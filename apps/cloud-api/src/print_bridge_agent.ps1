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
$Version = '2.8.0-pdf-excel-backup-lan-erp-hwid'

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

# 1b. Native Windows GDI+ Thermal Raster Renderer (GS v 0) for crisp Arabic + French 80mm printing
Add-Type -AssemblyName System.Drawing
$rasterCode = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Text;
using System.IO;
using System.Text.RegularExpressions;

public class FtThermalRaster {
  public static bool HasArabic(string text) {
    if (string.IsNullOrEmpty(text)) return false;
    foreach (char c in text) {
      if ((c >= 0x0600 && c <= 0x06FF) || (c >= 0x0750 && c <= 0x077F) || (c >= 0xFB50 && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFF)) {
        return true;
      }
    }
    return false;
  }

  public static byte[] RenderTextToEscPosRaster(string text, bool isKitchen) {
    const int widthPx = 576; // 80mm @ 203 DPI (72 bytes/row)
    const int widthBytes = widthPx / 8;
    string normalized = (text ?? "").Replace("\r\n", "\n").Replace("\r", "\n");
    string[] rawLines = normalized.Split('\n');
    List<string> lines = new List<string>();
    foreach (string l in rawLines) {
      if (l.Trim().Length > 0) lines.Add(l);
    }
    if (lines.Count == 0) return new byte[0];

    float basePt = isKitchen ? 28.5f : 21.5f;
    float tallPt = isKitchen ? 32.0f : 24.5f;
    const float marginX = 16.0f;
    // Use 476px safe printable width (right edge at 492px) so it fits 100% cleanly
    // on ALL 80mm thermal printers (including 72mm / 512-dot heads) with zero MRU clipping!
    const float maxDrawW = 476.0f;
    const float fitTargetW = 466.0f;

    using (Font fMono = new Font("Consolas", basePt, FontStyle.Bold, GraphicsUnit.Pixel))
    using (Font fMonoTall = new Font("Consolas", tallPt, FontStyle.Bold, GraphicsUnit.Pixel))
    using (Font fArab = new Font("Tahoma", basePt, FontStyle.Bold, GraphicsUnit.Pixel))
    using (Font fArabTall = new Font("Tahoma", tallPt, FontStyle.Bold, GraphicsUnit.Pixel)) {
      List<int> heights = new List<int>();
      int totalH = 6;
      foreach (string l in lines) {
        string t = l.Trim();
        bool emph = Regex.IsMatch(t, @"^(TOTAL|NET A PAYER|RESTE A PAYER)", RegexOptions.IgnoreCase);
        int h = emph ? 35 : (isKitchen ? 37 : 28);
        heights.Add(h);
        totalH += h;
      }
      totalH += 6;

      using (Bitmap bmp = new Bitmap(widthPx, totalH))
      using (Graphics g = Graphics.FromImage(bmp)) {
        g.Clear(Color.White);
        g.TextRenderingHint = TextRenderingHint.SingleBitPerPixelGridFit;
        g.SmoothingMode = SmoothingMode.None;

        int y = 4;
        for (int i = 0; i < lines.Count; i++) {
          string l = lines[i];
          string t = l.Trim();
          bool emph = Regex.IsMatch(t, @"^(TOTAL|NET A PAYER|RESTE A PAYER)", RegexOptions.IgnoreCase);
          bool arab = HasArabic(l);
          Font baseF = arab ? (emph ? fArabTall : fArab) : (emph ? fMonoTall : fMono);

          // Split clean 2-column rows (e.g. "TOTAL TTC:     400 MRU" or "Bankily / ...   200 MRU")
          // so the right amount is ALWAYS flush-right inside the safe printable width and never clips or BiDi-swaps.
          string[] cols = Regex.Split(t, @"\s{2,}");
          bool isTwoCol = (cols.Length == 2 && !t.StartsWith("-") && !t.StartsWith("=") && !t.StartsWith("*"));

          if (isTwoCol) {
            string leftTxt = cols[0];
            string rightTxt = cols[1];
            Font fL = HasArabic(leftTxt) ? (emph ? fArabTall : fArab) : (emph ? fMonoTall : fMono);
            Font fR = HasArabic(rightTxt) ? (emph ? fArabTall : fArab) : (emph ? fMonoTall : fMono);
            Font drawFL = fL;
            Font drawFR = fR;
            bool dispL = false;
            bool dispR = false;
            try {
              SizeF szL = g.MeasureString(leftTxt, fL, 4000, StringFormat.GenericTypographic);
              SizeF szR = g.MeasureString(rightTxt, fR, 4000, StringFormat.GenericTypographic);
              float needed = szL.Width + szR.Width + 14.0f;
              if (needed > fitTargetW && needed > 1f) {
                float ratio = (fitTargetW / needed) * 0.94f;
                drawFL = new Font(fL.FontFamily, Math.Max(13.0f, fL.Size * ratio), FontStyle.Bold, GraphicsUnit.Pixel);
                drawFR = new Font(fR.FontFamily, Math.Max(13.0f, fR.Size * ratio), FontStyle.Bold, GraphicsUnit.Pixel);
                dispL = true;
                dispR = true;
              }
              using (StringFormat sfL = new StringFormat(StringFormat.GenericTypographic))
              using (StringFormat sfR = new StringFormat(StringFormat.GenericTypographic)) {
                sfL.FormatFlags |= StringFormatFlags.NoWrap;
                sfL.Alignment = StringAlignment.Near;
                sfR.FormatFlags |= StringFormatFlags.NoWrap;
                sfR.Alignment = StringAlignment.Far;
                RectangleF rect = new RectangleF(marginX, y, maxDrawW, heights[i] + 4);
                g.DrawString(leftTxt, drawFL, Brushes.Black, rect, sfL);
                g.DrawString(rightTxt, drawFR, Brushes.Black, rect, sfR);
              }
            } finally {
              if (dispL) drawFL.Dispose();
              if (dispR) drawFR.Dispose();
            }
          } else {
            Font drawF = baseF;
            bool disposeDrawF = false;
            try {
              SizeF sz = g.MeasureString(l, baseF, 4000, StringFormat.GenericTypographic);
              if (sz.Width > fitTargetW && sz.Width > 1f) {
                float scaled = Math.Max(13.0f, baseF.Size * (fitTargetW / sz.Width) * 0.94f);
                drawF = new Font(baseF.FontFamily, scaled, FontStyle.Bold, GraphicsUnit.Pixel);
                disposeDrawF = true;
              }
              using (StringFormat sf = new StringFormat(StringFormat.GenericTypographic)) {
                sf.FormatFlags |= StringFormatFlags.NoWrap;
                if (arab && !l.Contains("  ")) {
                  sf.Alignment = StringAlignment.Center;
                  sf.FormatFlags |= StringFormatFlags.DirectionRightToLeft;
                } else {
                  sf.Alignment = StringAlignment.Near;
                }
                g.DrawString(l, drawF, Brushes.Black, new RectangleF(marginX, y, maxDrawW, heights[i] + 4), sf);
              }
            } finally {
              if (disposeDrawF) drawF.Dispose();
            }
          }
          y += heights[i];
        }

        // Convert 576 x totalH bitmap into ESC/POS GS v 0 raster command
        MemoryStream ms = new MemoryStream();
        ms.Write(new byte[] { 0x1B, 0x40 }, 0, 2); // ESC @
        // Print in horizontal strips of max 250px height for universal printer buffer safety
        int stripMax = 250;
        for (int y0 = 0; y0 < totalH; y0 += stripMax) {
          int h = Math.Min(stripMax, totalH - y0);
          ms.Write(new byte[] {
            0x1D, 0x76, 0x30, 0x00,
            (byte)(widthBytes & 0xFF), (byte)((widthBytes >> 8) & 0xFF),
            (byte)(h & 0xFF), (byte)((h >> 8) & 0xFF)
          }, 0, 8);
          for (int row = 0; row < h; row++) {
            int py = y0 + row;
            for (int bx = 0; bx < widthBytes; bx++) {
              byte b = 0;
              for (int bit = 0; bit < 8; bit++) {
                int px = bx * 8 + bit;
                Color c = bmp.GetPixel(px, py);
                if (c.R < 180 || c.G < 180 || c.B < 180) {
                  b |= (byte)(1 << (7 - bit));
                }
              }
              ms.WriteByte(b);
            }
          }
        }
        return ms.ToArray();
      }
    }
  }
}
"@

