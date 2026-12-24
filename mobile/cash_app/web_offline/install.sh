#!/bin/sh
# Usage: web_offline/install.sh build/web
# Flutter registers flutter_service_worker.js again when the page already has a service worker, so this one must
# keep that name. With any other, Flutter's own file would remove it.
set -eu
cp "$(dirname "$0")/service_worker.js" "$1/flutter_service_worker.js"
sed -i "s|</body>|<script>navigator.serviceWorker?.register('flutter_service_worker.js').catch(() => {});</script></body>|" "$1/index.html"
grep -q "serviceWorker?.register" "$1/index.html"
