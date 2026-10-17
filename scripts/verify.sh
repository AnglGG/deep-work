#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
# The manifest keeps dependent scripts and their report assertions together.
exec python3 "$project_dir/verification/runner.py" "$@"
