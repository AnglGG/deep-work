#!/bin/zsh
# Un trabajo pesado (compilar, pruebas, simulador) a la vez en este Mac de 16 GB, entre todos los checkouts.
# Uso: zsh scripts/turno.sh <orden> [argumentos…]
exec /usr/bin/lockf -k "${TMPDIR:-/tmp}/deep-work-turno.lock" nice -n 10 "$@"
