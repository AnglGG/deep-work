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
print 'sistema:' $(sw_vers -productVersion) $(date)
visor() { build/visor/Visor.app/Contents/MacOS/Visor -AppleLanguages '(es)' -AppleLocale es_ES -AppleShowScrollBars $1 & local app=$!; ( sleep 240; kill $app ) 2>/dev/null & wait $app }
export VISOR_OUT=$PWD/build/visor/fotos
# Barras que aparecen al desplazar, como con trackpad; y, sin elegir escenas, dos fotos con ellas siempre a la vista: esa máquina no tiene trackpad.
VISOR_SCENES=abrir,empezar,fila,hueco,semana visor WhenScrolling || fallo=$?
for pareja in dia:12210941 semana:12210900 apuntar:12210941 completar:12211400 planificar:12211400; do
  sudo TZ=Europe/Madrid date ${pareja#*:}2026
  VISOR_DATOS=${pareja%:*} VISOR_SCENES=p-${pareja%:*} visor WhenScrolling || fallo=$?
done
sudo date -u $(date -u -r $((real + SECONDS)) +%m%d%H%M%Y.%S)
exit ${fallo:-0}
