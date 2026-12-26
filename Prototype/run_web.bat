@echo off
cd /d "%~dp0"
flutter run -d chrome --web-port 8090 --dart-define=API_URL=http://127.0.0.1:8088
pause
