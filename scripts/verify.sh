#!/bin/zsh
# Los grupos que nombres (sin nombres: todos). Uso: zsh scripts/verify.sh swift-tasks-ui · --list
exec python3 "${0:A:h}/verify.py" "$@"
