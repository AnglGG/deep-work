"""What every checks' executable carries (`scripts/sin_ventanas.m`): nothing of theirs reaches the screen, and none stays waiting."""
from pathlib import Path
import os
import signal
import subprocess
import tempfile
import unittest

GUARD = Path(__file__).resolve().parents[1] / 'sin_ventanas.m'
PROBE = '''
#import <AppKit/AppKit.h>
int main(int count, char **words) { @autoreleasepool {
    [NSApplication sharedApplication].activationPolicy = NSApplicationActivationPolicyProhibited;
    NSString *what = @(words[1]);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 80, 40) styleMask:0 backing:NSBackingStoreBuffered defer:YES];
    if ([what isEqual:@"menú"]) [[NSMenu new] popUpMenuPositioningItem:nil atLocation:NSZeroPoint inView:nil];
    if ([what isEqual:@"seguimiento"]) [NSNotificationCenter.defaultCenter postNotificationName:NSMenuDidBeginTrackingNotification object:[NSMenu new]];
    if ([what isEqual:@"ventana"]) [window orderFrontRegardless];
    if ([what isEqual:@"hoja"]) [window beginSheet:[NSWindow new] completionHandler:nil];
    if ([what isEqual:@"aviso"]) [[NSAlert new] runModal];
    if ([what isEqual:@"espera"]) sleep(20);
    return 0;
} }
'''


class SinVentanas(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory(); cls.addClassCleanup(cls.folder.cleanup)
        source = Path(cls.folder.name) / 'prueba.m'; source.write_text(PROBE)
        cls.binary = source.with_suffix('')
        subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fmodules', str(source), str(GUARD), '-o', str(cls.binary)], check=True)

    def run_probe(self, what, limit='10'):
        return subprocess.run([str(self.binary), what], env={**os.environ, 'CHECKS_LIMIT': limit}, capture_output=True, text=True, timeout=15)

    def test_nothing_reaches_the_screen(self):
        for what in ['menú', 'seguimiento', 'ventana', 'hoja', 'aviso']:
            with self.subTest(what):
                result = self.run_probe(what)
                self.assertEqual(result.returncode, 97, result.stderr)
                self.assertTrue(result.stderr.startswith('✗ la prueba intentó abrir'), result.stderr)

    def test_the_rest_goes_on(self): self.assertEqual(self.run_probe('nada').returncode, 0)

    def test_none_stays_waiting(self): self.assertEqual(self.run_probe('espera', limit='1').returncode, -signal.SIGALRM)


if __name__ == '__main__': unittest.main()
