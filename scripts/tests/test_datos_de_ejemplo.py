"""The example data is invented: none of the words of a list kept outside the repository appears in it."""
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
WORDS = Path.home() / '.config/deep-work/palabras-vetadas.txt'
# Everything that ends up in a picture: the iPhone's sample with its flows, and the Mac scenes.
WHERE = ['ios', 'scripts/visor']


def words(text):
    return [line.strip().casefold() for line in text.splitlines() if line.strip() and not line.startswith('#')]


def places(root, names, forbidden):
    """`file:line` of each match, never the word: a file named with one is told by its folder."""
    found = []
    for name in names:
        path, shown = root / name, name
        while any(word in shown.casefold() for word in forbidden): shown = shown.rpartition('/')[0]
        if shown != name: found.append(f'a name in {shown or "."}/')
        if path.is_symlink() or not path.is_file(): continue
        try: lines = path.read_text(encoding='utf-8').splitlines()
        except UnicodeDecodeError: continue
        found += [f'{shown or "."}:{number}' for number, line in enumerate(lines, 1) if any(word in line.casefold() for word in forbidden)]
    return found


class DatosDeEjemplo(unittest.TestCase):
    def test_a_word_is_found_whatever_its_case_and_is_not_repeated_in_the_message(self):
        import tempfile
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder); (root / 'a.swift').write_text('uno\nlet x = "pRoHibidaOtra"\n'); (root / 'foto.png').write_bytes(b'\x89PNG\xff'); (root / 'b').mkdir(); (root / 'b/Prohibida.md').write_text('prohibida')
            self.assertEqual(places(root, ['a.swift', 'foto.png', 'b/Prohibida.md', 'Prohibida/c.md'], words('# nota\n\nProhibida\n')), ['a.swift:2', 'a name in b/', 'b:1', 'a name in ./'])

    @unittest.skipUnless(WORDS.is_file(), 'there is no list on this machine')
    def test_the_example_data_is_invented(self):
        forbidden = words(WORDS.read_text(encoding='utf-8'))
        self.assertTrue(forbidden, 'the list is empty')
        names = subprocess.check_output(['git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard', '--', *WHERE], cwd=ROOT, text=True).split('\0')
        self.assertEqual(places(ROOT, [n for n in names if n], forbidden), [], 'example data must be invented')


if __name__ == '__main__':
    unittest.main()
