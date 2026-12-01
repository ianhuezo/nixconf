#!/bin/sh
img=$(readlink -f "${1#file://}")
prompt=$(cat "$(dirname "$0")/prompt.md")
TERM=dumb exec timeout 180 claude -p --add-dir "$(dirname "$img")" --allowedTools "Read(/$img)" \
  --output-format json "Read $img $prompt" </dev/null
