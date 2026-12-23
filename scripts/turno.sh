#!/bin/zsh
# Un trabajo pesado (compilar, pruebas, simulador) a la vez en este Mac de 16 GB, entre todos los checkouts.
# A los 25 minutos se para solo (código 124), con todo lo que haya lanzado, y pasa el siguiente. Esperar no cuenta.
# Uso: zsh scripts/turno.sh <orden> [argumentos…]
#      zsh scripts/turno.sh --resumen [horas]     en qué se fue el turno y cuánto esperó cada uno, sin esperar turno
[[ $1 == --resumen ]] && exec python3 "${0:A:h}/turno.py" "$@"
zmodload zsh/datetime
export TURNO_DESDE=$EPOCHREALTIME
exec /usr/bin/lockf -k "${TMPDIR:-/tmp}/deep-work-turno.lock" nice -n 10 python3 "${0:A:h}/turno.py" 1500 "$@"
