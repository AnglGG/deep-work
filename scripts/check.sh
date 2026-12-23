#!/bin/zsh
# Lo que tu cambio puede romper; --all para todo; --base REF para comparar con otra referencia.
exec python3 "${0:A:h}/verify.py" --affected "$@"
