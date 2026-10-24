# B2 Sonido — revisión de callbacks

Responsable: Sol implementador, sin subdelegación.
Inicio UTC: 2026-10-24T22:43:20Z. Base explícita: 63a376e1903bb7beb8f259a6c6fc7a1d28e88113.
Baseline: build/swift-sound-callback-review-baseline.json.
Commit de producto y regresión: 9dbd1c0.

## Causa y comportamiento corregido

IFramePlayback posee web vigente, candidato y AdapterPlayback. Los consumidores
reciben snapshot/onChange mediante YouTubePlaybackDriver; no cambia su contrato.
didReceive ya filtra identidad. No se modifica ese callback ni la composición.

- Terminación: faltaba validar identidad. Una web sustituida o candidato cancelado
  desconectaba falsamente el vigente. Ahora esos callbacks se ignoran sin notificar.
- Fallo provisional: se cancelaba cualquier candidato, aunque fallara el vigente.
  Ahora solo se elimina el candidato que falló y se conserva otro candidato cargando.
- Terminación del candidato: se libera antes de stopLoading, se termina su carga y
  se informa la interrupción; conserva conexión, reproducción, identidad y posición
  confirmadas del vigente. No envía comandos de pausa/reproducción al vigente.
- Terminación del vigente: desconecta y detiene su estado; conserva otro candidato,
  su URL pendiente e intención de carga, e informa la interrupción pertinente.
- Los errores provisionales conservan localizedDescription. loading refleja si
  todavía existe candidato. Los callbacks tardíos del candidato descartado no
  restauran errores ni cancelan intentos posteriores.

## Regresión observada y comprobación

CallbackChecks.swift utiliza @testable solo en el harness, WKWebView reales con
almacén efímero y llamadas directas a los métodos reales WKNavigationDelegate.
No es un modelo duplicado del handler. Inyecta identidades y estado inicial conocido;
no provoca una caída real del proceso WebKit ni entrega asíncrona del SO.
No carga HTML, navega, conecta YouTube ni necesita red o audio en estos 11 controles.
Incluye web sustituida, vigente con candidato diferente, terminación de ambos roles,
preservación de identidad/posición/error y callbacks tras cancelación explícita.

Comandos y retornos observados:

- `python3 scripts/swift_targets.py build/sound-callback-red --module SoundAdapter --test`
  compila producto anterior con la regresión nueva; retorno 0.
- `build/sound-callback-red/SoundAdapterChecks build/sound-callback-red/run --callbacks`
  retorna 1: «Replaced web termination is ignored» falla antes de corregir.
- Una sonda independiente enlazada al mismo producto anterior confirma el segundo
  bug: fallo provisional del vigente conserva candidato = false, retorno 1.
  Enlazada al producto corregido: true, retorno 0. Sonda conservada en
  /tmp/deepwork-sound-navigation-regression.swift; logs build/sound-navigation-{red,green}.log.
- Build equivalente en build/sound-callback-green y ejecución --callbacks: retorno 0,
  11 controles verdes; native-module.json acredita cero ventanas visibles/activación.
- `zsh scripts/check.sh --quick`: retorno 0, run 20261024-224422-397919-0f084502,
  unit226 + adapter32 = 258 checks; 40.31 s del runner. Incluye los 21 controles
  anteriores del adaptador (audio sintético con salida silenciada), sin sonido audible.
- Revisión del diff, contratos, errores e interacciones de identidad cerrada antes
  del gate: build/reviews/swift-sound-callback-review.json. Sin cambio visual de UI.
- `zsh scripts/check.sh`: retorno 0, run 20261024-224513-941636-e2a1d2cf,
  299 checks, 18.93 s; ejecuta unit226/domain37/UI36 y reutiliza 33 grupos,
  incluido adapter32. deliveryReady:true, missingGroups:[], passed:true,
  sourcesUnchanged:true y snapshotUnchanged:true. Sin completa adicional.

Recibo: verification/runtime/20261024-224513-941636-e2a1d2cf/delivery.json.
Log: build/sound-callback-delivery.log. Los runs originales de Sonido e Historial
se exponen por symlinks hacia sus entradas originales, conservando su cadena.
El runner decidió compatibilidad por hashes; no se editaron reportes ni se limpiaron.

## Límites, alcance y medición

Solo SoundAdapter, su harness y esta nota. Tooling, composición y otros módulos
intactos; archivos Swift cambiados de 59, 51 y 33 líneas. Registro aquí por el alcance
exclusivo autorizado; no se modifica verification/RESULTS.md.
Sin instalación, push, permisos, datos personales, foco ni entrada global.
YouTube real, entrega real del callback por caída de WebKit y recuperación de red
no acreditados. Las pruebas verifican efectos del delegado sobre identidades reales.
El producto conserva la política existente de reproducción/intención del IFrame.

Medidor ejecutado UNA vez: /tmp/deepwork-swift-sound-callback-review-usage.json.
Ventana UTC 2026-10-24T22:43:20Z → 2026-10-24T22:45:43Z: 4 sesiones Codex.
Ventana compartida, sin atribución individual ni ahorro causal; solo registros
locales, caché/tokens no equivalen a cuota e inferencias activas pueden faltar.
Sin medición CPU/energía. Primer flujo: terminación tardía roja, después 11 casos
verdes; repetición motivada por corrección, sin retrabajo posterior observado.
Los tiempos de runner anteriores no se suman como tiempo de implementación.
