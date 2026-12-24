# Encender la sincronización por iCloud

El código está puesto en los dos aparatos y **solo se enciende en una app firmada con el contenedor** (`DeepWorkCloudContainer` en su Info.plist).
El 22/12/2026 se crearon en Apple el contenedor, el grupo `group.local.angel.deepwork` y los cuatro App ID, y una lectura real desde el Mac funcionó.

| | Mac | iPhone |
|---|---|---|
| Id de la app | `local.angel.deepwork` | `local.angel.deepwork.ios` (y `.widgets`, `.share`) |
| Contenedor, uno para los dos | `iCloud.local.angel.deepwork` | el mismo |
| Entitlements | `native-entry/Cloud.entitlements` | `ios/Config/Cloud.entitlements` |
| Entorno de iCloud y de avisos | desarrollo | desarrollo |

**Los dos deben usar el mismo entorno**: si no, cada uno ve una base distinta. En desarrollo no hay que desplegar el esquema: la primera sincronización lo crea.
TestFlight usa producción: pasar a él obliga a desplegar el esquema y a cambiar también el Mac.

## Pasos (**el contenedor no se puede borrar ni renombrar**)

1. La cuenta: sesión en Xcode, o `APPLE_KEY_ID` y `APPLE_ISSUER` de una clave de App Store Connect. Con clave se renuevan perfiles, pero crear un
   contenedor o un grupo y asignarlos a un App ID solo se hace en developer.apple.com. Recién asignado, iCloud puede contestar «Invalid bundle ID» unos minutos.
2. `zsh scripts/turno.sh python3 scripts/cloud_profile.py --register`: registra este Mac, el App ID y el contenedor, y deja el perfil en
   `~/.config/deep-work/DeepWork.provisionprofile`. Desde entonces `build.sh` firma con iCloud. Sin ese archivo compila como siempre, sin iCloud.
3. `zsh scripts/turno.sh zsh scripts/build.sh` y, con Deep Work cerrada, `python3 scripts/install.py`.
4. `zsh scripts/turno.sh zsh ios/device.sh install`: registra lo del iPhone, compila y la instala por cable o wifi. No la abre.

Los perfiles duran un año. **Con el del Mac caducado, macOS no deja abrir la app**: `build.sh` se niega a firmar si le quedan menos de 30 días; se renueva
con los pasos 2 a 4. Un entitlement que el perfil no autoriza hace lo mismo (el sistema la mata al abrir, salida 137), y `build.sh` también lo comprueba.

## Qué comprobar entonces con iCloud real

- Avisos silenciosos: el sistema puede retrasarlos o no entregarlos ([ejemplo](https://developer.apple.com/forums/thread/816350)). Por eso el Mac mira
  además cada minuto, y el móvil al abrir y cada minuto mientras se usa. Medir cuánto tardan.
- Límite de 1 MB por registro ([CKRecord](https://developer.apple.com/documentation/cloudkit/ckrecord)): la foto va comprimida y, si aun así no cabe, se dice.
- Modo avión, sesión de iCloud cerrada y borrar los datos de Deep Work en Ajustes › iCloud: probados solo con el doble.
- Pausar o terminar desde la pantalla de bloqueo, la isla o el widget, y lo que se apunta con Siri, sale hacia el Mac en ese momento. Lo que se apunta desde Compartir es de otro proceso, sin iCloud: sale en cuanto la app se despierta, por un aviso del Mac o al abrirla.

## Apagar

Borra el perfil de `~/.config/deep-work/`, compila e instala. No borres `Organizer/sync/log.json` con órdenes en camino: es lo que evita aplicar dos veces
la misma. Sin él, tareas y bloques siguen sin duplicarse, porque llevan el id del móvil.
