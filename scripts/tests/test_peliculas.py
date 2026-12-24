import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import peliculas as films


def still(value, seconds=0.5): return [value] * int(seconds * films.RATE)
def quiet(series): return films.stills([0] + [10 * (a != b) for a, b in zip(series, series[1:])])
def holes(series): return films.holes(series, quiet(series))
def arrives(series): return films.arrives(series, quiet(series))


class Films(unittest.TestCase):
    def test_what_disappears_on_the_way_is_found_and_when(self):
        series = still(2300) + [1700, 900, 400, 365, 1100] + still(1800)
        self.assertEqual(holes(series), [(32, 33)])

    def test_a_hole_that_stays_still_is_a_hole(self):
        self.assertEqual(holes(still(2300) + still(200, 0.4) + still(1800)), [(30, 53)])

    def test_all_but_empty_is_a_hole_however_long(self):
        self.assertEqual(holes(still(2300) + still(60, 2) + still(1800)), [(30, 149)])

    def test_a_place_with_less_where_the_film_rests_is_not_a_hole(self):
        self.assertEqual(holes(still(2300) + still(800, 1.3) + still(1800)), [])

    def test_the_app_comes_in_at_once(self):
        self.assertEqual(arrives(still(2000) + still(0, 0.8) + [900, 1900] + still(2200)), [])
        self.assertEqual(arrives(still(2000) + still(0, 2) + [900, 1900] + still(2200)), [], "however long iOS takes")
        self.assertEqual(arrives(still(2000) + still(0, 0.8) + still(1200, 1) + still(2200)), [(78, 138)], "half of it, and the rest a second later")
        self.assertEqual(arrives(still(2000) + still(0, 0.8) + still(2200) + still(0, 0.3) + still(2200)), [(108, 125)], "here, gone and here again")

    def test_a_film_where_nothing_happens_is_wrong(self):
        full = bytes((0, 255) * (films.WIDTH // 2)) * films.HEIGHT
        self.assertEqual(films.wrong('testDia', [full] * 200), ['no pasa nada, o la imagen no llega a quedarse quieta'])

    def test_less_to_draw_is_not_a_hole(self):
        self.assertEqual(holes(still(2300) + [1500, 700, 420] + still(400)), [])
        self.assertEqual(holes(still(400) + [500, 900, 1500] + still(2300)), [])

    def test_a_clock_that_ticks_keeps_the_picture_still(self):
        self.assertEqual(films.stills([0, 0, 0.22, 0] * 20), [(0, 79)])

    def test_a_text_that_fades_into_another_is_slow_and_one_that_changes_at_once_is_not(self):
        self.assertEqual(films.slow([0] * 30 + [0.6] * 12 + [0] * 30), [(29, 41)])
        self.assertEqual(films.slow([0] * 30 + [6.3] + [0.2] * 14 + [0] * 30), [], "the glow beside it goes out slowly")

    def test_two_places_with_as_much_drawn_are_two(self):
        one = bytes((0, 255) * (films.WIDTH // 2)) * films.HEIGHT; other = bytes((255, 0) * (films.WIDTH // 2)) * films.HEIGHT
        self.assertEqual(films.wrong('testPestana', [one] * 60 + [other] * 60), [])

    def test_before_the_first_touch_nothing_counts(self):
        full = bytes((0, 255) * (films.WIDTH // 2)) * films.HEIGHT; empty = bytes(films.WIDTH * films.HEIGHT)
        film = [full] * 60 + [empty] * 20 + [full] * 120
        self.assertIn('del segundo 1,00 al 1,32', films.wrong('testDia', film)[0])
        half = full[:len(full) // 2] + empty[:len(full) // 2]
        self.assertEqual(films.wrong('testDia', film + [half] * 60 + [full] * 60, ready=half), [])
        self.assertEqual(films.wrong('testDia', film, ready=bytes([90]) * len(full)), ['no se ve la pantalla de antes del primer toque'])
        self.assertEqual(films.wrong('testDia', [full] * 60 + [half] * 60 + [empty] * 60, end=half), [], 'after the last picture iOS takes the app away')
        self.assertEqual(films.wrong('testDia', film, end=bytes([90]) * len(full)), ['no se ve la pantalla del final'])

    def test_a_film_cut_short_is_named(self):
        class Read: returncode = 0; stdout = '{"testFailures": [{"testName": "testCaptura()", "failureText": "no está el campo\\nmás"}]}'
        self.assertEqual(films.cut('x', run=lambda *a, **k: Read), [('testCaptura', 'no está el campo')])
        class None_: returncode = 1; stdout = ''
        self.assertEqual(films.cut('x', run=lambda *a, **k: None_), [('?', 'sin decir por qué')])

if __name__ == '__main__': unittest.main()
