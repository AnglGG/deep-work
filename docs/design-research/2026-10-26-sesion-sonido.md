# Investigación de diseño: Sesión y Sonido (2026-10-26)

> Informe preliminar de la investigación delegada. Sus estimaciones y propuestas no son decisiones aprobadas. Consultar las correcciones técnicas, el alcance y los límites de evidencia en [el plan consolidado](2026-10-26-plan-rediseno.md).

Alcance: Sesión en ventana normal y a pantalla completa (reposo y en curso), popover de Sonido, cabecera/pestañas y contador diario. No se ha tocado código de producto ni se ha guardado nada en Mobbin.

Convención: **[Observado]** = visto en una pantalla de Mobbin (enlace `https://mobbin.com/screens/<id>`). **[Juicio]** = opinión mía, no verificable en Mobbin.

Límite declarado: Mobbin devuelve sobre todo iOS/web para temporizadores y audio; casi no hay pantallas de escritorio macOS. Se han hecho unas 15 búsquedas (temporizador de foco, dial circular, ruido blanco/lluvia, volumen, popover con segmented y toggle, totales diarios, pestañas pill, chips). Todas las referencias son móviles o web: sirven como patrón de jerarquía y tratamiento, no como medidas ni como comportamiento de ventana. No se buscó fuera de Mobbin.

## 1. Diagnóstico de las capturas

Fuente: captura del popover de Sonido y captura de Sesión a pantalla completa.

1. **[Juicio] Pantalla completa = ventana normal ampliada.** Los controles (objetivo, selector Temporizador/Cronómetro, Profundo/Superficial, presets, Empezar) conservan su tamaño y quedan flotando en un lienzo vacío. El reloj/dial no gana peso proporcional, así que no hay un foco claro y sobra aire sin intención.
2. **[Juicio] Competencia de jerarquía.** Cabecera (Hoy, pestañas), objetivo, dos segmentados, presets y Música compiten con el dial al mismo nivel tipográfico. En un modo de foco la única cifra dominante debería ser el tiempo.
3. **[Juicio] El popover de Sonido apila controles heterogéneos.** Selector de fuente, subtipos, play, volumen y checkbox tienen alturas, pesos y alineaciones distintos. El checkbox "seguir sonando al pausar" destaca como control de formulario clásico frente al resto de estilo propio.
4. **[Juicio] Sin sombra, solo contorno y relleno plano.** Es coherente con DESIGN.md, pero con tantas filas la separación depende solo del espaciado. Faltan separadores finos o agrupación explícita.
5. **[Observado en DESIGN.md]** Restricciones: cápsula única Temporizador/Cronómetro (200 ms, ease-out), Reduce Motion sin deslizamientos ni fundidos, sin animaciones en reposo, popover máx. 352 pt con flecha 16×8 que crece hacia arriba, lima solo para progreso/confirmación, Empezar comprime 2 % al pulsar.

## 2. Referencias priorizadas

