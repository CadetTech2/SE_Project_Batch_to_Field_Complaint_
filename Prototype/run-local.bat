@echo off
cd /d "%~dp0"
if not exist ".dart_tool\package_config.json" (
  python setup_flutter.py
  if errorlevel 1 goto failed
)
start "VAN-VGreen backend" cmd /k python backend\server.py
timeout /t 3 /nobreak >nul
flutter run -d chrome --web-port 8090 --dart-define=API_URL=http://127.0.0.1:8088
pause
exit /b
:failed
echo Setup failed. Check Python and Flutter SDK installation and run setup_flutter.py again.
pause
exit /b 1
