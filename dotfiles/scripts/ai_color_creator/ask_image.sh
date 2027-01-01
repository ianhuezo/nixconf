#!/usr/bin/env bash
# One image in, one JSON value out. Extra options are Claude-specific.
set -eo pipefail
backend=$1
image=$2
system=$3
prompt=$4
shift 4
export TERM=dumb

case $backend in
  claude)
    cd "$(dirname "$image")"
    answer=$(timeout 180 claude -p "$@" --tools Read --strict-mcp-config --add-dir "$PWD" \
      --output-format json --system-prompt "$system" "$([ -n "$RAW" ] || echo "Read $image. ")$prompt" </dev/null | jq -er 'select(.is_error != true) | .result')
    ;;
  omp)
    # Attach pixels, not a filename or a tool request. Keep local wallpapers
    # out of session history and never fall back to a cloud model.
    # GLM shares the endpoint. Fail before attaching the image when the
    # selected model is down, still loading, or serving a different model.
    url=$(yq -er '.providers.dgx-spark-hy.baseUrl' "$HOME/.omp/agent/models.yml")
    if ! curl -fsS --max-time 4 "$url/models" | jq -e 'any(.data[]; .id == "hy4.1-flash")' >/dev/null; then
      echo 'Hy4.1 Flash is not serving on the Spark pair' >&2
      exit 69
    fi
    input=$(mktemp --suffix=.jpg)
    trap 'rm -f "$input"' EXIT
    magick "$image[0]" -auto-orient -resize '1600x1600>' -strip -quality 94 "$input"
    if [ -n "$RAW" ]; then
      answer=$(jq -n --arg system "$system" --arg prompt "$prompt" '{
        model: "hy4.1-flash", max_tokens: 4000, thinking_token_budget: 1500,
        chat_template_kwargs: {reasoning_effort: "high"},
        messages: [{role: "system", content: $system}, {role: "user", content: $prompt}]}' |
        curl -fsS --max-time 240 "$url/chat/completions" -H 'Content-Type: application/json' -d @- | jq -er '.choices[0].message.content')
    else
      answer=$(timeout 180 omp -p --config "$(dirname "$0")/omp.yml" --model dgx-spark-hy/hy4.1-flash --thinking off \
        --offline --no-session --no-title --no-context-files --no-rules --no-skills --no-tools \
        --system-prompt "$system" "@$input" "$prompt" </dev/null)
    fi
    ;;
  *) echo "Unknown theme generator: $backend" >&2; exit 2 ;;
esac

if [ -n "$RAW" ]; then printf '%s\n' "$answer"; exit; fi

# Drop optional prose and Markdown fences, preserving nested arrays/objects.
printf '%s' "$answer" | jq -Rsec 'capture("(?<json>\\{.*\\}|\\[.*\\])"; "m").json | fromjson'
