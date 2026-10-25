# B3 — latencia real y continuidad de interacción

Implementador único Sol medium/default, sin delegación. Inicio UTC
2026-10-25T11:21:25Z. Binding T3 comprobado: `t3-99c05e28`, rama
`t3/fix-swift-interaction-latency`, base `6ef0a79bb8d5cf14eb47bf6b7149bae918a263f7`,
árbol inicialmente limpio. Baseline: `build/latency-task-baseline.json`.
Skills: angl-development, diagnosing-bugs, verification-loop y ponytail;
para UX, Impeccable Operate animate/polish/critique/audit nativos, HIG y accessibility.
No subagentes ni cambios al checkout raíz/AGENTS ajeno.

## Reproducción y causa comprobada

Solo muestra pasiva del PID exacto instalado: `build/latency/installed-idle.sample.txt`;
estaba esperando eventos, no bloqueado continuamente. No se leyó su documento ni
se interactuó con esa app. El caso personal y su tamaño de historial no se atribuyen
al fixture. B3 deliveryReady previo no cubría latencia.

Bucle rojo: NSButton.mouseDown con mouseUp en cola privada de la app; composición
real NativeRuntime/DesktopApplication, documento y Metal, adaptadores externos fake.
Binarios originales intactos de `t3-38c5b9e1/build/Deep-Work-modules`. Primera señal:
1.000 registros, 11,2 s al cambiar modo, 3,2 s warm; CPU próxima al 100 %.
Perfil `baseline-scale.sample.txt`: configure → synchronize → ACK por registro →
JSON/write. Hipótesis enviadas a Astra antes de corregir: normalización y N ACKs;
búsquedas/serialización de archivo completo; refresco global de listas; render/input.

Experimentos separados, sin builds paralelos a medidas:

1. La escritura añadía `since:null` a sesiones legacy intactas. El journal compara
   JSON y generaba 1.000 recibos falsos; cada ACK reescribía todo el documento.
   Contador temporal SOLO en build/: cold 1.001 escrituras, warm 1; con 100: 101/1.
   Preservar JSON si el valor tipado íntegro no cambia reduce cold a una escritura,
   sin cambiar ACK, versiones, replay ni orden de efectos.
2. Fases con 1.000: storage 150–170 ms, sync cold 7,55 s/warm 90 ms, refresh 2,8 s
   (Historial 2,63 s), raster/PNG 70–90 ms. Crear ISO8601DateFormatter por fecha,
   ocho recorridos, era la segunda causa. FormatStyle por valor: microbucle 8.000
   fechas 2.628 → 3,35 ms; Historial 2,63 s → 22 ms. Sin cache de datos.
3. Perfil warm mostró búsquedas lineales por registro en escritura/journal.
   Índices locales y comparación directa antes de firmas: storage 150 → 23–26 ms.
   Capacidad opcional SessionConfigurationStorage escribe únicamente minutes/mode/
   kind bajo el mismo lock y commit atómico; memoria se publica tras éxito.
4. Composición deja de reconstruir Historial/Calendario ocultos. Navegar refresca
   el destino. Notificar editor/toast solo invalida layout y demanda de pulso,
   sin recalcular los totales ni reenviar superficies de estado.

## Antes/después con el mismo input representativo

100/1.000 registros, cuatro sesiones por día, 20 objetivos, extras legacy, silencio;
cuatro cambios de modo (cold + tres warm), luego duración/start/pause/resume/finish/
Undo. Ninguna suite/build durante las medidas. PNG fuera del intervalo.

| Registros / medida | Original | Corregida (snapshot medido) |
|---|---:|---:|
| 100: acción cold | 501 ms | 65 ms |
| 100: acción warm | 341–358 ms | 15–23 ms |
| 100: input → raster warm | 384–406 ms | 42–74 ms |
| 1.000: acción cold | 12.276 ms | 59 ms |
| 1.000: acción warm | 3.206–3.379 ms | 21–24 ms |
| 1.000: input → raster cold / warm | 12.345 / 3.260–3.460 ms | 83 / 41–45 ms |

