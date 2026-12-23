"""A check never holds a measured time to a bare number: `inTime` (scripts/avance.swift) loosens the limit when the Mac is not alone."""
from pathlib import Path
import re
import unittest

PROJECT = Path(__file__).resolve().parents[2]
MEASURES = r'(?:Date\(\)\.timeIntervalSince\(|systemUptime\s*-|uptimeNanoseconds\s*-|CACurrentMediaTime\(\)\s*-|\b\w+Ms\(|\btimed\s*\{|\bms\s*\{|\bbest\s*\{)'
NAMED = re.compile(r'\b(\w+)\s*(?::\s*\w+\s*)?=(?!=)\s*(?:try\s+)?(?:await\s+)?[^;"=\n]*?' + MEASURES)
DIRECT = re.compile(r'Date\(\)\.timeIntervalSince\(\w+\)\s*<=?\s*\d')
# «… (12 ms)», «under 100 ms»: what the sentence promises is a time, however its number was reached.
SPOKEN = re.compile(r'\bms\b')


def bare_limits(text):
    """(line, what) of every measured time compared with a number outside `inTime`."""
    names, found = set(NAMED.findall(text)), []
    for number, line in enumerate(text.splitlines(), 1):
        code = re.sub(r'inTime\([^()]*(?:\([^()]*\)[^()]*)*\)', '', line)
        bare = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
        if re.match(r'\s*(?://|while\b)', bare): continue
        for name in names:
            if re.search(r'(?<![\w.])' + name + r'\s*<=?\s*\d', bare): found.append((number, name))
        if DIRECT.search(bare): found.append((number, 'Date().timeIntervalSince'))
        if 'check(' in bare.lower() and SPOKEN.search(' '.join(re.findall(r'"((?:\\.|[^"\\])*)"', code))):
            found += [(number, name) for name in re.findall(r'([\w.\[\]]+)\s*<=?\s*\d', bare) if (number, name) not in found]
    return found


class TestTimeLimits(unittest.TestCase):
    def test_it_catches_them(self):
        for text in ('let drop = ms { x() }\ntry check("no espera", drop < 100)',
                     'let start=try timed{try work()}\ntry checks.check("no espera",start<0.2)',
                     'try check("a la vez", Date().timeIntervalSince(started) < 2.5 && ok)',
                     'let took = Date().timeIntervalSince(asked); print(took)\ntry check("junto", ok && took < 3)',
                     'handlerMs = (ProcessInfo.processInfo.systemUptime-before)*1000\ntry check("sin esperar", open && handlerMs < 50)',
                     'let controls = frameMs(blurred: 15)\ntry expect("en un fotograma", controls < 16.7)',
                     'let took = (CACurrentMediaTime() - began) * 1000\ntry check("a tiempo", took < 16)',
                     'try check("120 events draw within 150 ms", resize.frames < 0.15)'):
            self.assertTrue(bare_limits(text), text)

    def test_and_nothing_else(self):
        for text in ('let drop = ms { x() }\ntry check("no espera", inTime(drop, under: 100))',
                     'let start = Date()\nwhile Date().timeIntervalSince(start) < 3 { spin() }',
                     'try check("dura 30 min", asked.timeIntervalSince(from) == 1800 && events.count < 3)',
                     '// drop < 100 era el límite'):
            self.assertEqual(bare_limits(text), [], text)

    def test_no_check_of_the_mac_has_one(self):
        found = [f'{path.relative_to(PROJECT)}:{line} {name}' for path in sorted((PROJECT / 'native-swift').rglob('*.swift')) if 'tests' in path.parts
                 for line, name in bare_limits(path.read_text())]
        self.assertEqual(found, [], 'usa inTime(tiempo, under: límite)')


if __name__ == '__main__': unittest.main()
