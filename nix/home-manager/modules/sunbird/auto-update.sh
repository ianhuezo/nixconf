repo=/etc/nixos
package="$repo#nixosConfigurations.joyboy.config.home-manager.users.ianh.modules.sunbird.package"
file=$repo/nix/home-manager/modules/sunbird/package.nix

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$file" "$tmp/package.nix"

fail() {
  tail -n 20 "$tmp/log" >&2
  notify-send -a Sunbird -u critical "$1" "$(grep -v -e '^warning:' -e '^Error: ' "$tmp/log" | tail -n 8)" || true
  exit 1
}

status=0
nix run --quiet "$package.update" -- "$file" > "$tmp/log" 2>&1 || status=$?
if [[ $status == 75 ]]; then
  tail -n 1 "$tmp/log"
  exit 0
elif [[ $status != 0 ]]; then
  fail "Sunbird update held back"
fi
if cmp -s "$file" "$tmp/package.nix"; then
  tail -n 1 "$tmp/log"
  exit 0
fi

if ! nix build --no-link --profile "$profile" "$package" > "$tmp/log" 2>&1; then
  cp "$tmp/package.nix" "$file"
  fail "Sunbird update failed to build"
fi
nix-env -p "$profile" --delete-generations +2
sunbird-prewarm "$profile"
notify-send -a Sunbird "Sunbird updated" "Reopen Sunbird to use the new version." || true
