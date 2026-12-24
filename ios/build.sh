#!/bin/zsh
# Compila la app de iPhone para el simulador, sin equipo ni certificado.
# Uso: zsh scripts/turno.sh zsh ios/build.sh [build|build-for-testing|test-without-building …]
set -e
cd "${0:A:h}/.."
exec xcodebuild -project ios/DeepWork.xcodeproj -scheme "${ESQUEMA:-DeepWork}" -derivedDataPath build/ios -destination "${DESTINO:-generic/platform=iOS Simulator}" \
  -skipPackageUpdates ONLY_ACTIVE_ARCH=YES ARCHS=arm64 "${@:-build}"
