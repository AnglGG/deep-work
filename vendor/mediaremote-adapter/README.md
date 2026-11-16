# mediaremote-adapter (vendored)

Copia mínima de https://github.com/ungive/mediaremote-adapter (BSD-3-Clause, ver LICENSE),
commit 14eed9389241d06e29f7326c19e9ebc6ec8a5f36. Solo las fuentes del framework y el script Perl;
sin tests ni CMake. `scripts/native_app_build.py` compila `MediaRemoteAdapter.framework` con clang
dentro de `Contents/Resources/MediaRemoteAdapter/` y copia `bin/mediaremote-adapter.pl` al lado.
Deep Work lo usa solo para leer «lo que suena» y enviar play/pausa/anterior/siguiente (Composition/Desktop/NowPlayingAdapter.swift).
