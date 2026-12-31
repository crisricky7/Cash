#!/bin/sh
# Fails if an APK is not signed with the key in android_signing/certificate.sha256.
# With another one, Android would refuse to install it over the version that people already have.
# Usage: tool/check_signature.sh APK...
set -eu
expected=$(cat "$(dirname "$0")/../android_signing/certificate.sha256")
apksigner=$(command -v apksigner || ls "$ANDROID_HOME"/build-tools/*/apksigner | sort -V | tail -1)
for apk in "$@"; do
  # Each version of apksigner starts these lines in its own way, and some repeat them for each kind of signature.
  found=$("$apksigner" verify --print-certs "$apk" | sed -n 's/.*certificate SHA-256 digest: *//p' | sort -u)
  if [ "$found" != "$expected" ]; then
    echo "$apk is signed with another key: ${found:-none}"
    exit 1
  fi
  echo "$apk: right signature"
done
