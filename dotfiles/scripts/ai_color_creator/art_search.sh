#!/bin/sh
mode=$1
variant=$2
colors=$3
spec=$(cat "$(dirname "$(readlink -f "$0")")/animation.txt")
wall=$(readlink -f "${4#file://}")
order=$5
shift 5
root=/tmp/theme-wizard/$mode
dir=$root/$(date +%s)
ua="Mozilla/5.0 (X11; Linux x86_64)"
key=$(jq -r '.apiKey // empty' ~/.config/wallhaven/api.json 2>/dev/null)
mkdir -p "$dir"
[ -f "$wall" ] && magick "$wall[0]" -resize 256x256 "$dir/wall.png"
take() { if [ "$order" = random ]; then shuf | head -n "$1"; else head -n "$1"; fi; }
i=0
for q in "$@"; do
  i=$((i + 1))
  enc=$(printf %s "$q" | jq -sRr @uri)
  tag=$(printf %s "$q" | tr 'A-Z ' 'a-z_' | jq -sRr @uri)
  if [ "$mode" = sticker ]; then
    curl -s --max-time 8 -A "$ua" "https://safebooru.org/index.php?page=dapi&s=post&q=index&json=1&limit=24&tags=$enc+transparent_background+rating:general$([ "$order" = random ] && echo +sort:random)" \
      | jq -r '[.[]? | select(.file_url | test("\\.(png|gif)$"))][:6][] | [.preview_url, .file_url, "https://safebooru.org/index.php?page=post&s=view&id=\(.id)", .hash] | @tsv' > "$dir/$i-s.tsv" 2>/dev/null &
    curl -s --max-time 8 -A "$ua" "https://danbooru.donmai.us/posts.json?limit=40&tags=$tag+transparent_background" \
      | jq -r '.[]? | select(.rating == "g" and (.file_url // "" | test("\\.(png|gif)$"))) | [.preview_file_url, .file_url, "https://danbooru.donmai.us/posts/\(.id)", .md5] | @tsv' | take 6 > "$dir/$i-b.tsv" 2>/dev/null &
    continue
  fi
  curl -s --max-time 8 "https://wallhaven.cc/api/v1/search?q=$enc&purity=100&ratios=portrait&sorting=$order${key:+&apikey=$key}" \
    | jq -r '.data[:6][]? | [.thumbs.original, .path, .url] | @tsv' > "$dir/$i-w.tsv" &
  curl -s --max-time 8 -A "$ua" "https://yande.re/post.json?limit=40&tags=$tag+rating:s" \
    | jq -r '.[]? | select(.height > .width) | [.preview_url, .sample_url, "https://yande.re/post/show/\(.id)", .md5] | @tsv' | take 6 > "$dir/$i-y.tsv" 2>/dev/null &
  [ "$order" = random ] || {
    vqd=$(curl -s --max-time 5 -A "$ua" "https://duckduckgo.com/?q=$enc&iax=images&ia=images" | grep -oE "vqd=[\"']?[0-9-]+" | head -1 | grep -oE '[0-9-]+$')
    [ -n "$vqd" ] && curl -s --max-time 5 -A "$ua" -H "Referer: https://duckduckgo.com/" "https://duckduckgo.com/i.js?l=us-en&o=json&p=1&f=,,,,layout:Tall,&q=$enc&vqd=$vqd" \
      | jq -r '.results[:4][]? | [.thumbnail, .image, .url] | @tsv'
  } > "$dir/$i-d.tsv" 2>/dev/null &
