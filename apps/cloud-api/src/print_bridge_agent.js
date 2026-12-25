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
const HOST = process.env.FULLTEK_PRINT_HOST || '0.0.0.0';
const VERSION = '2.7.2-offline-lan-erp';

function getLanIps() {
  const ips = [];
  const nets = os.networkInterfaces();
  for (const list of Object.values(nets)) {
    for (const addr of list || []) {
      if (addr && addr.family === 'IPv4' && !addr.internal && addr.address) {
        ips.push(addr.address);
      }
    }
  }
  return ips;
}

const DATA_DIR = process.env.LOCALAPPDATA
  ? path.join(process.env.LOCALAPPDATA, 'FullTekPrintBridge')
  : path.join(os.homedir(), '.fulltek-print-bridge');
const LAN_STATE_FILE = path.join(DATA_DIR, 'lan-state.json');
const PRINTER_CFG_FILE = path.join(DATA_DIR, 'printers-config.json');

// Optional offline POS Web bundle directory (allows tablets to open http://<IP>:19100/pos/ without Internet)
const POS_WEB_DIR = [
  path.join(__dirname, 'pos-web'),
  path.join(__dirname, '..', 'fulltek_pos', 'dist_web'),
].find((p) => fs.existsSync(path.join(p, 'index.html'))) || null;

let lanStoreByTenant = {};
try {
  if (fs.existsSync(LAN_STATE_FILE)) {
    lanStoreByTenant = JSON.parse(fs.readFileSync(LAN_STATE_FILE, 'utf8')) || {};
  }
} catch (_) {
  lanStoreByTenant = {};
}

function saveLanStore() {
  try {
    fs.mkdirSync(DATA_DIR, { recursive: true });
    fs.writeFileSync(LAN_STATE_FILE, JSON.stringify(lanStoreByTenant), 'utf8');
  } catch (_) {}
}

function getTenantLanBucket(tenantCode) {
  const key = String(tenantCode || 'default').trim().toLowerCase() || 'default';
  if (!lanStoreByTenant[key]) {
    lanStoreByTenant[key] = {
      rev: 0,
      updatedAt: new Date().toISOString(),
      updatedBy: '',
      openOrders: [],
      tables: [],
      kdsTickets: [],
      closedOrderIds: [],
    };
  }
  return lanStoreByTenant[key];
}

