# Verificación vigente

## Módulos y selección

Cada manifest anidado `native-swift/**/module.json` declara sus suites dentro de
`tests`, fixtures y referencias visuales propios. `tests.suites` permite recorridos
independientes del mismo dueño sin crear un módulo de producto ficticio. El runner,
la captura de entradas, la selección y los recibos comunes permanecen en
`verification/`; sus pruebas están en `verification/tests`. Las herramientas de
build/registro tienen pruebas en `scripts/tests`. No existe `tests/` en la raíz.

```sh
python3 scripts/swift_targets.py build/calendar-module --module CalendarDomain
python3 scripts/swift_targets.py build/calendar-checks --module CalendarDomain --test
zsh scripts/verify.sh swift-calendar-domain
zsh scripts/verify.sh swift-sound-domain
zsh scripts/verify.sh swift-activity-domain swift-activity-adapter # uso Mac/iPhone; Biome sintético
zsh scripts/verify.sh swift-tasks-domain swift-tasks-adapter # Todoist/Notion stub HTTP, sin red ni llavero
zsh scripts/verify.sh swift-routines-domain swift-capture-domain swift-capture-ui # rutinas locales, parser ⌘K y panel offscreen; ⌥Space se registra y libera una vez
zsh scripts/verify.sh swift-tasks-ui # columna Hoy/Mañana/Bandeja, fila y edición en línea; PNG claro/oscuro fuera de pantalla
zsh scripts/verify.sh swift-planner-ui # calendario del organizador: capas plan/real, interacciones y renders Día/3 días/Semana
zsh scripts/verify.sh swift-integration swift-desktop
python3 -m unittest discover -s scripts/tests -p test_colocated_modules.py
zsh scripts/check.sh --contracts
```

`--module` compila la unidad y sus dependencias reales; `--test` añade únicamente
los proveedores del harness. No es despliegue parcial de la app. `sources` excluye
`tests` en cualquier nivel y las builds de producto no habilitan `-enable-testing`.
Las huellas de producto excluyen tests; el inventario de verificación sí incluye
su contenido, fixtures, PNG y herramientas, también en la copia congelada.

Selección comprobada por `test_colocated_modules.py`:

- Implementación interna de SoundDomain → unit + swift-sound-domain.
- Test de SoundDomain → unit + su suite; journal de Sessions → su suite persistence.
- Contrato D2D de SoundDomain → su suite, Adapter, UI y composición consumidora.
- Contrato común, manifest con impacto global, herramientas o ruta desconocida →
  ampliación conservadora. Archivos con declaraciones públicas fuera de D2D y
  fuentes eliminadas incluyen consumidores conservadoramente. La selección de consumidores viene del grafo de imports
  declarado y de enlaces test-only, no de proximidad de carpetas.

Un cambio interno se comprueba por la interfaz del dueño. Si cambia su significado
externo, incluye el contrato y sus consumidores en el alcance; las pruebas locales
no demuestran por sí solas ausencia de regresiones de integración. Los grupos
compuestos mantienen casos sobre documentos, journals, crashes y vistas reales.

## Prueba del cambio

Empieza por un resultado que pueda observarse. Si una tarea vence pasado mañana,
debe aparecer en el grupo de futuras y desaparecer al completarla. Una prueba
que solo comprueba «Hoy» puede seguir pasando aunque se pierda esa tarea.

Para empezar en una rama con cambios previos, usa una base única antes de editar
y mantén el mismo `--since` al planificar, comprobar y registrar la revisión.
Con una rama ya terminada usa `--base origin/main` en esos tres pasos. La selección
por Git incluye commits, índice, archivos modificados y nuevos. Inspecciona los
grupos, su motivo y las declaraciones de `tests.harness` en el manifiesto dueño.
Puedes planificar en Linux con `python3 verification/check.py --base HEAD --dry-run`.
La ejecución Swift y la entrega requieren macOS, Xcode, Python 3 con soporte
para el filtro de extracción de tar y Node.

### Comprobar un defecto

Añade una comprobación con nombre estable y único. Guárdala junto al módulo.
Usa un commit que contenga el defecto y sea compatible con la interfaz probada.
Desde el árbol corregido ejecuta, por ejemplo, lo siguiente con esa base.

