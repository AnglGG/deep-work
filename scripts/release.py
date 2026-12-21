"""Turn a signed build into a Sparkle release: zip, EdDSA signature, optional delta, signed appcast.

    python3 scripts/release.py prepare --app "build/Deep Work.app" --channel nightly \
        --download-base https://github.com/OWNER/REPO/releases/download/TAG --out dist \
        [--appcast-url URL | --appcast FILE] [--delta]  # private key: DEEPWORK_SPARKLE_PRIVATE_KEY or --key-file

One appcast holds both channels (T3 Code's model): stable items carry no <sparkle:channel>, nightly items
carry `nightly`; a nightly user sees both, a stable user only stable. The previous feed is verified with
the same key before anything in it is trusted. Keeps every stable item and the newest KEEP_NIGHTLY nightlies.

    python3 scripts/release.py keys --out DIR   # new EdDSA pair with openssl (never the login keychain)
"""
import argparse
import base64
from email.utils import formatdate
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sparkle

SPARKLE_NS = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
DC_NS = 'http://purl.org/dc/elements/1.1/'
ET.register_namespace('sparkle', SPARKLE_NS)
ET.register_namespace('dc', DC_NS)
KEEP_NIGHTLY = 10
TITLE = 'Deep Work'


def s(tag): return f'{{{SPARKLE_NS}}}{tag}'


def tool(name): return str(sparkle.ensure_sparkle() / 'bin' / name)


class Signer:
    """sign_update with the private key on stdin: the key never touches disk or argv."""
    def __init__(self, key): self.key = key.strip()

    def run(self, *arguments):
        result = subprocess.run([tool('sign_update'), '--ed-key-file', '-', *arguments],
                                input=self.key, capture_output=True, text=True)
        if result.returncode: raise RuntimeError(f'sign_update {arguments[-1]}: {result.stderr.strip()}')
        return result.stdout.strip()

    def file(self, path): return self.run('-p', str(path))
    def feed(self, path): self.run('--disable-signing-warning', str(path))
    def verify_feed(self, path):
        return subprocess.run([tool('sign_update'), '--verify', '--ed-key-file', '-', str(path)],
                              input=self.key, capture_output=True, text=True).returncode == 0


def app_info(app): return plistlib.loads((Path(app) / 'Contents/Info.plist').read_bytes())


def zip_app(app, archive):
    archive.unlink(missing_ok=True)
    subprocess.run(['ditto', '-c', '-k', '--sequesterRsrc', '--keepParent', str(app), str(archive)], check=True)
    return archive


def unzip_app(archive, into):
    into.mkdir(parents=True, exist_ok=True)
    subprocess.run(['ditto', '-x', '-k', str(archive), str(into)], check=True)
    return next(into.glob('*.app'))


def empty_feed():
    rss = ET.Element('rss', {'version': '2.0'})
    channel = ET.SubElement(rss, 'channel')
    ET.SubElement(channel, 'title').text = TITLE
    return ET.ElementTree(rss)


def load_feed(path, signer):
    if path is None or not Path(path).exists(): return empty_feed()
    if not signer.verify_feed(path): raise RuntimeError(f'{path}: appcast signature does not verify with this key')
    return ET.parse(path)


def items(feed): return feed.getroot().find('channel').findall('item')


def item_channel(item):
    node = item.find(s('channel'))
    return node.text if node is not None else 'stable'


def item_version(item): return int(item.find(s('version')).text)


def enclosure(parent, url, length, signature, **extra):
    attributes = {'url': url, 'length': str(length), 'type': 'application/octet-stream', s('edSignature'): signature}
    attributes.update({s(key): value for key, value in extra.items()})
    return ET.SubElement(parent, 'enclosure', attributes)


def previous_item(feed, channel, version):
    """Newest older item a user on `channel` may be running: same channel (stable also for nightly users)."""
    candidates = [item for item in items(feed) if item_version(item) < version
                  and (item_channel(item) == channel or channel == 'nightly')]
    return max(candidates, key=item_version, default=None)


def make_delta(old_archive, new_app, out, work):
    old_app = unzip_app(old_archive, work / 'old')
    subprocess.run([tool('BinaryDelta'), 'create', str(old_app), str(new_app), str(out)], check=True,
                   capture_output=True)
    return out