function mergeLanPush(tenantCode, body) {
  const bucket = getTenantLanBucket(tenantCode);
  const closedSet = new Set(Array.isArray(bucket.closedOrderIds) ? bucket.closedOrderIds : []);
  for (const cid of Array.isArray(body.closedOrderIds) ? body.closedOrderIds : []) {
    if (cid) closedSet.add(String(cid));
  }
  // Keep last 500 closed IDs
  const closedList = Array.from(closedSet).slice(-500);
  const closedLookup = new Set(closedList);

  // Merge openOrders by id (skip closed orders)
  const ordersById = new Map();
  for (const o of Array.isArray(bucket.openOrders) ? bucket.openOrders : []) {
    if (o && o.id && !closedLookup.has(String(o.id))) {
      ordersById.set(String(o.id), o);
    }
  }
  for (const o of Array.isArray(body.openOrders) ? body.openOrders : []) {
    if (!o || !o.id || closedLookup.has(String(o.id))) continue;
    const id = String(o.id);
    const existing = ordersById.get(id);
    const incomingItems = Array.isArray(o.items) ? o.items : [];
    const existingItems = existing && Array.isArray(existing.items) ? existing.items : [];
    if (!existing) {
      if (incomingItems.length > 0) ordersById.set(id, o);
    } else {
      const inTs = Date.parse(o.updatedAt || o.createdAt || '') || 0;
      const exTs = Date.parse(existing.updatedAt || existing.createdAt || '') || 0;
      if (incomingItems.length >= existingItems.length || inTs >= exTs) {
        ordersById.set(id, o);
      }
    }
  }
  const mergedOrders = Array.from(ordersById.values());

  // Merge tables by id, reconciling with mergedOrders
  const tablesById = new Map();
  for (const t of Array.isArray(bucket.tables) ? bucket.tables : []) {
    if (t && t.id) tablesById.set(String(t.id), { ...t });
  }
  for (const t of Array.isArray(body.tables) ? body.tables : []) {
    if (t && t.id) tablesById.set(String(t.id), { ...(tablesById.get(String(t.id)) || {}), ...t });
  }
  const openOrderByTableId = new Map();
  for (const o of mergedOrders) {
    if (o.tableId) openOrderByTableId.set(String(o.tableId), o);
  }
  for (const [tid, tbl] of tablesById.entries()) {
    const activeOrd = openOrderByTableId.get(tid);
    if (activeOrd) {
      tbl.status = 'occupied';
      tbl.activeOrderId = activeOrd.id;
      tbl.serverName = activeOrd.serverName || activeOrd.staffName || tbl.serverName;
    } else if (tbl.activeOrderId && closedLookup.has(String(tbl.activeOrderId))) {
      tbl.status = 'free';
      tbl.activeOrderId = null;
      tbl.serverName = null;
    }
  }
  const mergedTables = Array.from(tablesById.values());

  // Merge kdsTickets by id (status progression: preparing -> ready -> served)
  const statusRank = { pending: 0, preparing: 1, ready: 2, served: 3 };
  const kdsById = new Map();
  for (const k of Array.isArray(bucket.kdsTickets) ? bucket.kdsTickets : []) {
    if (k && k.id) kdsById.set(String(k.id), k);
  }
  for (const k of Array.isArray(body.kdsTickets) ? body.kdsTickets : []) {
    if (!k || !k.id) continue;
    const id = String(k.id);
    const ex = kdsById.get(id);
    if (!ex || (statusRank[k.status] ?? 1) >= (statusRank[ex.status] ?? 1)) {
      kdsById.set(id, k);
    }
  }
  const mergedKds = Array.from(kdsById.values()).slice(-120);

  bucket.rev = (bucket.rev || 0) + 1;
  bucket.updatedAt = new Date().toISOString();
  bucket.updatedBy = String(body.deviceName || body.deviceId || 'POS');
  bucket.openOrders = mergedOrders;
  bucket.tables = mergedTables;
  bucket.kdsTickets = mergedKds;
  bucket.closedOrderIds = closedList;
  saveLanStore();
  return bucket;
}

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
};

