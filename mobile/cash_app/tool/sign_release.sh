#!/bin/sh
# Signs the APKs of a draft release on this computer and publishes them. The key never leaves it: GitHub receives
# only what the signature changed in each file, and the "Build APK" workflow adds it.
# It needs apksigner, gh and zstd.
# Usage: tool/sign_release.sh KEY_FOLDER TAG [BRANCH]
set -eu
key=$(cd "$1" && pwd)
tag=$2
branch=${3:-main}
repository=crisricky7/cash
tools=$(cd "$(dirname "$0")" && pwd)
# The folder has the names of tool/create_signing_key.sh, or the ones of GitHub's secrets.
password=$(ls "$key/password.txt" "$key/ANDROID_KEYSTORE_PASSWORD.txt" 2> /dev/null | head -1)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

for name in casmy casmy-ninos; do
  id=$(gh api "repos/$repository/releases" --jq ".[] | select(.tag_name == \"$tag\" and .draft) | .assets[] | select(.name == \"$name-sin-firmar.apk\") | .id")
  gh api -H "Accept: application/octet-stream" "repos/$repository/releases/assets/$id" > "$name-sin-firmar.apk"
  # The oldest Android that the app supports does not use the v1 signature.
  apksigner sign --ks "$key/casmy.p12" --ks-type PKCS12 --ks-key-alias casmy --ks-pass "file:$password" \
    --v1-signing-enabled false --v4-signing-enabled false --out "$name.apk" "$name-sin-firmar.apk"
  zstd -q -19 --ultra --long=27 --patch-from="$name-sin-firmar.apk" "$name.apk" -o "$name.patch"
done
"$tools/check_signature.sh" casmy.apk casmy-ninos.apk
sha256sum casmy.apk casmy-ninos.apk
gh api -X POST "repos/$repository/actions/workflows/build-apk.yml/dispatches" -f ref="$branch" \
  -f "inputs[draft]=$tag" -f "inputs[signatures]=$(tar cz casmy.patch casmy-ninos.patch | base64 -w0)"
echo "GitHub is publishing $tag."
