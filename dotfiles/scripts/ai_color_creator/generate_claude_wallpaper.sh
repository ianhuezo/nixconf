#!/bin/sh
img=$(readlink -f "${1#file://}")
prompt=$(cat "$(dirname "$0")/prompt.md")
cd "$(dirname "$img")" && TERM=dumb exec timeout 180 claude -p --tools Read --strict-mcp-config --add-dir "$(dirname "$img")" --output-format json \
  --system-prompt "You design desktop colour themes from wallpapers and answer with JSON only." "Read $img $prompt" </dev/null
