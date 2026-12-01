#!/usr/bin/env node
'use strict';

/**
 * Full-Tek Resto Print Bridge (Zero-Dependency Local Windows/Linux/macOS ESC/POS Service)
 * Listens on http://127.0.0.1:19100
 * Supports:
 *   - network   : Raw TCP/IP port 9100 (Ethernet RJ45 & Wi-Fi thermal printers)
 *   - usb       : Windows RAW Spooler (winspool.Drv WritePrinter — zero dialog)
 *   - serial    : RS-232 DB9 COM1..COM20 (System.IO.Ports.SerialPort)
 *   - bluetooth : Paired Bluetooth thermal printers (auto-resolved friendly name -> port)
 */

const http = require('http');
const net = require('net');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');

const PORT = Number(process.env.FULLTEK_PRINT_PORT || 19100);
const HOST = '127.0.0.1';
const VERSION = '1.0.0';

// ---------------------------------------------------------------------------
// 1. ESC/POS Byte Builder (80mm / 58mm, CP858 French accents, Cut, Drawer, Beep)
// ---------------------------------------------------------------------------

// Map common French/Latin-1 characters to CP858 byte values
const CP858_MAP = {
  'Ç': 0x80, 'ü': 0x81, 'é': 0x82, 'â': 0x83, 'ä': 0x84, 'à': 0x85, 'ç': 0x87,
  'ê': 0x88, 'ë': 0x89, 'è': 0x8a, 'ï': 0x8b, 'î': 0x8c, 'ì': 0x8d, 'Ä': 0x8e,
  'É': 0x90, 'ô': 0x93, 'ö': 0x94, 'ò': 0x95, 'û': 0x96, 'ù': 0x97, 'ÿ': 0x98,
  'Ö': 0x99, 'Ü': 0x9a, '€': 0xd5, '°': 0xf8, 'À': 0xb7, 'Â': 0xb6, 'È': 0xd4,
  'Ê': 0xd2, 'Ë': 0xd3, 'Î': 0xd7, 'Ï': 0xd8, 'Ô': 0xe2, 'Ù': 0xeb, 'Û': 0xea,
  '«': 0xae, '»': 0xaf, '·': 0xfa, '×': 0x78, '—': 0x2d, '–': 0x2d, '’': 0x27,
  '‘': 0x27, '“': 0x22, '”': 0x22, 'œ': 0x6f, 'Œ': 0x4f,
};

function encodeTextCp858(str) {
  const bytes = [];
  for (const ch of String(str || '')) {
    const code = ch.charCodeAt(0);
    if (code === 0x0a || code === 0x0d || (code >= 0x20 && code <= 0x7e)) {
      bytes.push(code);
    } else if (CP858_MAP[ch] !== undefined) {
      bytes.push(CP858_MAP[ch]);
    } else {
      // Strip emoji / unsupported glyphs cleanly to avoid printer garbage
      const norm = ch.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
      for (const nc of norm) {
        const ncCode = nc.charCodeAt(0);
        if (ncCode >= 0x20 && ncCode <= 0x7e) bytes.push(ncCode);
      }
    }
  }
  return Buffer.from(bytes);
}

