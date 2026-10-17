#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
exec python3 "$project_dir/verification/check.py" "$@"
