# Vídeo 15:34:40 — implementación

Inicio UTC: 2026-10-25T15:03:58Z (inicio del run T3; medidor al cierre una vez).
Base: `b626a67d1e2987bbd95443555e14f74caeae166e`. Binding comprobado:
`t3/implement-video-1534-changes`, worktree `t3-ce10f9ce`. Sol 6.1 medio estándar,
único escritor; no delegación. Instalación diferida; app personal intacta.

## Bloques y contrato

B0 editor modal → B1 categoría/alta durable → B2 preparación sin Agenda →
B3 gestos/selectores → B4 Calendario → B5 Historial → B6 integración/candidata.
Cada bloque incluye interacción/pruebas y revisión, sin suite completa por bloque.

Alta manual: Sessions recibe ID estable, inicio/final pasado positivo (≤1440 min),
tipo deep/shallow, objetivo y tiempo efectivo explícito positivo ≤intervalo.
Crea un registro finished con un tramo cerrado y procedencia manual, sin plan
artificial ni cambios al activo. La transacción durable y su journal son los
existentes de Historial. Reintento idéntico devuelve el mismo registro; ID con
contenido distinto falla. Solape con tramo real/activo falla con explicación.
Undo elimina por ID y restaurar conserva el mismo ID/metadatos. Progress y
Calendario leen la misma entrada. Error conserva memoria/disco previos.

## Estado R01–R33

Pendientes de implementación y evidencia; no se da cobertura por conservar el ID.
- [ ] R01 Conservar la distinción Previsto / Realizado — pendiente.
- [ ] R02 Relacionar o reunir lo previsto que ya se ha realizado — pendiente.
- [ ] R03 Admitir eventos de calendario que no son trabajo — pendiente.
- [ ] R04 Sacar la revisión permanente del plano principal — pendiente.
- [ ] R05 No ofrecer «Empezar este bloque» para actividades no laborales — pendiente.
- [ ] R06 Registrar lo ya hecho desde Calendario — pendiente.
- [ ] R07 Ajustar el horario real al registrar retrospectivamente — pendiente.
- [ ] R08 Separar título de categoría de trabajo y de lo que se publica fuera — pendiente.
- [ ] R09 Elegir tipo en el momento de crear — pendiente.
- [x] R10 El editor debe aislar el fondo y conservar su borrador — repro roja 150518; verde 150645, host hitTest + mouse local; completar matriz errores/cancelación en B6.
- [ ] R11 Reducir elementos en Sesión y aclarar la preparación — pendiente.
- [ ] R12 Retirar «Agenda · hoy y mañana» de Sesión — pendiente.
- [ ] R13 Explicar «Ajustar a 6/5» y el siguiente bloque — pendiente.
- [ ] R14 Poder volver atrás después de ajustar duración — pendiente.
- [ ] R15 Elegir un bloque y su duración sin buscar otra superficie — pendiente.
- [ ] R16 Evitar cambios de minutos por gesto vertical accidental — pendiente.
- [ ] R17 Mantener geometría del reloj al mostrar contenido secundario — pendiente.
- [ ] R18 Conservar la utilidad de «Mover siguiente», simplificando su encaje — pendiente.
- [ ] R19 Conservar el objetivo de Sesión — pendiente.
- [ ] R20 Deseleccionar/desenfocar objetivo al pulsar fuera — pendiente.
- [ ] R21 Igualar extensión visual, hover, press y selección del selector de modo — pendiente.
- [ ] R22 Mejorar la transición Profundo / Superficial — pendiente.
- [ ] R23 Simplificar Historial en conjunto — pendiente.
- [ ] R24 Retirar «Por objetivo» del Historial visible — pendiente.
- [ ] R25 Reducir densidad y repetición de la lista de sesiones — pendiente.
- [ ] R26 Dar más espacio y jerarquía a la rejilla de Calendario — pendiente.
- [ ] R27 Reducir la botonera permanente de Calendario — pendiente.
- [ ] R28 Quitar o aclarar la fila de prioridades redundante — pendiente.
- [ ] R29 Hacer comprensibles y contextuales los resultados — pendiente.
- [ ] R30 Conservar cierre/borrado del registro de prueba y recuperación — pendiente.
- [ ] R31 Diseñar para el tamaño habitual de trabajo — pendiente.
- [ ] R32 Cierre del feedback y cola completa — pendiente.
- [ ] R33 Observación adicional: avisos de Calendario fuera de contexto — pendiente.

B1 mínimo comprobado: run `20261025-151026-411581-e8015175`, 227 checks verdes.
Procedencia/efectivo/tramo/export/reinicio, retry/undo y no laboral cubiertos por
HistoryPersistence/ManualChecks y NativeApp/ManualChecks. UI manual/matrices y
fallos adicionales pendientes de B6; no acredita EventKit real.
