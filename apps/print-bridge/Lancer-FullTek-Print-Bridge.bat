@echo off
title Full-Tek Resto Print Bridge (127.0.0.1:19100)
echo ============================================================
echo   FULL-TEK RESTO — PRINT BRIDGE (Impression Directe POS)
echo ============================================================
echo.
where node >nul 2>nul
if %errorlevel% neq 0 (
  echo [ERREUR] Node.js n'est pas installe sur ce PC.
  echo Telechargez Node.js LTS sur https://nodejs.org puis relancez ce fichier.
  pause
  exit /b 1
)
node "%~dp0server.js"
pause