CPU por transición con raster, 1.000: original cold 12.089 ms y warm 3.252–3.387 ms;
corregida cold 70 ms, warm 42–45 ms. No son energía ni ahorro de cuota.
Los hashes de `performance-summary.json` corresponden al snapshot medido (12:11),
anterior a la corrección final de la caja del error en SessionDrawing: 24→28 pt y
texto junto a acciones también en fallo. `postMeasurementDelta` conserva los hashes
anterior/final y el traslado del diagnóstico fuera de CI; no relabela medidas como
posteriores. Solo se recapturó el error corregido, sin repetir el benchmark.
Los informes originales quedan en `build/latency/baseline-interaction-complete/`,
`final2-hidden/latency/` y `performance-summary.json`. El watchdog de un segundo
falló en los binarios originales; también fallaron identidad/foco de filas.
En la candidata, 52 checks ocultos verdes. El raster no acredita compositor.

## Persistencia y regresiones

87 checks HistoryPersistence más hijos de reapertura, 44 Progress y regresiones de
Calendario dirigidas: extras objeto/lista/null, nil/ausente, cambios reales,
configuración scoped ante otro escritor confirmado, journal pendiente/versión,
falla real de disco, rollback de memoria/documento y retry; reapertura en proceso
separado sin regenerar efectos. Un ACK obsoleto conserva el recibo nuevo del mismo
ID. Se conservan pruebas existentes de crash después del efecto y antes del ACK,
replay idempotente y conflicto expectedBefore. No ACK batch ni background writes.

Parser: fechas con/sin fracción, 1/3/9 dígitos, Z, offsets con/sin dos puntos,
inválidas, límites locales y DST de Madrid. Igual validez, instante dentro de la
precisión milisegundo del parser anterior y mismo día local. No se cambió el parser de Calendario.

## UX y evidencia temporal

Dirección aprobada y contratos en DESIGN. Press nativo inmediato con tinte neutro;
cápsula 200 ms retargetable; entrada de pestaña 120 ms; Música 140/100 ms con
invalidación del cierre anterior. Reduce Motion quita movimiento/fades. No bloquea
controles, no presenta éxito antes del commit, no añade animaciones de reposo.
Historial reutiliza filas por valor/tema/detalles/zona; Calendario reutiliza eventos
sin cambios, manteniendo controles distintos para cada día de un evento largo.
Los cambios externos reales invalidan esos nodos; no se ocultan datos con cache.

Autorización acotada de ventana visible transmitida por Astra: solo fixture ad-hoc
LSBackgroundOnly, panel no activante, sin makeKey/activate/input global, datos y
servicios fake, capture solo windowID si acceso ya concedido, cierre garantizado.
Cuatro variantes claro/oscuro × 560/420, reversa a los 40 ms, reapertura durante
cierre, navegación rápida, teclado/Return, dial normal/RM, pulso real, finish/Undo,
Agenda y error durable. La app nunca se activó ni quedó key; cero ventanas al salir.

Pasada sin sampler/PNG en el tramo crítico (`final2-visible`): 17–27 ms de handler visible;
primer press observado a 13,7 ms antes del commit. Mediana CADisplayLink 16,67 ms,
p90 16,7–28,8 ms, máximos 26,5–54,6 ms durante ráfagas de acciones. 8/10 huecos
>25 ms solapan acciones; dos de 27,8/28,8 ms no. Dial: mediana 16,67/máximo 28,8;
pulso: 16,66/máximo 23,8 ms, sin huecos >25 ms en 65 intervalos.

Se perfiló esa recurrencia, no se descartó como ruido: `visible-main.sample.txt`
encuentra tracking/drawing AppKit, refrescos y espera Metal síncrona. Instrumentación
separada de Metal: textura mediana 0,96 ms, GPU 5,96 ms, readback 0,43 ms; GPU cold
máxima 27,46 ms. Con sampler, picos hasta 75 ms; no se usan como benchmark final.
No bloqueo de red/EventKit ni IO personal demostrado. El diagnóstico reproducible final repitió las cuatro variantes con captura fuera
del intervalo: 17–46 ms de handler y huecos máximos de 25–72 ms en ráfagas. Se
conservan ambas pasadas; no se escoge el máximo más favorable. Los callbacks y
posiciones de presentación NO cuentan frames GPU presentados: no se promete 60 fps ni cero ms.

