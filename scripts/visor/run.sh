#!/bin/zsh
# Solo en la máquina de GitHub: pantalla Retina, la hora del ejemplo, y una foto de cada escena en build/visor/fotos.
set -e
[[ $CI == true ]] || { print -u2 'Solo en GitHub: usa scripts/visor.sh'; exit 64; }
cd "${0:A:h}/../.."
python3 scripts/visor/build.py
build/visor/display > build/visor/display.txt 2>&1 & sleep 4; cat build/visor/display.txt
sudo systemsetup -setusingnetworktime off >/dev/null 2>&1 || true
sudo systemsetup -settimezone Europe/Madrid >/dev/null 2>&1 || true
real=$(date +%s); SECONDS=0
sudo TZ=Europe/Madrid date 122111422026
# El Mac de Ángel tiene trackpad: barras que aparecen al desplazar. Sobre un fondo de color se ven el cristal y las sombras.
defaults write -g AppleShowScrollBars -string ${VISOR_BARRAS:-WhenScrolling}
fondo=$(ls /System/Library/Desktop\ Pictures/*.heic | head -1); [[ -n $fondo ]] && osascript -e "tell application \"System Events\" to tell every desktop to set picture to POSIX file \"$fondo\"" || true
print 'sistema:' $(sw_vers -productVersion) $(date)
VISOR_OUT=$PWD/build/visor/fotos build/visor/Visor.app/Contents/MacOS/Visor -AppleLanguages '(es)' -AppleLocale es_ES || fallo=$?
sudo date -u $(date -u -r $((real + SECONDS)) +%m%d%H%M%Y.%S)
exit ${fallo:-0}
