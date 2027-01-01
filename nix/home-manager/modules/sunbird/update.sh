file=${1:-/etc/nixos/nix/home-manager/modules/sunbird/package.nix}
if ! manifest=$(curl -fsS --retry 5 --retry-all-errors "https://discord.com/api/updates/distributions/phoenix/manifests/latest?channel=stable&platform=linux&arch=x64"); then
  echo "Discord's update server is unreachable" >&2
  exit 75
fi
version=$(jq -er '.full.host_version | join(".")' <<< "$manifest")
sha256=$(jq -er .full.package_sha256 <<< "$manifest")
url=$(jq -er .full.url <<< "$manifest")

if [[ $version == "$old_version" ]]; then
  echo "Already on the latest Discord, $version"
  exit 0
fi
if ! grep -qF "\"$old_version\"" "$file" || ! grep -qF "\"$old_sha256\"" "$file"; then
  echo "$file does not pin Discord $old_version" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Checking Discord $old_version -> $version"
distro=$(nix store prefetch-file --json --name "discord-phoenix-$version.distro" \
  --expected-hash "sha256:$sha256" "$url" | jq -er .storePath)
brotli -dc "$distro" | tar -xO files/bin/discord-phoenix > "$tmp/new"

found() {
  { sigscan "$1" check || true; } | sed -n 's/^ok    \(.\{1,20\}\).*/\1/p' | sort
}
found "$old" > "$tmp/old.ok" &
baseline=$!
found "$tmp/new" > "$tmp/new.ok"
wait "$baseline"

if [[ ! -s $tmp/old.ok ]]; then
  echo "The check found nothing in the current build; not updating" >&2
  exit 1
fi
lost=$(comm -23 "$tmp/old.ok" "$tmp/new.ok")
if [[ -n $lost ]]; then
  printf 'Not updating: Discord %s breaks these Sunbird hooks:\n%s\n' "$version" "$lost" >&2
  exit 1
fi

sed -i "s/\"$old_version\"/\"$version\"/; s/\"$old_sha256\"/\"$sha256\"/" "$file"
echo "All $(wc -l < "$tmp/old.ok") hooks still match. Pinned Discord $version; rebuild to install it."
