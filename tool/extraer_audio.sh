#!/usr/bin/env bash
# Copia la pista de audio (sin recomprimir) de los videos de ORIGEN a DESTINO,
# conservando las subcarpetas. No modifica los originales y omite lo ya hecho.
# Uso: tool/extraer_audio.sh [ORIGEN] [DESTINO]
set -euo pipefail
src="${1:-$HOME/Personal/Musica}"
dst="${2:-$HOME/Música/x314_music}"
ok=0 omitidos=0 fallos=0
while IFS= read -r -d '' f; do
  rel="${f#"$src"/}"
  # El contenedor depende del códec: así nunca hace falta recomprimir.
  codec="$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name -of csv=p=0 "$f" || true)"
  opciones=()
  case "$codec" in
    aac) ext=m4a; opciones=(-movflags +faststart) ;;
    opus) ext=opus ;;
    vorbis) ext=ogg ;;
    mp3) ext=mp3 ;;
    *) echo "Sin audio compatible (${codec:-ninguno}): $rel" >&2; fallos=$((fallos + 1)); continue ;;
  esac
  out="$dst/${rel%.*}.$ext"
  if [[ -s "$out" ]]; then omitidos=$((omitidos + 1)); continue; fi
  mkdir -p "$(dirname "$out")"
  tmp="${out%.*}.parcial.$ext"
  if ffmpeg -nostdin -v error -y -i "$f" -map 0:a:0 -vn -c:a copy "${opciones[@]}" "$tmp"; then
    mv -- "$tmp" "$out"; ok=$((ok + 1))
  else
    rm -f -- "$tmp"; echo "No se pudo extraer: $rel" >&2; fallos=$((fallos + 1))
  fi
done < <(find "$src" -type f \( -iname '*.mp4' -o -iname '*.m4v' -o -iname '*.mov' -o -iname '*.webm' -o -iname '*.mkv' \) -print0)
echo "Extraídos: $ok · ya existían: $omitidos · con error: $fallos"
echo "Destino: $dst"