```sh
python3 verification/compare.py swift-tasks-domain --base "$BASE" \
  --expect 'Future tasks after tomorrow stay visible until completed'
```

El control actual debe pasar completo. La misma prueba actual sobre el Swift de
la base debe fallar exactamente en ese punto, con las comprobaciones anteriores
de su fase intactas. Las comprobaciones de procesos secundarios llevan el prefijo
del informe, por ejemplo `native-restore.json::`. Si el padre solo señala la
salida fallida de ese proceso, cuenta la aserción del hijo. Dos fallos
independientes impiden atribuir el defecto a una sola comprobación.
Si la base también pasa, hay que mejorar la reproducción. Si falla al
compilar, escoge una interfaz común o reproduce el fallo con un cambio aislado.

### Poner a prueba las propias pruebas

```sh
python3 verification/compare.py swift-tasks-domain --regressions native-swift/Tasks/Domain/tests/regressions.json
python3 verification/compare.py swift-progress --regressions native-swift/History/Progress/tests/regressions.json
```

Para otro caso copia el formato de una lista en la carpeta de la prueba. Elige un defecto plausible por
comportamiento en una fuente que el grupo compile. `source` es la ruta relativa
o un nombre único, `before` debe aparecer una vez, `after` introduce el defecto y
`expect` identifica la comprobación que debe detectarlo. Se prueba cada fallo
por separado en una copia temporal. Si sobrevive, añade un caso por la interfaz
pública, conserva el control sano y repite. Revisa que la lista desafíe justo
el comportamiento modificado. No basta con conservar el número de pruebas.

### Medir un objetivo de tiempo

Fija `BASE` antes de optimizar, sobre un commit que ya incluya las pruebas
y la lista de regresiones del grupo. Si solo tiene pruebas antiguas, prepara
primero una referencia con los casos actuales y el producto anterior.

```sh
BASE=$(git rev-parse HEAD)
# Después de optimizar el código ejercitado, manteniendo las pruebas intactas
python3 verification/compare.py swift-tasks-domain --base "$BASE" --target 70 \
  --regressions native-swift/Tasks/Domain/tests/regressions.json
```

`--target 70` exige que la pasada más lenta del cambio tarde como máximo el
30 % de la más rápida de la base. Seis pares alternan el orden. Si una serie
varía más del 35 % sobre su mínimo o las pasadas cruzan el umbral, falta
evidencia. Si ni la mejor combinación lo alcanza, se incumple el objetivo. Cada versión se compila
una vez para la medición, se calienta y se ejecuta en carpetas nuevas. Se mide
la ejecución completa del grupo, incluido arranque, restauración si corresponde
y lectura del informe. Quedan fuera compilación y otras suites. Compara los
mismos nombres en el mismo orden y exige que ambas versiones detecten todos
los fallos de `regressions.json` junto a la prueba. El comparador exige
esa misma lista, aserciones y datos en la base. Si cambia un archivo del
directorio de pruebas, un recurso externo del grupo (como la música o la
referencia web de Escritorio) o se aporta otra lista, devuelve 2.
La mediana es orientativa. Solo decide el veredicto con los seis pares.
Una comprobación perdida durante la ejecución, una detección perdida o una
aserción que falla en el cambio y pasaba en la base dan salida 1.

Si optimizas las propias pruebas, separa primero la preparación costosa del
caso que debe seguir protegido. Mide las dos copias con `verify.sh` y ejecuta
`--regressions` con la lista de la base en ambas. Revisa cambios en las
aserciones, los dobles y los datos. Documenta cada escenario conservado o
perdido. Sin equivalencia demostrada, informa de los tiempos como diagnóstico.
El comparador automático solo acredita un grupo con las pruebas intactas.

Tareas incluye dominio, adaptador e interfaz. El ejemplo cubre solo dominio.
Para una petición sobre toda el área consulta también los consumidores con
`--contracts` y mide todos los grupos afectados. Para extender la medición
a otro grupo fija primero su propia lista y comprueba que detecta los fallos.

### Alcance y resultados

