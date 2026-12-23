#!/bin/zsh
# Los recorridos del iPhone, en el simulador y por turnos. Si ya pasaron con este mismo contenido, en este checkout o en otro, lo dice y no
# coge turno. Uso: zsh ios/recorridos.sh [--otra-vez]
exec python3 "${0:A:h}/../scripts/recorridos.py" "$@"
