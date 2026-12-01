# Full-Tek Resto Print Bridge v2.0 (100% Native Windows PowerShell / .NET — Zero Node.js)
# Listens on http://127.0.0.1:19100/
# Supports: USB (Windows RAW Spooler), Network RJ45/Wi-Fi (TCP 9100), Serial DB9 (COM), Bluetooth

$ErrorActionPreference = 'Continue'
$Port = 19100
if ($env:FULLTEK_PRINT_PORT) {
  $parsedPort = 0
  if ([int]::TryParse($env:FULLTEK_PRINT_PORT, [ref]$parsedPort) -and $parsedPort -gt 0) {
    $Port = $parsedPort
  }
}
$Version = '2.0.0-native-win'

# 1. Compile native Win32 RAW Printer helper once at startup
$rawPrintCode = @"
using System;
using System.Runtime.InteropServices;
public class FtNativeRawPrint {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
  public class DOCINFOA {
    [MarshalAs(UnmanagedType.LPStr)] public string pDocName;
    [MarshalAs(UnmanagedType.LPStr)] public string pOutputFile;
    [MarshalAs(UnmanagedType.LPStr)] public string pDataType;
  }
  [DllImport("winspool.Drv", EntryPoint = "OpenPrinterA", SetLastError = true, CharSet = CharSet.Ansi)]
  public static extern bool OpenPrinter(string szPrinter, out IntPtr hPrinter, IntPtr pd);
  [DllImport("winspool.Drv", EntryPoint = "ClosePrinter", SetLastError = true)]
  public static extern bool ClosePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "StartDocPrinterA", SetLastError = true, CharSet = CharSet.Ansi)]
  public static extern bool StartDocPrinter(IntPtr hPrinter, int level, [In, MarshalAs(UnmanagedType.LPStruct)] DOCINFOA di);
  [DllImport("winspool.Drv", EntryPoint = "EndDocPrinter", SetLastError = true)]
  public static extern bool EndDocPrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "StartPagePrinter", SetLastError = true)]
  public static extern bool StartPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "EndPagePrinter", SetLastError = true)]
  public static extern bool EndPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint = "WritePrinter", SetLastError = true)]
  public static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, int dwCount, out int dwWritten);
  [DllImport("user32.dll")]
  public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")]
  public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

  public static bool MinimizeForegroundWindow() {
    IntPtr hWnd = GetForegroundWindow();
    if (hWnd == IntPtr.Zero) return false;
    return ShowWindow(hWnd, 6); // SW_MINIMIZE
  }

  public static void SendBytes(string printerName, byte[] bytes) {
    IntPtr hPrinter = IntPtr.Zero;
    if (!OpenPrinter(printerName, out hPrinter, IntPtr.Zero)) {
      throw new Exception("Impossible d'ouvrir l'imprimante Windows : " + printerName);
    }
    try {
      DOCINFOA di = new DOCINFOA();
      di.pDocName = "FullTek POS Ticket";
      di.pDataType = "RAW";
      if (!StartDocPrinter(hPrinter, 1, di)) {
        throw new Exception("StartDocPrinter echoue sur : " + printerName);
      }
      try {
        StartPagePrinter(hPrinter);
        IntPtr ptr = Marshal.AllocCoTaskMem(bytes.Length);
        try {
          Marshal.Copy(bytes, 0, ptr, bytes.Length);
          int written = 0;
          if (!WritePrinter(hPrinter, ptr, bytes.Length, out written)) {
            throw new Exception("WritePrinter echoue sur : " + printerName);
          }
        } finally {
          Marshal.FreeCoTaskMem(ptr);
        }
        EndPagePrinter(hPrinter);
      } finally {
        EndDocPrinter(hPrinter);
      }
    } finally {
      ClosePrinter(hPrinter);
    }
  }
}
"@

if (-not ('FtNativeRawPrint' -as [type])) {
  Add-Type -TypeDefinition $rawPrintCode -Language CSharp
}

