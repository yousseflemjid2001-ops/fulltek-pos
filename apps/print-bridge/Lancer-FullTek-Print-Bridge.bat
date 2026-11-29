@echo off
title Full-Tek Resto Print Bridge (127.0.0.1:19100)
echo ============================================================
echo   FULL-TEK RESTO — PRINT BRIDGE NATIF WINDOWS (SANS NODE.JS)
echo ============================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fulltek-print-bridge.ps1"
pause
