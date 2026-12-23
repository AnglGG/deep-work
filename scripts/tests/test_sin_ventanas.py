"""What every checks' executable carries (`scripts/sin_ventanas.m`): nothing of theirs reaches the screen, and none stays waiting."""
from pathlib import Path
import os
import signal
import subprocess
import tempfile
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from verify import run_suite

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
    if ([what isEqual:@"globo"]) [[NSPopover new] showRelativeToRect:NSZeroRect ofView:window.contentView preferredEdge:NSRectEdgeMaxY];
    if ([what isEqual:@"archivos"]) [[NSOpenPanel openPanel] runModal];
    if ([what isEqual:@"delante"]) [NSApp activate];
    if ([what isEqual:@"otra app"]) [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"deep-work-que-no-existe:"]];
    if ([what isEqual:@"quitar"]) [window orderOut:nil];
    if ([what isEqual:@"espera"]) sleep(20);
    NSView *view = [NSView new];
    if ([what isEqual:@"nula"]) view.frame = CGRectNull;
    if ([what isEqual:@"cero entre cero"]) [view setFrameSize:NSMakeSize(0.0 / view.bounds.size.width, 10)];
    if ([what isEqual:@"origen"]) [view setFrameOrigin:NSMakePoint(10, INFINITY)];
    if ([what isEqual:@"regla"]) [view.widthAnchor constraintEqualToConstant:10].constant = CGFLOAT_MAX;
    if ([what isEqual:@"grande"]) { view.frame = NSMakeRect(-4000, 0, 20000, 1e5); [view.widthAnchor constraintEqualToConstant:10].constant = 20000; }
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

    def run_probe(self, what, limit='10', **more):
        return subprocess.run([str(self.binary), what], env={**{k: v for k, v in os.environ.items() if k != 'CHECKS_KEEP_GOING'}, 'CHECKS_LIMIT': limit, **more}, capture_output=True, text=True, timeout=15)

    def test_nothing_reaches_the_screen(self):
        for what in ['menú', 'seguimiento', 'ventana', 'hoja', 'aviso', 'globo', 'archivos', 'delante', 'otra app']:
            with self.subTest(what):
                result = self.run_probe(what)
                self.assertEqual(result.returncode, 97, result.stderr)
                self.assertTrue(result.stderr.startswith('✗ la prueba intentó abrir'), result.stderr)

    def test_no_view_takes_a_measure_that_is_not_finite(self):
        for what, said in [('nula', 'medida que no es finita'), ('cero entre cero', 'medida que no es finita'), ('origen', 'medida que no es finita'), ('regla', 'distancia imposible')]:
            with self.subTest(what):
                result = self.run_probe(what)
                self.assertEqual(result.returncode, 97, result.stderr)
                self.assertTrue(result.stderr.startswith('✗ la prueba intentó poner a NSView una ' + said), result.stderr)

    def test_going_on_it_is_written_down(self):
        result = self.run_probe('nula', CHECKS_KEEP_GOING='1')
        self.assertEqual(result.returncode, 0, result.stderr); self.assertIn('✗ la prueba intentó poner a NSView', result.stderr)

    def test_the_rest_goes_on(self):
        for what in ['nada', 'quitar', 'grande']: self.assertEqual(self.run_probe(what).returncode, 0, what)

    def test_none_stays_waiting(self): self.assertEqual(self.run_probe('espera', limit='1').returncode, -signal.SIGALRM)

    def test_a_group_cut_short_fails_and_says_why(self):
        for ending, said in [("echo '✗ la prueba intentó abrir un menú en la pantalla'; exit 97", 'la prueba intentó abrir un menú'), ("echo '✗ la prueba intentó poner a NSView una medida que no es finita'; exit 0", 'una medida que no es finita'), ('kill -ALRM $$', 'sin avanzar')]:
            folder = Path(tempfile.mkdtemp(dir=self.folder.name)); script = folder / 'grupo'
            script.write_text('#!/bin/sh\n' + ending + '\n'); script.chmod(0o755)
            with (folder / 'log.txt').open('w') as log, self.assertRaises(RuntimeError) as raised: run_suite(script, folder, log)
            self.assertIn(said, str(raised.exception))


if __name__ == '__main__': unittest.main()
