#!/bin/zsh
# Las transiciones del iPhone, grabadas y miradas fotograma a fotograma; por turnos. Si ya salieron bien con este mismo contenido, lo dice y no
# coge turno. Uso: zsh ios/peliculas.sh [--otra-vez]
exec python3 "${0:A:h}/../scripts/peliculas.py" "$@"
