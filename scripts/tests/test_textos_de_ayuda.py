"""AppKit does not keep the `owner` of a help tag: one made on the spot is gone when the pointer asks for its text, and the app can close."""
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
CALL = re.compile(r'\baddToolTip\s*\(')
OWNER = re.compile(r'\bowner\s*:\s*self\s*,')


def unkept(text):
    """The lines that give a help tag an owner other than the view itself."""
    lines = []
    for call in CALL.finditer(text):
        depth, end = 1, call.end()
        while end < len(text) and depth:
            depth += {'(': 1, ')': -1}.get(text[end], 0); end += 1
        if not OWNER.search(text[call.end():end]): lines.append(text.count('\n', 0, call.start()) + 1)
    return lines


class TextosDeAyuda(unittest.TestCase):
    def test_only_the_view_itself_is_a_safe_owner(self):
        self.assertEqual(unkept('a\naddToolTip(r, owner: "x" as NSString, userData: nil)\naddToolTip(f(r), owner: self, userData: nil)\n'
                                'addToolTip(\n  r,\n  owner: words(self, 1),\n  userData: nil)\naddToolTip(r, owner: self.text, userData: nil)'), [2, 4, 8])

    def test_no_help_tag_has_an_owner_nobody_keeps(self):
        names = subprocess.check_output(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard', '*.swift'], cwd=ROOT, text=True).split('\0')
        found = [f'{name}:{line}' for name in names if name and (ROOT / name).is_file() for line in unkept((ROOT / name).read_text(encoding='utf-8'))]
        self.assertEqual(found, [], 'give the view itself as owner, and answer in view(_:stringForToolTip:point:userData:)')


if __name__ == '__main__': unittest.main()
