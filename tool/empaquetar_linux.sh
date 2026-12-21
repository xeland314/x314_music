#!/usr/bin/env bash
# Compila la app y crea build/x314-music_VERSION_ARQ.deb.
# Uso: tool/empaquetar_linux.sh
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build linux --release

id=com.xeland314.x314_music
version="$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)"
arch="$(dpkg --print-architecture)"
case "$arch" in amd64) flutter_arch=x64 ;; *) flutter_arch="$arch" ;; esac
bundle="build/linux/$flutter_arch/release/bundle"

root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
chmod 755 "$root"
install -d "$root/DEBIAN" "$root/opt" "$root/usr/bin"
cp -r "$bundle" "$root/opt/x314_music"
ln -s /opt/x314_music/x314_music "$root/usr/bin/x314-music"
chmod -R u=rwX,go=rX "$root/opt"
install -Dm644 "linux/packaging/$id.desktop" "$root/usr/share/applications/$id.desktop"
install -Dm644 "linux/packaging/$id.svg" "$root/usr/share/icons/hicolor/scalable/apps/$id.svg"
install -Dm644 LICENSE "$root/usr/share/doc/x314-music/copyright"

# La glibc mínima depende del sistema donde se compila.
glibc="$(find "$root/opt" -type f \( -name '*.so*' -o -name x314_music \) \
  -exec objdump -T {} + 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -V | tail -1)"

cat > "$root/DEBIAN/control" <<CONTROL
Package: x314-music
Version: $version
Architecture: $arch
Maintainer: xeland314 <xeland314@users.noreply.github.com>
Installed-Size: $(du -sk "$root/opt" | cut -f1)
Depends: libc6 (>= $glibc), libstdc++6, libgtk-3-0t64 | libgtk-3-0, libmpv2 | libmpv1
Recommends: ffmpeg
Section: sound
Priority: optional
Homepage: https://github.com/xeland314/x314_music
Description: Reproductor de música local con playlists por carpetas
 Cada subcarpeta de la carpeta elegida es una playlist. Con favoritos,
 letras sincronizadas y controles multimedia del sistema.
CONTROL

out="build/x314-music_${version}_$arch.deb"
dpkg-deb --root-owner-group --build "$root" "$out"
echo "Instalar con: sudo apt install ./$out"
