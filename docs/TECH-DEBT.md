# Límites vigentes

- YouTube real y EventKit real dependen de servicios/permisos externos. Un stub no
  acredita reproducción, autoplay, disponibilidad ni operaciones sobre calendarios
  personales. La suite ordinaria es aislada y silenciosa; no corrige permisos.
- La retirada completa de la referencia legacy requiere cerrar su mapa de cobertura.
  Infrastructure aún compila el StateStore declarado en extraSources; Composition
  compara JSON/traza con reglas puras web. No se borra código consumido por nombre.
- Las suites legacy verifican su implementación anterior, no la app instalada.
  Su infraestructura/cadenas se conservan como referencia explícita. Los escenarios
  exclusivos de DOM no deben trasladarse a Swift como requisitos de producto.
- Las pruebas ocultas comprueban eventos locales y snapshots; no acreditan VoiceOver,
  entrada física, haptics, fluidez del compositor ni aceptación visual personal.
- Agrupar carpetas no demuestra aislamiento. Las bibliotecas, imports permitidos y
  capacidades D2D proporcionan las fronteras; shared/tooling y desconocidos amplían
  por impacto. La app se empaqueta y firma como un único producto macOS.

Los incidentes y experimentos anteriores se conservan en Git y en
[RESULTS](../verification/RESULTS.md); sus rutas originales no se reescriben como
si hubiesen ejecutado la estructura nueva. La limpieza fuente no autoriza borrar
runs, builds, worktrees ni recibos transitivos, ni tocar la app/datos personales.
