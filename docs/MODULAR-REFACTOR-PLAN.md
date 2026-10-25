# Migración modular de Deep Work a Swift

Estado B3: composición implementada, verificación integrada y paridad en revisión; no declarada terminada. Véase [B3-INTEGRATION](swift-migration/B3-INTEGRATION.md).

Estado: ejecución autorizada por Ángel el 24/10/2026, tras aprobar Swift y WebKit limitado a YouTube. Inicio de ejecución: 2026-10-24T20:49:13Z.
Responsable: Astra. Inicio de esta revisión registrado: 2026-10-24T20:45:37Z.

## Decisiones confirmadas

Ángel quiere toda la interfaz y la lógica de producto en Swift, conservando el aspecto y comportamiento actuales. SwiftUI y AppKit son herramientas de presentación, no motivos para rediseñar. Esta decisión sustituye el plan anterior de refactorizar a fondo JavaScript y conservar la interfaz web.

Se mantienen módulos por capacidad, features internas independientes, APIs `apis/domain_to_domain`, prohibición de imports internos ajenos, estado con dueño y archivos de código de hasta 100 líneas. No comprimir sentencias para cumplir tamaño. Pruebas y herramientas mantenidas también cumplen el límite; documentación, binarios, terceros y artefactos generados se proponen excluidos.

La aplicación será exclusivamente macOS 14+. Se retirarán la interfaz HTML/CSS/JS, el puente general web/nativo y los fallbacks de navegador cuando sus sustitutos nativos estén comprobados. YouTube puede conservar un adaptador WebKit si no hay una alternativa nativa adecuada, según autorización expresa de Ángel. Los scripts de build/verificación no son lógica del producto y pueden seguir en Python/shell.

## Referencias y punto de partida

La estructura toma como referencia las reglas de Symmetry y el método de planificación del monorepo Budgy/CutMax: alcance completo, base de comportamiento, contratos comunes, bloques con responsables e integración ordenada. Aquí se incluye la reorganización interna que aquel traslado aplazó. No se heredan permisos de despliegue, plazos ni número de agentes.

- [Reglas de Symmetry](/Users/angelgallegogueto/Developer/Symmetry/rest-api/RULES.md).
- [Plan Budgy/CutMax](/Users/angelgallegogueto/Developer/t3-workspaces/budgy/planes/monorepo-marketing/PLAN.md).
- [Deuda del traslado](/Users/angelgallegogueto/Developer/t3-workspaces/budgy/planes/monorepo-marketing/DEUDA.md).

Base de la revisión inicial: `96f5643`. Inventario inicial de código versionado: 193 archivos, 55 mayores de 100 líneas. Ya no se pretende dividir todos los archivos JS: se migran sus comportamientos y se retiran. Hay un cambio concurrente en AGENTS.md sobre conservación de builds/evidencia; se conserva sin modificar. Revalidar commit, cambios y contratos antes de implementar.

Actualmente Swift aloja WKWebView y gestiona servicios nativos; JavaScript posee parte de las reglas y del estado además de representar la UI. No basta con rehacer pantallas: deben migrarse reloj lógico, acciones, planificación, ledger, recuperación y reglas de reproducción. Los motores Swift existentes se reutilizan y reorganizan.

## Arquitectura propuesta

Las dependencias apuntan hacia reglas y casos de uso. El negocio no importa SwiftUI, AppKit, WebKit, EventKit ni detalles del archivo persistido. Define puertos que los adaptadores implementan; la composición los conecta. Foundation puede usarse donde corresponda. Un API D2D no devuelve estado mutable ni entidades de frameworks.

Cada dominio se organiza en `apis/domain_to_domain`, `core`, `features` e `interfaces`; los adaptadores y la presentación se separan de las reglas. Los targets Swift hacen privados los internos; las guardas complementan al compilador para limitar quién puede importar la superficie pública. No se crea un target por archivo ni una API universal con todos los métodos.

