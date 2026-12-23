# Diseño vigente: «Cielo»

Aprobado por Ángel el 21/12/2026. Medidas, textos y comportamiento exactos: `docs/design-research/2026-12-21-cielo/`
(`PLAN.md` manda sobre `prototipos/`; `capturas/` es cómo se ve). Los editores de bloque y captura salieron de
`docs/design-research/2026-12-21-editores/`.

**Para qué.** Un segundo cerebro simple: apuntar al momento, ver el día, reajustarlo sin esfuerzo, no olvidar nada y medir lo
trabajado. Si algo no se usa casi a diario o añade un concepto que aprender, no entra: nada de ajustes nuevos, rachas,
paneles, etiquetas ni IA dentro.

1. **Siempre oscuro.** Fondo `#000`, tinta `#F5F5F7`, secundario `#98989D`, superficies y eventos de otros `#1C1C1E`.
2. **El color es la hora** (`DayColor`). Hecho: relleno. Previsto: contorno de 2 px y título de ese color sobre negro.
   Pasado sin medir: contorno `#48484C` y «Lo hice». El color no dice tipo, proyecto ni calendario.
3. **Bloque en marcha.** Se llena de arriba abajo hasta ahora, con halo suave y cuenta atrás grande si mide ≥ 96 pt; +15 min,
   Pausar y Terminar. El nivel nunca corta el texto. La pausa es un corte limpio.
4. **Mover o estirar empuja** a los siguientes (`DayPush`). Reuniones y lo trabajado no se mueven; lo que no cabe vuelve a la
   lista con fecha de hoy. Un solo «Deshacer» lo devuelve todo.
5. **Huecos** (`DayGaps`): desde 30 min dicen «1 h libre» (en el iPhone solo el primero; los demás, el mismo gesto sin texto); al tocarlos se elige una tarea y se pregunta por el siguiente.
6. **Un campo** para apuntar: sin fecha, a la lista; con día, a la lista con fecha; con hora, al calendario. Antes de guardar se
   ilumina lo entendido y se dice dónde irá.
7. **Los controles son los del sistema** (Ángel, 22/12/2026): botones, menús, casillas, interruptores, campos, fechas, popovers,
   hojas, alertas, símbolos SF, cristal y flecha del ratón. Propio solo lo que macOS no tiene: la rejilla del día y sus bloques,
   el notch, las filas de tareas y los discos de color de Google. Los botones del notch los dibuja uno solo, `NotchControl`,
   con las formas del sistema: su ventana no toma el teclado y macOS pinta apagados los suyos. Lo que no se ve no se crea: un botón con borde pesa decenas de KB.
8. **Lista:** atrasadas, hoy, próximas y «Sin fecha»; a igual fecha, por prioridad.
9. **Movimiento** solo con los muelles de `Motion`; «Reducir movimiento» lo quita. Contraste ≥ 4,5:1. Todo con teclado y VoiceOver.

Antes de crear un control, color o animación, usa los de `Shared/Motion` (`SystemControls`, `EditorKit`, `Theme`, `Motion`).
Los textos dicen qué pasó y qué hacer, en español llano, sin nombres internos.
