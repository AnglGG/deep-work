# Entrega continua (Sparkle + GitHub Actions)

Modelo de T3 Code: cada push a `main` publica una **nightly**; un tag `v*.*.*` publica una **estable**.
Un solo appcast sirve a los dos canales: los elementos estables no llevan `<sparkle:channel>`; los
nightly llevan `nightly`. Quien elige nightly ve los dos y quien elige estable, solo los estables.

## Piezas

| Pieza | Dónde | Qué hace |
|---|---|---|
| Sparkle 2.10.1 | `scripts/sparkle.py` | Descarga fijada por sha256 a `~/Library/Caches/local.angel.deepwork.build`, embebe el framework sin XPC (la app no está en sandbox) y lo firma de dentro afuera |
| Versión e Info.plist | `scripts/release_info.py` | `CFBundleVersion` = `git rev-list --count HEAD` (monótono en `main`); claves de Sparkle solo si hay clave pública |
| Actualizador | `native-entry/Updates.swift` | Descarga en segundo plano e instala **al salir**; ninguna comprobación, descarga ni reinicio con una sesión de foco activa (en marcha o en pausa); menú «Buscar actualizaciones…» y «Canal de actualizaciones» |
| Publicación | `scripts/release.py` | zip con `ditto`, firma EdDSA, delta con `BinaryDelta` frente a lo último del canal, appcast con poda (todas las estables + 10 nightlies) y **feed firmado** (`SURequireSignedFeed`) |
| CI | `scripts/ci_release.sh` + `.github/workflows/release.yml` | `check.sh --base <anterior>`, ida y vuelta de `state.json`, build, `install.py --check`, release, subida |
| Primera instalación | `python3 scripts/install.py --latest [--channel nightly]` | Lee el feed, verifica la firma EdDSA del zip con la clave fijada (`scripts/ed25519.py`, sin depender de Homebrew), exige el equipo de firma y luego hace la instalación de siempre |
| Esquema de `state.json` | `StateSchema` (Infrastructure) | `version` + `readableBy`; una build rechaza sin escribir un documento cuyo `readableBy` supera lo que entiende |

Las builds sin clave pública (`scripts/sparkle-public-key.txt` o `DEEPWORK_SPARKLE_PUBLIC_KEY`)
no llevan feed ni comprueban nada. Las copias de verificación tampoco: cambian `CFBundleIdentifier`
y el actualizador solo arranca si coincide con `DeepWorkUpdatesBundle`.

## Activarlo (cada paso necesita el visto bueno de Ángel)

1. **Dónde vive el feed.** El repositorio es privado y Sparkle descarga sin credenciales. Propuesta:
   un repositorio público solo de releases, `AnglGG/deep-work-releases` (ya es el valor de
   `FEED_URL`). Alternativas: hacer público este repositorio, o un token en el llavero con
   `SPUUpdater.httpHeaders` y URLs de la API (frágil: la redirección a S3 y el `Accept` por recurso).
2. **Clave EdDSA:** `python3 scripts/release.py keys --out <carpeta privada>` (openssl, nunca el llavero).
   La pública va a `scripts/sparkle-public-key.txt` (commit); la privada, solo al secret
   `SPARKLE_PRIVATE_KEY`, y una copia en Hush. Perderla obliga a rotar la clave con una versión puente.
3. **Certificado:** exportar «Apple Development: Ángel Gallego (FYT3CY62ZP)» con su clave privada a
   `.p12` desde Acceso a Llaveros → `base64 -i cert.p12 | pbcopy` → secret `BUILD_CERTIFICATE_BASE64`;
   `P12_PASSWORD` y `KEYCHAIN_PASSWORD`. Caduca al año: renovarlo y actualizar el secret.
4. `RELEASES_TOKEN` (token de grano fino, Contents: write en el repo de releases) y la variable `RELEASES_REPO`.
5. Push del workflow a `main`. El cron nocturno queda comentado: cada push ya publica una nightly.

## Coste (repo privado, runner `macos-26`, 3 núcleos M1)

Precio publicado: **$0,062/min** (rebaja del 1/1/2026). Estimación por ejecución escalando lo medido
en el Mac (×1,5–2 por un runner más lento; no medido en GitHub):

| Push que toca… | Grupos | Minutos aprox. | Coste |
|---|---|---|---|
| Solo docs / scripts de release | unit + build | 8–10 | ~$0,60 |
| Un módulo Swift | build + sus grupos | 12–20 | ~$1 |
| Compartidos (Infrastructure, composición, `scripts/`) | completa | 30–40 | ~$2,30 |

`main` recibió 11 pushes en los últimos 30 días → **~200–400 min/mes, ~$12–25/mes**. Los minutos
incluidos del plan se gastan más deprisa con macOS (históricamente ×10: 2.000 min de Free ≈ 200 min
de macOS); no he podido confirmar el multiplicador vigente en la documentación oficial.
Para abaratar: `workflow_dispatch` con `skip_check` (solo empaquetar) o publicar solo tags.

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
vigilante de Power; faltan la app y las dylib) y revisar entitlements (EventKit, Recordatorios,
AppleEvents de MediaRemote); `xcrun notarytool submit --wait` con una API key de App Store Connect en
secrets y `xcrun stapler staple`; cambiar el `TEAM_ID` y la identidad de `development_identity`. Sparkle
acepta el cambio de firma si la clave EdDSA no cambia. Con eso el cask dejaría de chocar con Gatekeeper.

## Pruebas

- `python3 scripts/update_e2e.py --work <dir>`: sonda sin ventana con el `Updates.swift` real y una clave
  desechable; N encuentra N+1 (delta), verifica, instala al salir; bloqueo con sesión de foco; canal
  estable; feed manipulado rechazado. Limpia bundles, defaults y LaunchServices.
- `python3 scripts/state_roundtrip.py --base main`: N (base) ↔ N+1 sobre el mismo `state.json` y rechazo
  explícito de un esquema futuro incompatible.
- `scripts/tests/test_release.py` (grupo `unit`): vector RFC 8032, appcast, canales, poda, delta.