- **Sesiones:** core con registros, tramos e invariantes; features de sesión activa, consulta de historial y edición/borrado/deshacer. El dial es presentación de duración y conserva pruebas propias. Un único dueño escribe registros; consultar el historial no entrega acceso mutable.
- **Progreso:** objetivos, agregados y exportación, consumiendo snapshots de Sesiones. Esta separación debe validarse con los consumidores reales antes de congelar contratos.
- **Calendario:** core de identidad, versiones y permisos; features de planificación, agenda, preparación, edición y sincronización. Adaptador EventKit separado. El ledger controla metadatos de sincronización mediante un puerto restringido, nunca el tiempo de Sesiones.
- **Sonido:** core de intención y contratos; features de biblioteca, audio local, reproducción YouTube y ajustes. Playback coordina motores por protocolo. La lógica y controles son Swift; el posible HTML/JS de YouTube se limita al adaptador externo.
- **Presentación de la app:** shell, navegación, apariencia, avisos, menú, barra y notch. Consume modelos de lectura y envía intenciones; las vistas de cada feature viven con su feature.
- **Infraestructura:** persistencia compatible, reloj del sistema y adaptadores externos. No concentra decisiones de negocio. Se reutilizan StateStore, motores nativos y contratos útiles.
- **Composición y verificación:** arranque y conexiones públicas; harness nativo aislado, escenarios, snapshots y selector de impacto.

Solo las interfaces del consumidor acceden al D2D del proveedor. Entre features del mismo dominio se utiliza core o la API pública de la feature; no servicios internos. Evitar ciclos mediante contratos y coordinación externa, no imports diferidos. Core contiene lo compartido por razón de negocio, no todo lo que dos archivos usan. El límite de 100 líneas se combina con nombres claros, efectos explícitos y responsabilidad coherente.

## YouTube investigado

Consulta iniciada con Agent Reach/Exa y contrastada con fuentes primarias el 24/10/2026; revisión documental y del adaptador actual, sin reproducción real.

