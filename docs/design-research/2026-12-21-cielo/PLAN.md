# Cielo: el rediseño del Mac y la app de iPhone

Aprobado por Ángel el 21/12/2026. Sustituye lo que contradiga en `DESIGN.md`, `docs/ORGANIZER-DESIGN.md`,
`docs/ORGANIZER-FEATURES.md` y el mapa de `AGENTS.md` (colores por tipo, tarjetas de tarea, tareas sin fecha, «versión móvil
descartada», «el principal implementa»: Ángel pidió expresamente varios agentes en paralelo para esto).

## Para quién y para qué
Solo para Ángel: «quiero que sea mi must». Un segundo cerebro simple: apuntar al momento, ver el día, reajustarlo sin esfuerzo,
no olvidar nada y medir lo trabajado. «Ves un calendario, ves las tareas al lado, entiendes lo que tienes que hacer».
**Filtro:** si no se usa casi a diario o añade un concepto que aprender, no entra. Nada de ajustes nuevos, rachas, paneles,
etiquetas, estados ni IA dentro.

## Referencia
`prototipos/*.dc.html` es la fuente exacta de medidas, textos y comportamiento (HTML; la lógica está en la clase
`Component`). `capturas/` e `ios/` enseñan parte de las pantallas; las demás del Mac, con el visor (`AGENTS.md`), y las del iPhone, con sus recorridos. Los datos son de ejemplo. Si prototipo y este texto difieren, manda este texto.

## Reglas comunes
1. **Negro** `#000`. Tinta `#F5F5F7`, secundario `#98989D`, eventos y superficies `#1C1C1E`. Sin modo claro: la app va siempre en oscuro.
2. **El color es la hora** (`DayDomain.DayColor`). Hecho = relleno. Previsto = contorno de 2 px y título con ese color, fondo negro.
   Eventos de otros = `#1C1C1E` y texto secundario. Pasado sin medir = contorno `#48484C` y botón «Lo hice».
   El color ya no dice profundo/superficial ni el color de Google en Día; el dato se conserva, no se pinta.
3. **Bloque en marcha**: se rellena de arriba abajo hasta ahora, halo suave, cuenta atrás grande si mide ≥ 96 pt, y +15 min /
   Pausar / Terminar. El texto nunca queda cortado por el nivel: se aparta (`flota` en el prototipo). Pausa = corte limpio.
4. **Mover o estirar empuja** a los siguientes (`DayPush`); reuniones y lo ya trabajado no se mueven; lo que no cabe vuelve
   a la lista con fecha de hoy. Un solo «Deshacer» devuelve todo.
5. **«¿Qué haces a las 13:00?»** (`DayGaps`): los huecos ≥ 30 min muestran «1 h libre»; al tocarlos se elige una tarea, cae
   ahí (1 h, o lo que quepa) y se pregunta por el siguiente.
6. **Un campo**: sin fecha → lista; con día → lista con fecha; con hora → calendario; cumpleaños → «Que no se te olvide».
   Lo entendido se ilumina en el texto y se dice dónde irá antes de guardar.
7. **Fecha opcional en las tareas** (`TaskItem.due` / `TaskChange.setDue`, que ya existen). Orden: atrasadas, hoy, próximas y al final
   «Sin fecha». A igual fecha, por prioridad. No se escribe `deadline`.
8. Animaciones con los muelles de `Motion`; «Reducir movimiento» las quita. Contraste ≥ 4,5:1. Todo con VoiceOver y teclado.

## Reparto (dueño único por archivo)
| Agente | Rama | Es dueño de |
|---|---|---|
| Día | `cielo-dia` | `Planner/UI/**`, `Shared/Motion/**`, `Composition/Desktop/{OrganizerScreen,OrganizerBlocks,OrganizerPlan,OrganizerDayPlan,OrganizerBlockEnd,OrganizerNavigation,OrganizerTheme,OrganizerNotch}.swift` |
| Lista | `cielo-lista` | `Tasks/**`, `Capture/**`, `Composition/Desktop/{OrganizerTasks,OrganizerCapture,OrganizerWrites,OrganizerDoneTasks,OrganizerRowStart}.swift` |
| Sincronización | `cielo-sync` | `Sync/{Domain,Adapter}/**` (nuevos), `Composition/Desktop/OrganizerSync.swift` (nuevo) |
| iPhone | `cielo-iphone` | `ios/**` (nuevo) |

`DayDomain` es común: solo se corrige un fallo demostrado, con su prueba. En `DesktopOrganizer.swift` y otros compartidos, cambios mínimos y
aditivos; dilos en el informe. Lo que necesites de otro agente se pide con un punto de entrada (cierre o protocolo), no se toca su archivo.

## Cómo trabajar
- Empieza con `git merge --ff-only cielo` en tu checkout y crea tu rama. Commits pequeños en ella. Sin push, sin PR.
- **Este Mac tiene 16 GB y Ángel lo está usando.** Toda compilación, prueba o simulador va con `zsh scripts/turno.sh <orden>` (uno a la vez entre
  todos; esperar turno es normal). Nada de ventanas visibles, foco, ratón, teclado ni sonido.
- Prohibido: abrir, cerrar o instalar `~/Applications/Deep Work.app`; escribir en `~/Library/Application Support/Deep Work`; usar
  tokens, Google, Todoist, Notion o iCloud reales; tocar el portal de Apple, crear contenedores o certificados; `tccutil`; el llavero.
- Dentro de tu trabajo usa pruebas del módulo (`scripts/verify.sh <grupo>`). La puerta completa la pasa quien integra.
- Mira las capturas que generes antes de decir que algo se ve bien. Borra `verification/runtime` antiguos y bundles de prueba tuyos al acabar.
- Al terminar: rama y SHA, qué funciona y cómo lo comprobaste, qué falta, qué puntos de entrada esperas de otros y fallos conocidos.
