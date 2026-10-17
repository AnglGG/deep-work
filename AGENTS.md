# Deep Work — mapa para agentes

App macOS local (macOS 14+): AppKit aloja WKWebView; interfaz modular en
`web/`, servida desde el bundle mediante `deepwork://app/`. Sin servidor web.

## Dónde cambiar

- `native/App/`: composición, ciclo de vida y ventana; `native/Web/`: esquema,
  puente y adaptador IFrame. Dominios en `Audio/`, `YouTube/`, `Calendar/`,
  `State/`, `StatusBar/` y `Notch/`.
- `web/main.js` compone los dominios `session/`, `sound/`, `calendar/`,
  `progress/`, `state/` y `shared/`. Reutiliza sus reglas, clientes y vistas.
- Protocolo compartido: `web/shared/protocol.js` ↔
  `native/Protocol/BridgeProtocol.swift`. Conserva nombres y payloads.
- `window.deepWork` es un contrato estable de interacción y verificación.
  La guarda `tests/unit/architecture.test.js` protege las fronteras.
- `native/Verification/` contiene fixtures y modos aislados;
  `verification/` contiene escenarios, runner y manifiesto de grupos/impacto.
- [Arquitectura](docs/ARCHITECTURE.md), [pruebas](docs/TESTING.md),
  [deuda y límites](docs/TECH-DEBT.md), [diseño](DESIGN.md).

## Comandos desde la raíz

```sh
zsh scripts/build.sh                       # build completa y firma estable
zsh scripts/build.sh --incremental         # solo si cambian entradas
zsh scripts/check.sh                       # unitarias + impacto respecto a main
zsh scripts/check.sh --working-tree        # solo cambios desde HEAD + untracked
zsh scripts/check.sh --base <ref> --dry-run # inspeccionar selección
zsh scripts/check.sh --group youtube       # forzar grupo; conserva unitarias
zsh scripts/verify.sh --list
zsh scripts/verify.sh youtube-shuffle --repeat 5 --jobs 1
zsh scripts/verify.sh core calendar         # grupos concretos
zsh scripts/verify.sh --jobs 2              # suite completa; obligatorio antes de main
```

`check` compara rama, índice, working tree y archivos nuevos; el mapa mantenible
está en `verification/groups.py`. Un archivo desconocido o una pieza compartida
selecciona todo. `--group` puede repetirse. `verify` detecta fuentes distintas
por contenido y actualiza la build automáticamente. Solo web/música: copia y
firma sin Swift. Solo `unit`: no necesita build. El ciclo rápido **no sustituye
la suite completa antes de integrar en main**.

`--jobs` vale 2 por defecto; los grupos largos arrancan pronto. Una cadena
con restauraciones es un único trabajo.
Cada grupo web usa bundle ID, estado y preferencias propios; WKWebView usa
almacén efímero; no hay puertos. Grupos serie y motivos en `SERIAL_GROUPS`.
Informes, logs, copias de prueba y resumen en `verification/runtime/<run>/`.
`--repeat` conserva todos los intentos; no reintenta para esconder fallos.

## Cobertura por grupo

- `unit`: Node `tests/unit/` y Python `tests/tooling/`; reglas y arquitectura.
- `core`: sesión, persistencia, cierre/suspensión simulados, progreso y revisión.
- `appearance`: claro/oscuro, tamaños, sesión, historial y controles YouTube.
- `premium-dial`: gestos sintéticos, teclado, límites, restauración y apariencia.
- `stopwatch`: selector, conteo, pausa, cierre/Calendario, límite de 12 h, reinicio,
  menú/notch y matriz claro/oscuro de reposo, marcha, horas y foco.
- `custom`, `custom-ready`: editor de duración, preferencias y preparación.
- `audio`, `music`: puente, ruido y biblioteca; `native-audio`: AVAudioPlayer
  real silenciado, reloj, bucle e importación.
- `youtube`, `youtube-shuffle`: controles, listas, orden y restauración con stub.
- `calendar`: permisos/escrituras simulados, reinicio y apariencia, sin EventKit.
- `motion`: reglas de movimiento; `notch-snapshots`: renders fuera de pantalla.
- `native-policy`: políticas Foundation con adaptadores en memoria.

## Convenciones y evidencia

Diseño minimalista blanco y negro según [DESIGN.md](DESIGN.md). No añadas
patrones visuales ni dependencias si existe una pieza reutilizable. En pruebas
de apariencia usa foco programático y `[data-verification-focus]`: una ventana
oculta no activa `:focus-visible` como una interacción humana.

Commits con un propósito; para cambios de GPT termina el mensaje con una línea
en blanco y `Co-Authored-By: GPT-6.1 Sol <noreply@openai.com>`.
Registra comandos, retorno, runs, duración, fallos y límites en
[verification/RESULTS.md](verification/RESULTS.md). Compilar no prueba el flujo;
un stub no acredita servicios reales. Las intermitencias sin causa demostrada
siguen abiertas aunque varias repeticiones pasen.

## Restricciones obligatorias

- Verificación en segundo plano: sin sonido, ventanas visibles, activar apps,
  tomar foco ni usar ratón/teclado globales. No abras la app al terminar.
- No abras, cierres ni mates `~/Applications/Deep Work.app`.
- No escribas `~/Library/Application Support/Deep Work/state.json`.
- No toques `build/verified/` ni `build/installed-*`.
- No uses `tccutil`, no modifiques permisos ni aceptes avisos del llavero.
- Conserva la firma de build `Apple Development: Ángel Gallego (FYT3CY62ZP)`.
  Las copias aisladas de verificación se firman ad-hoc, nunca se instalan.
- No delegues a otros agentes.