- La [API IFrame oficial](https://developers.google.com/youtube/iframe_api_reference) usa un reproductor web controlado mediante JavaScript. Google contempla [WKWebView para plataformas Apple](https://developers.google.com/youtube/terms/required-minimum-functionality).
- [YouTubePlayerKit](https://github.com/SvenTiigi/YouTubePlayerKit) ofrece llamadas Swift, pero su [implementación de reproducción](https://github.com/SvenTiigi/YouTubePlayerKit/blob/main/Sources/API/YouTubePlayer%2BPlaybackAPI.swift) usa WKWebView y JavaScript. Añadirlo no elimina WebKit. Su documentación declara que no soporta audio en segundo plano; no se adopta como sustituto sin comprobar paridad.
- [AVPlayer](https://developer.apple.com/documentation/AVFoundation/AVPlayer) reproduce recursos multimedia y HLS. No convierte por sí mismo una página de YouTube en un recurso reproducible. Hay proyectos como [Undertone](https://github.com/JoaoCVerissimo/undertone) que extraen URLs con yt-dlp y las pasan a AVPlayer: eso añade un extractor externo, URLs con caducidad y mantenimiento ante cambios de YouTube. Su existencia acredita una vía técnica, no paridad ni fiabilidad en Deep Work; no se ejecutó ni se adopta.
- No se ha identificado en las fuentes revisadas un SDK oficial macOS equivalente que reproduzca YouTube con AVPlayer sin extracción. No se afirma imposibilidad técnica.

Recomendación: conservar y aislar el adaptador WebKit existente detrás de `YouTubePlayback`; biblioteca, cola, shuffle, estado y controles permanecen en Swift. Reubicar el HTML/JS mínimo en ese adaptador y eliminar la WebView de la interfaz principal. No introducir una dependencia solo para envolver lo que ya existe. La semántica actual de reproducción oculta requiere pruebas específicas: ni la documentación ni un stub acreditan su funcionamiento real. Si falla la paridad, se registra como bloqueo, no se rediseña ni elimina YouTube silenciosamente.

## Bloques y criterios de terminado

### B0 Inventario y referencia de paridad

Fijar commit y snapshot de tarea; mapear todas las operaciones y escenarios actuales a sus futuros dueños. Obtener referencias visuales de claro/oscuro, tamaños y estados: reposo, marcha, pausa, edición, vacío, error, conflicto y deshacer. Extraer tipografía, medidas, espaciado, colores y movimiento de la UI existente y DESIGN.md. Capturas con fixtures deterministas y ventanas ocultas. Clasificar cada elemento como migrar, reutilizar o retirar, con consumidores y sustituto.

Terminado: matriz trazable de comportamiento y apariencia; fallos previos separados; no hay función sin destino. La versión web se conserva como referencia durante la transición y no se refactoriza por estética.

### B1 Base Swift y primer recorrido vertical

Un responsable prepara targets, contratos D2D, registro/composición, estado, persistencia y reloj inyectados, estilo nativo común y harness de pruebas. Implementar el primer recorrido sesión/dial: configurar → iniciar → pausar → finalizar → guardar y restaurar con fixtures. Es un bloque completo antes de repartir el resto. AppKit puede complementar SwiftUI para reproducir gestos, texto y foco sin cambiar el diseño.

Terminado: lógica Swift comprobable sin UI, primera pantalla comparada visual y funcionalmente con la base, imports prohibidos rechazados, JSON compatible y lectura/escritura aisladas. Los contratos mínimos de Sesiones, Sonido, Calendario y almacenamiento permiten integrar el resto sin modificar internos. El núcleo común no contiene todo el producto ni duplica autoridades de estado.

### B2 Funcionalidades independientes

Después de B1 pueden abrirse frentes con contratos y archivos asignados:

1. Completar Sesión activa: modos, reloj, dial, notas, preparación y ciclo de vida.
2. Historial y Progreso: consulta, edición, borrar/deshacer, objetivos, exportación y pantallas Swift.
3. Calendario: planificación, agenda, edición, preparación y sincronización completas; vistas Swift y EventKit.
4. Sonido: biblioteca y controles Swift, motores existentes, restauración y adaptador YouTube aislado.
5. Shell de la app: navegación, apariencia, avisos, menús, barra/notch, ventana y conexiones de ciclo de vida.

Sesión e Historial son features distintas; comparten contratos estables y un dueño de registros. Ningún frente modifica el core común por su cuenta. Si aparecen cambios necesarios en esos contratos, el integrador los resuelve antes de continuar a sus consumidores. Subdividir Calendario/Sonido adicionalmente solo cuando las responsabilidades y archivos permitan independencia comprobable.

Cada frente incluye implementación, depuración, pruebas de comportamiento y comparación visual de sus estados. Terminado: todos sus escenarios mapeados pasan en Swift; no se omiten casos por haber desaparecido el DOM. Integración en serie conforme terminan, sin esperar al último frente para revisar.

### B3 Integración y retirada del camino antiguo

Conectar todos los módulos nativos y comprobar flujos cruzados: plan → sesión → tramos → calendario/historial; audio y pausa; edición externa/conflictos; deshacer y restauración. Mantener un solo dueño del estado y un solo reloj efectivo. El código anterior sirve de referencia en builds aisladas; no se ejecutan dos implementaciones de negocio sobre los mismos datos.

Retirar `web/`, WebBridge general, BundleSchemeHandler/deepwork://, Web Audio fallback y localStorage cuando el inventario y los tests acrediten su reemplazo. Retirar globals `window.deepWork` al migrar todos sus consumidores de verificación a un contrato nativo equivalente; no mantener una WebView para conservar tests antiguos. El único puente JS permitido en el resultado sería el de YouTube. Buscar consumidores y recursos huérfanos antes de borrar.

Terminado: app completa Swift, salvo el adaptador YouTube documentado; sin lógica de producto JS ni interfaz web distribuida. Eliminar compatibilidad de navegador no implica borrar migraciones y recuperación de datos legítimas.

### B4 Entrega por impacto

Actualizar guardas, mapa de contratos, build, runner, AGENTS, ARCHITECTURE y TESTING para que describan el sistema nativo. Conservar la semántica de `check.sh`, recibos, huellas y cadenas de reinicio. Los escenarios web migran a pruebas de reglas Swift, harness nativo de acciones y snapshots nativos; cada escenario antiguo tiene correspondencia o justificación de retirada por soporte de navegador eliminado.

El cambio de motor de UI invalida la evidencia web como prueba de la nueva app: sirve de referencia, no de verde reutilizable. Resultados nativos previos solo se reutilizan si entradas/entorno siguen siendo compatibles. Revisión de renders e interacciones antes de la puerta costosa; cierre `check.sh` sin flags de feedback, `deliveryReady:true` y `sourcesUnchanged:true`. No ampliar el umbral del comparador para ocultar una diferencia visual. Diferencias de rasterización se distinguen de cambios de diseño y se revisan explícitamente.

Terminado: paridad de todos los flujos y estados del alcance, guardas verdes, tamaño cumplido, sin deuda estructural aplazada ni pruebas debilitadas. Demostrar selección localizada para presentación de Calendario, planificación e inicio planificado, incluyendo consumidores reales. Cambios de persistencia, build o selector y alcance desconocido mantienen comprobaciones amplias.

## Ejecución y restricciones

B0 → B1 son secuenciales; B2 admite hasta cinco frentes independientes si se autoriza delegación. B3 integra en serie y B4 cierra. Astra decide arquitectura y revisa; Sol implementa y comprueba; los archivos comunes tienen un único responsable. Los escritores usarían worktrees creados por T3 desde una base explícita, nunca copias con datos personales compartidos. Ángel autoriza ahora la ejecución autónoma del reparto discutido: base primero y hasta cinco frentes independientes después. Esta autorización puntual de la conversación prevalece para esta migración sobre «No delegues» del AGENTS antiguo; no autoriza delegación anidada ni agentes persistentes.

Mantener macOS 14+, firma/identidad de la app, JSON y migraciones existentes, preferencias, IDs, checkpoints, orden de efectos, conflictos, acuses y rollback. Conservar teclado, foco, accesibilidad, animaciones y geometría del diseño actual. No abrir/instalar/cerrar la app personal, escribir su estado, activar ventanas, reproducir sonido ni tocar permisos. Conservar `build/verified/` y `build/installed-*`. Verificación offscreen y silenciada; si una interacción requiere primer plano, registrar el límite y acordarla antes de ejecutarla.

Medir CPU/energía y latencia solo en ventanas sin builds/suites concurrentes, con escenarios comparables. La migración no se presenta como ahorro demostrado. Reversión por commits propios y builds aisladas; al conservar formato de datos no se introduce una migración destructiva. La limpieza posterior conserva las cadenas de evidencia según AGENTS.md.

## Estado de aprobación y evidencia

Confirmados: destino Swift para interfaz y lógica, paridad visual/funcional, modularización profunda, límite de archivos y WebKit como alternativa acotada para YouTube. Propuestos: mapa concreto de dominios, secuencia B0–B4, reparto y criterios detallados. El mensaje posterior de Ángel autoriza comenzar y continuar hasta completar el objetivo. Las decisiones técnicas dentro de este alcance las resuelve el coordinador, sin más preguntas de rutina. No incluye instalar ni intervenir en la app en uso.

Esta revisión solo cambia el plan. Investigación documental contrastada con código local; ninguna reproducción real, build, captura nueva o suite ejecutada. Medición local parcial desde el inicio registrado, ventana compartida con otras tareas; no atribuir consumo individual.

## Seguimiento de ejecución

- B0/B1: implementados por Sol desde `90df3cc5536659148c8eb156dcaa1362c2d60f8b`, commit de código `fd7aeba`. Inventario y traspaso en `docs/swift-migration/`; primer recorrido nativo y legacy acreditados con `deliveryReady:true` en `verification/runtime/20261024-212805-042764-add049e4/delivery.json`. El bloque compara su pantalla y documenta diferencias; la paridad de todos los modos/servicios y el corte de arranque siguen en B2/B3.
- B2: contratos B1 revisados; preparación común e incidencias de paridad detalladas en `docs/swift-migration/STATUS.md`. Base integrada `736ee23`; aclaración pendiente sobre delegación antes de lanzar nuevos frentes.
- B3/B4: pendientes.
- Coordinador conserva el cambio ajeno de AGENTS.md; no se incluye en los commits de esta tarea.

Trazabilidad B0/B1: taskId `node:delegated-task:command%3Amcp%3A29062fc2-2dd8-4828-a963-0f4285bb37b5%3Adelegate-task%3Adeepwork-swift-b0-b1-20261024-r1`.
Worktree/evidencia: `/Users/angelgallegogueto/.t3/worktrees/deep-work/t3-19084656`.
