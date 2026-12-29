#!/bin/bash
# Finds each app's original icon, before Omarchy recolours it, and how it fits a
# Mac-style tile. Arguments come in pairs: a key and its icon names, split by |.
# Prints one line each: key, file, tile or glyph, scale, x and y shift, color.

cache="${XDG_CACHE_HOME:-$HOME/.cache}/mac-dock"

find_icon() {
  local name=$1 dir size
  if [[ $name == /* ]]; then
    [[ -f $name ]] && echo "$name"
    return
  fi
  [[ -n $name && $name != */* ]] || return
  for dir in /usr/share/icons/hicolor /var/lib/flatpak/exports/share/icons/hicolor "$HOME/.local/share/flatpak/exports/share/icons/hicolor" "$HOME/.local/share/icons/hicolor"; do
    for size in scalable 512x512 256x256 192x192 128x128 96x96 64x64 48x48; do
      for file in "$dir/$size/apps/$name.svg" "$dir/$size/apps/$name.png"; do
        [[ -f $file ]] && { echo "$file"; return; }
      done
    done
  done
  for file in "/usr/share/pixmaps/$name.svg" "/usr/share/pixmaps/$name.png"; do
    [[ -f $file ]] && { echo "$file"; return; }
  done
}

while (( $# >= 2 )); do
  key=$1 file=""
  IFS='|' read -ra names <<<"$2"
  shift 2
  for name in "${names[@]}"; do
    file=$(find_icon "$name")
    [[ -n $file ]] && break
  done
  kind=glyph scale=0.9 dx=0 dy=0 color='#ffffff'
  if [[ -n $file ]]; then
    square=(-background none "$file[0]" -resize 128x128 -gravity center -extent 128x128)
    read -r w h x y fill < <(magick "${square[@]}" -alpha extract -threshold 50% -trim -format '%w %h %X %Y %[fx:mean]\n' info: 2>/dev/null)
    if [[ -n $fill ]]; then
      # A square icon that fills its box is a tile already; anything else is
      # a shape that stands on one.
      read -r kind scale dx dy px py < <(awk -v w="$w" -v h="$h" -v x="$x" -v y="$y" -v f="$fill" 'BEGIN {
        x += 0; y += 0; big = w > h ? w : h; small = w > h ? h : w
        tile = small / big > 0.97 && f > 0.9
        printf "%s %.4f %.4f %.4f %d %d\n", tile ? "tile" : "glyph", tile ? 128 / small * 1.05 : 0.8 * 128 / big, 0.5 - (x + w / 2) / 128, 0.5 - (y + h / 2) / 128, x + w / 2, y + h * 0.9 }')
      if [[ $kind == tile ]]; then
        color=$(magick "${square[@]}" -depth 8 -format "%[hex:u.p{$px,$py}]" info: 2>/dev/null)
        color="#${color:0:6}"
        # Cut it to the tile's shape once, and keep the result.
        cut="$cache/${file//\//_}.$(stat -Lc %Y "$file").png"
        if [[ ! -s $cut ]]; then
          full=$(awk -v s="$scale" 'BEGIN { printf "%d", 256 * s }')
          mkdir -p "$cache" && magick -background none -density 384 "$file[0]" -resize "${full}x$full" -gravity center \
            -background "$color" -extent 256x256 \
            \( -size 256x256 xc:black -fill white -draw 'roundrectangle 0,0 255,255 57.6,57.6' \) \
            -alpha off -compose CopyOpacity -composite "$cut.$$.png" 2>/dev/null && mv "$cut.$$.png" "$cut"
        fi
        if [[ -s $cut ]]; then
          file=$cut scale=1 dx=0 dy=0
        fi
      fi
    fi
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$key" "$file" "$kind" "$scale" "$dx" "$dy" "$color"
done
