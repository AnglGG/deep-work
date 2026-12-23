#!/bin/zsh
# Compila la app para el iPhone de Ángel, firmada y con iCloud. Con «install», además la instala por cable o wifi; no la abre.
# La primera vez registra en su cuenta de Apple los identificadores, el grupo y el contenedor de iCloud (que no se puede borrar): solo si él lo pide.
# Cuál es su iPhone: el UDID en ~/.config/deep-work/iphone (este repositorio es público).
# Uso: zsh scripts/turno.sh zsh ios/device.sh [install]
set -e
cd "${0:A:h}/.."
# La cuenta de Xcode, o una clave de App Store Connect.
account=()
[[ -n "$APPLE_KEY_ID" ]] && account=(-authenticationKeyPath ~/.appstoreconnect/private_keys/AuthKey_$APPLE_KEY_ID.p8 -authenticationKeyID $APPLE_KEY_ID -authenticationKeyIssuerID $APPLE_ISSUER)
xcodebuild -quiet -project ios/DeepWork.xcodeproj -scheme DeepWork -configuration Release -derivedDataPath build/ios-device -destination 'generic/platform=iOS' \
  -skipPackageUpdates -allowProvisioningUpdates $account CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY='Apple Development' DEVELOPMENT_TEAM=P8S62G64UF \
  APP_ENTITLEMENTS=Config/Cloud.entitlements CLOUD_CONTAINER=iCloud.local.angel.deepwork build
app="build/ios-device/Build/Products/Release-iphoneos/Deep Work.app"
codesign --verify --deep --strict "$app"
[[ "$1" == install ]] && xcrun devicectl device install app --device "${IPHONE:-$(<~/.config/deep-work/iphone)}" "$app"
echo "Lista: $PWD/$app"
