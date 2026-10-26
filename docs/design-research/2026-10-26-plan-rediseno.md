# Plan de rediseño — Deep Work

26/10/2026. **Rediseño implementado y verificado.** Cierre `check.sh` del run `20261026-004120-760461-58fd82d3`, `deliveryReady:true`. Código aplicado, sin sustituir la app instalada.

Dirección ya elegida por Ángel: evolución fuerte conservando monocromo, cristal suave y dial metálico; pantalla completa inmersiva; editor junto al bloque. No se vuelve a preguntar por estas decisiones. La petición posterior autoriza aplicar los cambios necesarios sobre esta composición y las conclusiones verificadas de Sol, conservando estas decisiones.

## Ejecución vigente

Base común: commit `7d99d6c90b586803473ed44f61b6fe39f2577e91`; contratos de SoundUI, CalendarUI, SessionUI y AppShell existentes, sin API nueva requerida para empezar Sonido/Detalle. Baseline `build/redesign-sol-20261026-task-baseline.json` conserva los cambios previos sin commit. El coordinador integra y posee DESIGN/PRODUCT/RESULTS/contratos compartidos; cada escritor usa un worktree y solo su módulo asignado.

Investigación terminada: [Sol Sonido/Sesión](2026-10-26-sol-mobbin.md), seis referencias web, y [Sol Calendario](2026-10-26-sol-calendario.md), cinco referencias y trece capturas. Acceso autenticado resuelto sin cambios de configuración. Se adoptan selección única, subtipos en filas, zona de escucha/volumen, switch adaptable, escala real del dial, editor compacto y geometría adaptable de Calendario. Inmersión primero por jerarquía de estado, sin temporizador nuevo de autoocultación.

Evidencia previa: cinco runs originales enlazados bajo verification/runtime/prior-redesign-*; el selector acredita cobertura para las entradas anteriores a implementación. Las referencias originales y sus capturas se conservan; las modificaciones invalidarán solo los grupos que determine el selector.

## Evidencia y límites de la fase anterior

- Investigación previa de dos subagentes Sonnet: [Sesión y Sonido](2026-10-26-sesion-sonido.md) y [Calendario e Historial](2026-10-26-calendario-historial.md). Registran unas 15 y 16 búsquedas respectivamente, con referencias web/iOS. Son informes de investigación, no validación nativa.
- El coordinador ha inspeccionado las cuatro capturas originales de Ángel y contrastado las propuestas con AppKit/Metal y DESIGN.md completo. PRODUCT.md aún describe el contenedor web histórico; no gobierna las decisiones técnicas de este plan.
- En la fase anterior no se logró consultar Mobbin. Sol resolvió después el transporte MCP autenticado y contrastó capturas originales; los informes nuevos y sus manifiestos registran esa evidencia. El fallo previo del navegador no implica inaccesibilidad actual.
- Las referencias sin ID de WHOOP/Brink/Opal quedan fuera de la justificación. No se atribuye el popover a Notion Calendar o Fantastical: no se obtuvieron capturas suyas. Anclarlo es una decisión expresa de Ángel.
- La maqueta HTML es un boceto de composición con datos de ejemplo. No reproduce el material Metal ni demuestra comportamiento AppKit, reproducción, sincronización o persistencia.

## Qué tomar de la investigación

