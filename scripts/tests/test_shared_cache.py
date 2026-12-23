"""The shared cache is one folder for every checkout: publishing in it never trips over what another one drops."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

PROJECT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT / 'scripts'))
import swift_targets


class TestSharedCache(unittest.TestCase):
    def test_publishing_at_once_with_no_room_never_fails(self):
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(swift_targets, 'SHARED_BYTES', 400):
            cache, product = Path(folder) / 'cache', Path(folder) / 'Module.o'
            cache.mkdir(); product.write_bytes(b'x' * 100)
            with ThreadPoolExecutor(12) as pool:
                for done in [pool.submit(swift_targets.share, cache / str(n), [product]) for n in range(300)]: done.result()

    def test_the_least_used_go_first(self):
        with tempfile.TemporaryDirectory() as folder:
            cache, product = Path(folder) / 'cache', Path(folder) / 'Module.o'
            cache.mkdir(); product.write_bytes(b'x' * 1000)
            with mock.patch.object(swift_targets, 'SHARED_BYTES', 2500):
                for n in range(3):
                    swift_targets.share(cache / str(n), [product])
                    swift_targets.os.utime(cache / str(n), (n + 1, n + 1))
                swift_targets.share(cache / 'new', [product])
            self.assertEqual({entry.name for entry in cache.iterdir()}, {'2', 'new'})


if __name__ == '__main__': unittest.main()