function tryServePosStatic(req, res, pathname) {
  if (!POS_WEB_DIR) return false;
  if (pathname === '/pos') {
    res.writeHead(302, { Location: '/pos/' });
    res.end();
    return true;
  }
  if (!pathname.startsWith('/pos/')) return false;
  let rel = pathname.slice('/pos/'.length) || 'index.html';
  rel = decodeURIComponent(rel).replace(/\.\./g, '');
  let filePath = path.join(POS_WEB_DIR, rel);
  if (!fs.existsSync(filePath) || fs.statSync(filePath).isDirectory()) {
    filePath = path.join(POS_WEB_DIR, 'index.html');
  }
  const ext = path.extname(filePath).toLowerCase();
  const mime = MIME_TYPES[ext] || 'application/octet-stream';
  try {
    const data = fs.readFileSync(filePath);
    res.writeHead(200, {
      'Content-Type': mime,
      'Cache-Control': ext === '.html' ? 'no-cache' : 'public, max-age=3600',
    });
    res.end(data);
    return true;
  } catch (_) {
    return false;
  }
}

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
  includeBarcodeQr = true,
}) {
  const chunks = [];
  const safeCopies = Math.max(1, Math.min(3, Number(copies || 1)));

  for (let c = 0; c < safeCopies; c++) {
    // ESC @ (Init) + ESC t 19 (CP858) + ESC M 0 (Font A 12x24) + ESC 3 22 (tight eco-paper spacing)
    chunks.push(Buffer.from([0x1b, 0x40, 0x1b, 0x74, 0x13, 0x1b, 0x4d, 0x00, 0x1b, 0x33, 0x16]));

    const boldNormal = Buffer.from([0x1b, 0x45, 0x01, 0x1d, 0x21, 0x00]); // Bold Font A (dark & compact)
    const boldTall = Buffer.from([0x1b, 0x45, 0x01, 0x1d, 0x21, 0x01]);   // Double-height Bold ONLY on TOTAL

    const lines = String(text || '').replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
    for (const line of lines) {
      const trim = line.trim();
      if (!trim) continue;
      const isEmphasis = /^(TOTAL|NET A PAYER|RESTE A PAYER)/i.test(trim);
      chunks.push(isEmphasis ? boldTall : boldNormal);
      chunks.push(encodeTextCp858(`${line}\n`));
    }

    // Native ESC/POS Code-128B + QR Code sur les tickets caisse (si activé dans Paramétrage)
    if (!isKitchen && includeBarcodeQr) {
      const m = String(text || '').match(/(?:[A-Z]{1,6}\d*-\d+|#\d+)/i);
      const rawCode = (m && m[0] ? m[0] : 'FT-TICKET').replace('#', 'T-').toUpperCase();
      const codeBytes = Buffer.from(`{B${rawCode}`, 'ascii');
      const qrData = Buffer.from(`FULLTEK|TICKET|${rawCode}`, 'utf8');
      const qrLen = qrData.length + 3;
      const pL = qrLen & 0xff;
      const pH = (qrLen >> 8) & 0xff;
      chunks.push(Buffer.from([
        0x1b, 0x61, 0x01, // ESC a 1 : Center
        0x1d, 0x48, 0x02, // GS H 2 : HRI below barcode
        0x1d, 0x68, 0x30, // GS h 48 : Height
        0x1d, 0x77, 0x02, // GS w 2 : Module width
        0x1d, 0x6b, 0x49, codeBytes.length, // GS k 73 (Code 128)
      ]));
      chunks.push(codeBytes);
      chunks.push(Buffer.from([0x0a]));
      // ESC/POS QR Code (Model 2, size 6, EC Level M)
      chunks.push(Buffer.from([
        0x0a,
        0x1d, 0x28, 0x6b, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00,
        0x1d, 0x28, 0x6b, 0x03, 0x00, 0x31, 0x43, 0x06,
        0x1d, 0x28, 0x6b, 0x03, 0x00, 0x31, 0x45, 0x31,
        0x1d, 0x28, 0x6b, pL, pH, 0x31, 0x50, 0x30,
      ]));
      chunks.push(qrData);
      chunks.push(Buffer.from([
        0x1d, 0x28, 0x6b, 0x03, 0x00, 0x31, 0x51, 0x30, // Print QR
        0x0a,
        0x1b, 0x61, 0x00, // ESC a 0 : Left align
      ]));
    }

    // Reset size & 3 minimal feeds so paper clears cutter cleanly
    chunks.push(Buffer.from([0x1d, 0x21, 0x00, 0x1b, 0x45, 0x00, 0x0a, 0x0a, 0x0a]));

    if (buzzer) {
      chunks.push(Buffer.from([0x1b, 0x42, 0x03, 0x02]));
    }
    if (autoCut) {
      // GS V 66 0 : Standard Epson Partial Auto-Cut
      chunks.push(Buffer.from([0x1d, 0x56, 0x42, 0x00]));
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

let _printersCache = null;
let _printersCacheAt = 0;
let _printersInFlight = null;

async function discoverPrintersCached(forceRefresh = false) {
  const now = Date.now();
  if (!forceRefresh && _printersCache && (now - _printersCacheAt) < 30000) {
    return _printersCache;
  }
  if (_printersInFlight) {
    // If we already have a cached snapshot, return it immediately while refresh finishes in background
    if (_printersCache && !forceRefresh) return _printersCache;
    return _printersInFlight;
  }
  _printersInFlight = discoverPrinters()
    .then((res) => {
      if (!res.error || !_printersCache) {
        _printersCache = res;
        _printersCacheAt = Date.now();
      }
      return _printersCache || res;
    })
    .finally(() => {
      _printersInFlight = null;
    });
  return _printersInFlight;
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

  const parsedUrl = new URL(req.url || '/', `http://127.0.0.1:${PORT}`);
  const pathname = parsedUrl.pathname;

  try {
    if (req.method === 'GET' && tryServePosStatic(req, res, pathname)) {
      return;
    }

    if (req.method === 'GET' && (pathname === '/' || pathname === '/health')) {
      const lanIps = getLanIps();
      sendJson(res, 200, {
        ok: true,
        service: 'Full-Tek Print Bridge & LAN Relay',
        version: VERSION,
        platform: process.platform,
        port: PORT,
        lanRelay: true,
        lanIps,
        posWebAvailable: Boolean(POS_WEB_DIR),
      });
      return;
    }

    if (pathname === '/config') {
      if (req.method === 'GET') {
        if (fs.existsSync(PRINTER_CFG_FILE)) {
          try {
            const raw = JSON.parse(fs.readFileSync(PRINTER_CFG_FILE, 'utf8'));
            sendJson(res, 200, raw);
            return;
          } catch (_) {}
        }
        sendJson(res, 200, { ok: true, empty: true });
        return;
      }
      if (req.method === 'POST') {
        const b = await readJsonBody(req);
        fs.mkdirSync(DATA_DIR, { recursive: true });
        fs.writeFileSync(PRINTER_CFG_FILE, JSON.stringify(b), 'utf8');
        sendJson(res, 200, { ok: true, saved: true });
        return;
      }
    }

    if (req.method === 'GET' && pathname === '/lan/state') {
      const tenant = parsedUrl.searchParams.get('tenant') || 'default';
      const since = Number(parsedUrl.searchParams.get('since') || -1);
      const bucket = getTenantLanBucket(tenant);
      if (since >= 0 && since === bucket.rev) {
        sendJson(res, 200, { ok: true, unchanged: true, rev: bucket.rev });
        return;
      }
      sendJson(res, 200, {
        ok: true,
        rev: bucket.rev,
        updatedAt: bucket.updatedAt,
        updatedBy: bucket.updatedBy,
        openOrders: bucket.openOrders,
        tables: bucket.tables,
        kdsTickets: bucket.kdsTickets,
        closedOrderIds: bucket.closedOrderIds,
        lanIps: getLanIps(),
      });
      return;
    }

    if (req.method === 'POST' && pathname === '/lan/push') {
      const b = await readJsonBody(req);
      const tenant = b.tenantCode || parsedUrl.searchParams.get('tenant') || 'default';
      const merged = mergeLanPush(tenant, b);
      sendJson(res, 200, {
        ok: true,
        rev: merged.rev,
        updatedAt: merged.updatedAt,
        updatedBy: merged.updatedBy,
        openOrders: merged.openOrders,
        tables: merged.tables,
        kdsTickets: merged.kdsTickets,
        closedOrderIds: merged.closedOrderIds,
      });
      return;
    }

    if (req.method === 'POST' && pathname === '/lan/reset') {
      const b = await readJsonBody(req);
      const key = String(b.tenantCode || 'default').trim().toLowerCase() || 'default';
      lanStoreByTenant[key] = {
        rev: (lanStoreByTenant[key]?.rev || 0) + 1,
        updatedAt: new Date().toISOString(),
        updatedBy: 'RESET',
        openOrders: [],
        tables: [],
        kdsTickets: [],
        closedOrderIds: [],
      };
      saveLanStore();
      sendJson(res, 200, { ok: true, rev: lanStoreByTenant[key].rev });
      return;
    }

    if (req.method === 'GET' && pathname === '/printers') {
      const force = parsedUrl.searchParams.get('refresh') === '1';
      const info = await discoverPrintersCached(force);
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
        includeBarcodeQr: b.includeBarcodeQr !== false,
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

    // ── Local Loopback -> Master LAN Relay Proxy (bypasses browser HTTPS -> HTTP LAN Mixed Content) ──
    if (req.method === 'POST' && pathname === '/lan/proxy') {
      const b = await readJsonBody(req);
      const targetMethod = String(b.method || 'GET').toUpperCase();
      const targetUrl = String(b.url || '').trim();
      if (!/^http:\/\/(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|127\.0\.0\.1|localhost)/i.test(targetUrl)) {
        sendJson(res, 400, { ok: false, error: 'URL LAN privee requise.' });
        return;
      }
      let parsedTarget;
      try {
        parsedTarget = new URL(targetUrl);
      } catch {
        sendJson(res, 400, { ok: false, error: 'URL LAN invalide.' });
        return;
      }
      const outBody = typeof b.body === 'string' ? b.body : (b.body != null ? JSON.stringify(b.body) : null);
      const proxyRes = await new Promise((resolve) => {
        const reqOut = http.request(
          {
            hostname: parsedTarget.hostname,
            port: Number(parsedTarget.port || 19100),
            path: parsedTarget.pathname + parsedTarget.search,
            method: targetMethod,
            timeout: 5000,
            headers: outBody
              ? {
                  'Content-Type': 'application/json; charset=utf-8',
                  'Content-Length': Buffer.byteLength(outBody, 'utf8'),
                  Connection: 'close',
                }
              : { Connection: 'close' },
          },
          (r) => {
            let chunks = '';
            r.setEncoding('utf8');
            r.on('data', (c) => { chunks += c; });
            r.on('end', () => resolve({ status: r.statusCode || 200, text: chunks }));
          },
        );
        reqOut.on('timeout', () => {
          reqOut.destroy();
          resolve({ status: 502, text: JSON.stringify({ ok: false, error: `Timeout vers ${targetUrl}` }) });
        });
        reqOut.on('error', (e) => {
          resolve({ status: 502, text: JSON.stringify({ ok: false, error: `Relais LAN injoignable (${e.code || e.message})` }) });
        });
        if (outBody && targetMethod === 'POST') reqOut.write(outBody, 'utf8');
        reqOut.end();
      });
      res.writeHead(proxyRes.status, {
        'Content-Type': 'application/json; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Private-Network': 'true',
      });
      res.end(proxyRes.text);
      return;
    }

    // ── Direct Network Scale Driver (Dibal TCP 3000/3001 & DWS HTTP / Rongta / Aclas) ──
    if (req.method === 'POST' && pathname === '/scale/test') {
      const b = await readJsonBody(req);
      const ip = String(b.ip || '').trim();
      const rxPort = Number(b.rxPort || 3000);
      if (!ip) {
        sendJson(res, 400, { ok: false, error: 'Adresse IP de la balance requise.' });
        return;
      }
      const started = Date.now();
      const resTest = await new Promise((resolve) => {
        const sock = new net.Socket();
        let settled = false;
        const finish = (payload) => {
          if (settled) return;
          settled = true;
          try { sock.destroy(); } catch {}
          resolve(payload);
        };
        sock.setTimeout(2800);
        sock.once('connect', () => {
          finish({
            ok: true,
            reachable: true,
            latencyMs: Date.now() - started,
            message: `Balance joignable sur ${ip}:${rxPort} (${Date.now() - started} ms)`,
          });
        });
        sock.once('timeout', () => {
          finish({
            ok: false,
            reachable: false,
            error: `Délai dépassé (2.8s) vers ${ip}:${rxPort}. Vérifiez câble RJ45, IP fixe et port RX TCP=${rxPort} sur la balance.`,
          });
        });
        sock.once('error', (e) => {
          finish({
            ok: false,
            reachable: false,
            error: `Connexion impossible vers ${ip}:${rxPort} (${e.code || e.message})`,
          });
        });
        sock.connect(rxPort, ip);
      });
      sendJson(res, resTest.ok ? 200 : 502, resTest);
      return;
    }

    if (req.method === 'POST' && pathname === '/scale/dibal/push') {
      const b = await readJsonBody(req);
      const ip = String(b.ip || '').trim();
      const rxPort = Number(b.rxPort || 3000);
      const txPort = Number(b.txPort || 3001);
      const protocol = String(b.protocol || 'TCP_RAW').toUpperCase();
      const scaleGroup = String(b.scaleGroup || '00').padStart(2, '0').slice(-2);
      const eanPrefix = String(b.eanPrefix || '22').padStart(2, '0').slice(-2);
      const articles = Array.isArray(b.articles) ? b.articles : [];
      if (!ip) {
        sendJson(res, 400, { ok: false, error: 'Adresse IP de la balance requise.' });
        return;
      }
      if (articles.length === 0) {
        sendJson(res, 400, { ok: false, error: 'Aucun article pesé (PLU) à envoyer.' });
        return;
      }
      const started = Date.now();

      const sanitizeAscii = (s, maxLen) =>
        String(s || '')
          .normalize('NFD')
          .replace(/[\u0300-\u036f]/g, '')
          .replace(/[^\x20-\x7E]/g, ' ')
          .replace(/\s+/g, ' ')
          .trim()
          .slice(0, maxLen)
          .padEnd(maxLen, ' ');

      const buildDibalH2Frame = (art) => {
        const plu = String(art.plu || '1').replace(/\D/g, '').padStart(5, '0').slice(-5);
        const name1 = sanitizeAscii(art.nameFr || art.name || 'ARTICLE', 24);
        const priceInt = Math.max(0, Math.round(Number(art.priceMru || 0) * 100));
        const priceStr = String(priceInt).padStart(7, '0').slice(-7);
        const promoInt = Math.max(0, Math.round(Number(art.promoPriceMru || 0) * 100));
        const promoStr = String(promoInt).padStart(7, '0').slice(-7);
        const unitType = art.isWeighed === false ? '1' : '0'; // 0 = kg, 1 = pièce
        const section = String(art.section || '01').replace(/\D/g, '').padStart(2, '0').slice(-2);
        const dlcDays = String(Math.max(0, Math.min(999, Number(art.dlcDays || 0)))).padStart(3, '0');
        const body = `${scaleGroup}H2${plu}${name1}${priceStr}${promoStr}${unitType}${section}${eanPrefix}${dlcDays}`;
        let xor = 0;
        for (let i = 0; i < body.length; i++) xor ^= body.charCodeAt(i);
        const chk = xor.toString(16).toUpperCase().padStart(2, '0');
        return `${body}${chk}\r\n`;
      };

      if (protocol === 'DWS_HTTP') {
        const dwsPort = Number(b.rxPort || 80);
        const payload = JSON.stringify({
          scaleGroup,
          eanPrefix,
          articles: articles.map((a) => ({
            plu: String(a.plu || '').replace(/\D/g, '').padStart(5, '0'),
            name: String(a.nameFr || a.name || '').trim(),
            price: Number(a.priceMru || 0),
            promoPrice: Number(a.promoPriceMru || 0),
            isWeighed: a.isWeighed !== false,
            dlcDays: Number(a.dlcDays || 0),
          })),
        });
        const httpRes = await new Promise((resolve) => {
          const reqOut = http.request(
            {
              host: ip,
              port: dwsPort,
              path: '/api/plu/batch',
              method: 'POST',
              timeout: 4500,
              headers: {
                'Content-Type': 'application/json',
                'Content-Length': Buffer.byteLength(payload),
              },
            },
            (r) => {
              let bodyOut = '';
              r.on('data', (c) => { bodyOut += c.toString(); });
              r.on('end', () => {
                resolve({
                  ok: r.statusCode >= 200 && r.statusCode < 300,
                  statusCode: r.statusCode,
                  sentCount: articles.length,
                  protocol: 'DWS_HTTP',
                  elapsedMs: Date.now() - started,
                  response: bodyOut.slice(0, 200),
                });
              });
            }
          );
          reqOut.on('timeout', () => {
            reqOut.destroy();
            resolve({ ok: false, error: `Timeout DWS HTTP vers ${ip}:${dwsPort}` });
          });
          reqOut.on('error', (e) => {
            resolve({ ok: false, error: `Erreur DWS HTTP vers ${ip}:${dwsPort} (${e.code || e.message})` });
          });
          reqOut.write(payload);
          reqOut.end();
        });
        sendJson(res, httpRes.ok ? 200 : 502, httpRes);
        return;
      }

      // Default: Direct TCP/IP socket stream (Dibal RX Port 3000 / TX Port 3001)
      const frames = articles.map(buildDibalH2Frame);
      const rawBuf = Buffer.from(frames.join(''), 'ascii');
      const tcpRes = await new Promise((resolve) => {
        const sock = new net.Socket();
        let settled = false;
        let ackStatus = 'SENT';
        const finish = (payload) => {
          if (settled) return;
          settled = true;
          try { sock.destroy(); } catch {}
          resolve(payload);
        };
        sock.setTimeout(5000);
        sock.once('connect', () => {
          sock.write(rawBuf, () => {
            // Wait briefly for optional inline ACK (0x06) / NACK (0x15)
            setTimeout(() => {
              finish({
                ok: ackStatus !== 'NACK',
                sentCount: articles.length,
                bytes: rawBuf.length,
                ackStatus,
                rxPort,
                txPort,
                protocol: 'TCP_RAW',
                elapsedMs: Date.now() - started,
                message: `${articles.length} article(s) PLU envoyés vers ${ip}:${rxPort} (${ackStatus})`,
              });
            }, 350);
          });
        });
        sock.on('data', (chunk) => {
          if (chunk.includes(0x06)) ackStatus = 'ACK_OK';
          else if (chunk.includes(0x15)) ackStatus = 'NACK';
        });
        sock.once('timeout', () => {
          finish({
            ok: false,
            error: `Timeout TCP vers ${ip}:${rxPort}. Vérifiez que la balance est allumée et sur le même réseau LAN.`,
          });
        });
        sock.once('error', (e) => {
          finish({
            ok: false,
            error: `Erreur TCP vers ${ip}:${rxPort} (${e.code || e.message})`,
          });
        });
        sock.connect(rxPort, ip);
      });
      sendJson(res, tcpRes.ok ? 200 : 502, tcpRes);
      return;
    }

    if (req.method === 'POST' && pathname === '/system/minimize') {
      const addr = String(req.socket?.remoteAddress || '');
      const isLocal = addr === '127.0.0.1' || addr === '::1' || addr === '::ffff:127.0.0.1';
      if (!isLocal) {
        sendJson(res, 403, { ok: false, error: 'Action locale uniquement.' });
        return;
      }
      if (process.platform === 'win32') {
        const ps = 'Add-Type -Name W -Namespace N -MemberDefinition "[DllImport(\\"user32.dll\\")] public static extern IntPtr GetForegroundWindow(); [DllImport(\\"user32.dll\\")] public static extern bool ShowWindow(IntPtr h, int n);"; $h = [N.W]::GetForegroundWindow(); [N.W]::ShowWindow($h, 6) | Out-Null';
        execFile('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', ps], () => {});
      }
      sendJson(res, 200, { ok: true, minimized: true });
      return;
    }

    if (req.method === 'POST' && pathname === '/system/shutdown') {
      const addr = String(req.socket?.remoteAddress || '');
      const isLocal = addr === '127.0.0.1' || addr === '::1' || addr === '::ffff:127.0.0.1';
      if (!isLocal) {
        sendJson(res, 403, { ok: false, error: 'Arrêt autorisé uniquement depuis le PC local.' });
        return;
      }
      if (process.platform === 'win32') {
        execFile('shutdown', ['/s', '/t', '3', '/c', 'Arrêt demandé depuis Full-Tek Resto POS'], () => {});
      }
      sendJson(res, 200, { ok: true, shuttingDown: true });
      return;
    }

    sendJson(res, 404, { ok: false, error: 'Route inconnue' });
  } catch (err) {
    sendJson(res, 500, { ok: false, error: err?.message || String(err) });
  }
});

server.listen(PORT, HOST, () => {
  const ips = getLanIps();
  console.log(`[Full-Tek Print Bridge & LAN Relay v${VERSION}] Actif sur http://127.0.0.1:${PORT}`);
  if (ips.length > 0) {
    console.log('=== RESEAU LOCAL (WI-FI / LAN SANS INTERNET) ===');
    for (const ip of ips) {
      console.log(`  -> URL Relais LAN (a saisir sur Tablettes / KDS) : http://${ip}:${PORT}`);
      if (POS_WEB_DIR) {
        console.log(`  -> URL POS Offline Tablettes (sans Internet)     : http://${ip}:${PORT}/pos/`);
      }
    }
  }
  console.log('Pret pour impression directe ESC/POS + Synchro Multi-Caisses/Tablettes/KDS hors-ligne.');
  // Pre-warm printer discovery in background so the first "Détecter" click is instant
  discoverPrintersCached(true).catch(() => {});
});
