#!/bin/zsh
set -euo pipefail
project_dir="${0:A:h:h}"
if [[ "${DEEPWORK_BUILD_LOCKED:-}" != "1" ]]; then
  if [[ "${1:-}" == "--incremental" ]]; then
    exec python3 "$project_dir/scripts/build_state.py"
  fi
  exec python3 "$project_dir/scripts/build_state.py" --force "$@"
fi
if [[ "${DEEPWORK_LEGACY_REFERENCE:-}" == "1" ]]; then
  exec zsh "$project_dir/scripts/build_legacy_reference.sh" "$@"
fi
exec python3 "$project_dir/scripts/native_app_build.py" "$project_dir/build/Deep Work.app"
