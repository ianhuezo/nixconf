# Feed only the requested UI roots to the cross-build matcher. Expanding every
# locator first pulls tens of thousands of unrelated callers and callees into it.
case "${1:-}" in
  -h|--help)
    echo "Usage: sunbird-match [--compare] ['settings section' 'settings page changed' 'settings page select' ...]"
    echo "Check both builds. Rank candidates on a miss, or always with --compare."
    exit 0 ;;
esac
compare=false
if [[ ${1:-} == --compare ]]; then
  compare=true
  shift
fi
if (( $# == 0 )); then
  set -- 'settings section' 'settings page changed' 'settings page select'
fi
only=()
for name in "$@"; do
  case "$name" in
    'settings '*|'gpui builders'|'gpui layouts'|'slider'|'svg builders'|'asset loader'|\
    'scroll handle'|'selectable text'|'element '*|'native modal'|'channel toolbar'|\
    'target context menus'|'message context menu'|'autocomplete'|'pane commands'|\
    'user settings set'|'built-in commands'|'built-in command lists'|'profile roles'|\
    'friend row'|'folder toggle'|'favorite media'|'favorite poster'|'gif picker'|\
    'gif front page'|'gif search'|'mana theme'|'scene draw'|'window frames') only+=(--only "$name") ;;
    *) echo "Unknown UI locator: $name" >&2; exit 2 ;;
  esac
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sigscan "$old" check "${only[@]}" > "$tmp/old" &
baseline=$!
status=0
sigscan "$new" check "${only[@]}" > "$tmp/new" || status=$?
if ! wait "$baseline"; then
  # A missing baseline locator cannot be ranked, but the new build can
  # still be checked. Do not treat a scanner failure as a missing locator.
  grep '^MISS  ' "$tmp/old" >&2 || exit 1
fi
cat "$tmp/new"
# A miss is exactly when a proposal is useful. Never report a guess as a pass.
if [[ $compare == true && $status == 0 ]] || grep -q '^MISS  ' "$tmp/new"; then
  sigscan "$old" match "$new" "$tmp/old" "$tmp/new"
fi
exit "$status"
