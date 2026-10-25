# Deep Work

App local para macOS 14+: sesiones de foco, historial, calendario y sonido.
Interfaz Swift/AppKit; WebKit se limita al adaptador IFrame YouTube. No hay servidor.

## Código

`native-entry/main.swift` arranca DesktopComposition. En `native-swift/`:

- `Sound/{Domain,Adapter,UI}`: reglas de reproducción, motores y panel.
- `Calendar/{Domain,Adapter,UI}`: planes/sincronización, EventKit y vistas.
- `Session/{Domain,UI}`: ciclo, controles y preparación.
- `History/{UI,Progress}`: historial y totales; persistencia en Sessions/Infrastructure.
- `Shell`: ventana, menú, pulso y notch.
- `Composition/{Session,Application,Desktop}`: conexiones y lifecycle.
- `Shared/{Contracts,Infrastructure}`: capacidades/valores comunes y persistencia.

Cada unidad mantiene su biblioteca Swift, `module.json`, `apis/domain_to_domain`,
interfaces y tests propios. Las carpetas funcionales no fusionan targets ni pruebas.
La comunicación externa cruza capacidades públicas; vistas sin estado mutable.

## Desarrollar y comprobar

```sh
zsh scripts/build.sh
python3 scripts/swift_targets.py build/sound-module --module SoundDomain --test
zsh scripts/verify.sh swift-sound-domain
zsh scripts/verify.sh swift-integration swift-desktop
zsh scripts/check.sh --quick
zsh scripts/check.sh
```

`build.sh` firma el producto con Apple Development FYT3CY62ZP, sin instalar ni abrir.
`check.sh` cierra por impacto con recibo `deliveryReady:true`; antes de grupos
costosos exige feedback verde y revisión registrada. Instrucciones completas y
límites de mocks/servicios en [TESTING](docs/TESTING.md).

[Arquitectura](docs/ARCHITECTURE.md), [diseño](DESIGN.md),
[producto](PRODUCT.md), [deuda](docs/TECH-DEBT.md) y
[resultados](verification/RESULTS.md).

`native/` y `web/` conservan referencia anterior con consumidores explícitos;
no se empaquetan en producto. Sus suites no acreditan la composición Swift.
`verification/` contiene runner/selector y evidencia local; las pruebas se guardan
junto a sus dueños. `research/` y el diario de migración se recuperan desde Git.
La limpieza de fuente no elimina builds, worktrees, recibos ni instalaciones.

YouTube depende de su IFrame API y de red/políticas del proveedor. Un stub offline
no prueba reproducción real. No se usan extractores externos ni control de otra app.
