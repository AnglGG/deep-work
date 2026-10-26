# Deep Work — contexto de producto existente

Contexto documentado a partir del encargo de Ángel, README.md, DESIGN.md y la
implementación existente. No introduce una nueva dirección ni sustituye acuerdos.

- App personal local para macOS 14 o posterior: interfaz nativa AppKit en Swift,
  con dial Metal. WKWebView queda limitado al reproductor YouTube en SoundAdapter;
  sin servidor web de producto ni dependencias de UI externas.
- Trabajo principal: elegir duración/modo y empezar una sesión. El reloj y su
  estado son protagonistas; Historial y música son superficies secundarias.
- La biblioteca musical guarda vídeos y listas enteras de YouTube a partir de
  enlaces pegados. Añadir no interrumpe la reproducción. Puede renombrar, eliminar
  y deshacer; conserva ajustes, biblioteca y última selección confirmada.
  Durante sesiones profundas o superficiales se puede añadir y seleccionar música.
  El notch ofrece las fuentes de YouTube guardadas y acceso al mismo panel editor.
- El panel usa el sistema monocromo y los controles existentes. Debe poder
  operarse con teclado, mostrar el elemento activo y explicar errores sin ruido
  decorativo. Vacío, carga, fallo y pausa son estados reales de la misma tarea.
- Ventanas verificadas: normal 560×660 y compacta 420×520 puntos, claro y oscuro.
  Es una app de escritorio; compacto no equivale a soporte móvil táctil.
- La persistencia usa el documento local existente. El reproductor y la pausa de
  sonido son independientes del reloj; no se añade vídeo al panel.
- El acabado actual conserva identidad y composición aprobadas en DESIGN.md.
  No requiere una nueva ronda de comps ni adopta una estética de otra aplicación.

La verificación automatizada usa estado aislado, audio silenciado y doble offline
para YouTube. No acredita VoiceOver, sonido audible o el servicio real.

Calendario complementa la sesión: el usuario elige calendarios visibles separados
del destino de escritura. La agenda de hoy y mañana permite iniciar cualquier
bloque con su duración y clasificación por serie (Profundo, Superficial, Ocultar
en Deep Work). Ocultar solo retira la oferta de inicio. Las sesiones se escriben
en directo por tramos separados para todas las sesiones nuevas; los planes
quedan intactos, también los propios sin invitados. Los registros anteriores
mantienen su vínculo y restauración. Los tramos profundos usan «Deep work» y los
superficiales «Trabajo superficial», seguido del objetivo cuando lo hay. Se corrige
el título heredado incorrecto de tramos superficiales ya sincronizados, conservando
su identidad, horario y notas; no se recrean eventos eliminados ni se sobrescriben
ediciones externas, invitados, planes o decisiones de mantener lo del Calendario.
Ediciones externas de tramos producen conflicto sin sobrescribirlas.
Ajustar recorta la sesión ante solapes; mover el siguiente solo admite eventos
propios sin invitados, esa ocurrencia, con confirmación y Deshacer durante 8 s.
El estado de sincronización permanece visible. La pestaña Calendario ofrece Día y, cuando cabe, Semana sin redimensionar la
ventana. Permite crear/editar/borrar eventos propios sin invitados, editar una ocurrencia recurrente, deshacer y resolver conflictos explícitamente. Los tramos cerrados
se editan a través de su Sesión sin inventar minutos efectivos. Los ocultos siguen
visibles atenuados; invitados y eventos ajenos son de solo lectura. Sesión, Historial
y Calendario tienen atajos ⌘1/⌘2/⌘3 y mini-reloj activo fuera de Sesión.
Verificación de Calendario con fixtures aislados; no acredita EventKit/Google real.

Los cambios «Este y los siguientes» y el borrado de eventos recurrentes se hacen
en Calendario de macOS; Deep Work no abre esa app automáticamente. Se conserva
el inicio y la clasificación de series y el ajuste/restauración de planes antiguos por Sesión.

Día compara Previsto y Realizado en columnas. Cada bloque puede marcarse como
prioridad, describir qué se quiere terminar y registrar Completado, Parcial o No
hecho, incluso sin usar el reloj (sin inventar tiempo). Terminar una sesión guarda
solo tiempo; Revisar bloque es opcional y el resultado se puede corregir o devolver
a Por revisar. Los resultados y prioridades son locales y persisten al reiniciar.
El avance cuenta solo prioridades completadas explícitamente. El diseño conserva
monocromo/cristal y usa lima en avance/confirmación con celebración finita.
