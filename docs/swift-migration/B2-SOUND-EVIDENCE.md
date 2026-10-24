# B2 — Sonido Swift

Responsable: Sol implementador; coordinación/revisión/integración: Astra.
Inicio UTC observado: 2026-10-24T22:01:39Z.
HEAD inicial: f32dacf728ffff10cb7d3f68c41be0867ae44bfc, árbol limpio.
Baseline: build/swift-b2-sound-baseline.json.
Worktree T3 conservado; sin subdelegación ni cambio de binding.

## Alcance y dueños

- SoundDomain (Foundation): preferencias restringidas, biblioteca YouTube, validación
  de enlaces, renombrado, borrado/deshacer de 8 segundos, selección, cola por ID,
  permutación, historial anterior/siguiente, avance/repetición al agotarse, posición,
  restauración y recuperación de vídeos no disponibles. Solo solicita audioPaused
  mediante SessionAudioControl; no conserva ni escribe registros de Sesión.
- SoundAdapter: AVAudioPlayer para archivos y ruidos, índice local legacy, importación
  con validación/commit/rollback, exclusión de motores, selector de archivos inyectable,
  IFrame YouTube efímero. WebKit solo existe dentro de ese adaptador; HTML mínimo
  reproduce y comunica estado, sin biblioteca ni controles de producto web.
- SoundUI: vista AppKit hospedable; controles, biblioteca con filas conservadas por ID,
  pegado, edición/foco, acciones, mensajes, deshacer, volumen y pausa. Sin AppShell,
  Calendario, almacenamiento ni reglas de cola propios.
- Cada módulo declara su manifiesto y harness en sus paths exclusivos. El registro
  existente descubre swift-sound-domain / swift-sound-adapter / swift-sound-ui.
  Todos los archivos Swift de producto y pruebas permanecen <=100 líneas.

## Conexión exacta para el integrador

En el ejecutor main, con UN CompatibleDocument ya abierto y su dueño de Sesiones:

```swift
let youtube = IFramePlayback()
let engine = try NativeSoundEngine(directory: isolatedOrFinalAudioDirectory,
    bundledDirectory: bundledMusicDirectory, outputMuted: false, youtube: youtube)
let sound = try SoundController(storage: document.soundSettings(), engine: engine,
    audioControl: sessionsAudioControl)
let picker = SoundFilePicker()
let screen = SoundPanel(controller: sound, importFiles: { picker.choose(completion: $0) })
screen.setExpanded(false) // estado inicial del host; abrir por intención del pie
```

Shell hospeda `screen` como overlay con el tamaño de contenido completo
560×660/420×520; las regiones transparentes no capturan clicks. `setExpanded(_:)`
controla el panel; el pie propio contiene el toggle y las opciones. El host aporta
su fondo y las demás vistas; las capturas aisladas usan un fondo neutro claro/oscuro.
Shell cierra el overlay por click exterior llamando setExpanded(false); el hitTest
del panel deja pasar esas regiones y Escape se resuelve en su responder local.
`SoundController.snapshot` devuelve valores, no estado mutable.
`SoundController.onChange` tiene un consumidor de presentación (SoundPanel lo conecta).
Para varios observadores, componer un único callback en Composition tras crear la vista.

Conectar `handle(SessionSoundIntent)` a los efectos de SessionComposition.
Antes de prepare/play, Composition entrega la identidad y fase confirmadas con
`setSession(id:running:review:)`; no hay copia autoritativa del activo en Sonido.
Con id vacío no se solicita audioPaused: la escucha libre funciona aunque Sesiones
rechace mutaciones sin activo. Con id activo, incluso pausado, Sonido solicita el cambio.
El pulse existente puede llamar `refresh()` para refrescar posición y caducidad de
Deshacer; no se añade otro reloj de negocio. Los callbacks de AVFoundation y WebKit
vuelven al main actor. La conformidad del protocolo legacy no aislado utiliza
`@preconcurrency`: la composición debe respetar el contrato main fijado en B1.

Ajustes: exclusivamente SoundSettingsStorage / claves B2. El motor guarda solo el
índice local `music-index.json`, Music/ y Noise/ bajo la ruta inyectada. No escribe
state.json ni abre una ruta personal por defecto. CompatibleDocument es el único
escritor del envelope. `tests.dependencies:[Infrastructure]` permite al harness usar
ese dueño real sin introducir una dependencia de infraestructura en producción.

## Bloques y evidencia observada durante implementación

1. Biblioteca/cola/ajustes: compilación del dominio y recorrido público local.
   Enlaces canónicos, lotes inválidos/duplicados, renombrado con ID estable, fallo de
   guardado, deshacer que mezcla adiciones, restauración de biblioteca explícita vacía
   y migración del enlace antiguo. Cola ordenada/shuffle, reordenación por ID,
   eliminación de vídeo actual, no disponibles, renovación de sesión y tiempo.