# 2. ESC/POS Byte Builder (CP858 French accents, Kitchen bold/2x height, Cut, Drawer, Buzzer)
$Cp858Map = @{
  [int][char]'Ç' = 0x80; [int][char]'ü' = 0x81; [int][char]'é' = 0x82; [int][char]'â' = 0x83;
  [int][char]'ä' = 0x84; [int][char]'à' = 0x85; [int][char]'ç' = 0x87; [int][char]'ê' = 0x88;
  [int][char]'ë' = 0x89; [int][char]'è' = 0x8A; [int][char]'ï' = 0x8B; [int][char]'î' = 0x8C;
  [int][char]'ì' = 0x8D; [int][char]'Ä' = 0x8E; [int][char]'É' = 0x90; [int][char]'ô' = 0x93;
  [int][char]'ö' = 0x94; [int][char]'ò' = 0x95; [int][char]'û' = 0x96; [int][char]'ù' = 0x97;
  [int][char]'ÿ' = 0x98; [int][char]'Ö' = 0x99; [int][char]'Ü' = 0x9A; [int][char]'€' = 0xD5;
  [int][char]'°' = 0xF8; [int][char]'À' = 0xB7; [int][char]'Â' = 0xB6; [int][char]'È' = 0xD4;
  [int][char]'Ê' = 0xD2; [int][char]'Ë' = 0xD3; [int][char]'Î' = 0xD7; [int][char]'Ï' = 0xD8;
  [int][char]'Ô' = 0xE2; [int][char]'Ù' = 0xEB; [int][char]'Û' = 0xEA; [int][char]'«' = 0xAE;
  [int][char]'»' = 0xAF; [int][char]'·' = 0xFA; [int][char]'×' = 0x78; [int][char]'—' = 0x2D;
  [int][char]'–' = 0x2D; [int][char]'’' = 0x27; [int][char]'‘' = 0x27; [int][char]'“' = 0x22;
  [int][char]'”' = 0x22; [int][char]'œ' = 0x6F; [int][char]'Œ' = 0x4F;
}

function ConvertTo-Cp858Bytes([string]$Text) {
  $list = New-Object System.Collections.Generic.List[byte]
  if ([string]::IsNullOrEmpty($Text)) { return $list.ToArray() }
  foreach ($ch in $Text.ToCharArray()) {
    $code = [int]$ch
    if ($code -eq 10 -or $code -eq 13 -or ($code -ge 32 -and $code -le 126)) {
      $list.Add([byte]$code)
    } elseif ($Cp858Map.ContainsKey($code)) {
      $list.Add([byte]$Cp858Map[$code])
    } else {
      $norm = $ch.ToString().Normalize([System.Text.NormalizationForm]::FormD)
      foreach ($nc in $norm.ToCharArray()) {
        $ncCode = [int]$nc
        if ($ncCode -ge 32 -and $ncCode -le 126) {
          $list.Add([byte]$ncCode)
        }
      }
    }
  }
  return $list.ToArray()
}

function Build-EscPosBytes {
  param(
    [string]$Text = '',
    [bool]$IsKitchen = $false,
    [bool]$AutoCut = $true,
    [bool]$OpenDrawer = $false,
    [bool]$Buzzer = $false,
    [int]$Copies = 1
  )
  $ms = New-Object System.IO.MemoryStream
  $safeCopies = [Math]::Max(1, [Math]::Min(3, $Copies))
  $textBytes = ConvertTo-Cp858Bytes $Text

  for ($c = 0; $c -lt $safeCopies; $c++) {
    # ESC @ (Init) + ESC t 19 (CP858) + ESC M 0 (Large Font A 12x24) + ESC 3 26 (compact crisp spacing)
    $init = [byte[]]@(0x1B, 0x40, 0x1B, 0x74, 0x13, 0x1B, 0x4D, 0x00, 0x1B, 0x33, 0x1A)
    $ms.Write($init, 0, $init.Length)

    # Bold ON (ESC E 1) for ALL tickets (Caisse & Cuisine) so thermal print is dark and crisp
    $boldNormal = [byte[]]@(0x1B, 0x45, 0x01, 0x1D, 0x21, 0x00)
    $boldTall   = [byte[]]@(0x1B, 0x45, 0x01, 0x1D, 0x21, 0x01)

    $lines = ("$Text" -replace "`r`n", "`n" -replace "`r", "`n") -split "`n"
    $headerHighlighted = $false
    foreach ($line in $lines) {
      $trim = $line.Trim()
      $isEmphasis = $false
      if (-not $headerHighlighted -and $trim.Length -gt 0 -and -not ($trim -match '^[=\-\*_]+$')) {
        $isEmphasis = $true
        $headerHighlighted = $true
      } elseif ($trim -match '(?i)(TOTAL|NET A PAYER|RESTE A PAYER|MONTANT|BON |COMMANDE #|TICKET #|TABLE )') {
        $isEmphasis = $true
      }

      if ($isEmphasis) {
        $ms.Write($boldTall, 0, $boldTall.Length)
      } else {
        $ms.Write($boldNormal, 0, $boldNormal.Length)
      }
      $lb = ConvertTo-Cp858Bytes ($line + "`n")
      if ($lb.Length -gt 0) {
        $ms.Write($lb, 0, $lb.Length)
      }
    }

    # Reset style + minimal 1 line feed (no paper waste)
    $reset = [byte[]]@(0x1D, 0x21, 0x00, 0x1B, 0x45, 0x00, 0x0A)
    $ms.Write($reset, 0, $reset.Length)

    if ($Buzzer) {
      $beep = [byte[]]@(0x1B, 0x42, 0x03, 0x02)
      $ms.Write($beep, 0, $beep.Length)
    }
    if ($AutoCut) {
      # GS V 66 1 : Partial cut with minimal feed (saves ~2cm per ticket)
      $cut = [byte[]]@(0x1D, 0x56, 0x42, 0x01)
      $ms.Write($cut, 0, $cut.Length)
    }
  }

  if ($OpenDrawer) {
    $kick = [byte[]]@(0x1B, 0x70, 0x00, 0x19, 0xFA)
    $ms.Write($kick, 0, $kick.Length)
  }

  return $ms.ToArray()
}

