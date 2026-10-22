# Deep Work — contexto de producto existente

Contexto documentado a partir del encargo de Ángel, README.md, DESIGN.md y la
implementación existente. No introduce una nueva dirección ni sustituye acuerdos.

- App personal local para macOS 14 o posterior: AppKit aloja una interfaz HTML/CSS/JS
  en WKWebView; sin servidor web de producto ni dependencias de UI externas.
- Trabajo principal: elegir duración/modo y empezar una sesión. El reloj y su
  estado son protagonistas; Historial y música son superficies secundarias.
- La biblioteca musical guarda vídeos y listas enteras de YouTube a partir de
  enlaces pegados. Añadir no interrumpe la reproducción. Puede renombrar, eliminar
  y deshacer; conserva ajustes, biblioteca y última selección confirmada.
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