function buildEscPosBuffer({
  text = '',
  isKitchen = false,
  autoCut = true,
  openDrawer = false,
  buzzer = false,
  copies = 1,
}) {
  const chunks = [];
  const safeCopies = Math.max(1, Math.min(3, Number(copies || 1)));

  for (let c = 0; c < safeCopies; c++) {
    // ESC @ (Init) + ESC t 19 (CP858) + ESC M 0 (Large Font A 12x24) + ESC 3 26 (compact crisp spacing)
    chunks.push(Buffer.from([0x1b, 0x40, 0x1b, 0x74, 0x13, 0x1b, 0x4d, 0x00, 0x1b, 0x33, 0x1a]));

    const boldNormal = Buffer.from([0x1b, 0x45, 0x01, 0x1d, 0x21, 0x00]); // Bold Font A (dark & crisp)
    const boldTall = Buffer.from([0x1b, 0x45, 0x01, 0x1d, 0x21, 0x01]);   // Double-height Bold for headers & totals

    const lines = String(text || '').replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
    let headerHighlighted = false;
    for (const line of lines) {
      const trim = line.trim();
      let isEmphasis = false;
      if (!headerHighlighted && trim.length > 0 && !/^[=\-*_]+$/.test(trim)) {
        isEmphasis = true;
        headerHighlighted = true;
      } else if (/(TOTAL|NET A PAYER|RESTE A PAYER|MONTANT|BON |COMMANDE #|TICKET #|TABLE )/i.test(trim)) {
        isEmphasis = true;
      }
      chunks.push(isEmphasis ? boldTall : boldNormal);
      chunks.push(encodeTextCp858(`${line}\n`));
    }

    // Reset size & minimal 1 line feed (no wasted paper)
    chunks.push(Buffer.from([0x1d, 0x21, 0x00, 0x1b, 0x45, 0x00, 0x0a]));

    if (buzzer) {
      chunks.push(Buffer.from([0x1b, 0x42, 0x03, 0x02]));
    }
    if (autoCut) {
      // GS V 66 1 : Partial cut with minimal feed
      chunks.push(Buffer.from([0x1d, 0x56, 0x42, 0x01]));
    }
  }

  if (openDrawer) {
    // ESC p 0 25 250 : Kick RJ11 cash drawer pin 2
    chunks.push(Buffer.from([0x1b, 0x70, 0x00, 0x19, 0xfa]));
  }

  return Buffer.concat(chunks);
}

function buildDrawerOnlyBuffer() {
  return Buffer.from([0x1b, 0x40, 0x1b, 0x70, 0x00, 0x19, 0xfa, 0x1b, 0x70, 0x01, 0x19, 0xfa]);
}

// ---------------------------------------------------------------------------
// 2. Transports: Network TCP 9100 | Windows USB RAW | Serial DB9 / Bluetooth
// ---------------------------------------------------------------------------

function sendNetworkTcp(host, port, buffer) {
  return new Promise((resolve, reject) => {
    const cleanHost = String(host || '').trim();
    const cleanPort = Number(port || 9100) || 9100;
    if (!cleanHost) return reject(new Error('Adresse IP imprimante manquante.'));
    const sock = new net.Socket();
    let settled = false;
    const done = (err) => {
      if (settled) return;
      settled = true;
      try { sock.destroy(); } catch (_) {}
      if (err) reject(err);
      else resolve({ ok: true, transport: 'network', target: `${cleanHost}:${cleanPort}` });
    };
    sock.setTimeout(4500);
    sock.on('timeout', () => done(new Error(`Délai dépassé vers ${cleanHost}:${cleanPort}`)));
    sock.on('error', (err) => done(new Error(`Connexion impossible (${cleanHost}:${cleanPort}) : ${err.message}`)));
    sock.connect(cleanPort, cleanHost, () => {
      sock.write(buffer, () => {
        sock.end();
        setTimeout(() => done(null), 120);
      });
    });
  });
}

function runPowerShell(script) {
  return new Promise((resolve, reject) => {
    const encoded = Buffer.from(script, 'utf16le').toString('base64');
    execFile(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', encoded],
      { timeout: 15000, maxBuffer: 2 * 1024 * 1024 },
      (err, stdout, stderr) => {
        if (err) {
          return reject(new Error((stderr || err.message || 'Erreur PowerShell').trim()));
        }
        resolve(String(stdout || '').trim());
      }
    );
  });
}

async function sendWindowsRawUsb(printerName, buffer) {
  const cleanName = String(printerName || '').trim();
  if (!cleanName) throw new Error('Nom de l’imprimante USB manquant.');
  const tmpFile = path.join(os.tmpdir(), `ft_raw_${Date.now()}_${Math.random().toString(36).slice(2)}.bin`);
  fs.writeFileSync(tmpFile, buffer);
  const safePrinter = cleanName.replace(/'/g, "''");
  const safeFile = tmpFile.replace(/'/g, "''");
  const ps = `
$ErrorActionPreference = 'Stop'
$code = @"
using System;
using System.IO;
using System.Runtime.InteropServices;
public class FtRawPrint {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Ansi)]
  public class DOCINFOA {
    [MarshalAs(UnmanagedType.LPStr)] public string pDocName;
    [MarshalAs(UnmanagedType.LPStr)] public string pOutputFile;
    [MarshalAs(UnmanagedType.LPStr)] public string pDataType;
  }
  [DllImport("winspool.Drv", EntryPoint="OpenPrinterA", SetLastError=true, CharSet=CharSet.Ansi)]
  public static extern bool OpenPrinter(string szPrinter, out IntPtr hPrinter, IntPtr pd);
  [DllImport("winspool.Drv", EntryPoint="ClosePrinter", SetLastError=true)]
  public static extern bool ClosePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="StartDocPrinterA", SetLastError=true, CharSet=CharSet.Ansi)]
  public static extern bool StartDocPrinter(IntPtr hPrinter, int level, [In, MarshalAs(UnmanagedType.LPStruct)] DOCINFOA di);
  [DllImport("winspool.Drv", EntryPoint="EndDocPrinter", SetLastError=true)]
  public static extern bool EndDocPrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="StartPagePrinter", SetLastError=true)]
  public static extern bool StartPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="EndPagePrinter", SetLastError=true)]
  public static extern bool EndPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.Drv", EntryPoint="WritePrinter", SetLastError=true)]
  public static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, int dwCount, out int dwWritten);

  public static void SendFile(string printerName, string filePath) {
    byte[] bytes = File.ReadAllBytes(filePath);
    IntPtr hPrinter = IntPtr.Zero;
    if (!OpenPrinter(printerName, out hPrinter, IntPtr.Zero))
      throw new Exception("Impossible d'ouvrir l'imprimante: " + printerName);
    try {
      DOCINFOA di = new DOCINFOA();
      di.pDocName = "FullTek POS Ticket";
      di.pDataType = "RAW";
      if (!StartDocPrinter(hPrinter, 1, di)) throw new Exception("StartDocPrinter echoue");
      try {
        StartPagePrinter(hPrinter);
        IntPtr pUnmanagedBytes = Marshal.AllocCoTaskMem(bytes.Length);
        try {
          Marshal.Copy(bytes, 0, pUnmanagedBytes, bytes.Length);
          int written = 0;
          if (!WritePrinter(hPrinter, pUnmanagedBytes, bytes.Length, out written))
            throw new Exception("WritePrinter echoue");
        } finally {
          Marshal.FreeCoTaskMem(pUnmanagedBytes);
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
Add-Type -TypeDefinition $code -Language CSharp
[FtRawPrint]::SendFile('${safePrinter}', '${safeFile}')
Write-Output 'OK'
`;
  try {
    await runPowerShell(ps);
    return { ok: true, transport: 'usb', target: cleanName };
  } finally {
    try { fs.unlinkSync(tmpFile); } catch (_) {}
  }
}

async function sendSerialCom(comPort, baudRate, buffer) {
  const cleanPort = String(comPort || '').trim().toUpperCase();
  if (!cleanPort) throw new Error('Port COM (DB9 / Bluetooth) manquant.');
  const safeBaud = Number(baudRate || 9600) || 9600;
  const tmpFile = path.join(os.tmpdir(), `ft_com_${Date.now()}_${Math.random().toString(36).slice(2)}.bin`);
  fs.writeFileSync(tmpFile, buffer);
  const safePort = cleanPort.replace(/'/g, "''");
  const safeFile = tmpFile.replace(/'/g, "''");
  const ps = `
$ErrorActionPreference = 'Stop'
$bytes = [System.IO.File]::ReadAllBytes('${safeFile}')
$sp = New-Object System.IO.Ports.SerialPort '${safePort}', ${safeBaud}, 'None', 8, 'One'
$sp.WriteTimeout = 4000
$sp.Open()
try {
  $sp.Write($bytes, 0, $bytes.Length)
  Start-Sleep -Milliseconds 120
} finally {
  $sp.Close()
  $sp.Dispose()
}
Write-Output 'OK'
`;
  try {
    await runPowerShell(ps);
    return { ok: true, transport: 'serial', target: `${cleanPort}@${safeBaud}` };
  } finally {
    try { fs.unlinkSync(tmpFile); } catch (_) {}
  }
}

async function discoverPrinters() {
  if (process.platform !== 'win32') {
    return { usbPrinters: [], serialPorts: [], bluetoothPrinters: [] };
  }
  const ps = `
$ErrorActionPreference = 'SilentlyContinue'
$usb = @()
try {
  $printers = Get-Printer | Select-Object Name, PortName, DriverName, PrinterStatus
  foreach ($p in $printers) {
    $usb += @{ name = "$($p.Name)"; port = "$($p.PortName)"; driver = "$($p.DriverName)"; status = "$($p.PrinterStatus)" }
  }
} catch {}

$serial = @()
$bt = @()
try {
  $pnp = Get-CimInstance Win32_PnPEntity | Where-Object { $_.Name -match '\\(COM\\d+\\)' }
  foreach ($d in $pnp) {
    if ($d.Name -match '\\((COM\\d+)\\)') {
      $com = $Matches[1]
      $isBt = ($d.Name -match 'Bluetooth') -or ($d.PNPDeviceID -match 'BTHENUM')
      if ($isBt) {
        $bt += @{ name = "$($d.Name)"; port = $com }
      } else {
        $serial += @{ name = "$($d.Name)"; port = $com }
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
      $serial += @{ name = "Port Série $rp"; port = $rp }
    }
  }
} catch {}

@{ usbPrinters = $usb; serialPorts = $serial; bluetoothPrinters = $bt } | ConvertTo-Json -Depth 4 -Compress
`;
  try {
    const out = await runPowerShell(ps);
    if (!out) return { usbPrinters: [], serialPorts: [], bluetoothPrinters: [] };
    const parsed = JSON.parse(out);
    const toArr = (v) => (Array.isArray(v) ? v : v ? [v] : []);
    return {
      usbPrinters: toArr(parsed.usbPrinters),
      serialPorts: toArr(parsed.serialPorts),
      bluetoothPrinters: toArr(parsed.bluetoothPrinters),
    };
  } catch (e) {
    return { usbPrinters: [], serialPorts: [], bluetoothPrinters: [], error: e.message };
  }
}

// ---------------------------------------------------------------------------
// 3. HTTP Server with CORS + Chrome Private Network Access (HTTPS -> 127.0.0.1)
// ---------------------------------------------------------------------------

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Allow-Private-Network': 'true',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 2 * 1024 * 1024) {
        reject(new Error('Payload trop volumineux'));
        req.destroy();
      }
    });
    req.on('end', () => {
      if (!data.trim()) return resolve({});
      try { resolve(JSON.parse(data)); } catch (e) { reject(new Error('JSON invalide')); }
    });
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
      'Access-Control-Allow-Private-Network': 'true',
      'Access-Control-Max-Age': '86400',
    });
    res.end();
    return;
  }

  const pathname = (req.url || '/').split('?')[0];

  try {
    if (req.method === 'GET' && (pathname === '/' || pathname === '/health')) {
      sendJson(res, 200, {
        ok: true,
        service: 'Full-Tek Print Bridge',
        version: VERSION,
        platform: process.platform,
        port: PORT,
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/printers') {
      const info = await discoverPrinters();
      sendJson(res, 200, { ok: true, ...info });
      return;
    }

    if (req.method === 'POST' && pathname === '/drawer') {
      const b = await readJsonBody(req);
      const type = String(b.type || 'usb').toLowerCase();
      const target = String(b.target || '').trim();
      const port = Number(b.port || (type === 'network' ? 9100 : 9600));
      const buf = buildDrawerOnlyBuffer();
      let result;
      if (type === 'network') {
        result = await sendNetworkTcp(target, port, buf);
      } else if (type === 'serial' || type === 'bluetooth') {
        result = await sendSerialCom(target, port, buf);
      } else {
        result = await sendWindowsRawUsb(target, buf);
      }
      sendJson(res, 200, { ok: true, drawer: true, ...result });
      return;
    }

    if (req.method === 'POST' && pathname === '/print') {
      const b = await readJsonBody(req);
      const type = String(b.type || 'usb').toLowerCase();
      const target = String(b.target || '').trim();
      const port = Number(b.port || (type === 'network' ? 9100 : 9600));
      const buf = buildEscPosBuffer({
        text: String(b.text || ''),
        isKitchen: Boolean(b.isKitchen),
        autoCut: b.autoCut !== false,
        openDrawer: Boolean(b.openDrawer),
        buzzer: Boolean(b.buzzer),
        copies: Number(b.copies || 1),
      });

      let result;
      if (type === 'network') {
        result = await sendNetworkTcp(target, port, buf);
      } else if (type === 'serial' || type === 'bluetooth') {
        result = await sendSerialCom(target, port, buf);
      } else {
        result = await sendWindowsRawUsb(target, buf);
      }
      sendJson(res, 200, { ok: true, bytes: buf.length, ...result });
      return;
    }

    sendJson(res, 404, { ok: false, error: 'Route inconnue' });
  } catch (err) {
    sendJson(res, 500, { ok: false, error: err?.message || String(err) });
  }
});

server.listen(PORT, HOST, () => {
  console.log(`[Full-Tek Print Bridge v${VERSION}] Actif sur http://${HOST}:${PORT}`);
  console.log('Pret pour impression directe ESC/POS sans apercu (USB, Reseau RJ45/Wi-Fi, Serie DB9, Bluetooth).');
});