El comparador cubre los grupos Swift con `runner: module` enumerados por
`python3 verification/compare.py --help`. Usa las herramientas actuales y
reemplaza `native-swift` y `native/State` desde Git. El modo `--expect` superpone
las pruebas actuales. El modo de tiempo usa las pruebas de cada versión.
Para otros grupos o una petición sobre tiempo total, ejecuta la cadena real
con `verify.sh` en dos copias aisladas de las revisiones, fijando máquina, grupos
y concurrencia. Alterna el orden y conserva todos los intentos, tiempos e informes.
Para UI revisa los PNG y la interacción. Para servicios simulados especifica
qué parte sigue sin comprobarse con el proveedor real.

Encontrarás el veredicto, entradas, entorno y tiempos en
`build/comparison-*/comparison.json`, los informes de control y fallos junto a él
y el diagnóstico en `run.log`. Salidas 0 (cumplido), 1 (incumplido) y 2
(sin prueba suficiente, incluidos errores de uso o preparación). Estos
resultados no generan recibos de entrega.

Lee también `arguments`, `baseSubject` y `baseIsAncestor`. Verifica que la base
corresponda al código que se quiere comparar. Si usas una base sintética, guarda
su parche y la orden junto al informe. Solo valida el método. `head` identifica
el último commit local. `localChanges` enumera las rutas que difieren de él e
`inputHash` identifica el contenido probado, incluidos los cambios sin commit.

## Cierre trazable

```sh
# Antes de editar
zsh scripts/check.sh --snapshot build/tarea-base-unica.json
# Después de editar
zsh scripts/check.sh --since build/tarea-base-unica.json --dry-run
zsh scripts/check.sh --since build/tarea-base-unica.json --quick
# Cuando cambia interfaz, obtener y revisar renders afectados:
zsh scripts/check.sh --since build/tarea-base-unica.json --prepare
# Registra qué comprobaste. Añade --visual-evidence RUTA_PNG_REAL si afecta a UI.
zsh scripts/check.sh --since build/tarea-base-unica.json --record-review build/reviews/tarea-unica.json --note "$REVISION"
zsh scripts/check.sh
```

La última orden es la puerta de entrega por impacto. Solo `deliveryReady:true`
para entradas actuales acredita cierre. `--quick`, `--prepare`, `--working-tree`,
`--since`, `--base` y `--group` son feedback. Se conserva evidencia verde por
contenido/entorno, incluidos grupos independientes de runs parcialmente fallidos;
un fallo o intento incompleto posterior para las mismas entradas y entorno
invalida ese grupo hasta repetirlo con éxito. Una ejecución interrumpida
queda pendiente antes de capturar los archivos. Si se corta durante la copia,
solo se conoce la selección y se bloquean esos grupos. Si un resumen está truncado
se descartan las evidencias anteriores porque se desconoce su alcance. No hay completa adicional por rutina.
Las ediciones invalidan solo la evidencia afectada.
El review registrado es atestación del agente, no nueva aprobación del usuario.
No se edita durante la pasada final. SnapshotUnchanged acredita la copia;
sourcesUnchanged acredita que sigue coincidiendo con el árbol actual.

Los grupos Swift construyen harnesses ocultos sin fabricar un bundle legacy.
`swift-desktop` empaqueta el grafo real, firma ad hoc su copia y sustituye solo la
entrada por el harness. `swift-integration` comprueba disco/replay en procesos
separados. El IFrame offline no acredita reproducción YouTube real ni EventKit real.
Audio local usa AVFoundation silenciado. Prueba YouTube con red, explícita y fuera
 de los grupos offline (vídeo público, volumen 0, host siempre oculto):
 `SoundAdapterChecks DIRECTORIO_NUEVO --youtube-network` tras compilar con --test.
 Captura estado real y errores en youtube-network.json; no usa cuentas ni instalada. Los diagnósticos visibles son opt-in y no
se ejecutan por los grupos ordinarios. Sin foco, input global ni app personal.

Las cadenas legacy de referencia se mantienen en `group_manifest.py`; sus escenarios
viven en `web/<dueño>/tests/scenarios`, resueltos por `scenarios.py`. La suite Node
vive en `web/<dueño>/tests`. Los probes nativos están en `native/<dueño>/tests`.
Se conservan las 168 instancias originales más ampliaciones y cadenas de restore.
Solo `build_legacy_reference.sh` construye esa referencia, nunca producto Swift.

