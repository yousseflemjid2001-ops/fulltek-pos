@echo off
title Full-Tek Resto — Print Bridge & Relais LAN (Port 19100)
echo ============================================================
echo   FULL-TEK RESTO — PRINT BRIDGE & RELAIS LAN MULTI-CAISSES
echo ============================================================
echo.
where node >nul 2>nul
if %ERRORLEVEL% EQU 0 (
  echo [OK] Mode Node.js detecte : Relais LAN Wi-Fi + Impression ESC/POS actifs sur le port 19100.
  echo.
  node "%~dp0server.js"
) else (
  echo [INFO] Node.js non detecte : demarrage en mode Windows PowerShell natif...
  echo.
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fulltek-print-bridge.ps1"
)
pause