| # | App / pantalla | Enlace | Patrón concreto [Observado] | Por qué encaja [Juicio] |
|---|---|---|---|---|
| 1 | WHOOP, actividad en curso con anillo | https://mobbin.com/screens/2b556fce-4fd5-4267-abe9-d1c7409595d3 | Anillo grande con contador mono central y CTA de finalizar con contorno | Modelo de Sesión inmersiva: un solo elemento dominante y CTA secundario discreto |
| 2 | WHOOP, resumen con cifra grande | https://mobbin.com/screens/1d8e1c57-2a40-498d-8f06-d8f5b2e513a8 | Número grande con etiqueta pequeña debajo | Contador "Hoy" de la cabecera: cifra + microetiqueta |
| 3 | Insight Timer, ajustes de sesión | https://mobbin.com/screens/585941c1-30c9-4094-8dcd-2e5766cb04d2 | Filas etiqueta + valor + chevron, tono apagado | Objetivo y modo como filas tranquilas en vez de controles sueltos |
| 4 | Insight Timer, lista de sonidos | https://mobbin.com/screens/24e8e76b-c263-4e4d-91d6-359332e5385c | Lista con check en el elemento activo | Subtipos de Ruido/Música: selección por marca, sin radios |
| 5 | Insight Timer, volumen | https://mobbin.com/screens/77266369-9205-48f4-aa32-4e2f327a9cac | Slider con iconos de altavoz y valor | Volumen del popover |
| 6 | Insight Timer, mini-reproductor | https://mobbin.com/screens/b5d9706c-93fe-4cbf-b363-3cbd7bfd6662 | Barra compacta con tiempo y pausa | Estado de sonido en curso dentro de Sesión inmersiva |
| 7 | hilos, segmentado uniforme | https://mobbin.com/screens/7024bdca-6ffb-4d8a-8a5d-56ea38a52a86 | Un segmentado homogéneo de opciones | Fuentes Ruido/Música/YouTube/Silencio en un único control |
| 8 | Waymo, segmentado | https://mobbin.com/screens/70f855db-1ae7-401b-8de7-dd603484efd4 | Segmentado con activo claro | Refuerza la referencia 7 |
| 9 | Apple Music web, volumen | https://mobbin.com/screens/7bd2ef54-565a-42a6-ad5d-2fa21b98f2a3 | Slider fino con iconos | Slider de baja altura en monocromo |
| 10 | Perplexity, slider con marcas | https://mobbin.com/screens/f2ab7166-fbf6-438a-b975-c204bd9cdce7 | Slider con ticks | Opción para volumen con marcas discretas |
| 11 | Once, interruptor con etiqueta | https://mobbin.com/screens/a090b030-6535-40a3-ba2b-2a5153c0b589 | Mini-toggle con etiqueta en fila | Sustituye al checkbox "seguir sonando al pausar" |
| 12 | NYT, ajuste con toggle | https://mobbin.com/screens/2cb0e06a-84b4-446b-b873-09c5dece5fe7 | Fila título + descripción + toggle | Mismo patrón, con descripción corta |
| 13 | Voicenotes, ajuste con toggle | https://mobbin.com/screens/ba12f8b0-30f5-4cb0-9000-5ec9a6835235 | Filas separadas por hairline | Separación sin sombra en el popover |
| 14 | Mintlify, pill segmentado | https://mobbin.com/screens/03b084b9-d5ed-41be-a9ca-43445af854f2 | Pestañas pill con estado activo de contorno | Pestañas Sesión/Historial/Calendario |
| 15 | Linear, pestañas de vista | https://mobbin.com/screens/e142df2a-3527-499c-8f81-1b715947ac0c y https://mobbin.com/screens/ef9e1029-1437-4774-a7cf-ca3d2a657f83 | Pestañas de texto con subrayado/relleno suave | Alternativa más silenciosa para la cabecera |
| 16 | X, chips | https://mobbin.com/screens/4f90a23d-9792-47af-ab2e-2742ce9f6bd7 | Chip seleccionado negro lleno, no seleccionado con contorno fino | Presets 25/50/90 |
| 17 | Joi, chips | https://mobbin.com/screens/3aa92646-0fd1-4f01-b1c3-e4588902b6f2 | Mismo patrón de chips | Refuerza la referencia 16 |
| 18 | Fresha, chips | https://mobbin.com/screens/b3c44593-f44d-4033-b3d7-c20435b4882c | Mismo patrón de chips | Refuerza la referencia 16 |
| 19 | pillowtalk, contador con punto | https://mobbin.com/screens/23bd09d7-5b4f-49da-87dd-554162c55ae1 | Cifra con punto lima como indicador | Punto lima junto a "Hoy" solo cuando hay progreso |
| 20 | Jomo, cifra diaria | https://mobbin.com/screens/1278d377-a1dd-4ada-8f69-508268153b1a | Total diario compacto | Contador "Hoy" |

Referencias de la fase de búsqueda sin ID guardado en este informe (WHOOP, Brink, Opal): tiempo digital mono grande y cápsula blanca ancha de inicio. Son [Observado] en la sesión de búsqueda; no se citan con enlace porque no se conservó el ID. Verificar antes de usar.

### Descartes (con motivo)

- Swiggy, BitePal, Sweatcoin, Square, Sweatpals, Railway, Dropbox Dash, Bevel, corner, Givingli, Gumloop: dominio ajeno, sin patrón aprovechable.
- Waymo (Live Activity / hoja clara), Jomo (Live Activity): formatos de iOS sin equivalente en macOS.
- Google Health/Fitbit: densidad y color fuera del lenguaje monocromo.
- Calm: degradados azules e ilustración, rompe el monocromo.
- Voicenotes (modal de vídeo), Gemini Notebook, Microsoft Copilot: poco valor para la superficie.
- pillowtalk (rueda "elegir voz"): rueda decorativa que competiría con el dial metálico.

## 3. Propuestas por superficie

### 3.1 Sesión, ventana normal

