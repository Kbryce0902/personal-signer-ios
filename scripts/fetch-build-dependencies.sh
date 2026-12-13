#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dependencies_dir="$repo_dir/.build-dependencies"
muxer_dir="$dependencies_dir/minimuxer"
muxer_commit=12be70dc2627307a16bfd2dc7a009080d5bec909
muxer_patch="$repo_dir/scripts/minimuxer-app-lookup.patch"
anisette_dir="$dependencies_dir/AnisetteKit"
anisette_commit=db8b41022697b6c19be8a5f01a1ce834145a2a26
anisette_patch="$repo_dir/scripts/anisette-cleanup.patch"

fetch_checkout() {
  local destination="$1" url="$2" revision="$3" patch="${4:-}"
  if [[ -e "$destination" ]]; then
    return
  fi
  (
    incoming="$(mktemp -d "$dependencies_dir/incoming.XXXXXX")"
    trap 'rm -rf -- "$incoming"' EXIT
    git -C "$incoming" init --quiet
    git -C "$incoming" fetch --quiet --depth 1 "$url" "$revision"
    git -C "$incoming" checkout --quiet --detach FETCH_HEAD
    if [[ -n "$patch" ]]; then
      git -C "$incoming" apply "$patch"
    fi
    mv -- "$incoming" "$destination"
  )
}

mkdir -p "$dependencies_dir"
# minimuxer references Common and DeviceGateway as relative Swift packages.
fetch_checkout "$muxer_dir" https://github.com/SideStore/minimuxer.git "$muxer_commit" "$muxer_patch"
if [[ "$(git -C "$muxer_dir" rev-parse HEAD)" != "$muxer_commit" ]] ||
   [[ -n "$(git -C "$muxer_dir" ls-files --others --exclude-standard)" ]] ||
   ! git -C "$muxer_dir" -c core.abbrev=7 diff --no-color --no-ext-diff HEAD | cmp -s "$muxer_patch" -; then
  printf '%s\n' 'The local minimuxer source differs from the pinned checkout with the app lookup patch.' >&2
  exit 1
fi

fetch_checkout "$anisette_dir" https://github.com/mahee96/AnisetteKit.git "$anisette_commit" "$anisette_patch"
if [[ "$(git -C "$anisette_dir" rev-parse HEAD)" != "$anisette_commit" ]] ||
   [[ -n "$(git -C "$anisette_dir" ls-files --others --exclude-standard)" ]] ||
   ! git -C "$anisette_dir" -c core.abbrev=7 diff --no-color --no-ext-diff HEAD | cmp -s "$anisette_patch" -; then
  printf '%s\n' 'The local AnisetteKit source differs from the pinned checkout with the cleanup patch.' >&2
  exit 1
fi

apple_auth_version=0.1.3
apple_auth_checksum=183c9bb77a97f98d2c1369be0ade5a5238170b8598536c050dc52213550b98fd
apple_auth_dir="$dependencies_dir/AppleAuth"
apple_auth_archive="$dependencies_dir/AppleAuth-$apple_auth_version.zip"

if [[ ! -d "$apple_auth_dir" ]]; then
  (
    incoming="$(mktemp -d "$dependencies_dir/apple-auth.XXXXXX")"
    trap 'rm -rf -- "$incoming"' EXIT
    curl --fail --silent --show-error --location --max-time 120 \
      "https://github.com/apple-auth/apple-auth/releases/download/v$apple_auth_version/AppleAuth.zip" \
      --output "$incoming/AppleAuth.zip"
    printf '%s  %s\n' "$apple_auth_checksum" "$incoming/AppleAuth.zip" | shasum -a 256 -c -
    unzip -q "$incoming/AppleAuth.zip" -d "$incoming"
    test -f "$incoming/AppleAuth/Package.swift"
    python3 "$repo_dir/scripts/prepare-apple-auth-framework.py" \
      "$incoming/AppleAuth/Artifacts/apple_auth.xcframework"
    mv -- "$incoming/AppleAuth.zip" "$apple_auth_archive"
    mv -- "$incoming/AppleAuth" "$apple_auth_dir"
  )
fi

printf '%s  %s\n' "$apple_auth_checksum" "$apple_auth_archive" | shasum -a 256 -c -
if [[ ! -d "$apple_auth_dir/Artifacts/apple_auth.xcframework/ios-arm64/apple_auth.framework" ]]; then
  python3 "$repo_dir/scripts/prepare-apple-auth-framework.py" "$apple_auth_dir/Artifacts/apple_auth.xcframework"
fi

zip_dir="$dependencies_dir/ZIPFoundation"
zip_commit=e7048f0569f0ba37df26f8357f560b9d25e9a284
fetch_checkout "$zip_dir" https://github.com/weichsel/ZIPFoundation.git "$zip_commit"
if [[ "$(git -C "$zip_dir" rev-parse HEAD)" != "$zip_commit" ]] ||
   [[ -n "$(git -C "$zip_dir" status --porcelain)" ]]; then
  echo "Unexpected ZIPFoundation checkout. Use a clean pinned dependency." >&2
  exit 1
fi