# 3. Transports
function Send-NetworkTcp([string]$TargetHost, [int]$TargetPort, [byte[]]$Bytes) {
  $cleanHost = "$TargetHost".Trim()
  if ([string]::IsNullOrEmpty($cleanHost)) { throw "Adresse IP imprimante manquante." }
  $cleanPort = if ($TargetPort -gt 0) { $TargetPort } else { 9100 }
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $iar = $client.BeginConnect($cleanHost, $cleanPort, $null, $null)
    $ok = $iar.AsyncWaitHandle.WaitOne(4500, $false)
    if (-not $ok) {
      throw "Delai depasse vers ${cleanHost}:${cleanPort}"
    }
    $client.EndConnect($iar)
    $stream = $client.GetStream()
    $stream.WriteTimeout = 4500
    $stream.Write($Bytes, 0, $Bytes.Length)
    $stream.Flush()
    Start-Sleep -Milliseconds 120
  } finally {
    $client.Close()
  }
}

function Send-SerialCom([string]$ComPort, [int]$BaudRate, [byte[]]$Bytes) {
  $cleanPort = "$ComPort".Trim().ToUpper()
  if ([string]::IsNullOrEmpty($cleanPort)) { throw "Port Serie/Bluetooth manquant." }
  $safeBaud = if ($BaudRate -gt 0) { $BaudRate } else { 9600 }
  $sp = New-Object System.IO.Ports.SerialPort $cleanPort, $safeBaud, 'None', 8, 'One'
  $sp.WriteTimeout = 4500
  $sp.Open()
  try {
    $sp.Write($Bytes, 0, $Bytes.Length)
    Start-Sleep -Milliseconds 120
  } finally {
    $sp.Close()
    $sp.Dispose()
  }
}

function Dispatch-Bytes([string]$Type, [string]$Target, [int]$TargetPort, [byte[]]$Bytes) {
  $t = "$Type".Trim().ToLower()
  if ($t -eq 'network') {
    Send-NetworkTcp $Target $TargetPort $Bytes
    return @{ transport = 'network'; target = "${Target}:${TargetPort}" }
  } elseif ($t -eq 'serial' -or $t -eq 'bluetooth') {
    Send-SerialCom $Target $TargetPort $Bytes
    return @{ transport = $t; target = "${Target}@${TargetPort}" }
  } else {
    $cleanName = "$Target".Trim()
    if ([string]::IsNullOrEmpty($cleanName)) { throw "Nom de l'imprimante USB manquant." }
    [FtNativeRawPrint]::SendBytes($cleanName, $Bytes)
    return @{ transport = 'usb'; target = $cleanName }
  }
}

function Get-DiscoveredPrinters {
  $usb = New-Object System.Collections.ArrayList
  try {
    $printers = Get-Printer | Select-Object Name, PortName, DriverName, PrinterStatus
    foreach ($p in $printers) {
      [void]$usb.Add(@{
        name = "$($p.Name)"
        port = "$($p.PortName)"
        driver = "$($p.DriverName)"
        status = "$($p.PrinterStatus)"
      })
    }
  } catch {}

  $serial = New-Object System.Collections.ArrayList
  $bt = New-Object System.Collections.ArrayList
  try {
    $pnp = Get-CimInstance Win32_PnPEntity | Where-Object { $_.Name -match '\(COM\d+\)' }
    foreach ($d in $pnp) {
      if ($d.Name -match '\((COM\d+)\)') {
        $com = $Matches[1]
        $isBt = ($d.Name -match 'Bluetooth') -or ($d.PNPDeviceID -match 'BTHENUM')
        if ($isBt) {
          [void]$bt.Add(@{ name = "$($d.Name)"; port = $com })
        } else {
          [void]$serial.Add(@{ name = "$($d.Name)"; port = $com })
        }
      }
    }
  } catch {}
  try {
    $rawPorts = [System.IO.Ports.SerialPort]::GetPortNames()
    foreach ($rp in $rawPorts) {
      $existsS = $serial | Where-Object { $_.port -eq $rp }
      $existsB = $bt | Where-Object { $_.port -eq $rp }
      if (-not $existsS -and -not $existsB) {
        [void]$serial.Add(@{ name = "Port Serie $rp"; port = $rp })
      }
    }
  } catch {}

  return @{
    ok = $true
    usbPrinters = @($usb)
    serialPorts = @($serial)
    bluetoothPrinters = @($bt)
  }
}

