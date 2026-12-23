# Publicar una versión (Sparkle + GitHub Actions)

**Desde el 23/12/2026 se publica a mano** (Actions › release › Run workflow). Una versión hecha en GitHub va firmada sin iCloud:
puesta encima de la app de Ángel, el Mac dejaría de sincronizar con su iPhone. Por eso `build.sh`, cuando encuentra el perfil de
iCloud, compila sin Sparkle ni feed. `check.yml` comprueba cada push a `main`, y a mano cualquier rama, sin publicar nada; una PR se comprueba en un Mac.

Una sola línea de versiones, sin canales (decisión de Ángel, 21/12/2026): **cada ejecución publica una
actualización** para todos. Versión corta `0.2.N`, `CFBundleVersion` N y release `build-N` en GitHub.

## Piezas

| Pieza | Dónde | Qué hace |
|---|---|---|
| Sparkle 2.10.1 | `scripts/sparkle.py` | Descarga fijada por sha256 a `~/Library/Caches/local.angel.deepwork.build`, embebe el framework sin XPC (la app no está en sandbox) y lo firma de dentro afuera |
| Versión e Info.plist | `scripts/release_info.py` | `CFBundleVersion` = `git rev-list --count HEAD` (monótono en `main`); claves de Sparkle solo si hay clave pública |
| Actualizador | `native-entry/Updates.swift` | Descarga en segundo plano e instala **al salir**; ninguna comprobación, descarga ni reinicio con una sesión de foco activa (en marcha o en pausa); menú «Buscar actualizaciones…» |
| Publicación | `scripts/release.py` | zip con `ditto`, firma EdDSA, delta con `BinaryDelta` frente a la versión anterior, appcast con las 10 últimas y **feed firmado** (`SURequireSignedFeed`) |
| CI | `scripts/ci_release.sh` + `.github/workflows/release.yml` | grupo `unit` (la suite completa se pasa antes de fusionar; en CI, a mano con `full_check`), ida y vuelta de `state.json`, build, `install.py --check`, release, subida |
| Primera instalación | `python3 scripts/install.py --latest` | Lee el feed, verifica la firma EdDSA del zip con la clave fijada (`scripts/ed25519.py`, sin depender de Homebrew), exige el equipo de firma y luego hace la instalación de siempre |
| Esquema de `state.json` | `StateSchema` (Infrastructure) | `version` + `readableBy`; una build rechaza sin escribir un documento cuyo `readableBy` supera lo que entiende |

Las builds sin clave pública (`scripts/sparkle-public-key.txt` o `DEEPWORK_SPARKLE_PUBLIC_KEY`)
no llevan feed ni comprueban nada. Las copias de verificación tampoco: cambian `CFBundleIdentifier`
y el actualizador solo arranca si coincide con `DeepWorkUpdatesBundle`.

## Activarlo (cada paso necesita el visto bueno de Ángel)

1. **Dónde vive el feed:** las Releases de este mismo repositorio, público desde el 21/12/2026
   (`FEED_URL` = `…/AnglGG/deep-work/releases/download/appcast/appcast.xml`). El workflow sube con el
   token del propio job (`contents: write`); no hace falta token ni repositorio aparte.
2. **Clave EdDSA:** `python3 scripts/release.py keys --out <carpeta privada>` (openssl, nunca el llavero).
   La pública va a `scripts/sparkle-public-key.txt` (commit); la privada, solo al secret
   `SPARKLE_PRIVATE_KEY`, y una copia en Hush. Perderla obliga a rotar la clave con una versión puente.
3. **Certificado:** exportar «Apple Development: Ángel Gallego (FYT3CY62ZP)» con su clave privada a
   `.p12` desde Acceso a Llaveros → `base64 -i cert.p12 | pbcopy` → secret `BUILD_CERTIFICATE_BASE64`;
   `P12_PASSWORD` y `KEYCHAIN_PASSWORD`. Caduca al año: renovarlo y actualizar el secret.
4. Lanzar el workflow a mano. Sin cron.

## Coste

**0 €.** El repositorio es público y los runners estándar de GitHub Actions (macOS incluido) son
gratis e ilimitados en repos públicos. Antes, en privado, se estimaban ~200–400 min/mes de macOS
a $0,062/min (~$12–25/mes). Cada push pasa solo `unit`; con `full_check`, la suite completa.

## Primera instalación: `install.py --latest` frente a Homebrew

Probados los dos (21/12/2026):

- **`install.py --latest`**: descarga sin cuarentena, verifica EdDSA y el equipo, rechaza la app
  abierta, conserva el backup y deja una sola copia en LaunchServices. Un zip alterado se rechaza.
- **Cask** (`packaging/homebrew/deep-work.rb`, tap local y `--appdir` de prueba): instala, pero
  Homebrew 7 ya no tiene `--no-quarantine` y la app queda con `com.apple.quarantine`; `spctl` la
  **rechaza** (Apple Development no está notarizada), así que el primer arranque exige «Abrir igualmente»
  en Ajustes. Además va a `/Applications` por defecto y se salta el icono aprobado, el backup y la
  limpieza de LaunchServices. Necesita el repo de releases público.

**Recomendación: `install.py --latest`.** El cask solo compensa con Developer ID y notarización.

## Notarización / Developer ID (no ahora)

Para compartir la app haría falta: Apple Developer Program de pago (99 $/año); certificado
**Developer ID Application**; hardened runtime en todo (`--options runtime` ya está en Sparkle y el
vigilante de Power; falta la app) y revisar entitlements (EventKit, Recordatorios,
AppleEvents de MediaRemote); `xcrun notarytool submit --wait` con una API key de App Store Connect en
secrets y `xcrun stapler staple`; cambiar el `TEAM_ID` y la identidad de `development_identity`. Sparkle
acepta el cambio de firma si la clave EdDSA no cambia. Con eso el cask dejaría de chocar con Gatekeeper.

## Pruebas

- `python3 scripts/update_e2e.py --work <dir>`: sonda sin ventana con el `Updates.swift` real y una clave
  desechable; N encuentra N+1 (delta), verifica, instala al salir; bloqueo con sesión de foco; feed
  manipulado rechazado. Limpia bundles, defaults y LaunchServices.
- `python3 scripts/state_roundtrip.py --base main`: N (base) ↔ N+1 sobre el mismo `state.json` y rechazo
  explícito de un esquema futuro incompatible.
- `scripts/tests/test_release.py` (grupo `unit`): vector RFC 8032, appcast, poda, delta.
