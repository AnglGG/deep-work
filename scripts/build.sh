#!/bin/zsh
# Compila y firma `build/Deep Work.app`; solo recompila lo que cambió. No la abre ni la instala.
exec python3 "${0:A:h}/native_app_build.py" "${0:A:h:h}/build/Deep Work.app"
