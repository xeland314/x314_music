#!/usr/bin/env bash
# Crea el instalador y el ZIP portable de Windows, en build/, a partir de la app
# ya compilada. Vale en Linux o en Git Bash; necesita NSIS (makensis) y 7z o zip.
# Uso: tool/empaquetar_windows.sh [CARPETA_RELEASE]
set -euo pipefail
cd "$(dirname "$0")/.."

origen="$(cd "${1:-build/windows/x64/runner/Release}" && pwd)"
for f in x314_music.exe libmpv-2.dll msvcp140.dll vcruntime140.dll data/app.so; do
  [ -f "$origen/$f" ] || { echo "Falta $f en $origen" >&2; exit 1; }
done
version="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)"
mkdir -p build
nombre="x314-music_${version}_windows-x64"
salida="$PWD/build"

# Git Bash usa rutas /d/…, que NSIS no entiende.
nativa() { if command -v cygpath >/dev/null; then cygpath -w "$1"; else echo "$1"; fi; }
if command -v cygpath >/dev/null; then
  # Sin esto, Git Bash también cambiaría las opciones.
  export MSYS2_ARG_CONV_EXCL='*'
fi
makensis "-V2" "-WX" "-INPUTCHARSET" UTF8 \
  "-DVERSION=$version" "-DORIGEN=$(nativa "$origen")" \
  "-DSALIDA=$(nativa "$salida/${nombre}_instalador.exe")" \
  windows/packaging/instalador.nsi

# Dentro de una carpeta, para que al extraer no se desparrame.
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
cp -r "$origen" "$tmp/x314_music"
zip="$salida/${nombre}_portable.zip"
rm -f "$zip"
if command -v zip >/dev/null; then
  (cd "$tmp" && zip -qr "$zip" x314_music)
else
  (cd "$tmp" && 7z a -bso0 "$(nativa "$zip")" x314_music)
fi
ls -l "$salida/$nombre"*