## Instalación y retención

Compilar no instala. `zsh scripts/build.sh` empaqueta y firma con Apple Development
FYT3CY62ZP; las copias aisladas se firman ad hoc. Una instalación requiere artefacto
exacto, recibo vigente, firma y contenido comprobados; intercambio atómico en el
mismo filesystem, app sin procesos, backup íntegro y rollback comprobable. No se
abre automáticamente ni se escriben datos personales como parte de verificar.

Evidencia de la instalación anterior conservada en su origen:
`/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-ce10f9ce/verification/runtime/20261025-165315-297169-8216bae0/delivery.json`.
Candidata firmada: `t3-ce10f9ce/build/Deep Work.app`. Evidencia del intercambio:
`t3-520f17a1/build/video153440-installation/`. Backup documentado:
`~/Applications/Deep Work Backups/20261025T170621Z-5c2dc9e3/Deep Work.app`.
Estos originales, sus cadenas transitivas, `build/verified` y `build/installed-*`
son intocables en esta tarea. Las nuevas rutas fuente no reescriben recibos viejos.

Última instalación autorizada («Instálalo»), 25/10/2026 18:36:21Z: candidata
`t3-90c669bd/build/Deep Work.app`, manifiesto `build/modular-cleanup-product.json`
y recibo `verification/runtime/20261025-181412-497256-ec3d3d6a/delivery.json`
del mismo origen. 664 inputs coincidentes en origen y base `07a4c063`; 45 grupos
acreditados, sin recompilar ni repetir suites. Instalada en `~/Applications/Deep Work.app`:
23 archivos/15 dylibs, fingerprint `63d892cf18916be38f075c25eb075e12c6f3dcbe557b666362995f1df2ea4ac9`,
firma strict/deep válida FYT3CY62ZP, Team P8S62G64UF, ID local.angel.deepwork.
Backup nuevo: `~/Applications/Deep Work Backups/20261025T183621Z-dbb9d552/Deep Work.app`;
cuatro anteriores conservados. Sin procesos, cierre ni apertura. Estado privado
idéntico durante el swap final (hash y metadatos solo en memoria).
Intercambio reversible `renameatx_np(RENAME_SWAP)` tras `ditto --rsrc --extattr --acl`.
Rollback anterior ejecutado y contenido/firma restaurados: macOS añadió
`com.apple.macl` al renombrar; se excluyó solo ese atributo gestionado por el SO
sin modificarlo. El primer comprobador falló antes del swap por API Python xattr
no disponible. Ese intento de rollback no completó comparación de estado;
el intercambio final sí. Staging fallido `~/Applications/.Deep Work-stage-20261025T183550Z-9083dbe3.app`
y reserva de backup vacía del mismo tag conservados. Para deshacer, con app
sin procesos, verificar backup, intercambiar atómicamente y conservar ambas versiones;
no ejecutar el backup ni escribir datos. Evidencia/scripts/incidentes locales:
`t3-2397cd65/build/modular-cleanup-installation/`. No se afirma aceptación personal.

Acceso global a Calendario, caducidad de notch y retirada de solapes de Sesión:
`Calendar/UI/tests/SettingsChecks.swift` comprueba permiso/activación separados,
destino editable, visibles independientes, vacío intencional, errores y borrador.
`Composition/Desktop/tests/CalendarSettingsChecks.swift` recorre menú→panel desde
las tres pestañas, guarda/reabre y reinicia el runtime con sesión intacta; sus PNG
420/560 claro/oscuro montan el contenido real en un host oculto. No muestran el
popover del sistema ni acreditan su posicionamiento en pantalla/VoiceOver.
`SessionOverlapRemovalChecks.swift` impide reaparición por refresh/preparación.
`Shell/tests/CompletionLifecycleChecks.swift` usa Sessions, reloj inyectado y
SystemNotchSurface real con presentador oculto: cierre manual/automático,
cronómetro, pausa, undo/reanudación, fallo de escritura, Reduce Motion y notch
deshabilitado, caducidad sin interacción y no resurrección del registro terminado.
No se solicitan permisos EventKit reales ni se abren Ajustes del Sistema.

