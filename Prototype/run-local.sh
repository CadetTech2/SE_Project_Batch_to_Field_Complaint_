#!/usr/bin/env bash
set -e
cd "$(dirname "$0")"
if [ ! -f .dart_tool/package_config.json ]; then python3 setup_flutter.py; fi
python3 backend/server.py &
api_pid=$!
trap 'kill "$api_pid" 2>/dev/null || true' EXIT
sleep 2
flutter run -d chrome --web-port 8090 --dart-define=API_URL=http://127.0.0.1:8088
