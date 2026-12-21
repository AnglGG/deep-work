#!/bin/zsh
# One release, as .github/workflows/release.yml runs it (and as it can be rehearsed locally without publishing).
#
# Channel: a v* tag → stable (short version = tag); anything else → nightly (MARKETING_VERSION-nightly.N).
# CFBundleVersion N = commits reachable from HEAD (needs a full clone). Env:
#   RELEASES_REPO   owner/repo whose Releases host archives and the feed (required)
#   CHECK_BASE      commit the change is measured from (check.sh --base, state round trip); default HEAD~1
#   SKIP_CHECK=1    skip check.sh (local rehearsal of the packaging only)
#   PUBLISH=1       create the GitHub release and replace the feed (CI only; needs GH_TOKEN)
#   DEEPWORK_SPARKLE_PRIVATE_KEY  EdDSA private key (secret); DEEPWORK_FEED_URL overrides the feed
set -euo pipefail
project="${0:A:h:h}"
cd "$project"
ref="${GITHUB_REF:-refs/heads/$(git branch --show-current)}"
count="$(git rev-list --count HEAD)"
marketing="$(python3 -c 'import sys; sys.path.insert(0, "scripts"); import release_info; print(release_info.MARKETING_VERSION)')"
if [[ "$ref" == refs/tags/v* ]]; then
  channel=stable; short="${ref#refs/tags/v}"; tag="v$short"
else
  channel=nightly; short="$marketing-nightly.$count"; tag="nightly-$count"
fi
repo="${RELEASES_REPO:?RELEASES_REPO=owner/repo}"
downloads="https://github.com/$repo/releases/download"
export DEEPWORK_BUILD_NUMBER="$count" DEEPWORK_SHORT_VERSION="$short" DEEPWORK_CHANNEL="$channel"
export DEEPWORK_FEED_URL="${DEEPWORK_FEED_URL:-$downloads/appcast/appcast.xml}"
[[ -n "${DEEPWORK_SPARKLE_PUBLIC_KEY:-}" || -s scripts/sparkle-public-key.txt ]] || { echo "no public EdDSA key" >&2; exit 1; }
base="${CHECK_BASE:-HEAD~1}"
echo "release $tag: channel=$channel CFBundleVersion=$count short=$short base=$base feed=$DEEPWORK_FEED_URL"

if [[ "${SKIP_CHECK:-0}" != 1 ]]; then
  zsh scripts/check.sh --base "$base"                      # impact-selected groups (feedback mode; no attestation)
  python3 scripts/state_roundtrip.py --base "$base"        # N (base) ↔ N+1 (this commit) on one state.json
fi
zsh scripts/build.sh --incremental                         # reuses check.sh's build when sources match
python3 scripts/install.py --check "build/Deep Work.app"   # approved icon, bundle id, codesign strict/deep
plutil -extract CFBundleVersion raw "build/Deep Work.app/Contents/Info.plist"

rm -rf dist
python3 scripts/release.py prepare --app "build/Deep Work.app" --channel "$channel" \
  --download-base "$downloads/$tag" --appcast-url "$DEEPWORK_FEED_URL" --delta --out dist

if [[ "${PUBLISH:-0}" == 1 ]]; then
  notes="Commit $(git rev-parse --short HEAD) · CFBundleVersion $count"
  flags=(); [[ "$channel" == nightly ]] && flags=(--prerelease)
  gh release create "$tag" dist/*.zip(N) dist/*.delta(N) --repo "$repo" --title "Deep Work $short" --notes "$notes" $flags
  gh release view appcast --repo "$repo" >/dev/null 2>&1 ||
    gh release create appcast --repo "$repo" --title "Feed de actualizaciones" --notes "appcast.xml de Sparkle (firmado)" --prerelease
  gh release upload appcast dist/appcast.xml --repo "$repo" --clobber
fi
ls -l dist