done
wait
awk -F'\t' '{k = $4 != "" ? $4 : $2; n = split(FILENAME, f, "/")} !seen[k]++ {print f[n] + 0 "\t" FNR "\t" $1 "\t" $2 "\t" $3}' "$dir"/*.tsv | sort -s -n -k1,1 -k2,2 | cut -f3- | head -20 | nl -nrz -w2 | {
  while IFS="$(printf '\t')" read -r id thumb full source; do
    {
      curl -sL --max-time 8 -A "$ua" "$thumb" -o "$dir/$id.jpg" && magick identify "$dir/$id.jpg[0]" >/dev/null 2>&1 \
        && jq -cn --arg id "$id" --arg thumb "$dir/$id.jpg" --arg full "$full" --arg source "$source" '{id: ($id|tonumber), $thumb, $full, $source}' > "$dir/$id.json" \
        || rm -f "$dir/$id.jpg"
    } &
  done
  wait
}
for f in "$dir"/[0-9]*.json; do
  [ -f "$dir/wall.png" ] && magick compare -metric phash "${f%.json}.jpg[0]" "$dir/wall.png" null: 2>&1 | awk '{exit !($1 < 5)}' && continue
  jq -c --argjson b "$(magick "${f%.json}.jpg[0]" -colorspace Gray -format '%[fx:mean]' info:)" '. + {brightness: $b}' "$f"
done > "$dir/all.jsonl"
if [ "$mode" = sticker ]; then
  cp "$dir/all.jsonl" "$dir/candidates.jsonl"
  ask="Pick up to 4 that would read well as a tiny (20 px) workspace icon on a $variant bar: one character, chibi or just the head, clean simple shape. For each give the point to centre a square crop on (their face) as fractions of that image (cx, cy), a zoom from 1 (full height) to 3 that keeps their whole head inside the square, and $spec"
else
  jq -c --arg v "$variant" 'select(if $v == "light" then .brightness > 0.45 else .brightness < 0.55 end)' "$dir/all.jsonl" > "$dir/candidates.jsonl"
  [ "$(wc -l < "$dir/candidates.jsonl")" -ge 4 ] || cp "$dir/all.jsonl" "$dir/candidates.jsonl"
  ask="The desktop theme is $variant with colours $colors, so prefer art whose brightness and colours fit it. Pick up to 4 that would look best as tall narrow splash art (about 1:3.7 portrait) beside a desktop: clean artwork of the subject, no text, watermarks, collages, screenshots or unrelated photos. For each give the point to centre the crop on (for a character, their face) as fractions of that image (cx, cy) and a zoom from 1 (full height) to 3."
fi
magick montage -font "$(fc-match -f '%{file}' sans)" -label '%t' -pointsize 28 $(jq -r .thumb "$dir/candidates.jsonl") -tile 5x -geometry 220x330+6+6 "$dir/sheet.jpg"
picks=$(cd "$dir" && MAX_THINKING_TOKENS=0 TERM=dumb timeout 120 claude -p --model sonnet --tools Read --strict-mcp-config --add-dir "$dir" --output-format json \
  --system-prompt "You pick artwork from numbered contact sheets and answer with JSON only." \
  "Read $dir/sheet.jpg. Each image has its number under it; they were found for: $*. $ask Return ONLY a JSON array, best first: [{\"id\": 1, \"cx\": 0.5, \"cy\": 0.4, \"zoom\": 1.2}]" </dev/null \
  | jq -r .result | awk '/^```/{f++; next} f==1 || !f' | tr -d '\n' | grep -o '\[.*\]' | jq -c --slurpfile c "$dir/candidates.jsonl" 'map(. as $p | ($c[] | select(.id == $p.id)) + $p)')
[ "${picks:-[]}" = "[]" ] || find "$root" -mindepth 1 -maxdepth 1 ! -path "$dir" -exec rm -rf {} +
[ "$mode" = sticker ] || { echo "$picks"; exit; }
echo "$picks" | jq -c '.[]' | {
  while read -r p; do
    out="$dir/pick-$(echo "$p" | jq -r .id).png"
    "$(dirname "$0")/cut_art.sh" "$(echo "$p" | jq -r .full)" "$(echo "$p" | jq -r .cx)" "$(echo "$p" | jq -r .cy)" "$(echo "$p" | jq -r .zoom)" "$out" 1 96x96 &
  done
  wait
}
echo "$picks" | jq -c '.[]' | while read -r p; do
  f="$dir/pick-$(echo "$p" | jq -r .id).png"
  [ -s "$f" ] && [ "$(magick "$f" -format '%[opaque]' info:)" = False ] && echo "$p" | jq -c --arg f "$f" '. + {file: $f}'
done | jq -sc .