Método visible separado de CI en
`verification/swift-modules/DesktopComposition/diagnostics/README.md`.
Informes de transición: `final2-visible/visible-latency/`; capturas compositor propias
previas `final-visible/visible-latency/`; diagnóstico final y PNG actuales en
`build/latency/final-diagnostic/`. El resumen conserva hashes y límites de cada fase.

## Incidencias, cierre y límites

Fallos de desarrollo conservados: dos precondiciones nuevas de fixture (configurar
con activo pausado; pedir Semana antes de asignar ancho y refrescar permisos),
corregidas sin cambiar reglas de producto ni reducir aserciones. El primer quick,
`20261025-121006-476783-b35179cd`, paró en unit: guarda correcta contra orderFront en
harness normal. El diagnóstico autorizado se movió a diagnostics/ con entrada
explícita independiente; la guarda no se modificó. Los consumidores no se habían
ejecutado. El segundo quick acreditó 1.468 checks/15 grupos en 134,56 s. La revisión
del PNG de error reveló texto detrás de Undo/Editar después de guardar: se conserva
la caja izquierda y se permiten dos líneas; se repiten solo SessionUI y consumidores
(4 grupos Swift + unit), conservando los 10 grupos Swift independientes. Se repite evidencia ausente/fallida; no se descartan verdes.

Comparación legacy viable offline: `legacy-reference-ready/latency.json`, cuatro
DOM clicks con selección comprobada, 7–9 ms para 1.000 registros. Persistencia fake
asíncrona: no se compara como bundle legacy instalado ni como escritura durable.
Primer intento diagnóstico descartado por elegir selector no limitado a button y
no esperar inicialización; se preserva el fallo, no se usa como baseline válido.

Cierre comprobado: `check.sh` sin flags, retorno 0, `deliveryReady:true` en
`verification/runtime/20261025-122430-230328-bc5acf4f/delivery.json`.
SHA256 `6317cdd69ad4d407dc04b27470759c4b3ea7d7d2b96738dadfb52852b7690d38`.
27 grupos ejecutados (3.790 checks, 504,27 s), 14 Swift previos vigentes conservados,
41 grupos cubiertos. Summary passed/snapshotUnchanged/sourcesUnchanged true;
inputHashes contrastados con el árbol final. No completa adicional ni fuentes
editadas durante la entrega.

`zsh scripts/build.sh` retorno 0; candidata **sin instalar ni abrir**:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-99c05e28/build/Deep Work.app`.
`codesign --verify --deep --strict` retorno 0; Apple Development: Ángel Gallego
(FYT3CY62ZP), TeamIdentifier P8S62G64UF. Fingerprints de fuentes/receta/recursos y
23 archivos firmados contrastados; binary fingerprint
`bfbab62673599e944459fe0aacb3970578a0b8ef13931b5a290abfecf959ba13`.
Evidencia: `build/latency/candidate-evidence.json`; manifiesto `build/source-manifest.json`.

Medidor local ejecutado **una vez**, retorno 0, result passed:
`/tmp/deepwork-swift-critical-latency-usage.json`, ventana compartida
11:21:25Z–12:35:34Z. Sin atribución individual, ahorro inferido ni medición de energía;
los límites de disponibilidad de registros figuran en el JSON. Documentación y
commit posteriores quedan fuera de esa ventana; no se repite el medidor.
No instalación, rollback, apertura/cierre de app instalada, datos personales,
permisos, servicios, push o PR. La experiencia con datos/servicios personales y un
ensayo de VoiceOver permanecen fuera del alcance comprobado. PRODUCT conserva su
esquema histórico; no se repararon contexto Impeccable ni hooks.