| Referencia registrada | Principio que sirve aquí | Aplicación propuesta y límite |
|---|---|---|
| [Insight Timer, selección](https://mobbin.com/screens/24e8e76b-c263-4e4d-91d6-359332e5385c) | Filas con una selección clara | Sonidos en lista, fuente en un único segmentado. Sin navegación móvil. |
| [Apple Music, volumen](https://mobbin.com/screens/7bd2ef54-565a-42a6-ad5d-2fa21b98f2a3) | Volumen discreto | Reutilizar SoundSlider y añadir lectura porcentual. |
| [Voicenotes, ajustes](https://mobbin.com/screens/ba12f8b0-30f5-4cb0-9000-5ec9a6835235) | Filas alineadas y separación fina | Reproducción, volumen y preferencia de pausa como grupos distintos. |
| [WHOOP, actividad](https://mobbin.com/screens/2b556fce-4fd5-4267-abe9-d1c7409595d3) | Una sola lectura dominante | Dial mayor en fullscreen, sin anillos deportivos. |
| [Linear, vistas](https://mobbin.com/screens/e142df2a-3527-499c-8f81-1b715947ac0c) | Navegación con poco peso | Conservar las tres pestañas sin competir con el reloj. |
| [Clockwise, edición](https://mobbin.com/screens/e7054460-8119-4b7c-a9d9-1988b42c30ca) | Separar edición y acción destructiva | Editor compacto y Borrar aislado. Su panel lateral no demuestra un popover anclado. |
| [Amie, semana](https://mobbin.com/screens/0352d620-9a82-4c67-aaa0-4ac09eed18af) | Franja de día completo | Sacar de la rejilla solo eventos con allDay confirmado, sin reinterpretar duración. |
| [Square, registrado y previsto](https://mobbin.com/screens/9eba6531-f7ba-44e9-b6c0-07ccf28d85c8) | Diferencia por intensidad | Plan suave y registro con más peso; tipo, resultado y vínculo siguen siendo datos distintos. |
| [Brick, semana](https://mobbin.com/screens/cf442781-3a85-4de9-8c0b-2a169eec4767) | Resumen y ritmo diario | Pulir el resumen existente, sin añadir delta, media o rachas por rutina. |

## Hallazgos contrastados y correcciones del borrador

1. `SessionLayout.swift` limita el dial a 300 pt (244 en compacto). También conserva `contextDialSize` durante una sesión: retirar el máximo por sí solo no resuelve redimensionar estando en marcha. Separar la reserva estable de contexto de la adaptación a ventana.
2. `CalendarLayout.swift` asigna `w-64` a la rejilla, sin máximo en Día. El editor recibe hasta 470 pt de alto y `CalendarEditorLayout.swift` coloca campos por coordenadas aunque algunos estén ocultos: explica el vacío del detalle de un tramo.
3. `CalendarDates.valid` excluye `allDay` de planes y preparación, **pero no acredita su exclusión de la rejilla**. `CalendarTimeline.reload` añade `controller.schedule.events` sin comprobar esa bandera. Reproducir esa vía con fixtures. El tipo real de «Examen SEM» no se ha leído; se retira la propuesta de convertir eventos de ≥23 h en todo el día.
4. Los 64 pt/h afectan a dibujo, selección de intervalos, desplazamiento Hoy, altura de contenido y gestos. Extraer geometría local de Calendar/UI y verificar todos sus consumidores; no una escala global de la app.
5. Ya existen `SoundSlider`, `SoundSwitch`, las familias de botones y `SessionModeHighlight`. No crear esos controles desde cero ni hacer que Sonido importe Session/UI.
6. La captura «Detalle del bloque» muestra trabajo registrado y tiempo efectivo. Su editor conserva la semántica de Sesión: no añadir automáticamente Prioridad/Resultado propios de un plan ni inventar minutos efectivos.

## Propuesta concreta

**Sonido.** Mantener ancla, máximo de 352 pt y crecimiento hacia arriba. Fuente en un único segmentado; Ruido muestra Marrón/Rosa/Blanco en lista compacta. Reproducción en una fila de estado y acción; debajo volumen con porcentaje y preferencia de pausa alineada. Reutilizar slider y switch. Música/YouTube conservan transporte, biblioteca, añadir progresivo, renombrar y deshacer. Silencio solo muestra fuentes. Error con recuperación junto al contenido; scroll interior antes que recortar controles en poca altura.

**Sesión.** Conservar objetivo, ambos selectores, reloj, presets, edición de minutos y CTA. Preparación agrupa controles cerca del reloj. Fullscreen agranda el dial dentro del espacio útil; texto y áreas de interacción siguen legibles. En marcha, composición limpia con objetivo/estado, Pausar y Terminar; ajustes bloqueados no parecen editables. Cabecera y Música conservan contraste y acceso constante; no se añade autoocultación por inactividad. Pausar permanece visible. Reduce Motion elimina transiciones. Inmersivo depende de fullscreen, no solo de ancho.

**Calendario.** Día conserva Previsto/Realizado centrados, con ancho útil máximo propuesto de 1000 pt a validar. Cabecera con fecha, Hoy, navegación y selector; en 420 pt se permiten dos filas deliberadas. Semana conserva umbral de 740 pt. Rejilla ligera, planes suaves y registros con más peso, sin confundir Profundo/Superficial con Plan/Real. AllDay confirmado en franja; eventos largos con hora conservan intervalo. Una línea de Ahora y sincronización visible. Primero mantener 64 pt/h: ampliar escala solo si los renders muestran mejora, pues agrandar cada hora reduce contexto visible.

**Editor.** Popover junto al bloque, altura según campos y ancho objetivo 320–360 pt. Título, fecha, inicio/final y acciones, sin huecos de campos ocultos. Plan: tipo, objetivo esperado, prioridad y resultado opcional. Tramo: tiempo efectivo y reglas de Sesión. Guardar primario, Cancelar explícito, Eliminar separado. Reposicionar dentro de ventana; en compacto, panel contenido en el área del calendario, cabecera de contexto y scroll. Es la misma tarjeta contenida, conservando el alcance macOS. Esc cancela el borrador; error/conflicto conserva edición; cerrar tras éxito. Respetar ajenos, recurrencias, deshacer contextual y foco de retorno.

**Historial.** Último bloque: afinar resumen y filas manteniendo los datos actuales. No reintroducir Por objetivo ni añadir comparaciones/medias sin acordar utilidad. No bloquea las cuatro prioridades.

## Reutilización y responsabilidad

| Dueño | Estado/API conservados | Trabajo de presentación |
|---|---|---|
| Sound/UI | Estado confirmado de Sound/Domain; selección no implica reproducción confirmada | Variantes SoundButton, SoundSlider y SoundSwitch; ordenar por fuente. Shell conserva dismiss/ancla/foco. |
| Session/UI | Session/Domain, reloj real y comandos | Layout y textura del dial al tamaño/escala de pantalla. No duplicar reloj ni estado. |
| Shell | Pestaña, presentación, teclado y foco | Cabecera coherente; composición conecta el contrato mínimo de fullscreen si hace falta. |
| Calendar/UI | CalendarController, eventos, planes y tramos diferenciados | Geometría local, franja de día completo y editor. CRUD, conflictos y permisos siguen en sus dueños. |
| History/UI | Registros/progreso actuales | Resumen y filas; borrar/deshacer conserva consumidores de Calendario. |

Extraer un primitivo compartido solo tras demostrar duplicación y revisar dependencias. No mover controles entre módulos por uniformidad visual. Registrar cambios de API/consumidores en el contrato vigente, sin otro selector de tests.

## Secuencia de implementación propuesta

| Bloque verificable | Dependencia | Primer recorrido y criterio de terminado |
|---|---|---|
| B1 · Sonido | Composición acordada | Abrir → ruido → reproducir/pausar → volumen → preferencia → cerrar y recuperar foco. Después Música/YouTube/Silencio, carga/fallo/vacío y nombres largos. |
| B2 · Detalle | Composición acordada; independiente de B1 | Tramo cerrado → editar título/horario → guardar/cancelar. Después planes, creación, ajenos, recurrencia, conflictos y eliminar/deshacer. |
| B3 · Sesión/fullscreen | Composición acordada; contrato mínimo de ventana | Preparar → empezar → entrar/salir de fullscreen → pausar → terminar. Temporizador/cronómetro, duración larga, foco y Reduce Motion. |
| B4 · Calendario adaptable | Reutiliza editor B2 | Día con plan + registro + allDay → crear/arrastrar/ajustar → Hoy. Unificar geometría a 64 pt/h antes de evaluar otra densidad; después Semana y cambio de ancho. |
| B5 · Historial | Independiente; última prioridad | Resumen → detalle → borrar/deshacer, vacío y títulos largos. Refinamiento de lo existente. |

Cada bloque incluye implementación, depuración y comprobación; no se divide por archivos. No hace falta una biblioteca nueva antes del primer recorrido. El estado de ejecución figura al inicio y al final de este documento.

## Estados y aceptación

- 420×520, 560×660, ancho intermedio y fullscreen real; claro/oscuro. Es macOS: no se promete app móvil. El documento de propuesta sí se adapta a lectores estrechos.
- Sonido: vacío, carga, pausa, fallo/reintento, silencio, metadatos largos y edición de biblioteca preservada durante refresh.
- Sesión: preparación, marcha, pausa, finalización, cronómetro con horas, edición exacta y fullscreen durante sesión activa.
- Calendario: sin permiso, vacío, actualización, error, conflicto externo, ajeno, recurrente, intervalos de 5/15 minutos, evento largo con hora, allDay, varios días y cambio horario. Renderizar no modifica datos externos.
- Editor: error sin pérdida de borrador, cancelar, foco de retorno, evento cambiado/eliminado fuera, tramo abierto no editable y tiempo efectivo diferenciado.
- Contraste, foco, teclado, hit regions y contenido largo en las superficies afectadas. Verificar rol/valor/acciones del toggle; no presuponer accesibilidad por su aspecto.

## Verificación y cierre de la futura implementación

Baseline único; feedback con `check.sh --quick`. Renders y recorridos afectados antes de la puerta costosa. Selección por `verification/contracts.py`, no por esta tabla. Si se toca Shell/composición/contratos, aceptar la ampliación correspondiente.

Antes de entregar producto: `--prepare` cuando falte evidencia, revisión de diff y PNG vigentes, `--record-review ... --visual-evidence ...` y `zsh scripts/check.sh` sin flags de feedback hasta `deliveryReady:true`. No editar durante esa pasada ni repetir evidencia válida. Actualizar DESIGN/PRODUCT al acordar e implementar; RESULTS registra comandos, runs, duración y límites. Aplicar conservación local al cerrar una entrega verificada, resolviendo referencias antes de retirar nada.

La fase de propuesta no compiló ni ejecutó la suite de producto para acreditar el boceto. La implementación actual requiere evidencia nativa antes de entregarse. El informe de consumo de la fase previa permanece en `build/usage/dw-redesign-research-plan.json`; sus totales de ventana compartida no son una medida aislada de esta continuación.

### B1 implementado e integrado

Sonido, escritor GPT-6.1 Sol: solo native-swift/Sound/UI; contratos/comandos del dominio intactos. Primer flujo ruido y teclado, después fuentes/biblioteca/errores. Feedback swift-sound-ui y unit con renders del mismo run; integrador cierra con check.sh sin flags y deliveryReady:true. No se exige una completa adicional por trabajador.

### B2 implementado e integrado

Investigación [Sol Calendario](2026-10-26-sol-calendario.md) terminada (cinco referencias, trece capturas). Se confirma editor compacto, franja allDay y máximo de Día; anclaje procede del usuario. Escritor B2: solo Calendar/UI, empezando por tramo cerrado → cancelar/guardar → foco, después variantes existentes. Una tarjeta de la misma familia se contiene en el área útil cuando no cabe al lado; sin velo y sin descartar borrador por clic fuera. Prioridad, resultado y expectativas solo donde ya aplica. B4 esperará la integración de B2. Sonido y editor no comparten estado ni API nuevos.

### Integración y cierre

B1 integrado en ece4c14; B2 en 6ecb4e2. B3 implementado en d3ad1f0, con refinamiento posterior de objetivo largo. B4 implementado: Día máximo 1000 pt, header compacto y franja allDay con expansión; 64 pt/h compartidos y resize de Semana sin refresco externo. API/dominio intactos. Historial queda fuera: no era una de las cuatro prioridades ni requiere datos nuevos para completarlas.

Las matrices aisladas están verdes; la revisión de composición actualiza expectativas de geometría a la dirección aprobada y conserva los recorridos funcionales. La entrega solo se declarará verificada al obtener deliveryReady:true. RESULTS conserva fallos, motivos y evidencia por bloque.

Cierre obtenido: deliveryReady:true, 45 grupos con evidencia vigente. Revisión y conservación documentadas en RESULTS. Galería final: [renders AppKit](2026-10-26-resultado.html). La app instalada y los datos personales permanecen intactos.