Organizador (`Composition/Desktop/tests/Organizer*Checks.swift`, modo
`--organizer-only` del harness): ventana compuesta, acciones de tareas y planificador
y `OrganizerDayChecks` (⌘K, «Marcar hecha» tras la sesión, «Ajustes», organizer.json
ausente/por defecto/no válido o con la clave retirada `assistant`, que carga y no se
reescribe, y un organizer-state.json antiguo con `closeDay`/`gestorPlans` que conserva
sesiones, tareas de bloque y repaso). Todo con fakes (`OrganizerFixtures`): sin red,
llavero ni servidor real; las ventanas siguen ocultas. PNG revisados:
`organizer-bar-{normal,compact}.png`, `organizer-settings-{light,dark}.png` y, en Look,
`hoy.png`, `main-oscuro.png`, `hover[-oscuro].png` y `estrecha.png` (960 px: el planificador
sigue llenando el resto); Shell añade `notch-notice.png`.
`OrganizerProjectChecks`: projects en organizer.json, reglas automáticas y elegidas,
filtro recordado, 35 % en el calendario y guardado solo de `projects` con 0600. Look:
`proyectos-{a,b,c,d}[-oscuro].png` y `ajustes-proyectos[-oscuro].png` (logos dibujados
en el test, nunca imágenes personales).
Bloques: `BlockChecks` (PlannerUI) cubre reglas de repetición, editor (fechas, validación,
invitados, todo el día, menú y panel de repetición, esc/⌘↵), tarjeta, atajos, menú
contextual, ⌥-arrastrar, diálogo de alcance y toast; look `block-popover`, `block-editor`,
`block-editor-repeat` y `block-gesture-{move,resize,create,toast,repeat}` en claro y oscuro.
`OrganizerBlockChecks` (Desktop) escribe de punta a punta en el Google falso: crear en línea
y con editor, tarjeta propia/ajena, editar, duplicar, copiar/pegar, color, eliminar con
«Deshacer» y ⌘Z, alcance de series (`saveSeries`/`deleteSeries`) y teclas por el shell.
Reconectar: `BlockEditorChecks` (CalendarDomain) distingue `signin` de `error` y prueba
`reconnect`; `GoogleChecks` comprueba `signsIn` y que sin token se lanza el inicio de sesión
(falso, nunca el llavero real); `OrganizerReconnectChecks` cubre píldora, eventos «sin
actualizar» de solo lectura, popover, «Ahora no» y «Reconectar». Look `reconectar[-oscuro].png`.
`OrganizerDayPlanChecks`: duración al soltar (+25 %, cancelar no escribe), regla de
entregas (4 h/5 h avisa, 10 h no), marcas y entregas fuera de la columna, repaso
(vencidas Hoy/Soltar/Borrar, estimar, apertura única y «Listo» persistido) y bloques
compartidos (atención, subtítulo, capacidad, «Deshacer», Completado/Parcial).
Renders `repaso-del-dia.png` y `duracion-al-soltar.png`.

## Guardas y pruebas de comportamiento

Los harnesses pertenecen a su módulo y prueban resultados y contratos, sin exigir
un archivo de test por fuente, nombres `test_shouldX_whenY` ni un límite de líneas.
Se conservan los escenarios existentes, incluidos los reorganizados previamente;
retirar la regla de espejo no elimina pruebas de comportamiento.

El compilador incluye pruebas anidadas; un subdirectorio con `main.swift` delimita
otra suite y se excluye. La misma enumeración alimenta la guarda de aislamiento.
Siguen activos dueños, dependencias, imports, separación de producción/tests y
prohibición de efectos externos o activación del escritorio en los fixtures.
Argumentos, delta de tarea y certificación conservan `check.sh` como entrada;
las tablas legacy se componen con los contratos Swift sin cambiar su prioridad.

`MailboxWakeupChecks` prueba recepción asíncrona real por archivos, lotes que
superan el máximo de una pasada, parada/reinicio y ausencia de sondeo en reposo.
`mailbox-work.json` cuenta exploraciones del directorio, no porcentaje de CPU
de toda la app. Los casos existentes siguen cubriendo autorización, edición
durable, versiones obsoletas, respuesta perdida y el cliente Python real.