2. Adaptadores: AVFoundation real con WAV sintético y salida en cero. Importa/rechaza,
   reloj avanza, pausa/reanuda, seek, selección fallida conserva ID y ruidos white/pink/
   brown en bucle. Motor YouTube sustituido por driver offline, sin red ni sonido.
   Fallo real del índice revierte copias; índice ilegible propaga error. CompatibleDocument
   mezcla ajustes con registros/campos ajenos y ledger intactos, fallo real de escritura,
   reintento intercalado y restauración de preferencias en proceso separado.
3. Vista: NSButton.performClick, NSEvent local command-V y Enter al field editor real,
   renombrado por delegate, fila estable, borrar/deshacer, reproducción/pausa y foco;
   ventanas borderless ocultas, activationPolicy.prohibited, observación de activación.
   Matriz claro/oscuro × 560×660/420×520 × música, vacío, reproducción, edición, error,
   ordenado y carga; 28 PNG, fixtures comparables a verification/youtube-appearance.js.

Primeros builds/suites dirigidos se ejecutaron con swift_targets.py --module ... --test
bajo build/sound-{domain,adapter,ui}/. Los reportes incrementales permanecen allí.
Una repetición manual de AudioChecks reutilizó un directorio de importación previo:
falló la expectativa de una biblioteca inicialmente vacía. Se conservó el reporte y
se usó un directorio nuevo; el runner siempre proporciona directorios aislados nuevos.
No se atribuyó ese fallo al producto ni se borró evidencia.

Comparación visual: referencias legacy conservadas en
/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-af25044f/verification/runtime/20261024-214945-069340-ab3cc716/youtube-appearance/youtube-matrix/.
Se inspeccionaron light-normal-playing, light-normal-empty y light-compact-error;
se corrigieron anclaje/ancho/altura, orden de feedback, filas, controles monocromos,
switch, texto truncado y edición de una línea. Las diferencias de rasterizado,
material/sombra y controles AppKit impiden afirmar identidad píxel a píxel.
El fondo/dial/chrome ajenos no están dibujados por este frente y no quedan acreditados
por la captura aislada de SoundPanel sobre fondo neutro.

## Seguridad y límites

No instalación, push ni PR; no arranque legacy modificado. No se abrió, cerró ni mató
la app instalada, ni se tocó su estado personal o build/verified/build/installed-*.
Sin permisos, EventKit, llavero, entrada global, activación o reproducción audible.
YouTube real y panel de archivos están implementados/compilados, pero sus efectos de
servicio no se prueban: fixtures sin red y sin panel visible. El título de lista usa
la misma página pública de lista que el adaptador anterior, sin endpoints privados
ni yt-dlp. No se acredita VoiceOver ni foco humano en primer plano.
No CPU/energía medidas. La migración completa de la app y el corte B3 pertenecen al
integrador; este documento acredita solamente el frente Sonido y enumera sus límites.

## Cierre

Feedback conservado (cada repetición responde a cambios o fallos concretos):

| Run | Resultado | Motivo de nueva evidencia |
|---|---|---|
| 20261024-221804-753582-078fcfaa | unit falló antes de grupos | guarda textual interpretó un nombre de aserción como motor AV en harness; renombrado sin tocar tooling |
| 20261024-221959-607548-7d410e34 | 293 checks, verde, 72.80 s | primer feedback de los tres módulos |
| 20261024-222153-338873-f10fd01e | 295 checks, verde, 46.29 s | restaurar tiempo/índice sin shuffle y mantener intención al cambiar fuente |
| 20261024-222432-899822-b1facc37 | 296 checks, verde | cola ordenada reanudada no avanza otra vez; ignorar callback del reproductor sustituido |
| 20261024-222553-122120-f832c0b2 | 299 checks, verde, 55.22 s | calendar fix compartido; edición de una línea, vacío/error comparables sin undo previo |
| 20261024-222721-113981-9fe63423 | 299 checks, verde, 72.26 s | base durable compartida, ocultar subtítulo al editar y separar retry/volumen |

Los tiempos son del runner observado, no una suma de fases solapadas ni medida de
implementación/ahorro. Build/sound-* conserva iteraciones previas manuales.
Revisión de consumidor real adicional: SessionAudioControl rechaza sin activo;
se protege escucha libre y se añade regresión. La matriz de música mostró botones
solapados: se ajustaron anchos y se añadieron aserciones geométricas de música/retry.
Feedback posterior conservado:

- 20261024-222902-049358-f7b00d94: unit224/domain37/adapter21/UI26 = 308,
  verde, 87.87 s; escucha libre sin activo y separación de acciones de música.
- 20261024-223204-456648-25fea173: unit224/UI26, verde, 36.34 s; dibujo explícito
  fuera de pantalla y tamaño de ventana oculto, sin caché parcial entre dimensiones.
- 20261024-223307-548591-aa1fcc8f: unit224/UI27, verde, 44.60 s; iteración intermedia
  de entrada multilinea. Comparar handler original reveló que Enter guarda y Shift+Enter
  inserta línea; se corrigió antes de cierre y no se usa esa semántica intermedia.
- 20261024-223501-913279-2ae3cc90: unit224/UI32, verde, 53.36 s; guardar/cancelar,
  exclusión de edición, retorno de foco y carga sin solapamiento. 28 PNG.
- 20261024-223620-128814-d864d09e: unit224/UI36, verde, 39.19 s; handlers reales
  de nombre inválido, Guardar y Cancelar, sin pérdida de ID.
- 20261024-223823-369656-5f188608 y 20261024-223916-546362-f47d6f8a:
  unit226/UI36, verdes, 26.64/15.75 s; nueva unit compartida y guardas del bitmap
  (invalidación del árbol, memoria inicializada, flush y área opaca suficiente).
  Las capturas finales añaden fondo neutro detrás del producto para inspección.

El parche upcoming 07eab8d se aplicó como 8abdf6a. El run común final
/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-a4853e39/verification/runtime/20261024-223708-765723-5e45c79b/
y sus referencias se exponen por symlinks originales. El runner, no esta nota, decide
compatibilidad. No se alteraron recibos ni se borraron runs.

Última matriz nativa y unit: 20261024-224017-848390-e8f01d77,
unit226/UI36, passed/snapshotUnchanged/sourcesUnchanged true, 23.80 s.
Capturas: verification/runtime/20261024-224017-848390-e8f01d77/swift-sound-ui/*.png
(28 PNG). Revisión visual final de carga, edición, error, biblioteca, música y vacío;
los PNG opacos se dibujan sobre fondo neutro, sin activar la ventana. La inspección
incluye comprobación de píxeles reales ante la representación parcial de transparencia
observada en el visor; no se confunde ese visor con una prueba de servicio.
Revisión vigente: build/reviews/swift-b2-sound-delivery.json, registrada desde base
f32dacf tras commit; el intento sin --base no consideró las imágenes del módulo porque
HEAD ya estaba limpio. No fue fallo de producto ni motivó repetir grupos verdes.

Puerta final REAL: zsh scripts/check.sh, sin flags de feedback.
Run: verification/runtime/20261024-224107-790828-65e4277b/.
- delivery.json: deliveryReady:true, missingGroups:[], executedGroups:[unit].
- summary.json: passed:true, sourcesUnchanged:true, snapshotUnchanged:true.
- unit226, 5.39 s; cobertura previa de 31 grupos reutilizada por hashes/entorno.
- Log: build/swift-b2-sound-delivery.log. Sin fuentes modificadas durante la pasada.
- Dominio37 y adaptador21: evidencia 20261024-222902-049358-f7b00d94 vigente;
  UI36: 20261024-224017-848390-e8f01d77 vigente. Servicios reales de YouTube no probados.

Commits propios de producto/pruebas: 8a828b6, 5675cca, 2fc8e26.
Pendiente B3 (dueño integrador): conectar el único CompatibleDocument y SessionAudioControl,
identidad/fase de Sesión, pulse, callbacks compuestos y host/cierre exterior; quitar dueños
legacy en el corte de composición y verificar la app Swift integrada. Son puertos completos
locales, no un cambio de arranque en este frente. La comparación de la app entera y las
pruebas humanas/YouTube de red/NSOpenPanel real siguen fuera de esta evidencia.
Se aplicaron los parches comunes autorizados ee8881d y 27a4019 mediante cherry-pick;
no se editaron sus herramientas. Sus hashes locales son 0074452 y 85c687b.
Calendar fix 13f1c162 se aplicó como 4f1a598; lote durable autorizado
46fb781 + 6e846f7 + 9fcd3a2 como 6955644 + dcfd05c + 480a633.
Medidor local ejecutado UNA vez: /tmp/deepwork-swift-b2-sound-usage.json.
Ventana UTC 2026-10-24T22:01:39Z → 2026-10-24T22:41:42Z; 15 sesiones locales
concurrentes. No atribuye consumo individual ni acredita ahorro causal; caché/tokens
no equivalen a cuota y pueden faltar inferencias todavía activas. Sin medición CPU/energía.