if (-not ('FtThermalRaster' -as [type])) {
  Add-Type -TypeDefinition $rasterCode -Language CSharp -ReferencedAssemblies System.Drawing
}

# 2. ESC/POS Byte Builder (Pure ASCII keys for PowerShell 5.1 safety — CP858 French accents, Compact Bold, Auto-Cut, Drawer, Buzzer)
$Cp858Map = @{
  0x00C7 = 0x80; 0x00FC = 0x81; 0x00E9 = 0x82; 0x00E2 = 0x83;
  0x00E4 = 0x84; 0x00E0 = 0x85; 0x00E7 = 0x87; 0x00EA = 0x88;
  0x00EB = 0x89; 0x00E8 = 0x8A; 0x00EF = 0x8B; 0x00EE = 0x8C;
  0x00EC = 0x8D; 0x00C4 = 0x8E; 0x00C9 = 0x90; 0x00F4 = 0x93;
  0x00F6 = 0x94; 0x00F2 = 0x95; 0x00FB = 0x96; 0x00F9 = 0x97;
  0x00FF = 0x98; 0x00D6 = 0x99; 0x00DC = 0x9A; 0x20AC = 0xD5;
  0x00B0 = 0xF8; 0x00C0 = 0xB7; 0x00C2 = 0xB6; 0x00C8 = 0xD4;
  0x00CA = 0xD2; 0x00CB = 0xD3; 0x00CE = 0xD7; 0x00CF = 0xD8;
  0x00D4 = 0xE2; 0x00D9 = 0xEB; 0x00DB = 0xEA; 0x00AB = 0xAE;
  0x00BB = 0xAF; 0x00B7 = 0xFA; 0x00D7 = 0x78; 0x2014 = 0x2D;
  0x2013 = 0x2D; 0x2019 = 0x27; 0x2018 = 0x27; 0x201C = 0x22;
  0x201D = 0x22; 0x0153 = 0x6F; 0x0152 = 0x4F;
}