def add_item(feed, *, app, archive, url, channel, signer, delta=None):
    info = app_info(app)
    version = int(info['CFBundleVersion'])
    channel_node = feed.getroot().find('channel')
    for item in items(feed):  # rebuilding the same version on the same channel replaces it
        if item_version(item) == version and item_channel(item) == channel: channel_node.remove(item)
    item = ET.SubElement(channel_node, 'item')
    ET.SubElement(item, 'title').text = f'{TITLE} {info["CFBundleShortVersionString"]}'
    ET.SubElement(item, 'pubDate').text = formatdate(usegmt=True)
    ET.SubElement(item, s('version')).text = str(version)
    ET.SubElement(item, s('shortVersionString')).text = info['CFBundleShortVersionString']
    ET.SubElement(item, s('minimumSystemVersion')).text = info.get('LSMinimumSystemVersion', '14.0')
    if channel != 'stable': ET.SubElement(item, s('channel')).text = channel
    enclosure(item, url, archive.stat().st_size, signer.file(archive))
    if delta:
        deltas = ET.SubElement(item, s('deltas'))
        enclosure(deltas, delta['url'], delta['path'].stat().st_size, signer.file(delta['path']),
                  version=str(version), deltaFrom=str(delta['from']))
    prune(feed)
    return item


def prune(feed):
    channel_node = feed.getroot().find('channel')
    nightly = sorted((item for item in items(feed) if item_channel(item) == 'nightly'), key=item_version, reverse=True)
    for item in nightly[KEEP_NIGHTLY:]: channel_node.remove(item)
    ordered = sorted(items(feed), key=item_version, reverse=True)
    for item in ordered: channel_node.remove(item)
    channel_node.extend(ordered)


def write_feed(feed, path, signer):
    ET.indent(feed)
    feed.write(path, encoding='utf-8', xml_declaration=True)
    signer.feed(path)


def fetch(url, target):
    try:
        with urllib.request.urlopen(url, timeout=120) as response, open(target, 'wb') as output:
            shutil.copyfileobj(response, output)
        return target
    except urllib.error.HTTPError as error:
        if error.code == 404: return None
        raise


def prepare(args, key):
    signer = Signer(key)
    app = Path(args.app).resolve()
    info = app_info(app)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    base = f'Deep-Work-{info["CFBundleShortVersionString"]}'
    archive = zip_app(app, out / f'{base}.zip')
    with tempfile.TemporaryDirectory() as work:
        work = Path(work)
        previous = args.appcast or (fetch(args.appcast_url, work / 'previous.xml') if args.appcast_url else None)
        feed = load_feed(previous, signer)
        delta = None
        version = int(info['CFBundleVersion'])
        older = previous_item(feed, args.channel, version) if args.delta else None
        if older is not None:
            old_url = older.find('enclosure').get('url')
            local = Path(args.out) / Path(old_url).name  # already next to the feed (local runs)
            old_archive = local if local.exists() else fetch(old_url, work / 'old.zip')
            if old_archive and old_archive.exists():
                old_version = item_version(older)
                path = make_delta(old_archive, app, out / f'{base}-from-{old_version}.delta', work)
                delta = {'path': path, 'from': old_version, 'url': f'{args.download_base}/{path.name}'}
        add_item(feed, app=app, archive=archive, url=f'{args.download_base}/{archive.name}',
                 channel=args.channel, signer=signer, delta=delta)
        write_feed(feed, out / 'appcast.xml', signer)
    print(f'{archive}\n{out / "appcast.xml"}' + (f'\n{delta["path"]}' if delta else ''))


def keys(out):
    """A new EdDSA pair: <out>/sparkle-private-key.txt (0600, base64 seed) and the public key on stdout."""
    out.mkdir(parents=True, exist_ok=True)
    pem = subprocess.run(['openssl', 'genpkey', '-algorithm', 'ed25519'], capture_output=True, check=True).stdout
    private = subprocess.run(['openssl', 'pkey', '-outform', 'DER'], input=pem, capture_output=True, check=True).stdout[-32:]
    public = subprocess.run(['openssl', 'pkey', '-pubout', '-outform', 'DER'], input=pem, capture_output=True, check=True).stdout[-32:]
    target = out / 'sparkle-private-key.txt'
    descriptor = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, 'w') as stream: stream.write(base64.b64encode(private).decode() + '\n')
    print(base64.b64encode(public).decode())


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest='command', required=True)
    p = commands.add_parser('prepare')
    p.add_argument('--app', required=True)
    p.add_argument('--channel', choices=('stable', 'nightly'), required=True)
    p.add_argument('--download-base', required=True)
    p.add_argument('--out', required=True)
    p.add_argument('--appcast', type=Path, help='previous appcast file')
    p.add_argument('--appcast-url', help='previous appcast URL (404 = first release)')
    p.add_argument('--delta', action='store_true', help='binary delta from the previous item the channel may run')
    p.add_argument('--key-file', type=Path)
    k = commands.add_parser('keys')
    k.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if args.command == 'keys': return keys(args.out)
    key = args.key_file.read_text() if args.key_file else os.environ.get('DEEPWORK_SPARKLE_PRIVATE_KEY', '')
    if not key.strip(): sys.exit('release: no private key (DEEPWORK_SPARKLE_PRIVATE_KEY or --key-file)')
    prepare(args, key)


if __name__ == '__main__':
    main()