1. **Cifra del tiempo como héroe, resto como filas tranquilas.** Objetivo, modo (Profundo/Superficial) y tipo (Temporizador/Cronómetro) pasan a una jerarquía de dos niveles: tipo de contador arriba como cápsula única; objetivo y modo como filas etiqueta + valor. Referencias 1, 3. Impacto alto. Coste AppKit: medio (reordenar layout y reutilizar SessionButton/ShellButton; sin controles nuevos). Riesgo: bajo si se conserva `SessionModeHighlight` visual. Se conserva: estructura, cápsula 200 ms, dial.
2. **Presets como chips de relleno/contorno.** 25/50/90 con seleccionado negro/blanco lleno y resto hairline. Referencias 16-18. Impacto medio. Coste: bajo (estado de SessionButton). Riesgo: bajo; contraste en claro y oscuro. Se conserva: lima reservado a progreso.
3. **Empezar como cápsula ancha, única llamada fuerte.** Referencia WHOOP/Brink [sin ID]. Impacto medio. Coste: bajo. Conserva la compresión 2 %.

### 3.2 Sesión inmersiva / pantalla completa

1. **Escala proporcional al lienzo.** Dial y cifra crecen con la altura de la pantalla, centrados; mínimo de reposo mayor que en ventana. Ref. 1. Impacto alto. Coste: medio-alto (reescalado del dial Metal y métricas tipográficas por tamaño). Riesgo: nitidez del dial y límites a 420×520 y 560×660; verificar ambos.
2. **Atenuación de elementos secundarios en curso.** Cabecera, presets y Música bajan opacidad (p. ej. 30-40 %) mientras corre la sesión y vuelven al mover el ratón. Con Reduce Motion el cambio es instantáneo. Impacto alto. Coste: medio (temporizador de inactividad y alfa por superficie). Riesgo: accesibilidad por teclado (⌘1/⌘2/⌘3 deben seguir funcionando) y descubribilidad; no ocultar del todo.
3. **CTA de pausa/finalizar con contorno bajo el dial.** Ref. 1, 6. Impacto medio. Coste: bajo. Conserva Empezar/Pausa existentes.
4. **Mini-estado de sonido en inmersivo.** Una línea discreta con sonido activo y pausa, derivada del popover. Ref. 6. Impacto bajo-medio. Coste: medio (nuevo componente). Opcional.

### 3.3 Popover de Sonido

1. **Un segmentado uniforme para las fuentes.** Ruido/Música/YouTube/Silencio con la misma altura y peso que el selector de Sesión. Ref. 7, 8. Impacto alto. Coste: bajo-medio (reutilizar la cápsula única). Silencio solo muestra el selector, como ya está.
2. **Subtipos como lista con check.** Ref. 4. Impacto medio. Coste: bajo.
3. **Slider fino con iconos y valor.** Ref. 5, 9; con ticks opcionales (10). Impacto medio. Coste: medio (slider propio si no existe). Riesgo: foco y accesibilidad.
4. **Mini-toggle con etiqueta en lugar del checkbox.** Ref. 11-13. Impacto medio. Coste: bajo-medio. Riesgo: respetar VoiceOver como control de casilla.
5. **Filas con separador hairline.** Ref. 13. Impacto bajo-medio. Coste: bajo; compatible con "sin sombra, solo contorno y relleno plano".
6. **Play como acción principal con peso visual propio.** Circular o ancho, sin lima salvo confirmación. Impacto medio. Coste: bajo.

Se conserva: ancla en Música, ancho máximo 352 pt, flecha 16×8, crece hacia arriba, composición por fuente.

### 3.4 Cabecera, pestañas y contador

1. **Pestañas pill con estado activo de contorno, o texto con subrayado.** Ref. 14, 15. Impacto medio. Coste: bajo (CalendarButton/HistoryButton/ShellButton ya existen). Decidir entre pill y texto con una captura de contraste.
2. **"Hoy" como cifra con microetiqueta.** Ref. 2, 19, 20. Impacto medio. Coste: bajo. Punto lima solo con sesión en curso/progreso.
3. **Mini-reloj fuera de Sesión sin cambios.** Se conserva.

## 4. Anti-objetivos

- No introducir color de acento fuera del lima de progreso/confirmación; nada de degradados (descartado Calm).
- No añadir animaciones en reposo ni deslizamientos con Reduce Motion activo.
- No añadir sombras al popover.
- No ocultar controles de forma que se pierdan ⌘1/⌘2/⌘3 o el acceso por teclado.
- No convertir el dial en rueda decorativa ni sustituir el dial metálico.
- No copiar patrones iOS (Live Activity, hojas modales) como si fueran de escritorio.
- No cambiar la estructura acordada (objetivo, tipo, modo, dial, presets, Empezar, pestañas, Hoy, Música).

## 5. Observado vs. juicio

- Observado: los patrones de las referencias 1-20 en Mobbin, a nivel de pantalla móvil/web.
- Juicio: todo el diagnóstico, el mapeo a AppKit, impactos, costes y riesgos, y los valores concretos de atenuación. No hay medidas contrastadas en macOS; cualquier cifra debe validarse en las ventanas 560×660 y 420×520, en claro y oscuro.
