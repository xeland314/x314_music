# x314 music

Reproductor para música local, en Android, Linux y Windows. Cada subcarpeta de la carpeta elegida es una playlist.

## Carpetas y álbumes

    Rock/…                      playlist
    Twice/Between 1&2/…         álbum, dentro de Twice
    Twice/The Feels.m4a         suelta: sencillo o sin clasificar

Una carpeta con subcarpetas muestra sus álbumes y debajo las sueltas, y se puede reproducir entera.

Al mover una canción de carpeta conserva su favorito, nombre editado y letra: se reconoce por el
nombre del archivo, que no debe cambiar ni repetirse. Muévela en vez de copiarla y borrar la
original después.

## Pasar la música al teléfono

    tool/extraer_audio.sh [ORIGEN] [DESTINO]

Copia el audio de los videos (MP4, WebM, MKV) sin recomprimir, de `~/Personal/Musica` a
`~/Música/x314_music`. Después copia esa carpeta al teléfono (por ejemplo, a `Music/`).

También se puede hacer desde el teléfono, sin la PC: menú → **Importar videos**.
Admite MP4 con audio AAC y WebM con Opus (este último, desde Android 10).
En Linux y Windows usa [FFmpeg](https://ffmpeg.org), que debe estar instalado.

## Lista en curso

Reproductor → **Sigue: …** muestra lo que suena, en su orden. Toca una canción para saltar a ella,
arrástrala por el asa para cambiarla de puesto o deslízala para quitarla. Ni los archivos ni la
playlist cambian.

## Letras

Reproductor → **Letra**. Se buscan en [LRCLIB](https://lrclib.net/docs) (comunitaria, sin clave) o se
pegan a mano, en texto simple o LRC. La traducción siempre se pega: LRCLIB no las ofrece. Si tiene
las mismas líneas que la original, se ve debajo de cada una.

Se guardan en el dispositivo. Solo se usa internet al buscar, y a LRCLIB solo se envía el texto buscado.

## Copia de seguridad

Menú → **Guardar copia de seguridad**: favoritos, nombres editados, letras y traducciones en un
archivo JSON. **Restaurar copia** lo suma a lo que haya, también en otro teléfono o PC con las mismas
carpetas. La música no va en la copia.

## Tema

Menú → **Tema**: claro, oscuro (el de siempre) o el del sistema. El widget es siempre oscuro.

## Escritorio

La misma app: elige la carpeta y cada subcarpeta es una playlist. Se maneja también con las teclas
multimedia y los controles del sistema, y con el teclado: **espacio** (pausa), **Ctrl + ←/→**
(anterior y siguiente) y **Esc** (volver). Cerrar la ventana detiene la música.

**Linux** (Debian, Ubuntu y derivadas). Necesita `libmpv2`, que `apt` instala solo:

    tool/empaquetar_linux.sh
    sudo apt install ./build/x314-music_*.deb

**Windows** (10 o superior, 64 bits). Se compila en Windows con Visual Studio (C++), o en GitHub:
Actions → **Escritorio** → *Run workflow*. Salen un instalador, que no pide administrador, y un ZIP
portable: extráelo y abre `x314_music.exe`. Desinstalar conserva favoritos, letras y ajustes.

    flutter build windows --release
    tool/empaquetar_windows.sh    # en Git Bash, con NSIS

## Compilar e instalar en Android

    flutter build apk --release --split-per-abi
    adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

## Pruebas

    flutter test                                  # sin teléfono
    flutter test integration_test -d <dispositivo> # con audio real; -d linux necesita libmpv2

La prueba de integración borra los datos de la app en ese dispositivo
(carpeta elegida, favoritos y nombres editados): usa un emulador. En Linux, apunta
`XDG_DATA_HOME` a una carpeta temporal.
