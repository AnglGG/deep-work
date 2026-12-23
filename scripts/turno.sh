#!/bin/zsh
# El trabajo pesado (compilar, pruebas, simulador) de todos los checkouts en este Mac de 16 GB, por turnos: un carril siempre, y dos
# más (uno, con un simulador en marcha) solo si sobra memoria y procesador. El simulador solo va por el primero (`TURNO_IPHONE=1`
# si el guion no lo dice), y lo que mide, a solas (`TURNO_SOLO=1`, o si usa bench.py).
# A los 25 minutos se para solo (código 124), con todo lo que haya lanzado, y pasa el siguiente. Esperar no cuenta.
# El simulador no lo apagues tú: se queda si otro lo espera, y si no, se apaga aquí.
# Uso: zsh scripts/turno.sh <orden> [argumentos…]
#      zsh scripts/turno.sh --resumen [horas]     en qué se fue el turno y cuánto esperó cada uno, sin esperar turno
exec python3 "${0:A:h}/turno.py" ${${1:#--resumen}:+1500} "$@"