# 4. HTTP Listener Loop
function Write-JsonResponse($Response, [int]$StatusCode, $Obj) {
  $Response.StatusCode = $StatusCode
  $Response.Headers['Access-Control-Allow-Origin'] = '*'
  $Response.Headers['Access-Control-Allow-Methods'] = 'GET, POST, OPTIONS'
  $Response.Headers['Access-Control-Allow-Headers'] = 'Content-Type, Authorization'
  $Response.Headers['Access-Control-Allow-Private-Network'] = 'true'
  $Response.Headers['Cache-Control'] = 'no-store'
  $Response.ContentType = 'application/json; charset=utf-8'
  $json = ($Obj | ConvertTo-Json -Depth 6 -Compress)
  $buf = [System.Text.Encoding]::UTF8.GetBytes($json)
  $Response.ContentLength64 = $buf.Length
  $Response.OutputStream.Write($buf, 0, $buf.Length)
  $Response.OutputStream.Close()
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()

Write-Host "[Full-Tek Print Bridge v$Version] Actif sur http://127.0.0.1:$Port"

while ($listener.IsListening) {
  try {
    $ctx = $listener.GetContext()
    $req = $ctx.Request
    $res = $ctx.Response

    if ($req.HttpMethod -eq 'OPTIONS') {
      $res.StatusCode = 204
      $res.Headers['Access-Control-Allow-Origin'] = '*'
      $res.Headers['Access-Control-Allow-Methods'] = 'GET, POST, OPTIONS'
      $res.Headers['Access-Control-Allow-Headers'] = 'Content-Type, Authorization'
      $res.Headers['Access-Control-Allow-Private-Network'] = 'true'
      $res.Headers['Access-Control-Max-Age'] = '86400'
      $res.Close()
      continue
    }

    $path = $req.Url.AbsolutePath

    try {
      if ($req.HttpMethod -eq 'GET' -and ($path -eq '/' -or $path -eq '/health')) {
        Write-JsonResponse $res 200 @{
          ok = $true
          service = 'Full-Tek Print Bridge'
          version = $Version
          platform = 'win32'
          port = $Port
        }
        continue
      }

      if ($req.HttpMethod -eq 'GET' -and $path -eq '/printers') {
        $disc = Get-DiscoveredPrinters
        Write-JsonResponse $res 200 $disc
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and $path -eq '/window/minimize') {
        $minimized = [FtNativeRawPrint]::MinimizeForegroundWindow()
        Write-JsonResponse $res 200 @{ ok = $true; minimized = $minimized }
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and ($path -eq '/print' -or $path -eq '/drawer')) {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }

        $type = if ($b.type) { "$($b.type)" } else { 'usb' }
        $target = if ($b.target) { "$($b.target)" } else { '' }
        $defaultPort = if ($type.ToLower() -eq 'network') { 9100 } else { 9600 }
        $targetPort = if ($b.port) { [int]$b.port } else { $defaultPort }

        if ($path -eq '/drawer') {
          $drawerBuf = [byte[]]@(0x1B, 0x40, 0x1B, 0x70, 0x00, 0x19, 0xFA, 0x1B, 0x70, 0x01, 0x19, 0xFA)
          $r = Dispatch-Bytes $type $target $targetPort $drawerBuf
          Write-JsonResponse $res 200 @{ ok = $true; drawer = $true; transport = $r.transport; target = $r.target }
          continue
        }

        $autoCut = if ($null -ne $b.autoCut) { [bool]$b.autoCut } else { $true }
        $copies = if ($b.copies) { [int]$b.copies } else { 1 }
        $buf = Build-EscPosBytes `
          -Text "$($b.text)" `
          -IsKitchen ([bool]$b.isKitchen) `
          -AutoCut $autoCut `
          -OpenDrawer ([bool]$b.openDrawer) `
          -Buzzer ([bool]$b.buzzer) `
          -Copies $copies

        $r = Dispatch-Bytes $type $target $targetPort $buf
        Write-JsonResponse $res 200 @{ ok = $true; bytes = $buf.Length; transport = $r.transport; target = $r.target }
        continue
      }

      Write-JsonResponse $res 404 @{ ok = $false; error = 'Route inconnue' }
    } catch {
      Write-JsonResponse $res 500 @{ ok = $false; error = "$($_.Exception.Message)" }
    }
  } catch {
    Start-Sleep -Milliseconds 100
  }
}
