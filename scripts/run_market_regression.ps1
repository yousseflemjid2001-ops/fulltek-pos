# Full-Tek Market — Suite de tests de non-regression obligatoire avant push
# Usage : powershell -ExecutionPolicy Bypass -File .\scripts\run_market_regression.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

Write-Host "=== [1/4] Verification syntaxe Backend Cloud API (db.js / server.js) ===" -ForegroundColor Cyan
node --check (Join-Path $root "apps\cloud-api\src\db.js")
if ($LASTEXITCODE -ne 0) { throw "Syntax error in db.js" }
node --check (Join-Path $root "apps\cloud-api\src\server.js")
if ($LASTEXITCODE -ne 0) { throw "Syntax error in server.js" }

Write-Host "=== [2/4] Verification syntaxe Print Bridge PowerShell 5.1 ===" -ForegroundColor Cyan
$tokens = $null
$parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $root "apps\cloud-api\src\print_bridge_agent.ps1"),
    [ref]$tokens,
    [ref]$parseErrors
)
if ($parseErrors -and $parseErrors.Count -gt 0) {
    $parseErrors | ForEach-Object { Write-Error $_.Message }
    throw "Print Bridge PS 5.1 parse errors: $($parseErrors.Count)"
}
Write-Host "PS51_PARSE_ERRORS: 0" -ForegroundColor Green

Write-Host "=== [3/4] Suite de non-regression Backend Cloud API (5 scenarios) ===" -ForegroundColor Cyan
Push-Location (Join-Path $root "apps\cloud-api")
try {
    npm run test:regression
    if ($LASTEXITCODE -ne 0) { throw "Backend regression suite failed!" }
} finally {
    Pop-Location
}

Write-Host "=== [4/4] Suite de non-regression Flutter MarketStore (4 scenarios) ===" -ForegroundColor Cyan
Push-Location (Join-Path $root "apps\fulltek_pos")
try {
    flutter test test/market_regression_suite_test.dart
    if ($LASTEXITCODE -ne 0) { throw "Flutter regression suite failed!" }
} finally {
    Pop-Location
}

Write-Host "=== TOUS LES TESTS DE NON-REGRESSION ONT REUSSI (PRET POUR PUSH) ===" -ForegroundColor Green
