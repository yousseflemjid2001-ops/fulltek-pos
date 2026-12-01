@echo off
chcp 65001 >nul
title Full-Tek Resto - Installation Demarrage Automatique Caisse
echo ============================================================
echo   FULL-TEK RESTO - DEMARRAGE AUTO CAISSE PLEIN ECRAN
echo ============================================================
echo.
set "APP_URL=https://app.full-tek.com/"
set "PROFILE_DIR=%LOCALAPPDATA%\FullTek-POS-Kiosk"
set "BROWSER="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" set "BROWSER=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if "%BROWSER%"=="" if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" set "BROWSER=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if "%BROWSER%"=="" if exist "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" set "BROWSER=%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"
if "%BROWSER%"=="" if exist "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" set "BROWSER=%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"
if "%BROWSER%"=="" (
  echo [ERREUR] Ni Google Chrome ni Microsoft Edge n a ete trouve.
  pause
  exit /b 1
)
if not exist "%PROFILE_DIR%" mkdir "%PROFILE_DIR%"

echo [1/3] Creation du lanceur silencieux FullTek-Caisse...
set "LAUNCHER=%PROFILE_DIR%\Lancer-FullTek-Caisse.vbs"
(
  echo Set sh = CreateObject^("WScript.Shell"^)
  echo bridgeVbs = sh.ExpandEnvironmentStrings^("%%LOCALAPPDATA%%\FullTekPrintBridge\start-bridge.vbs"^)
  echo Set fso = CreateObject^("Scripting.FileSystemObject"^)
  echo If fso.FileExists^(bridgeVbs^) Then sh.Run "wscript.exe """ ^& bridgeVbs ^& """", 0, False
  echo WScript.Sleep 1200
  echo sh.Run """%BROWSER%"" --user-data-dir=""%PROFILE_DIR%"" --app=%APP_URL% --start-fullscreen --no-first-run --disable-session-crashed-bubble", 1, False
) > "%LAUNCHER%"

echo [2/3] Ajout au Demarrage Automatique de Windows + Bureau...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ws = New-Object -ComObject WScript.Shell; $startup = [Environment]::GetFolderPath([Environment+SpecialFolder]::Startup); $desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::Desktop); $s1 = $ws.CreateShortcut((Join-Path $startup 'FullTek-Resto-Caisse.lnk')); $s1.TargetPath = 'wscript.exe'; $s1.Arguments = '\"' + $env:LOCALAPPDATA + '\FullTek-POS-Kiosk\Lancer-FullTek-Caisse.vbs\"'; $s1.IconLocation = 'shell32.dll,21'; $s1.Save(); $s2 = $ws.CreateShortcut((Join-Path $desktop 'FullTek Resto Caisse.lnk')); $s2.TargetPath = 'wscript.exe'; $s2.Arguments = '\"' + $env:LOCALAPPDATA + '\FullTek-POS-Kiosk\Lancer-FullTek-Caisse.vbs\"'; $s2.IconLocation = 'shell32.dll,21'; $s2.Save();"

echo [3/3] Creation du script de desinstallation...
(
  echo @echo off
  echo del /f /q "%%APPDATA%%\Microsoft\Windows\Start Menu\Programs\Startup\FullTek-Resto-Caisse.lnk" 2^>nul
  echo del /f /q "%%USERPROFILE%%\Desktop\FullTek Resto Caisse.lnk" 2^>nul
  echo echo Demarrage automatique Full-Tek desactive.
  echo pause
) > "%PROFILE_DIR%\Desinstaller-AutoStart.bat"

echo.
echo [OK] Installation terminee !
echo   - Au prochain allumage du PC, Full-Tek s ouvrira en Plein Ecran automatiquement.
echo   - Connectez-vous UNE SEULE FOIS au compte du restaurant : il restera memorise.
echo.
echo Lancement de la caisse Full-Tek maintenant...
start "" wscript.exe "%LAUNCHER%"
timeout /t 4 >nul
exit /b 0
