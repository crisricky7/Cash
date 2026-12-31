#!/bin/sh
# Fails if an APK is not signed with the key in android_signing/certificate.sha256.
# With another one, Android would refuse to install it over the version that people already have.
# Usage: tool/check_signature.sh APK...
set -eu
expected=$(cat "$(dirname "$0")/../android_signing/certificate.sha256")
apksigner=$(command -v apksigner || ls "$ANDROID_HOME"/build-tools/*/apksigner | sort -V | tail -1)
for apk in "$@"; do
  found=$("$apksigner" verify --print-certs "$apk" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
  if [ "$found" != "$expected" ]; then
    echo "$apk is signed with another key: ${found:-none}"
    exit 1
  fi
  echo "$apk: right signature"
done
