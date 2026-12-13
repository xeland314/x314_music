# x314 music

Reproductor Android para música local. Cada subcarpeta de la carpeta elegida es una playlist.

## Pasar la música al teléfono

    tool/extraer_audio.sh [ORIGEN] [DESTINO]

Copia el audio de los videos (MP4, WebM, MKV) sin recomprimir, de `~/Personal/Musica` a
`~/Música/x314_music`. Después copia esa carpeta al teléfono (por ejemplo, a `Music/`).

También se puede hacer desde el teléfono, sin la PC: menú → **Importar videos**.
Admite MP4 con audio AAC y WebM con Opus (este último, desde Android 10).

## Letras

Reproductor → **Letra**. Se buscan en [LRCLIB](https://lrclib.net/docs) (comunitaria, sin clave) o se
pegan a mano, en texto simple o LRC. La traducción siempre se pega: LRCLIB no las ofrece. Si tiene
las mismas líneas que la original, se ve debajo de cada una.

Se guardan en el teléfono. Solo se usa internet al buscar, y a LRCLIB solo se envía el texto buscado.

## Copia de seguridad

Menú → **Guardar copia de seguridad**: favoritos, nombres editados, letras y traducciones en un
archivo JSON. **Restaurar copia** lo suma a lo que haya, también en otro teléfono con las mismas
carpetas. La música no va en la copia.

## Compilar e instalar

    flutter build apk --release --split-per-abi
    adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

## Pruebas

    flutter test                                  # sin teléfono
    flutter test integration_test -d <dispositivo> # con audio real

La prueba de integración borra los datos de la app en ese dispositivo
(carpeta elegida, favoritos y nombres editados): usa un emulador.
