#!/bin/sh
dir=/tmp/theme-wizard/splash
ua="Mozilla/5.0 (X11; Linux x86_64)"
key=$(jq -r '.apiKey // empty' ~/.config/wallhaven/api.json 2>/dev/null)
variant=$1
colors=$2
shift 2
rm -rf "$dir" && mkdir -p "$dir"
i=0
for q in "$@"; do
  i=$((i + 1))
  enc=$(printf %s "$q" | jq -sRr @uri)
  curl -s --max-time 8 "https://wallhaven.cc/api/v1/search?q=$enc&purity=100&ratios=portrait&sorting=relevance${key:+&apikey=$key}" \
    | jq -r '.data[:6][]? | [.thumbs.original, .path, .url] | @tsv' > "$dir/$i-w.tsv" &
  {
    vqd=$(curl -s --max-time 5 -A "$ua" "https://duckduckgo.com/?q=$enc&iax=images&ia=images" | grep -oE "vqd=[\"']?[0-9-]+" | head -1 | grep -oE '[0-9-]+$')
    [ -n "$vqd" ] && curl -s --max-time 5 -A "$ua" -H "Referer: https://duckduckgo.com/" "https://duckduckgo.com/i.js?l=us-en&o=json&p=1&f=,,,,layout:Tall,&q=$enc&vqd=$vqd" \
      | jq -r '.results[:4][]? | [.thumbnail, .image, .url] | @tsv'
  } > "$dir/$i-d.tsv" 2>/dev/null &
done
wait
cat "$dir"/*.tsv | awk -F'\t' '!seen[$2]++' | head -20 | nl -nrz -w2 | {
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
  jq -c --argjson b "$(magick "${f%.json}.jpg[0]" -colorspace Gray -format '%[fx:mean]' info:)" '. + {brightness: $b}' "$f"
done > "$dir/all.jsonl"
jq -c --arg v "$variant" 'select(if $v == "light" then .brightness > 0.45 else .brightness < 0.55 end)' "$dir/all.jsonl" > "$dir/candidates.jsonl"
[ "$(wc -l < "$dir/candidates.jsonl")" -ge 4 ] || cp "$dir/all.jsonl" "$dir/candidates.jsonl"
magick montage -font "$(fc-match -f '%{file}' sans)" -label '%t' -pointsize 28 $(jq -r .thumb "$dir/candidates.jsonl") -tile 5x -geometry 220x330+6+6 "$dir/sheet.jpg"
cd "$dir" && MAX_THINKING_TOKENS=0 TERM=dumb timeout 120 claude -p --model sonnet --tools Read --strict-mcp-config --add-dir "$dir" --output-format json \
  --system-prompt "You pick artwork from numbered contact sheets and answer with JSON only." \
  "Read $dir/sheet.jpg. Each image has its number under it; they were found for: $*. The desktop theme is $variant with colours $colors, so prefer art whose brightness and colours fit it. Pick up to 4 that would look best as tall narrow splash art (about 1:3.7 portrait) beside a desktop: clean artwork of the subject, no text, watermarks, collages, screenshots or unrelated photos. For each give the point to centre the crop on (for a character, their face) as fractions of that image (cx, cy) and a zoom from 1 (full height) to 3. Return ONLY a JSON array, best first: [{\"id\": 1, \"cx\": 0.5, \"cy\": 0.4, \"zoom\": 1.2}]" </dev/null \
  | jq -r .result | tr -d '\n' | grep -o '\[.*\]' | jq -c --slurpfile c "$dir/candidates.jsonl" 'map(. as $p | ($c[] | select(.id == $p.id)) + $p)'