function ConvertTo-Cp858Bytes([string]$Text) {
  $list = New-Object System.Collections.Generic.List[byte]
  if ([string]::IsNullOrEmpty($Text)) { return $list.ToArray() }
  foreach ($ch in $Text.ToCharArray()) {
    $code = [int]$ch
    if ($code -eq 10 -or $code -eq 13 -or ($code -ge 32 -and $code -le 126)) {
      $list.Add([byte]$code)
    } elseif ($null -ne $Cp858Map -and $Cp858Map.ContainsKey($code)) {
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
    [int]$Copies = 1,
    [bool]$IncludeBarcodeQr = $true
  )
  $ms = New-Object System.IO.MemoryStream
  $safeCopies = [Math]::Max(1, [Math]::Min(3, $Copies))

  $hasArabic = [FtThermalRaster]::HasArabic("$Text")

  for ($c = 0; $c -lt $safeCopies; $c++) {
    if ($hasArabic) {
      # True Arabic + French crisp 80mm thermal raster (GS v 0 — 576 dots @ 203 DPI)
      $rasterBytes = [FtThermalRaster]::RenderTextToEscPosRaster("$Text", $IsKitchen)
      if ($rasterBytes.Length -gt 0) {
        $ms.Write($rasterBytes, 0, $rasterBytes.Length)
      }
      if (-not $IncludeBarcodeQr) {
        $feed = [byte[]]@(0x0A, 0x0A)
        $ms.Write($feed, 0, $feed.Length)
      }
    } else {
      # ESC @ (Init) + GS L 28 0 + ESC t 19 (CP858) + ESC M 0 (Font A) + ESC 3 18 (ultra-compact tight line spacing)
      $init = [byte[]]@(0x1B, 0x40, 0x1D, 0x4C, 0x1C, 0x00, 0x1B, 0x74, 0x13, 0x1B, 0x4D, 0x00, 0x1B, 0x33, 0x12)
      $ms.Write($init, 0, $init.Length)

      # Crisp Bold ON (ESC E 1) for readability, double-height ONLY on TOTAL/NET A PAYER to stay ultra-compact
      $boldNormal = [byte[]]@(0x1B, 0x45, 0x01, 0x1D, 0x21, 0x00)
      $boldTall   = [byte[]]@(0x1B, 0x45, 0x01, 0x1D, 0x21, 0x01)

      $lines = ("$Text" -replace "`r`n", "`n" -replace "`r", "`n") -split "`n"
      foreach ($line in $lines) {
        $trim = $line.Trim()
        # Skip consecutive redundant empty lines to save thermal paper
        if ($trim.Length -eq 0) { continue }
        $isEmphasis = ($trim -match '(?i)^(TOTAL|NET A PAYER|RESTE A PAYER)') -or ($IsKitchen -and ($trim -match '^\d+x\s+' -or $trim -match '^(NOTE:|COMMENTAIRE:)'))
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

      # Reset style + 1 line feed
      $reset = [byte[]]@(0x1D, 0x21, 0x00, 0x1B, 0x45, 0x00, 0x0A)
      $ms.Write($reset, 0, $reset.Length)
    }

    if ((-not $IsKitchen) -and $IncludeBarcodeQr -and (-not [string]::IsNullOrWhiteSpace($Text))) {
      $m = [regex]::Match("$Text", '(?i)(?:[A-Z]{1,6}\d*-\d+|#\d+)')
      $rawCode = if ($m.Success) { $m.Value } else { 'FT-TICKET' }
      $docCode = $rawCode.Replace('#', 'T-').ToUpper()

      # Center + Compact Code-128B (GS k 73, height 34 dots)
      $code128Payload = [System.Text.Encoding]::ASCII.GetBytes("{B$docCode")
      $barHdr = [byte[]]@(
        0x1B, 0x61, 0x01, # ESC a 1 : Center
        0x1D, 0x48, 0x02, # GS H 2 : HRI below
        0x1D, 0x68, 0x22, # GS h 34 : Compact Height
        0x1D, 0x77, 0x02, # GS w 2 : Module width
        0x1D, 0x6B, 0x49, [byte]$code128Payload.Length
      )
      $ms.Write($barHdr, 0, $barHdr.Length)
      $ms.Write($code128Payload, 0, $code128Payload.Length)
      $lf = [byte[]]@(0x0A)
      $ms.Write($lf, 0, $lf.Length)

      # Compact Native ESC/POS QR Code (Model 2, module size 4, EC Level M)
      $qrBytes = [System.Text.Encoding]::UTF8.GetBytes("FULLTEK|TICKET|$docCode")
      $qrLen = $qrBytes.Length + 3
      $pL = [byte]($qrLen -band 0xFF)
      $pH = [byte](($qrLen -shr 8) -band 0xFF)
      $qrHdr = [byte[]]@(
        0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00,
        0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x04,
        0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31,
        0x1D, 0x28, 0x6B, $pL, $pH, 0x31, 0x50, 0x30
      )
      $ms.Write($qrHdr, 0, $qrHdr.Length)
      $ms.Write($qrBytes, 0, $qrBytes.Length)
      $qrPrint = [byte[]]@(
        0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30,
        0x0A, 0x0A,
        0x1B, 0x61, 0x00 # Left align
      )
      $ms.Write($qrPrint, 0, $qrPrint.Length)
    } else {
      $padFeed = [byte[]]@(0x0A, 0x0A)
      $ms.Write($padFeed, 0, $padFeed.Length)
    }

    if ($Buzzer) {
      $beep = [byte[]]@(0x1B, 0x42, 0x03, 0x02)
      $ms.Write($beep, 0, $beep.Length)
    }
    if ($AutoCut) {
      # GS V 66 0 : Standard Epson Partial Auto-Cut (supported by Xprinter, Epson, Rongta, Star, Bixolon)
      $cut = [byte[]]@(0x1D, 0x56, 0x42, 0x00)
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

function Get-LanIps {
  $ips = @()
  try {
    $addrs = [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName())
    foreach ($a in $addrs) {
      if ($a.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and -not [System.Net.IPAddress]::IsLoopback($a)) {
        $s = $a.IPAddressToString
        if ($s -and -not $s.StartsWith('169.254.')) { $ips += $s }
      }
    }
  } catch {}
  return $ips
}

$script:LanDir = Join-Path $env:LOCALAPPDATA 'FullTekPrintBridge'
$script:LanStateFile = Join-Path $script:LanDir 'lan-state.json'
$script:LanStore = @{}
if (Test-Path $script:LanStateFile) {
  try {
    $rawLan = [System.IO.File]::ReadAllText($script:LanStateFile, [System.Text.Encoding]::UTF8)
    $parsedLan = $rawLan | ConvertFrom-Json
    if ($parsedLan) {
      foreach ($p in $parsedLan.PSObject.Properties) {
        $script:LanStore[$p.Name] = $p.Value
      }
    }
  } catch {}
}

function Get-LanBucket([string]$tenant) {
  $key = if ([string]::IsNullOrWhiteSpace($tenant)) { 'default' } else { $tenant.Trim().ToLower() }
  if (-not $script:LanStore.ContainsKey($key)) {
    $script:LanStore[$key] = [pscustomobject]@{
      rev = 0
      updatedAt = (Get-Date).ToString('o')
      updatedBy = ''
      openOrders = @()
      tables = @()
      kdsTickets = @()
      closedOrderIds = @()
    }
  }
  return $script:LanStore[$key]
}

function Save-LanStore {
  try {
    if (-not (Test-Path $script:LanDir)) { New-Item -ItemType Directory -Path $script:LanDir -Force | Out-Null }
    $json = $script:LanStore | ConvertTo-Json -Depth 12 -Compress
    [System.IO.File]::WriteAllText($script:LanStateFile, $json, [System.Text.Encoding]::UTF8)
  } catch {}
}

$listener = New-Object System.Net.HttpListener
$lanBindOk = $false
try {
  $listener.Prefixes.Add("http://+:$Port/")
  $listener.Start()
  $lanBindOk = $true
} catch {
  # Zero-Admin LAN Architecture:
  # Windows HTTP.SYS reserves *:Port when HttpListener binds 127.0.0.1:Port, blocking TcpListener on LAN IPs.
  # Solution: bind HttpListener on internal loopback port (Port+1) and bind TcpListener on 0.0.0.0:Port (IPAddress.Any),
  # forwarding ALL local + LAN traffic to 127.0.0.1:(Port+1) with Host header rewritten & Connection: close!
  $internalPort = $Port + 1
  $fwdReady = $false
  try {
    $fwdCode = @'
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

public static class FtLanTcpForwarder {
  public static bool StartAny(int listenPort, int targetPort) {
    try {
      TcpListener tl = new TcpListener(IPAddress.Any, listenPort);
      tl.Server.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
      tl.Start();
      ThreadPool.QueueUserWorkItem(_ => {
        while (true) {
          try {
            TcpClient incoming = tl.AcceptTcpClient();
            ThreadPool.QueueUserWorkItem(__ => HandleClient(incoming, targetPort));
          } catch {
            Thread.Sleep(50);
          }
        }
      });
      return true;
    } catch { return false; }
  }

  private static void HandleClient(TcpClient incoming, int targetPort) {
    try {
      using (incoming)
      using (TcpClient local = new TcpClient("127.0.0.1", targetPort)) {
        incoming.NoDelay = true;
        local.NoDelay = true;
        incoming.ReceiveTimeout = 8000;
        incoming.SendTimeout = 8000;
        local.ReceiveTimeout = 8000;
        local.SendTimeout = 8000;
        NetworkStream sIn = incoming.GetStream();
        NetworkStream sLoc = local.GetStream();

        MemoryStream headMs = new MemoryStream();
        byte[] tmp = new byte[8192];
        int headerEnd = -1;
        while (headMs.Length < 65536) {
          int r = sIn.Read(tmp, 0, tmp.Length);
          if (r <= 0) break;
          headMs.Write(tmp, 0, r);
          byte[] cur = headMs.ToArray();
          string txt = Encoding.GetEncoding(28591).GetString(cur);
          headerEnd = txt.IndexOf("\r\n\r\n");
          if (headerEnd >= 0) break;
        }

        byte[] allInitial = headMs.ToArray();
        if (allInitial.Length > 0 && headerEnd > 0) {
          string headText = Encoding.GetEncoding(28591).GetString(allInitial, 0, headerEnd);
          long contentLength = 0;
          Match clMatch = Regex.Match(headText, @"(?im)^Content-Length:\s*(\d+)");
          if (clMatch.Success) { long.TryParse(clMatch.Groups[1].Value, out contentLength); }

          string fixedHeaders = Regex.Replace(
            headText,
            @"(?im)^Host:\s*[^\r\n]+",
            "Host: 127.0.0.1:" + targetPort
          );
          fixedHeaders = Regex.Replace(
            fixedHeaders,
            @"(?im)^Connection:\s*[^\r\n]+\r?\n?",
            ""
          );
          fixedHeaders = fixedHeaders.TrimEnd('\r', '\n') + "\r\nConnection: close";
          byte[] fixedHeaderBytes = Encoding.GetEncoding(28591).GetBytes(fixedHeaders + "\r\n\r\n");
          sLoc.Write(fixedHeaderBytes, 0, fixedHeaderBytes.Length);

          int bodyOffset = headerEnd + 4;
          int initialBodyLen = Math.Max(0, allInitial.Length - bodyOffset);
          if (initialBodyLen > 0) {
            sLoc.Write(allInitial, bodyOffset, initialBodyLen);
          }

          long remaining = contentLength - initialBodyLen;
          while (remaining > 0) {
            int toRead = (int)Math.Min(tmp.Length, remaining);
            int r = sIn.Read(tmp, 0, toRead);
            if (r <= 0) break;
            sLoc.Write(tmp, 0, r);
            remaining -= r;
          }
          sLoc.Flush();
          try { local.Client.Shutdown(SocketShutdown.Send); } catch {}
        } else if (allInitial.Length > 0) {
          sLoc.Write(allInitial, 0, allInitial.Length);
          sLoc.Flush();
          try { local.Client.Shutdown(SocketShutdown.Send); } catch {}
        }

        try { sLoc.CopyTo(sIn); } catch {}
      }
    } catch {}
  }
}
'@
    if (-not ('FtLanTcpForwarder' -as [type])) {
      Add-Type -TypeDefinition $fwdCode -Language CSharp
    }
    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://127.0.0.1:$internalPort/")
    $listener.Start()
    if ([FtLanTcpForwarder]::StartAny($Port, $internalPort)) {
      $fwdReady = $true
      $lanBindOk = $true
    }
  } catch {
    $fwdReady = $false
  }
  if (-not $fwdReady) {
    try { $listener.Stop() } catch {}
    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add("http://127.0.0.1:$Port/")
    $listener.Start()
  }
}

function Get-MachineHardwareIdentity {
  $mac = ''
  try {
    $nics = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
      $_.NetworkInterfaceType -ne 'Loopback' -and
      $_.NetworkInterfaceType -ne 'Tunnel' -and
      $_.OperationalStatus -eq 'Up'
    }
    foreach ($n in $nics) {
      $phys = $n.GetPhysicalAddress().ToString()
      if ($phys -and $phys.Length -ge 12) {
        $mac = ($phys -replace '(.{2})(?=.)', '$1:').ToUpper()
        break
      }
    }
    if (-not $mac) {
      $anyNic = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
        $_.NetworkInterfaceType -ne 'Loopback' -and $_.GetPhysicalAddress().ToString().Length -ge 12
      } | Select-Object -First 1
      if ($anyNic) {
        $phys = $anyNic.GetPhysicalAddress().ToString()
        $mac = ($phys -replace '(.{2})(?=.)', '$1:').ToUpper()
      }
    }
  } catch {}

  $machineGuid = ''
  try {
    $machineGuid = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name 'MachineGuid' -ErrorAction SilentlyContinue).MachineGuid
  } catch {}
  $machineName = $env:COMPUTERNAME
  $seed = "$machineGuid|$mac|$machineName"
  $hwid = 'HWID-UNKNOWN'
  try {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($seed))
    $hex = -join ($bytes[0..5] | ForEach-Object { $_.ToString('X2') })
    $hwid = "HWID-$hex"
  } catch {}
  return @{
    hwid = $hwid
    macAddress = $mac
    machineName = $machineName
  }
}

$script:FtHwIdentity = Get-MachineHardwareIdentity

Write-Host "[Full-Tek Print Bridge & LAN Relay v$Version] Actif sur port $Port (LAN: $lanBindOk, HWID: $($script:FtHwIdentity.hwid), MAC: $($script:FtHwIdentity.macAddress))"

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
      if ($req.HttpMethod -eq 'GET' -and ($path -eq '/' -or $path -eq '/health' -or $path -eq '/device-info')) {
        Write-JsonResponse $res 200 @{
          ok = $true
          service = 'Full-Tek Print Bridge & LAN Relay'
          version = $Version
          platform = 'win32'
          port = $Port
          lanRelay = $true
          lanBind = $lanBindOk
          lanIps = @(Get-LanIps)
          hwid = $script:FtHwIdentity.hwid
          macAddress = $script:FtHwIdentity.macAddress
          machineName = $script:FtHwIdentity.machineName
        }
        continue
      }

      if ($req.HttpMethod -eq 'GET' -and $path -eq '/lan/state') {
        $tenant = $req.QueryString['tenant']
        $sinceStr = $req.QueryString['since']
        $since = -1
        if ($sinceStr) { [void][int]::TryParse($sinceStr, [ref]$since) }
        $bucket = Get-LanBucket $tenant
        if ($since -ge 0 -and $since -eq [int]$bucket.rev) {
          Write-JsonResponse $res 200 @{ ok = $true; unchanged = $true; rev = [int]$bucket.rev }
          continue
        }
        Write-JsonResponse $res 200 @{
          ok = $true
          rev = [int]$bucket.rev
          updatedAt = $bucket.updatedAt
          updatedBy = $bucket.updatedBy
          openOrders = @($bucket.openOrders)
          tables = @($bucket.tables)
          kdsTickets = @($bucket.kdsTickets)
          closedOrderIds = @($bucket.closedOrderIds)
          lanIps = @(Get-LanIps)
        }
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and $path -eq '/lan/push') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $tenant = if ($b.tenantCode) { "$($b.tenantCode)" } else { $req.QueryString['tenant'] }
        $bucket = Get-LanBucket $tenant

        $closedSet = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($cid in @($bucket.closedOrderIds)) { if ($cid) { [void]$closedSet.Add("$cid") } }
        foreach ($cid in @($b.closedOrderIds)) { if ($cid) { [void]$closedSet.Add("$cid") } }
        $closedList = @($closedSet | Select-Object -Last 500)
        $closedLookup = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($cid in $closedList) { [void]$closedLookup.Add($cid) }

        $ordersById = @{}
        foreach ($o in @($bucket.openOrders)) {
          if ($o -and $o.id -and -not $closedLookup.Contains("$($o.id)")) { $ordersById["$($o.id)"] = $o }
        }
        foreach ($o in @($b.openOrders)) {
          if ($o -and $o.id -and -not $closedLookup.Contains("$($o.id)")) {
            $oid = "$($o.id)"
            $inItems = @($o.items).Count
            if (-not $ordersById.ContainsKey($oid)) {
              if ($inItems -gt 0) { $ordersById[$oid] = $o }
            } else {
              $exItems = @($ordersById[$oid].items).Count
              if ($inItems -ge $exItems) { $ordersById[$oid] = $o }
            }
          }
        }
        $mergedOrders = @($ordersById.Values)

        $tablesById = @{}
        foreach ($t in @($bucket.tables)) { if ($t -and $t.id) { $tablesById["$($t.id)"] = $t } }
        foreach ($t in @($b.tables)) { if ($t -and $t.id) { $tablesById["$($t.id)"] = $t } }
        $mergedTables = @($tablesById.Values)

        $kdsById = @{}
        $rank = @{ pending = 0; preparing = 1; ready = 2; served = 3 }
        foreach ($k in @($bucket.kdsTickets)) { if ($k -and $k.id) { $kdsById["$($k.id)"] = $k } }
        foreach ($k in @($b.kdsTickets)) {
          if ($k -and $k.id) {
            $kid = "$($k.id)"
            $ex = $kdsById[$kid]
            $nr = if ($rank.ContainsKey("$($k.status)")) { $rank["$($k.status)"] } else { 1 }
            $er = if ($ex -and $rank.ContainsKey("$($ex.status)")) { $rank["$($ex.status)"] } else { 1 }
            if (-not $ex -or $nr -ge $er) { $kdsById[$kid] = $k }
          }
        }
        $mergedKds = @($kdsById.Values | Select-Object -Last 120)

        $bucket.rev = [int]$bucket.rev + 1
        $bucket.updatedAt = (Get-Date).ToString('o')
        $bucket.updatedBy = if ($b.deviceName) { "$($b.deviceName)" } else { 'POS' }
        $bucket.openOrders = $mergedOrders
        $bucket.tables = $mergedTables
        $bucket.kdsTickets = $mergedKds
        $bucket.closedOrderIds = $closedList
        Save-LanStore

        Write-JsonResponse $res 200 @{
          ok = $true
          rev = [int]$bucket.rev
          updatedAt = $bucket.updatedAt
          updatedBy = $bucket.updatedBy
          openOrders = $mergedOrders
          tables = $mergedTables
          kdsTickets = $mergedKds
          closedOrderIds = $closedList
        }
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and $path -eq '/lan/reset') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $tenant = if ($b.tenantCode) { "$($b.tenantCode)" } else { 'default' }
        $bucket = Get-LanBucket $tenant
        $bucket.rev = [int]$bucket.rev + 1
        $bucket.updatedAt = (Get-Date).ToString('o')
        $bucket.updatedBy = 'RESET'
        $bucket.openOrders = @()
        $bucket.tables = @()
        $bucket.kdsTickets = @()
        $bucket.closedOrderIds = @()
        Save-LanStore
        Write-JsonResponse $res 200 @{ ok = $true; rev = [int]$bucket.rev }
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and $path -eq '/lan/proxy') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $targetMethod = if ($b.method) { "$($b.method)".ToUpper() } else { 'GET' }
        $targetUrl = if ($b.url) { "$($b.url)".Trim() } else { '' }
        if ($targetUrl -notmatch '^http://(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|127\.0\.0\.1|localhost)') {
          Write-JsonResponse $res 400 @{ ok = $false; error = 'URL LAN privee requise.' }
          continue
        }
        try {
          $wreq = [System.Net.HttpWebRequest]::Create($targetUrl)
          $wreq.Method = $targetMethod
          $wreq.KeepAlive = $false
          $wreq.Timeout = 5000
          $wreq.ReadWriteTimeout = 5000
          if ($targetMethod -eq 'POST' -and $null -ne $b.body) {
            $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes("$($b.body)")
            $wreq.ContentType = 'application/json; charset=utf-8'
            $wreq.ContentLength = $bodyBytes.Length
            $reqStream = $wreq.GetRequestStream()
            $reqStream.Write($bodyBytes, 0, $bodyBytes.Length)
            $reqStream.Close()
          }
          $wres = [System.Net.HttpWebResponse]$wreq.GetResponse()
          $sr = New-Object System.IO.StreamReader($wres.GetResponseStream(), [System.Text.Encoding]::UTF8)
          $respText = $sr.ReadToEnd()
          $sr.Close()
          $code = [int]$wres.StatusCode
          $wres.Close()
          $outBytes = [System.Text.Encoding]::UTF8.GetBytes($respText)
          $res.StatusCode = $code
          $res.ContentType = 'application/json; charset=utf-8'
          $res.Headers['Access-Control-Allow-Origin'] = '*'
          $res.Headers['Access-Control-Allow-Private-Network'] = 'true'
          $res.ContentLength64 = $outBytes.Length
          $res.OutputStream.Write($outBytes, 0, $outBytes.Length)
          $res.Close()
        } catch {
          Write-JsonResponse $res 502 @{ ok = $false; error = "Relais LAN injoignable ($targetUrl) : $($_.Exception.Message)" }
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

      if ($path -eq '/config') {
        $cfgDir = Join-Path $env:LOCALAPPDATA 'FullTekPrintBridge'
        $cfgFile = Join-Path $cfgDir 'printers-config.json'
        if ($req.HttpMethod -eq 'GET') {
          if (Test-Path $cfgFile) {
            $rawCfg = [System.IO.File]::ReadAllText($cfgFile, [System.Text.Encoding]::UTF8)
            $bufCfg = [System.Text.Encoding]::UTF8.GetBytes($rawCfg)
            $res.StatusCode = 200
            $res.ContentType = 'application/json; charset=utf-8'
            $res.Headers['Access-Control-Allow-Origin'] = '*'
            $res.Headers['Access-Control-Allow-Private-Network'] = 'true'
            $res.Headers['Cache-Control'] = 'no-store'
            $res.ContentLength64 = $bufCfg.Length
            $res.OutputStream.Write($bufCfg, 0, $bufCfg.Length)
            $res.OutputStream.Close()
          } else {
            Write-JsonResponse $res 200 @{ ok = $true; empty = $true }
          }
          continue
        }
        if ($req.HttpMethod -eq 'POST') {
          $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
          $rawBody = $reader.ReadToEnd()
          $reader.Close()
          if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null }
          if (-not [string]::IsNullOrWhiteSpace($rawBody)) {
            [System.IO.File]::WriteAllText($cfgFile, $rawBody, [System.Text.Encoding]::UTF8)
          }
          Write-JsonResponse $res 200 @{ ok = $true; saved = $true }
          continue
        }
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
        $includeBarcodeQr = if ($null -ne $b.includeBarcodeQr) { [bool]$b.includeBarcodeQr } else { $true }
        $copies = if ($b.copies) { [int]$b.copies } else { 1 }
        $buf = Build-EscPosBytes `
          -Text "$($b.text)" `
          -IsKitchen ([bool]$b.isKitchen) `
          -AutoCut $autoCut `
          -OpenDrawer ([bool]$b.openDrawer) `
          -Buzzer ([bool]$b.buzzer) `
          -Copies $copies `
          -IncludeBarcodeQr $includeBarcodeQr

        $r = Dispatch-Bytes $type $target $targetPort $buf
        Write-JsonResponse $res 200 @{ ok = $true; bytes = $buf.Length; transport = $r.transport; target = $r.target }
        continue
      }

      # ── Direct Network Scale Driver (Dibal TCP 3000 / DWS HTTP / Rongta / Aclas) ──
      if ($req.HttpMethod -eq 'POST' -and $path -eq '/scale/test') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $ip = if ($b.ip) { "$($b.ip)".Trim() } else { '' }
        $rxPort = if ($b.rxPort) { [int]$b.rxPort } else { 3000 }
        if ([string]::IsNullOrWhiteSpace($ip)) {
          Write-JsonResponse $res 400 @{ ok = $false; error = 'Adresse IP de la balance requise.' }
          continue
        }
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $tcp = New-Object System.Net.Sockets.TcpClient
        try {
          $iar = $tcp.BeginConnect($ip, $rxPort, $null, $null)
          $okConn = $iar.AsyncWaitHandle.WaitOne(2800, $false)
          if ($okConn -and $tcp.Connected) {
            $tcp.EndConnect($iar)
            $sw.Stop()
            Write-JsonResponse $res 200 @{
              ok = $true
              reachable = $true
              latencyMs = [int]$sw.ElapsedMilliseconds
              message = "Balance joignable sur ${ip}:${rxPort} ($($sw.ElapsedMilliseconds) ms)"
            }
          } else {
            Write-JsonResponse $res 200 @{
              ok = $false
              reachable = $false
              error = "Délai dépassé vers ${ip}:${rxPort}. Vérifiez câble RJ45, IP fixe et port RX TCP=${rxPort}."
            }
          }
        } catch {
          Write-JsonResponse $res 200 @{
            ok = $false
            reachable = $false
            error = "Connexion refusée vers ${ip}:${rxPort} : $($_.Exception.Message)"
          }
        } finally {
          try { $tcp.Close() } catch {}
        }
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and ($path -eq '/scale/dibal/push' -or $path -eq '/scale/sync')) {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $ip = if ($b.ip) { "$($b.ip)".Trim() } else { '' }
        $rxPort = if ($b.rxPort) { [int]$b.rxPort } else { 3000 }
        $brand = if ($b.brand) { "$($b.brand)".ToUpper() } else { 'DIBAL' }
        $protocol = if ($b.protocol) { "$($b.protocol)".ToUpper() } else { 'TCP_DIRECT' }
        $groupId = if ($b.scaleGroup) { [int]$b.scaleGroup } elseif ($b.groupId) { [int]$b.groupId } else { 0 }
        $scaleId = if ($b.scaleId) { [int]$b.scaleId } else { 0 }
        $sectionCode = if ($b.sectionCode) { [int]$b.sectionCode } else { 1 }
        $prefix = if ($b.eanPrefix) { "$($b.eanPrefix)" } else { '22' }
        $items = if ($b.articles) { @($b.articles) } elseif ($b.items) { @($b.items) } else { @() }

        if ([string]::IsNullOrWhiteSpace($ip)) {
          Write-JsonResponse $res 400 @{ ok = $false; error = 'Adresse IP de la balance requise.' }
          continue
        }
        if ($items.Count -eq 0) {
          Write-JsonResponse $res 400 @{ ok = $false; error = 'Aucun article PLU à envoyer.' }
          continue
        }

        $records = New-Object System.Collections.Generic.List[byte[]]
        $grpStr = $groupId.ToString().PadLeft(2, '0')
        $sclStr = $scaleId.ToString().PadLeft(2, '0')
        $secStr = $sectionCode.ToString().PadLeft(2, '0')
        foreach ($it in $items) {
          $pluDigits = ("$($it.plu)" -replace '[^0-9]', '')
          if ([string]::IsNullOrWhiteSpace($pluDigits)) { $pluDigits = '1' }
          $plu6 = $pluDigits.PadLeft(6, '0')
          if ($plu6.Length -gt 6) { $plu6 = $plu6.Substring($plu6.Length - 6) }
          $key3 = $pluDigits.PadLeft(3, '0')
          if ($key3.Length -gt 3) { $key3 = $key3.Substring($key3.Length - 3) }
          $srcName = if ($it.nameFr) { "$($it.nameFr)" } else { "$($it.name)" }
          $rawName = ($srcName -replace '[^\x20-\x7E]', ' ').Trim().ToUpper()
          if ($rawName.Length -gt 20) { $rawName = $rawName.Substring(0, 20) }
          $name20 = $rawName.PadRight(20, ' ')
          $promoVal = if ($it.promoPriceMru) { [double]$it.promoPriceMru } else { 0.0 }
          $priceNum = if ($promoVal -gt 0) { $promoVal } else { [double]($it.priceMru) }
          # Dibal 500-Range (D545F) default 3 decimals (0.001) — configurable via priceDecimals (0, 2, or 3)
          $priceDecimals = if ($null -ne $b.priceDecimals) { [int]$b.priceDecimals } else { 3 }
          $priceMult = [Math]::Pow(10, [Math]::Max(0, [Math]::Min(3, $priceDecimals)))
          $priceUnits = [int][Math]::Round($priceNum * $priceMult)
          if ($priceUnits -gt 999999) { $priceUnits = 999999 }
          $price6 = $priceUnits.ToString().PadLeft(6, '0')
          $priceCents = [int][Math]::Round($priceNum * 100)
          $typeFlag = if ($it.isWeighed -eq $false) { '1' } else { '0' }

          if ($brand -eq 'RONGTA' -or $brand -eq 'ACLAS') {
            $records.Add([System.Text.Encoding]::ASCII.GetBytes("$plu6;$rawName;$priceCents;$typeFlag;$prefix`r`n"))
          } else {
            # Dibal 500-Range (D545F / M-525 / W-025) HARDWARE-VERIFIED Register 00L2 — EXACT 130 bytes (NO CR/LF)
            # Verified byte-for-byte on physical Dibal D545F:
            # 0..1=GG(2), 2..3=L2(2), 4..5=EE(2), 6=M(1), 7..12=CODE(6), 13..15=DIRECT_KEY(3),
            # 16..35=NAME1(20), 36..89=FIELDS(54 zeros), 90..95=PRICE(6 digits), 96..129=PAD(34 zeros)
            $pad54 = ''.PadRight(54, '0')
            $rec = ("${grpStr}L2${sclStr}M${plu6}${key3}${name20}${pad54}${price6}").PadRight(130, '0')
            if ($rec.Length -gt 130) { $rec = $rec.Substring(0, 130) }
            $records.Add([System.Text.Encoding]::ASCII.GetBytes($rec))
          }
        }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $totalBytes = 0
        $sentOk = 0
        $replyText = ''
        $replyHex = ''
        try {
          if ($brand -eq 'DIBAL') {
            # Fast pre-flight reachability check (1.5s) so an offline/wrong scale IP never hangs the Print Bridge
            $probe = New-Object System.Net.Sockets.TcpClient
            try {
              $pIar = $probe.BeginConnect($ip, $rxPort, $null, $null)
              $pOk = $pIar.AsyncWaitHandle.WaitOne(1500, $false)
              if (-not ($pOk -and $probe.Connected)) {
                throw "Balance ${ip}:${rxPort} injoignable (vérifiez le câble RJ45 et l'adresse IP de la balance)."
              }
              $probe.EndConnect($pIar)
            } finally {
              try { $probe.Close() } catch {}
            }
            # Dibal 500 TCP 3000 processes 1 register reliably per TCP transaction (prevents dropping PLU #2+)
            foreach ($recBytes in $records) {
              $tcp = New-Object System.Net.Sockets.TcpClient
              try {
                $iar = $tcp.BeginConnect($ip, $rxPort, $null, $null)
                $okConn = $iar.AsyncWaitHandle.WaitOne(2000, $false)
                if (-not ($okConn -and $tcp.Connected)) {
                  throw "Connexion impossible vers ${ip}:${rxPort} (PLU #$($sentOk + 1))"
                }
                $tcp.EndConnect($iar)
                $stream = $tcp.GetStream()
                $stream.WriteTimeout = 3000
                $stream.ReadTimeout = 200
                $stream.Write($recBytes, 0, $recBytes.Length)
                $stream.Flush()
                $totalBytes += $recBytes.Length
                $sentOk++
                Start-Sleep -Milliseconds 25
                try {
                  if ($stream.DataAvailable) {
                    $rxBuf = New-Object byte[] 128
                    $nRead = $stream.Read($rxBuf, 0, $rxBuf.Length)
                    if ($nRead -gt 0) {
                      $slice = $rxBuf[0..($nRead - 1)]
                      $replyText = ([System.Text.Encoding]::ASCII.GetString($slice) -replace '[^\x20-\x7E]', '.').Trim()
                      $replyHex = ([System.BitConverter]::ToString($slice))
                    }
                  }
                } catch {}
              } finally {
                try { $tcp.Close() } catch {}
              }
              Start-Sleep -Milliseconds 25
            }
          } else {
            $tcp = New-Object System.Net.Sockets.TcpClient
            try {
              $iar = $tcp.BeginConnect($ip, $rxPort, $null, $null)
              $okConn = $iar.AsyncWaitHandle.WaitOne(3500, $false)
              if (-not ($okConn -and $tcp.Connected)) {
                throw "Impossible de joindre la balance sur ${ip}:${rxPort}."
              }
              $tcp.EndConnect($iar)
              $stream = $tcp.GetStream()
              $stream.WriteTimeout = 5000
              foreach ($recBytes in $records) {
                $stream.Write($recBytes, 0, $recBytes.Length)
                $totalBytes += $recBytes.Length
                $sentOk++
              }
              $stream.Flush()
              Start-Sleep -Milliseconds 200
            } finally {
              try { $tcp.Close() } catch {}
            }
          }
          $sw.Stop()
          $replySuffix = if (-not [string]::IsNullOrWhiteSpace($replyHex)) { " · Réponse: $replyText ($replyHex)" } else { '' }
          Write-JsonResponse $res 200 @{
            ok = $true
            sentCount = $sentOk
            bytes = $totalBytes
            elapsedMs = [int]$sw.ElapsedMilliseconds
            brand = $brand
            protocol = 'DIBAL_500_L2_130B'
            scaleReply = $replyText
            scaleReplyHex = $replyHex
            message = "✅ $sentOk/$($records.Count) PLU envoyés (Dibal 500 00L2) sur $brand (${ip}:${rxPort}) — $totalBytes octets$replySuffix"
          }
        } catch {
          Write-JsonResponse $res 200 @{
            ok = $false
            error = "Erreur transfert TCP vers ${ip}:${rxPort} : $($_.Exception.Message)"
          }
        }
        continue
      }

      # ── Dibal 500 Label/EAN/Currency Template Studio (Capture once -> Apply on any scale) ──
      if ($path -eq '/scale/dibal/template' -and $req.HttpMethod -eq 'GET') {
        $tplDir = Join-Path $env:LOCALAPPDATA 'FullTekPrintBridge'
        $tplFile = Join-Path $tplDir 'dibal-500-template.bin'
        if (Test-Path $tplFile) {
          $rawBytes = [System.IO.File]::ReadAllBytes($tplFile)
          $b64 = [System.Convert]::ToBase64String($rawBytes)
          $info = Get-Item $tplFile
          Write-JsonResponse $res 200 @{
            ok = $true
            hasTemplate = $true
            bytes = $rawBytes.Length
            blocks = [int][Math]::Ceiling($rawBytes.Length / 130.0)
            updatedAt = $info.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
            base64 = $b64
          }
        } else {
          Write-JsonResponse $res 200 @{ ok = $true; hasTemplate = $false; bytes = 0; blocks = 0; base64 = '' }
        }
        continue
      }

      if ($path -eq '/scale/dibal/template/capture' -and $req.HttpMethod -eq 'POST') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $listenPort = if ($b.port) { [int]$b.port } else { 3000 }
        $timeoutSec = if ($b.timeoutSec) { [int]$b.timeoutSec } else { 45 }

        $listener = $null
        $msCap = New-Object System.IO.MemoryStream
        try {
          $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, $listenPort)
          $listener.Start()
          $deadline = (Get-Date).AddSeconds($timeoutSec)
          $gotAny = $false
          $lastRx = Get-Date
          while ((Get-Date) -lt $deadline) {
            if ($listener.Pending()) {
              $cli = $listener.AcceptTcpClient()
              try {
                $st = $cli.GetStream()
                $st.ReadTimeout = 1200
                $buf = New-Object byte[] 4096
                while ($true) {
                  try {
                    $n = $st.Read($buf, 0, $buf.Length)
                    if ($n -le 0) { break }
                    $msCap.Write($buf, 0, $n)
                    $gotAny = $true
                    $lastRx = Get-Date
                  } catch { break }
                }
              } finally {
                try { $cli.Close() } catch {}
              }
            } else {
              if ($gotAny -and ((Get-Date) - $lastRx).TotalMilliseconds -ge 1500) { break }
              Start-Sleep -Milliseconds 100
            }
          }
          if ($msCap.Length -eq 0) {
            Write-JsonResponse $res 200 @{
              ok = $false
              error = "Aucune trame reçue sur 127.0.0.1:${listenPort} en ${timeoutSec}s. Dans DFS, mettez IP=127.0.0.1 puis cliquez Envoyer."
            }
          } else {
            $capBytes = $msCap.ToArray()
            $tplDir = Join-Path $env:LOCALAPPDATA 'FullTekPrintBridge'
            if (-not (Test-Path $tplDir)) { New-Item -ItemType Directory -Path $tplDir -Force | Out-Null }
            $tplFile = Join-Path $tplDir 'dibal-500-template.bin'
            [System.IO.File]::WriteAllBytes($tplFile, $capBytes)
            $b64 = [System.Convert]::ToBase64String($capBytes)
            $blkCount = [int][Math]::Ceiling($capBytes.Length / 130.0)
            Write-JsonResponse $res 200 @{
              ok = $true
              bytes = $capBytes.Length
              blocks = $blkCount
              base64 = $b64
              message = "✅ Modèle Dibal capturé ($($capBytes.Length) octets · $blkCount blocs) et sauvegardé !"
            }
          }
        } catch {
          Write-JsonResponse $res 200 @{
            ok = $false
            error = "Erreur capture port ${listenPort} : $($_.Exception.Message)"
          }
        } finally {
          try { if ($listener) { $listener.Stop() } } catch {}
        }
        continue
      }

      if ($path -eq '/scale/dibal/template/apply' -and $req.HttpMethod -eq 'POST') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = if ([string]::IsNullOrWhiteSpace($rawBody)) { @{} } else { $rawBody | ConvertFrom-Json }
        $ip = if ($b.ip) { "$($b.ip)".Trim() } else { '' }
        $rxPort = if ($b.rxPort) { [int]$b.rxPort } else { 3000 }
        $b64In = if ($b.base64) { "$($b.base64)".Trim() } else { '' }

        if ([string]::IsNullOrWhiteSpace($ip)) {
          Write-JsonResponse $res 400 @{ ok = $false; error = 'Adresse IP de la balance requise.' }
          continue
        }

        $tplBytes = $null
        if (-not [string]::IsNullOrWhiteSpace($b64In)) {
          try { $tplBytes = [System.Convert]::FromBase64String($b64In) } catch {}
        }
        if ($null -eq $tplBytes -or $tplBytes.Length -eq 0) {
          $tplFile = Join-Path (Join-Path $env:LOCALAPPDATA 'FullTekPrintBridge') 'dibal-500-template.bin'
          if (Test-Path $tplFile) {
            $tplBytes = [System.IO.File]::ReadAllBytes($tplFile)
          }
        }
        if ($null -eq $tplBytes -or $tplBytes.Length -eq 0) {
          Write-JsonResponse $res 200 @{
            ok = $false
            error = 'Aucun modèle Dibal enregistré. Capturez d''abord le modèle une fois (ou collez un modèle Base64).'
          }
          continue
        }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $sentBlocks = 0
        try {
          for ($off = 0; $off -lt $tplBytes.Length; $off += 130) {
            $chunkLen = [Math]::Min(130, $tplBytes.Length - $off)
            $tcp = New-Object System.Net.Sockets.TcpClient
            try {
              $iar = $tcp.BeginConnect($ip, $rxPort, $null, $null)
              $okConn = $iar.AsyncWaitHandle.WaitOne(3500, $false)
              if (-not ($okConn -and $tcp.Connected)) {
                throw "Connexion impossible vers ${ip}:${rxPort} (bloc #$($sentBlocks + 1))"
              }
              $tcp.EndConnect($iar)
              $st = $tcp.GetStream()
              $st.WriteTimeout = 5000
              $st.Write($tplBytes, $off, $chunkLen)
              $st.Flush()
              $sentBlocks++
              Start-Sleep -Milliseconds 160
            } finally {
              try { $tcp.Close() } catch {}
            }
            Start-Sleep -Milliseconds 180
          }
          $sw.Stop()
          Write-JsonResponse $res 200 @{
            ok = $true
            blocks = $sentBlocks
            bytes = $tplBytes.Length
            elapsedMs = [int]$sw.ElapsedMilliseconds
            message = "✅ Modèle Étiquette + MRU + EAN appliqué sur ${ip}:${rxPort} ($sentBlocks blocs · $($tplBytes.Length) octets)"
          }
        } catch {
          Write-JsonResponse $res 200 @{
            ok = $false
            error = "Erreur envoi modèle vers ${ip}:${rxPort} : $($_.Exception.Message)"
          }
        }
        continue
      }

      if ($req.HttpMethod -eq 'GET' -and $path -eq '/backup/list') {
        $baseDir = 'C:\FullTek\Backups'
        $folders = @()
        if (Test-Path -LiteralPath $baseDir) {
          $dirs = Get-ChildItem -LiteralPath $baseDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 90
          foreach ($d in $dirs) {
            $fls = Get-ChildItem -LiteralPath $d.FullName -File -ErrorAction SilentlyContinue
            $sz = 0
            if ($fls) {
              $sumObj = ($fls | Measure-Object -Property Length -Sum)
              if ($sumObj.Sum) { $sz = [long]$sumObj.Sum }
            }
            $folders += @{
              date = $d.Name
              path = $d.FullName
              fileCount = @($fls).Count
              totalBytes = $sz
              updatedAt = $d.LastWriteTime.ToString('o')
            }
          }
        }
        Write-JsonResponse $res 200 @{
          ok = $true
          baseDir = $baseDir
          folders = @($folders)
        }
        continue
      }

      if ($req.HttpMethod -eq 'POST' -and $path -eq '/backup/save-daily') {
        $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
        $rawBody = $reader.ReadToEnd()
        $reader.Close()
        $b = @{}
        if (-not [string]::IsNullOrWhiteSpace($rawBody)) {
          try {
            Add-Type -AssemblyName System.Web.Extensions -ErrorAction SilentlyContinue
            $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
            $js.MaxJsonLength = [int]::MaxValue
            $js.RecursionLimit = 100
            $b = $js.DeserializeObject($rawBody)
          } catch {
            $b = $rawBody | ConvertFrom-Json
          }
        }
        $rawDate = if ($b['date']) { "$($b['date'])".Trim() } else { (Get-Date).ToString('yyyy-MM-dd') }
        $safeDate = ($rawDate -replace '[^0-9\-]', '')
        if ([string]::IsNullOrWhiteSpace($safeDate)) { $safeDate = (Get-Date).ToString('yyyy-MM-dd') }
        $rawTenant = if ($b['tenantCode']) { "$($b['tenantCode'])".Trim() } else { 'FT' }
        $safeTenant = ($rawTenant -replace '[^a-zA-Z0-9_\-]', '')
        if ([string]::IsNullOrWhiteSpace($safeTenant)) { $safeTenant = 'FT' }

        $baseDir = 'C:\FullTek\Backups'
        $targetDir = Join-Path $baseDir (Join-Path $safeTenant $safeDate)
        if (-not (Test-Path -LiteralPath $targetDir)) {
          New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
        }

        $utf8Bom = New-Object System.Text.UTF8Encoding($true)
        $savedNames = @()
        $totalBytes = [long]0
        $filesList = @()
        if ($b['files']) { $filesList = @($b['files']) }

        foreach ($f in $filesList) {
          if (-not $f) { continue }
          $fNameRaw = if ($f -is [System.Collections.IDictionary]) { $f['name'] } else { $f.name }
          if (-not $fNameRaw) { continue }
          $rawName = [System.IO.Path]::GetFileName("$fNameRaw".Trim())
          $safeName = ($rawName -replace '[^a-zA-Z0-9._\-]', '_')
          if ([string]::IsNullOrWhiteSpace($safeName)) { continue }
          $destPath = Join-Path $targetDir $safeName
          $fContentRaw = if ($f -is [System.Collections.IDictionary]) { $f['content'] } else { $f.content }
          $content = if ($null -ne $fContentRaw) { "$fContentRaw" } else { '' }
          [System.IO.File]::WriteAllText($destPath, $content, $utf8Bom)
          $fi = New-Object System.IO.FileInfo($destPath)
          $savedNames += $safeName
          $totalBytes += $fi.Length
        }

        # Generation automatique de vrai fichier PDF A4 depuis *_PDF.html via Edge / Chrome headless
        $browserExe = $null
        $candidates = @(
          'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
          'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
          'C:\Program Files\Google\Chrome\Application\chrome.exe',
          'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
        )
        foreach ($cand in $candidates) {
          if (Test-Path -LiteralPath $cand) { $browserExe = $cand; break }
        }
        if ($browserExe) {
          foreach ($sn in @($savedNames)) {
            if ($sn -like '*_PDF.html') {
              try {
                $htmlFull = Join-Path $targetDir $sn
                $pdfName = ($sn -replace '_PDF\.html$', '.pdf')
                $pdfFull = Join-Path $targetDir $pdfName
                $fileUri = (New-Object System.Uri($htmlFull)).AbsoluteUri
                $argList = @(
                  '--headless',
                  '--disable-gpu',
                  '--no-sandbox',
                  '--no-pdf-header-footer',
                  "--print-to-pdf=`"$pdfFull`"",
                  "`"$fileUri`""
                )
                $proc = Start-Process -FilePath $browserExe -ArgumentList $argList -WindowStyle Hidden -PassThru
                if ($proc) {
                  [void]$proc.WaitForExit(15000)
                  if (-not $proc.HasExited) { try { $proc.Kill() } catch {} }
                }
                if (Test-Path -LiteralPath $pdfFull) {
                  $pdfFi = New-Object System.IO.FileInfo($pdfFull)
                  if ($pdfFi.Length -gt 500) {
                    $savedNames += $pdfName
                    $totalBytes += $pdfFi.Length
                  }
                }
              } catch {}
            }
          }
        }

        Write-JsonResponse $res 200 @{
          ok = $true
          folder = $targetDir
          savedCount = $savedNames.Count
          files = @($savedNames)
          totalBytes = $totalBytes
          savedAt = (Get-Date).ToString('o')
          message = "Sauvegarde locale enregistree dans $targetDir ($($savedNames.Count) fichier(s))"
        }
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
