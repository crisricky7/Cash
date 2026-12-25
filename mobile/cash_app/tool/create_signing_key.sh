#!/bin/sh
# Creates the key that signs the Android app, in a new folder that must stay out of the repository.
# Usage: tool/create_signing_key.sh FOLDER
set -eu
folder=${1:?Usage: $0 FOLDER}
umask 077
mkdir "$folder"
cd "$folder"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  cd - >/dev/null
  rmdir "$folder"
  echo "Choose a folder outside the repository." >&2
  exit 1
fi
KEY_PASSWORD=$(openssl rand -hex 24)
export KEY_PASSWORD
printf %s "$KEY_PASSWORD" > password.txt
# In a file, because Git Bash on Windows reads -subj "/CN=Casmy" as a path.
printf '[req]\nprompt = no\ndistinguished_name = name\n[name]\nCN = Casmy\n' > name.cnf
openssl req -x509 -newkey rsa:4096 -sha256 -days 18250 -config name.cnf \
  -keyout key.pem -out cert.pem -passout env:KEY_PASSWORD
openssl pkcs12 -export -name casmy -inkey key.pem -in cert.pem -passin env:KEY_PASSWORD \
  -out casmy.p12 -passout env:KEY_PASSWORD
rm key.pem cert.pem name.cnf
openssl base64 -A -in casmy.p12 -out keystore-base64.txt
echo "Created casmy.p12, keystore-base64.txt and password.txt in $folder. Keep a copy: without them, no new version installs over the old one."
