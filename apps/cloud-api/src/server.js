const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const zlib = require('node:zlib');
const {
  createDb,
  getDb,
  resetDatabaseForProduction,
  createSqliteBackup,
  listSqliteBackups,
  ensureTenantRepairAuditsTable,
  restoreTenantFromSqliteBackup,
  DEFAULT_DB_PATH,
  DEFAULT_DELIVERY_ZONES,
  hashPassword,
  verifyPassword,
} = require('./db');
const { createPgBackupManager } = require('./pg_sync');
const { handlePublicHotelRoute } = require('./hotel_public_routes');
const {
  getPublicKey,
  issueOfflineLicense,
  verifyOfflineLicense,
} = require('./license');
const {
  DEFAULT_JWT_SECRET,
  DEFAULT_EXPIRES_IN_SEC,
  signJwt,
  verifyJwt,
  extractBearerToken,
  authenticateSuperAdmin,
  requireSuperAdmin,
  requireTenantAuth,
} = require('./auth');
const { importCatalog } = require('./catalogImport');
const { handleCommercialRoute, ensureCommercialDefaults } = require('./commercial');
const { ensureQrMenuSchema, touchPosHeartbeat, handlePublicQrRoute, handlePosQrRoute } = require('./qrMenu');
const {
  ensureDeviceSecuritySchema,
  evaluateLoginDevice,
  enforceRequestDeviceAuth,
  handlePosSecurityRoute,
} = require('./deviceSecurity');
const { ensurePayBridgeSchema, handlePayBridgeRoute } = require('./paybridge');

const DEFAULT_ENABLED_THEMES = ['01', '04', '06', '07', '11'];
const DEFAULT_PAY_METHODS = ['Cash', 'Bankily', 'Masrivi', 'Sedad', 'Bimbank', 'Click', 'Karni'];
const VALID_KDS_STATIONS = new Set(['ALL', 'GRILL', 'KITCHEN', 'BAR']);

// Real-time Multi-Device Live State Hub (Tables, Open Orders & KDS) per tenant
const liveStateByTenantId = new Map();

function getLiveTenantBucket(tenantId) {
  const key = String(tenantId);
  if (!liveStateByTenantId.has(key)) {
    liveStateByTenantId.set(key, {
      rev: 0,
      updatedAt: new Date().toISOString(),
      updatedBy: '',
      openOrders: [],
      tables: [],
      kdsTickets: [],
      closedOrderIds: [],
    });
  }
  return liveStateByTenantId.get(key);
}

function mergeLiveTenantPush(tenantId, body) {
  const bucket = getLiveTenantBucket(tenantId);
  const closedSet = new Set(Array.isArray(bucket.closedOrderIds) ? bucket.closedOrderIds : []);
  for (const cid of Array.isArray(body.closedOrderIds) ? body.closedOrderIds : []) {
    if (cid) closedSet.add(String(cid));
  }
  const closedList = Array.from(closedSet).slice(-500);
  const closedLookup = new Set(closedList);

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

  const tablesById = new Map();
  for (const t of Array.isArray(bucket.tables) ? bucket.tables : []) {
    if (t && t.id) tablesById.set(String(t.id), { ...t });
  }
  for (const t of Array.isArray(body.tables) ? body.tables : []) {
    if (t && t.id) tablesById.set(String(t.id), { ...(tablesById.get(String(t.id)) || {}), ...t });
  }
  const openOrderByTableId = new Map();
  const openOrderByTableCode = new Map();
  for (const o of mergedOrders) {
    if (o.tableId) openOrderByTableId.set(String(o.tableId), o);
    if (o.tableCode && String(o.tableCode).trim()) {
      openOrderByTableCode.set(String(o.tableCode).trim().toLowerCase(), o);
    }
  }
  for (const [tid, tbl] of tablesById.entries()) {
    const codeKey = tbl.code ? String(tbl.code).trim().toLowerCase() : '';
    const activeOrd = openOrderByTableId.get(tid) || (codeKey ? openOrderByTableCode.get(codeKey) : null);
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

  const statusRank = { pending: 0, preparing: 1, ready: 2, served: 3, cancelled: 4 };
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
  const mergedKds = Array.from(kdsById.values())
    .sort((a, b) => (Date.parse(b.sentAt || '') || 0) - (Date.parse(a.sentAt || '') || 0))
    .slice(0, 120);

  bucket.rev = (bucket.rev || 0) + 1;
  bucket.updatedAt = new Date().toISOString();
  bucket.updatedBy = String(body.deviceName || body.deviceId || 'POS');
  bucket.openOrders = mergedOrders;
  bucket.tables = mergedTables;
  bucket.kdsTickets = mergedKds;
  bucket.closedOrderIds = closedList;
  return bucket;
}

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type,Authorization,X-FullTek-Device-Id,X-FullTek-Hwid,X-FullTek-Mac,X-FullTek-Device-Name',
};

// ── Single-Session Anti-Concurrent Login Lock (TTL 150s, Heartbeat ~40s) ──
const POS_SESSION_TTL_MS = 150 * 1000;
const _sessionTableReadyDbs = new WeakSet();
const _marketMdmTableReadyDbs = new WeakSet();

function ensureMarketMdmStateTable(database) {
  if (_marketMdmTableReadyDbs.has(database)) return;
  database.exec(`
    CREATE TABLE IF NOT EXISTS market_mdm_state (
      tenant_id INTEGER PRIMARY KEY REFERENCES tenants(id) ON DELETE CASCADE,
      payload_json TEXT NOT NULL DEFAULT '{}',
      rev INTEGER NOT NULL DEFAULT 1,
      updated_by TEXT NOT NULL DEFAULT '',
      updated_at TEXT NOT NULL
    );
  `);
  _marketMdmTableReadyDbs.add(database);
}

function ensureActivePosSessionsTable(database) {
  if (_sessionTableReadyDbs.has(database)) return;
  database.exec(`
    CREATE TABLE IF NOT EXISTS active_pos_sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tenant_id INTEGER NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
      session_key TEXT NOT NULL,
      staff_name TEXT NOT NULL DEFAULT '',
      staff_role TEXT NOT NULL DEFAULT '',
      device_id TEXT NOT NULL,
      terminal_name TEXT NOT NULL DEFAULT '',
      user_agent TEXT NOT NULL DEFAULT '',
      claimed_at TEXT NOT NULL,
      last_seen_at TEXT NOT NULL,
      UNIQUE(tenant_id, session_key)
    );
    CREATE INDEX IF NOT EXISTS idx_active_pos_sessions_tenant_seen
      ON active_pos_sessions(tenant_id, last_seen_at);
  `);
  _sessionTableReadyDbs.add(database);
}

function cleanupExpiredPosSessions(database, tenantId) {
  ensureActivePosSessionsTable(database);
  const cutoffIso = new Date(Date.now() - POS_SESSION_TTL_MS).toISOString();
  database
    .prepare('DELETE FROM active_pos_sessions WHERE tenant_id = ? AND last_seen_at < ?')
    .run(tenantId, cutoffIso);
}

function claimPosSession(database, {
  tenantId,
  sessionKey,
  staffName = '',
  staffRole = '',
  deviceId,
  terminalName = 'Poste POS',
  userAgent = '',
  force = false,
}) {
  cleanupExpiredPosSessions(database, tenantId);
  const nowIso = new Date().toISOString();
  const existing = database
    .prepare('SELECT * FROM active_pos_sessions WHERE tenant_id = ? AND session_key = ? LIMIT 1')
    .get(tenantId, sessionKey);

  const isConflict = Boolean(existing && existing.device_id && existing.device_id !== deviceId);
  if (isConflict && !force) {
    return {
      ok: false,
      conflict: {
        sessionKey: existing.session_key,
        staffName: existing.staff_name || staffName,
        staffRole: existing.staff_role || staffRole,
        deviceId: existing.device_id,
        terminalName: existing.terminal_name || 'Autre poste',
        claimedAt: existing.claimed_at,
        lastSeenAt: existing.last_seen_at,
      },
    };
  }

  if (existing) {
    database
      .prepare(`
        UPDATE active_pos_sessions
        SET staff_name = ?, staff_role = ?, device_id = ?, terminal_name = ?,
            user_agent = ?, claimed_at = ?, last_seen_at = ?
        WHERE id = ?
      `)
      .run(
        staffName || existing.staff_name,
        staffRole || existing.staff_role,
        deviceId,
        terminalName || existing.terminal_name,
        userAgent,
        isConflict ? nowIso : existing.claimed_at,
        nowIso,
        existing.id,
      );
  } else {
    database
      .prepare(`
        INSERT INTO active_pos_sessions
          (tenant_id, session_key, staff_name, staff_role, device_id, terminal_name, user_agent, claimed_at, last_seen_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      `)
      .run(tenantId, sessionKey, staffName, staffRole, deviceId, terminalName, userAgent, nowIso, nowIso);
  }

  return { ok: true, kickedOther: isConflict && force };
}

function heartbeatPosSession(database, { tenantId, sessionKey, deviceId, terminalName = '' }) {
  cleanupExpiredPosSessions(database, tenantId);
  const nowIso = new Date().toISOString();
  const existing = database
    .prepare('SELECT * FROM active_pos_sessions WHERE tenant_id = ? AND session_key = ? LIMIT 1')
    .get(tenantId, sessionKey);

  if (!existing) {
    // Re-claim silently if expired after brief network hiccup
    database
      .prepare(`
        INSERT INTO active_pos_sessions
          (tenant_id, session_key, staff_name, staff_role, device_id, terminal_name, user_agent, claimed_at, last_seen_at)
        VALUES (?, ?, '', '', ?, ?, '', ?, ?)
      `)
      .run(tenantId, sessionKey, deviceId, terminalName || 'Poste POS', nowIso, nowIso);
    return { ok: true };
  }

  if (existing.device_id !== deviceId) {
    return {
      ok: false,
      takenOverBy: existing.terminal_name || 'Autre poste',
    };
  }

  database
    .prepare(`
      UPDATE active_pos_sessions
      SET last_seen_at = ?, terminal_name = COALESCE(NULLIF(?, ''), terminal_name)
      WHERE id = ?
    `)
    .run(nowIso, terminalName, existing.id);
  return { ok: true };
}

function releasePosSession(database, { tenantId, sessionKey = '*', deviceId }) {
  ensureActivePosSessionsTable(database);
  if (sessionKey === '*') {
    const info = database
      .prepare('DELETE FROM active_pos_sessions WHERE tenant_id = ? AND device_id = ?')
      .run(tenantId, deviceId);
    return Number(info?.changes || 0);
  }
  const info = database
    .prepare('DELETE FROM active_pos_sessions WHERE tenant_id = ? AND session_key = ? AND device_id = ?')
    .run(tenantId, sessionKey, deviceId);
  return Number(info?.changes || 0);
}

function listActivePosSessions(database, tenantId) {
  cleanupExpiredPosSessions(database, tenantId);
  return database
    .prepare(`
      SELECT session_key AS sessionKey, staff_name AS staffName, staff_role AS staffRole,
             device_id AS deviceId, terminal_name AS terminalName,
             claimed_at AS claimedAt, last_seen_at AS lastSeenAt
      FROM active_pos_sessions
      WHERE tenant_id = ?
      ORDER BY last_seen_at DESC
    `)
    .all(tenantId);
}

function nowHM() {
  const d = new Date();
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}

function createHttpError(statusCode, message, extra = {}) {
  const err = new Error(message);
  err.statusCode = statusCode;
  Object.assign(err, extra);
  return err;
}

function parseJson(raw, fallback = []) {
  try {
    const v = JSON.parse(raw);
    return Array.isArray(v) ? v : fallback;
  } catch {
    return fallback;
  }
}

function serializeTenant(r, { includeSecrets = false, includeOwnerPin = false } = {}) {
  const parsedZones = parseJson(r.delivery_zones_json, []);
  const deliveryZones =
    parsedZones.length > 0 ? parsedZones : (r.module === 'resto' ? DEFAULT_DELIVERY_ZONES : []);
  return {
    id: r.id,
    tenantId: r.tenant_code,
    tenantCode: r.tenant_code,
    name: r.name,
    module: r.module,
    subType: r.sub_type,
    city: r.city,
    district: r.district,
    address: r.address,
    legalName: r.legal_name,
    nif: r.nif,
    rc: r.rc,
    phone: r.phone,
    email: r.email,
    manager: r.manager,
    defaultLang: r.default_lang,
    plan: r.plan,
    billing: r.billing,
    mrr: r.mrr,
    tills: r.tills,
    daysLeft: r.days_left,
    status: r.status,
    online: Boolean(r.online),
    pendingSync: r.pending_sync,
    enabledThemes: parseJson(r.enabled_themes, DEFAULT_ENABLED_THEMES),
    features: parseJson(r.features),
    payMethods: parseJson(r.pay_methods, DEFAULT_PAY_METHODS),
    deliveryZones,
    freeDeliveryAboveMru: Number(r.free_delivery_above_mru ?? 1500),
    hardware: parseJson(r.hardware),
    notes: r.notes,
    username: r.username,
    ...(includeSecrets ? { accountPassword: r.account_password } : {}),
    ...(includeSecrets || includeOwnerPin ? { ownerPin: r.owner_pin } : {}),
    initialPayMethod: r.initial_pay_method,
    initialPayRef: r.initial_pay_ref,
    initialOfflineCode: r.initial_offline_code,
  };
}

function sendJson(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    ...CORS_HEADERS,
  });
  res.end(body);
}

function sendJsonGzip(req, res, status, data) {
  const body = JSON.stringify(data);
  const ae = String((req && req.headers && req.headers['accept-encoding']) || '');
  if (body.length > 16384 && ae.includes('gzip')) {
    const gz = zlib.gzipSync(Buffer.from(body, 'utf8'), { level: 6 });
    res.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Content-Encoding': 'gzip',
      'Vary': 'Accept-Encoding',
      ...CORS_HEADERS,
    });
    res.end(gz);
    return;
  }
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    ...CORS_HEADERS,
  });
  res.end(body);
}

function readRawBody(req, limitBytes) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let totalBytes = 0;
    let settled = false;

    const fail = (err) => {
      if (settled) return;
      settled = true;
      chunks.length = 0;
      reject(err);
    };

    req.on('data', (chunk) => {
      if (settled) return;
      const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
      totalBytes += buf.length;
      if (totalBytes > limitBytes) {
        fail(createHttpError(413, 'Payload too large'));
        req.resume();
        return;
      }
      chunks.push(buf);
    });

    req.on('end', () => {
      if (settled) return;
      settled = true;
      resolve(Buffer.concat(chunks));
    });

    req.on('error', (err) => {
      fail(err);
    });

    req.on('aborted', () => {
      fail(createHttpError(400, 'Request aborted'));
    });
  });
}

function parseJsonBuffer(buf) {
  if (!buf || buf.length === 0) return {};
  const text = buf.toString('utf8').trim();
  if (!text) return {};
  try {
    return JSON.parse(text);
  } catch {
    throw createHttpError(400, 'Invalid JSON');
  }
}

async function readJsonBody(req, limitBytes) {
  const raw = await readRawBody(req, limitBytes);
  return parseJsonBuffer(raw);
}

function peekLeaseKeyId(leaseToken) {
  if (typeof leaseToken !== 'string') return null;
  const parts = leaseToken.trim().split('.');
  if (parts.length !== 2 || !parts[0]) return null;
  try {
    const payload = JSON.parse(Buffer.from(parts[0], 'base64url').toString('utf8'));
    if (payload && typeof payload.keyId === 'string' && payload.keyId.trim() !== '') {
      return payload.keyId.trim();
    }
  } catch {
    return null;
  }
  return null;
}

function resolveDatabase(options = {}) {
  if (options.db) {
    return {
      database: options.db,
      dbPath: options.dbPath || options.db.dbPath || DEFAULT_DB_PATH,
      ownsDb: false,
    };
  }

  const resolvedDbPath =
    options.dbPath ||
    process.env.DB_PATH ||
    process.env.FULLTEK_DB_PATH ||
    DEFAULT_DB_PATH;

  if (!options.dbPath && resolvedDbPath === DEFAULT_DB_PATH) {
    const singletonDb = getDb();
    if (singletonDb && singletonDb.isOpen !== false) {
      return {
        database: singletonDb,
        dbPath: resolvedDbPath,
        ownsDb: false,
      };
    }
  }

  return {
    database: createDb(resolvedDbPath),
    dbPath: resolvedDbPath,
    ownsDb: true,
  };
}

function pick(obj, ...keys) {
  if (!obj || typeof obj !== 'object') return undefined;
  for (const k of keys) {
    if (obj[k] !== undefined && obj[k] !== null) return obj[k];
  }
  return undefined;
}

function normalizeServiceMode(raw) {
  const s = String(raw || '').trim().toLowerCase().replace(/[\s-]+/g, '_');
  if (s === 'takeaway' || s === 'emporter') {
    return { dbMode: 'takeaway', channel: 'TAKEAWAY' };
  }
  if (s === 'delivery' || s === 'livraison') {
    return { dbMode: 'delivery', channel: 'DELIVERY' };
  }
  if (s === 'retail') {
    return { dbMode: 'retail', channel: 'RETAIL' };
  }
  return { dbMode: 'dine_in', channel: 'DINE_IN' };
}

function normalizePayMethod(raw) {
  const s = String(raw || '').trim().toLowerCase();
  if (s === 'cash' || s === 'especes' || s === 'espèces') return 'Cash';
  if (s === 'bankily') return 'Bankily';
  if (s === 'masrivi') return 'Masrivi';
  if (s === 'masrvi') return 'Masrvi';
  if (s === 'sedad') return 'Sedad';
  if (s === 'bimbank') return 'Bimbank';
  if (s === 'bim-bank') return 'BIM-Bank';
  if (s === 'bci-pay' || s === 'bcipay' || s === 'bci pay') return 'BCI-Pay';
  if (s === 'click') return 'Click';
  if (s === 'amanty') return 'Amanty';
  if (s === 'bamis digital' || s === 'bamis') return 'BAMIS Digital';
  if (s === 'moov money' || s === 'moov') return 'Moov Money';
  if (s === 'gazapay' || s === 'gaza pay') return 'GazaPay';
  if (s === 'mattel money' || s === 'mattel') return 'Mattel Money';
  if (s === 'baridcash' || s === 'barid cash') return 'BaridCash';
  if (s === 'rassidy') return 'Rassidy';
  if (s === 'chinguitty mobile' || s === 'chinguitty') return 'Chinguitty Mobile';
  if (s === 'cashily') return 'Cashily';
  if (s === 'attijari epay' || s === 'attijari') return 'Attijari ePAY';
  if (s === 'karni' || s === 'credit' || s === 'crédit') return 'Karni';
  if (s === 'mixte' || s === 'mixed' || s === 'split') return 'Mixte';
  if (s === 'gimtel' || s === 'carte gimtel') return 'Gimtel';
  return String(raw || 'Cash').trim() || 'Cash';
}

function normalizePayKey(raw) {
  const s = String(raw || '').trim().toLowerCase();
  if (s === 'cash' || s === 'especes' || s === 'espèces') return 'cash';
  if (s === 'bankily') return 'bankily';
  if (s === 'masrivi' || s === 'masrvi') return 'masrivi';
  if (s === 'sedad') return 'sedad';
  if (s === 'bimbank' || s === 'bim-bank') return 'bimbank';
  if (s === 'click') return 'click';
  if (s === 'karni' || s === 'credit' || s === 'crédit') return 'karni';
  return null;
}

function toUtcIso(raw) {
  const s = String(raw || '').trim();
  if (!s) return new Date().toISOString();
  if (/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}/.test(s)) {
    return `${s.replace(' ', 'T')}Z`;
  }
  const ms = Date.parse(s);
  return Number.isNaN(ms) ? new Date().toISOString() : new Date(ms).toISOString();
}

function extractModifierKeys(rawModifiers) {
  let mods = rawModifiers;
  if (typeof mods === 'string') {
    try {
      mods = JSON.parse(mods);
    } catch {
      mods = [];
    }
  }
  const modKeys = new Set();
  if (Array.isArray(mods)) {
    for (const m of mods) {
      if (typeof m === 'string' && m.trim()) {
        modKeys.add(m.trim().toLowerCase());
      } else if (m && typeof m === 'object') {
        for (const k of [m.bomKey, m.bom_key, m.id, m.key, m.nameFr, m.name_fr, m.nameEn, m.name_en, m.name]) {
          if (typeof k === 'string' && k.trim()) {
            modKeys.add(k.trim().toLowerCase());
          }
        }
      }
    }
  }
  return modKeys;
}

function resolveProductForTenant(database, tenantId, line) {
  if (!line || typeof line !== 'object') return null;
  const rawProdId = pick(line, 'product_id', 'productId');
  if (rawProdId !== undefined && rawProdId !== '' && /^\d+$/.test(String(rawProdId).trim())) {
    const byId = database
      .prepare('SELECT id, sku, name_fr, price_retail, kitchen_station FROM products WHERE tenant_id = ? AND id = ? LIMIT 1')
      .get(tenantId, Number(rawProdId));
    if (byId) return byId;
  }
  const sku = String(pick(line, 'sku', 'product_sku', 'productSku') ?? '').trim();
  if (sku) {
    const bySku = database
      .prepare('SELECT id, sku, name_fr, price_retail, kitchen_station FROM products WHERE tenant_id = ? AND sku = ? LIMIT 1')
      .get(tenantId, sku);
    if (bySku) return bySku;
  }
  const name = String(pick(line, 'name', 'name_fr', 'nameFr', 'item', 'item_name', 'itemName') ?? '').trim();
  if (name) {
    const byName = database
      .prepare('SELECT id, sku, name_fr, price_retail, kitchen_station FROM products WHERE tenant_id = ? AND LOWER(name_fr) = LOWER(?) LIMIT 1')
      .get(tenantId, name);
    if (byName) return byName;
  }
  return null;
}

function resolveKarniCustomer(database, tenantId, criteria = {}, createIfMissing = false) {
  const rawCustId = pick(criteria, 'karni_customer_id', 'karniCustomerId', 'customer_id', 'customerId');
  if (rawCustId !== undefined && String(rawCustId).trim() !== '') {
    const idStr = String(rawCustId).trim();
    if (/^\d+$/.test(idStr) && Number(idStr) > 0) {
      const byId = database
        .prepare('SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND id = ? LIMIT 1')
        .get(tenantId, Number(idStr));
      if (byId) return byId;
    }
    // Non-numeric local client ID (e.g. KRN-xxxx, cust-xxxx) or deleted ID: fall through to name/phone lookup
  }
  const custName = String(pick(criteria, 'customer_name', 'customerName', 'name') ?? '').trim();
  if (custName) {
    const byName = database
      .prepare('SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND LOWER(customer_name) = LOWER(?) LIMIT 1')
      .get(tenantId, custName);
    if (byName) return byName;
  }
  const custPhone = String(pick(criteria, 'customer_phone', 'customerPhone', 'phone_whatsapp', 'phone') ?? '').trim();
  if (custPhone) {
    const byPhone = database
      .prepare('SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND phone_whatsapp = ? LIMIT 1')
      .get(tenantId, custPhone);
    if (byPhone) return byPhone;
  }
  if (createIfMissing) {
    const safeName = custName || 'Client Compte 411';
    const existingSafe = database
      .prepare('SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND LOWER(customer_name) = LOWER(?) LIMIT 1')
      .get(tenantId, safeName);
    if (existingSafe) return existingSafe;
    const info = database.prepare(`
      INSERT INTO customer_credits_karni (
        tenant_id, customer_name, phone_whatsapp, credit_limit_mru, current_debt_mru, status
      ) VALUES (?, ?, ?, 10000, 0, 'active')
    `).run(tenantId, safeName, custPhone);
    return database.prepare('SELECT * FROM customer_credits_karni WHERE id = ? LIMIT 1').get(Number(info.lastInsertRowid));
  }
  return null;
}

function deductBomForProduct(database, tenantId, productId, qty, channelUpper, rawModifiers = []) {
  if (!productId || !(qty > 0)) return 0;
  const bomRows = database.prepare(`
    SELECT rb.id, rb.ingredient_id, rb.qty_per_unit, rb.condition_channel, rb.modifier_key,
           i.sku AS ing_sku, i.name_fr AS ing_name, i.pmp_cost_mru
    FROM recipes_bom rb
    JOIN ingredients i ON i.id = rb.ingredient_id
    WHERE rb.tenant_id = ? AND rb.product_id = ?
  `).all(tenantId, productId);

  if (bomRows.length === 0) return 0;

  const modKeys = extractModifierKeys(rawModifiers);
  const updateStock = database.prepare(`
    UPDATE ingredients
    SET current_stock = MAX(0, ROUND(current_stock - ?, 6)),
        updated_at = CURRENT_TIMESTAMP
    WHERE id = ? AND tenant_id = ?
  `);

  let totalCostMru = 0;
  for (const b of bomRows) {
    const ch = String(b.condition_channel || 'ALL').trim().toUpperCase();
    const channelMatches =
      ch === 'ALL' ||
      ch === '' ||
      ch === channelUpper ||
      (ch === 'TAKEAWAY_DELIVERY' && (channelUpper === 'TAKEAWAY' || channelUpper === 'DELIVERY'));
    if (!channelMatches) continue;

    const mk = String(b.modifier_key || '').trim().toLowerCase();
    if (mk !== '') {
      if (!modKeys.has(mk)) continue;
    } else {
      const exclSku = `-${String(b.ing_sku || '').trim().toLowerCase()}`;
      const exclName = `-${String(b.ing_name || '').trim().toLowerCase()}`;
      if ((b.ing_sku && modKeys.has(exclSku)) || (b.ing_name && modKeys.has(exclName))) continue;
    }

    const delta = Number(b.qty_per_unit) * qty;
    if (!Number.isFinite(delta) || delta === 0) continue;
    updateStock.run(delta, b.ingredient_id, tenantId);
    totalCostMru += delta * Number(b.pmp_cost_mru || 0);
  }
  return Math.round(totalCostMru);
}

function synthesizeTablesForZone(z) {
  const count = Math.max(0, Number(z.table_count || 0));
  const isVip = Boolean(z.is_vip);
  const cols = Math.max(1, Math.min(4, count));
  const out = [];
  for (let i = 0; i < count; i++) {
    const col = i % cols;
    const row = Math.floor(i / cols);
    const prefix = isVip ? 'KHAIMA' : 'T';
    out.push({
      id: `z${z.id}-t${i + 1}`,
      code: `${prefix}-${String(i + 1).padStart(2, '0')}`,
      seats: isVip ? 10 : 4,
      shape: isVip ? 'khaima' : (i % 2 === 0 ? 'round' : 'square'),
      x: Number((0.18 + col * 0.22).toFixed(2)),
      y: Number((0.25 + row * 0.3).toFixed(2)),
      status: 'free',
    });
  }
  return out;
}

function handlePosSyncItem(database, tenantId, item, nowIso, insertAudit) {
  if (!item || typeof item !== 'object' || Array.isArray(item)) {
    throw createHttpError(400, 'Each sync item must be a JSON object');
  }

  const entityType = String(item.entity_type || 'event').trim().toLowerCase().slice(0, 40) || 'event';
  const p = item.payload && typeof item.payload === 'object' && !Array.isArray(item.payload)
    ? item.payload
    : {};
  const externalId = String(pick(p, 'order_code', 'orderCode', 'ticket_number', 'ticketNumber', 'id') ?? item.id ?? '').trim();
  const actor = String(pick(p, 'staff_name', 'staffName', 'cashier_name', 'cashierName', 'approved_by', 'approvedBy') ?? 'POS Terminal').trim() || 'POS Terminal';
  const hm = nowHM();

  const isTraining =
    p.is_training === true ||
    p.isTraining === true ||
    p.is_training === 1 ||
    p.isTraining === 1;

  if (isTraining) {
    insertAudit.run(
      tenantId,
      actor,
      `POS_SYNC_TRAINING_${entityType.toUpperCase()}`,
      `POS Formation · ${entityType.toUpperCase()}`,
      `[MODE FORMATION] Ignoré des comptes réels · ${externalId || '-'}`,
      entityType,
      externalId,
      JSON.stringify(p),
      hm,
      1,
      nowIso,
    );
    return;
  }

  if (entityType === 'order') {
    let orderCode = externalId || `ORD-${Date.now()}`;
    const rawStatus = String(pick(p, 'status') ?? 'PAID').trim().toUpperCase();
    const status =
      rawStatus === 'COMPLETED' ? 'PAID'
        : rawStatus === 'PREPARING' ? 'KDS_PREP'
          : rawStatus === 'CANCELLED' ? 'VOID'
            : (['OPEN', 'KDS_PREP', 'READY', 'PAID', 'VOID'].includes(rawStatus) ? rawStatus : 'PAID');

    const rawModeInput = pick(p, 'service_mode', 'serviceMode', 'channel');
    const hasServiceMode = rawModeInput !== undefined;
    const rawMode = rawModeInput ?? 'dine_in';
    const { dbMode: serviceMode, channel } = normalizeServiceMode(rawMode);

    const rawDz = pick(p, 'delivery_zone', 'deliveryZone');
    const hasDeliveryZone = rawDz !== undefined;
    let deliveryZone = '';
    let dzFee = 0;
    if (rawDz && typeof rawDz === 'object') {
      deliveryZone = String(pick(rawDz, 'nameFr', 'name_fr', 'name', 'id') ?? '').trim();
      dzFee = Math.round(Number(pick(rawDz, 'feeMru', 'fee_mru') ?? 0));
    } else if (rawDz !== undefined) {
      deliveryZone = String(rawDz).trim();
    }
    const rawDeliveryFee = pick(p, 'delivery_fee_mru', 'deliveryFeeMru');
    const hasDeliveryFee =
      rawDeliveryFee !== undefined ||
      (rawDz && typeof rawDz === 'object' && pick(rawDz, 'feeMru', 'fee_mru') !== undefined);
    const deliveryFeeMru = Math.round(Number(rawDeliveryFee ?? dzFee ?? 0)) || 0;

    const rawCustomerName = pick(p, 'customer_name', 'customerName');
    const hasCustomerName = rawCustomerName !== undefined;
    const customerName = hasCustomerName ? String(rawCustomerName).trim() : '';
    const rawCustomerPhone = pick(p, 'customer_phone', 'customerPhone');
    const hasCustomerPhone = rawCustomerPhone !== undefined;
    const customerPhone = hasCustomerPhone ? String(rawCustomerPhone).trim() : '';
    const rawDeliveryAddress = pick(p, 'delivery_address', 'deliveryAddress');
    const hasDeliveryAddress = rawDeliveryAddress !== undefined;
    const deliveryAddress = hasDeliveryAddress ? String(rawDeliveryAddress).trim() : '';
    const tableName = String(pick(p, 'table_name', 'tableName', 'table_code', 'tableCode') ?? '').trim();
    const rawNotes = pick(p, 'notes', 'note');
    const hasNotes = rawNotes !== undefined;
    const notes = hasNotes ? String(rawNotes).trim() : '';
    const createdAtRaw = String(pick(p, 'created_at', 'createdAt') ?? '').trim();
    const orderCreatedAt = createdAtRaw || nowIso;

    const itemsList = Array.isArray(p.items) ? p.items : [];
    const computedSubtotal = itemsList.reduce((sum, l) => {
      if (!l || typeof l !== 'object') return sum;
      if (l.is_comp === true || l.isComp === true) return sum;
      const q = Math.max(0, Number(pick(l, 'qty', 'quantity') ?? 1));
      const up = Number(pick(l, 'unit_price', 'unitPrice', 'price_mru', 'priceMru') ?? 0);
      const lt = pick(l, 'line_total', 'lineTotal');
      return sum + (lt !== undefined ? Number(lt) : q * up);
    }, 0);

    const subtotalMru = Math.round(Number(pick(p, 'subtotal_mru', 'subtotalMru') ?? computedSubtotal)) || 0;
    const hasDiscount = pick(p, 'discount_mru', 'discountMru', 'discount_percent', 'discountPercent') !== undefined;
    const discountPct = Number(pick(p, 'discount_percent', 'discountPercent') ?? 0) || 0;
    const discountMru = Math.round(
      Number(pick(p, 'discount_mru', 'discountMru') ?? Math.round((subtotalMru * discountPct) / 100)),
    ) || 0;
    const arbounMru = Math.round(Number(pick(p, 'arboun_mru', 'arbounMru') ?? 0)) || 0;

    const explicitTotal = pick(p, 'total_mru', 'totalMru', 'net_total', 'netTotal');
    const hasTotal = explicitTotal !== undefined || itemsList.length > 0;
    const totalMru = Math.round(
      Number(explicitTotal !== undefined ? explicitTotal : Math.max(0, subtotalMru - discountMru - arbounMru + deliveryFeeMru)),
    ) || 0;

    const explicitTva = pick(p, 'tva_mru', 'tvaMru', 'tva_amount_mru', 'tvaAmountMru');
    const hasTva = explicitTva !== undefined || hasTotal;
    const tvaMru = Math.round(
      Number(explicitTva !== undefined ? explicitTva : Math.round((totalMru * 16) / 116)),
    ) || 0;

    const rawPayments = Array.isArray(p.payments) ? p.payments : [];
    const normalizedPayments = rawPayments
      .filter((pe) => pe && typeof pe === 'object')
      .map((pe) => {
        const refVal = pick(pe, 'reference', 'ref');
        const walletRaw = pick(pe, 'wallet_label', 'walletLabel');
        const effectiveMethod = normalizePayMethod(walletRaw || pe.method);
        return {
          method: effectiveMethod,
          ...(walletRaw ? { wallet_label: String(walletRaw).trim() } : {}),
          amount_mru: Math.round(Number(pick(pe, 'amount_mru', 'amountMru', 'amount') ?? 0)) || 0,
          reference: refVal !== undefined && String(refVal).trim() !== '' ? String(refVal).trim() : undefined,
          karni_customer_id: pick(pe, 'karni_customer_id', 'karniCustomerId', 'customer_id', 'customerId'),
          customer_name: pick(pe, 'customer_name', 'customerName'),
          customer_phone: pick(pe, 'customer_phone', 'customerPhone'),
        };
      })
      .filter((pe) => pe.amount_mru > 0);

    const hasPayMethod = normalizedPayments.length > 0 || pick(p, 'pay_method', 'payMethod') !== undefined;
    const hasPaymentsJson = rawPayments.length > 0 || p.payments !== undefined;
    const payMethod =
      normalizedPayments.length > 1
        ? 'Mixte'
        : normalizedPayments.length === 1
          ? normalizedPayments[0].method
          : normalizePayMethod(pick(p, 'pay_method', 'payMethod') ?? 'Cash');
    const paymentsJson = JSON.stringify(normalizedPayments);

    const kdsSentAtRaw = String(pick(p, 'kds_sent_at', 'kdsSentAt') ?? '').trim();
    const hasPendingItem = itemsList.some((l) => {
      const st = String(pick(l, 'kds_status', 'kdsStatus') ?? '').trim().toUpperCase();
      return st === 'PENDING' || st === 'PREPARING';
    });
    const kdsSentAt = kdsSentAtRaw || ((status === 'OPEN' || status === 'KDS_PREP' || hasPendingItem) ? orderCreatedAt : '');

    const applyOrderKarniCharges = (
      orderId,
      fallbackCustomerName = customerName,
      fallbackCustomerPhone = customerPhone,
      effectiveTotalMru = totalMru,
      effectivePayMethod = payMethod,
    ) => {
      if (status !== 'PAID') return;
      const karniEntries = normalizedPayments.filter((pe) => pe.method === 'Karni' && pe.amount_mru > 0);
      if (karniEntries.length === 0 && effectivePayMethod === 'Karni' && effectiveTotalMru > 0) {
        karniEntries.push({ method: 'Karni', amount_mru: effectiveTotalMru });
      }
      for (const ke of karniEntries) {
        const cust = resolveKarniCustomer(database, tenantId, {
          karni_customer_id: ke.karni_customer_id ?? pick(p, 'karni_customer_id', 'karniCustomerId', 'customer_id', 'customerId'),
          customer_name: ke.customer_name ?? fallbackCustomerName,
          customer_phone: ke.customer_phone ?? fallbackCustomerPhone,
        }, true);
        if (!cust) {
          throw createHttpError(400, 'Karni customer is required');
        }
        const curDebt = Number(cust.current_debt_mru || 0);
        // Offline-First sync replay: the sale already happened at the register;
        // never reject a completed offline ticket with HTTP 400 on credit limit.
        database.prepare(`
          UPDATE customer_credits_karni
          SET current_debt_mru = current_debt_mru + ?, updated_at = CURRENT_TIMESTAMP
          WHERE id = ? AND tenant_id = ?
        `).run(ke.amount_mru, cust.id, tenantId);
        database.prepare(`
          INSERT INTO karni_transactions (
            tenant_id, customer_id, order_id, tx_type, amount_mru, pay_method, ref, approved_by, notes, created_at
          ) VALUES (?, ?, ?, 'CHARGE', ?, 'Karni', ?, ?, ?, ?)
        `).run(tenantId, cust.id, orderId, ke.amount_mru, ke.reference || orderCode, actor, `Commande ${orderCode}`, nowIso);
      }
    };

    let existing = database
      .prepare('SELECT * FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1')
      .get(tenantId, orderCode);

    if (existing) {
      const existingUpper = String(existing.status || '').toUpperCase();
      if (existingUpper === 'PAID' || existingUpper === status) {
        // Check if incoming order has a DIFFERENT client-generated unique ID (e.g. two offline terminals collided on C2-1001)
        const incomingClientId = String(pick(p, 'id', 'client_id', 'clientId') ?? '').trim();
        let existingClientId = '';
        try {
          const prevAudit = database
            .prepare("SELECT after_json FROM audit_logs WHERE tenant_id = ? AND entity_type = 'order' AND entity_id = ? ORDER BY id DESC LIMIT 1")
            .get(tenantId, orderCode);
          if (prevAudit && prevAudit.after_json) {
            const parsedPrev = JSON.parse(prevAudit.after_json);
            existingClientId = String((parsedPrev && parsedPrev.id) || '').trim();
          }
        } catch (_) {}

        const existingTotal = Math.round(Number(existing.total_mru || 0));
        const existingTs = Date.parse(String(existing.created_at || '')) || 0;
        const incomingTs = Date.parse(String(orderCreatedAt || '')) || 0;
        const isSameCheckoutEcho =
          Math.abs(existingTotal - totalMru) <= 1 &&
          existingTs > 0 &&
          incomingTs > 0 &&
          Math.abs(existingTs - incomingTs) <= 180000;

        if (!isSameCheckoutEcho && incomingClientId && existingClientId && incomingClientId !== existingClientId) {
          // Distinct paid checkout that shared the same human ticket number: disambiguate order_code so zero revenue is ever lost!
          const suffix = incomingClientId.replace(/[^a-zA-Z0-9]/g, '').slice(-5) || String(Date.now()).slice(-4);
          orderCode = `${orderCode}#${suffix}`;
          existing = database
            .prepare('SELECT * FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1')
            .get(tenantId, orderCode);
        }
      }
    }

    if (existing) {
      const existingUpper = String(existing.status || '').toUpperCase();
      if (existingUpper === 'PAID' || existingUpper === status) {
        insertAudit.run(
          tenantId,
          actor,
          'POS_SYNC_ORDER_DEDUP',
          `POS Sync · Commande ${orderCode} (dédupliquée)`,
          `${payMethod} · ${totalMru} MRU`,
          'order',
          orderCode,
          JSON.stringify(p),
          hm,
          0,
          nowIso,
        );
        return;
      }

      if (status === 'PAID' || status === 'READY' || status === 'VOID') {
        const nextServiceMode = hasServiceMode ? serviceMode : (existing.service_mode || 'dine_in');
        const nextChannel = hasServiceMode ? channel : (existing.channel || 'DINE_IN');
        const nextDeliveryZone = hasDeliveryZone ? deliveryZone : (existing.delivery_zone || '');
        const nextDeliveryFeeMru = hasDeliveryFee ? deliveryFeeMru : Number(existing.delivery_fee_mru ?? 0);
        const nextCustomerName = hasCustomerName ? customerName : (existing.customer_name || '');
        const nextCustomerPhone = hasCustomerPhone ? customerPhone : (existing.customer_phone || '');
        const nextDeliveryAddress = hasDeliveryAddress ? deliveryAddress : (existing.delivery_address || '');
        const nextNotes = hasNotes ? notes : (existing.notes || '');
        const nextDiscountMru = hasDiscount ? discountMru : Number(existing.discount_mru ?? 0);
        const nextTotalMru = hasTotal ? totalMru : Number(existing.total_mru ?? 0);
        const nextTvaMru = hasTva ? tvaMru : Number(existing.tva_mru ?? 0);
        const nextPayMethod = hasPayMethod ? payMethod : (existing.pay_method || 'Cash');
        const nextPaymentsJson = hasPaymentsJson ? paymentsJson : (existing.payments_json || '[]');

        database.prepare(`
          UPDATE orders SET
            status = ?, pay_method = ?, payments_json = ?, total_mru = ?, tva_mru = ?,
            discount_mru = ?, delivery_fee_mru = ?, service_mode = ?, channel = ?,
            delivery_zone = ?, customer_name = ?, customer_phone = ?, delivery_address = ?,
            notes = ?
          WHERE id = ? AND tenant_id = ?
        `).run(
          status, nextPayMethod, nextPaymentsJson, nextTotalMru, nextTvaMru,
          nextDiscountMru, nextDeliveryFeeMru, nextServiceMode, nextChannel,
          nextDeliveryZone, nextCustomerName, nextCustomerPhone, nextDeliveryAddress,
          nextNotes, existing.id, tenantId,
        );
        if (status === 'READY') {
          database.prepare("UPDATE order_items SET kds_status = 'READY' WHERE order_id = ?").run(existing.id);
        }
        if (existingUpper !== 'PAID' && status === 'PAID') {
          applyOrderKarniCharges(existing.id, nextCustomerName, nextCustomerPhone, nextTotalMru, nextPayMethod);
        }
        insertAudit.run(
          tenantId,
          actor,
          'POS_SYNC_ORDER_UPDATE',
          `POS Sync · Commande ${orderCode} (${status})`,
          `${nextPayMethod} · ${nextTotalMru} MRU`,
          'order',
          orderCode,
          JSON.stringify(p),
          hm,
          0,
          nowIso,
        );
        return;
      }
    }

    const orderInfo = database.prepare(`
      INSERT INTO orders (
        tenant_id, order_code, table_name, channel, service_mode, delivery_zone, delivery_fee_mru,
        status, pay_method, payments_json, total_mru, tva_mru, discount_mru,
        customer_name, customer_phone, delivery_address, is_training, kds_sent_at, notes, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?)
    `).run(
      tenantId, orderCode, tableName, channel, serviceMode, deliveryZone, deliveryFeeMru,
      status, payMethod, paymentsJson, totalMru, tvaMru, discountMru,
      customerName, customerPhone, deliveryAddress, kdsSentAt, notes, orderCreatedAt,
    );
    const orderId = Number(orderInfo.lastInsertRowid);

    const insOrderItem = database.prepare(`
      INSERT INTO order_items (
        order_id, product_id, qty, unit_price, modifiers_json, kitchen_note, kitchen_station, kds_status
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
    `);

    for (const line of itemsList) {
      if (!line || typeof line !== 'object') continue;
      const prod = resolveProductForTenant(database, tenantId, line);
      if (!prod) continue;
      const qty = Math.max(1, Math.round(Number(pick(line, 'qty', 'quantity') ?? 1)));
      const unitPrice = Math.round(Number(pick(line, 'unit_price', 'unitPrice', 'price_mru', 'priceMru') ?? prod.price_retail ?? 0)) || 0;
      const rawMods = pick(line, 'modifiers', 'modifiers_json', 'selectedModifiers') ?? [];
      const modsJson = typeof rawMods === 'string' ? rawMods : JSON.stringify(Array.isArray(rawMods) ? rawMods : []);
      const kitchenNote = String(pick(line, 'kitchen_note', 'kitchenNote', 'note') ?? '').trim();
      const station = String(pick(line, 'kitchen_station', 'kitchenStation') ?? prod.kitchen_station ?? 'KITCHEN').trim().toUpperCase() || 'KITCHEN';
      const rawItemKds = String(pick(line, 'kds_status', 'kdsStatus') ?? '').trim().toUpperCase();
      const itemKdsStatus = ['PENDING', 'PREPARING', 'READY'].includes(rawItemKds)
        ? rawItemKds
        : ((status === 'PAID' || status === 'READY') ? 'READY' : 'PENDING');

      insOrderItem.run(orderId, prod.id, qty, unitPrice, modsJson, kitchenNote, station, itemKdsStatus);
      if (status !== 'VOID') {
        deductBomForProduct(database, tenantId, prod.id, qty, channel, rawMods);
      }
    }

    applyOrderKarniCharges(orderId);

    const syncReceiptUrl = String(pick(p, 'payment_receipt_url', 'paymentReceiptUrl') ?? '').trim();
    const syncPayRef = String(pick(p, 'payment_ref', 'paymentRef') ?? '').trim();
    if (syncReceiptUrl || syncPayRef) {
      try {
        ensureQrMenuSchema(database);
        database.prepare(`
          INSERT OR REPLACE INTO qr_payment_receipts (
            order_id, tenant_id, pay_method, payment_ref, receipt_image_data, verified, created_at
          ) VALUES (?, ?, ?, ?, ?, 1, ?)
        `).run(orderId, tenantId, payMethod, syncPayRef, syncReceiptUrl, orderCreatedAt);
      } catch {}
    }

    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_ORDER',
      `POS Sync · Commande ${orderCode}`,
      `${payMethod} · ${totalMru} MRU`,
      'order',
      orderCode,
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  if (entityType === 'remake') {
    const extId = String(pick(p, 'id') ?? item.id ?? '').trim();
    if (extId) {
      const dup = database
        .prepare("SELECT id FROM audit_logs WHERE tenant_id = ? AND action = 'POS_SYNC_REMAKE' AND entity_id = ? LIMIT 1")
        .get(tenantId, extId);
      if (dup) {
        insertAudit.run(tenantId, actor, 'POS_SYNC_REMAKE_DEDUP', 'POS Sync · Remake (dédupliqué)', extId, 'remake', extId, JSON.stringify(p), hm, 0, nowIso);
        return;
      }
    }
    const actionType = String(pick(p, 'action_type', 'actionType', 'type') ?? 'REMAKE').trim().toUpperCase() || 'REMAKE';
    const reason = String(pick(p, 'reason') ?? '').trim();
    const qty = Math.max(1, Math.round(Number(pick(p, 'qty', 'quantity') ?? 1)));
    const amountMru = Math.round(Number(pick(p, 'amount_mru', 'amountMru') ?? 0)) || 0;
    const approvedBy = String(pick(p, 'approved_by', 'approvedBy') ?? actor).trim();

    const orderRef = String(pick(p, 'order_code', 'orderCode', 'ticket', 'orderTicket') ?? '').trim();
    let orderId = pick(p, 'order_id', 'orderId') ?? null;
    if (!orderId && orderRef) {
      const ord = database.prepare('SELECT id FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1').get(tenantId, orderRef);
      if (ord) orderId = ord.id;
    }

    const prod = resolveProductForTenant(database, tenantId, p);
    const productId = prod ? prod.id : null;
    const { channel } = normalizeServiceMode(pick(p, 'service_mode', 'serviceMode', 'channel') ?? 'dine_in');
    let bomCost = 0;
    if (actionType === 'REMAKE' && productId) {
      bomCost = deductBomForProduct(database, tenantId, productId, qty, channel, pick(p, 'modifiers', 'modifiers_json') ?? []);
    }
    const costValueMru = Math.round(Number(pick(p, 'cost_value_mru', 'costValueMru') ?? bomCost)) || 0;
    const remakeCreatedAt = String(pick(p, 'created_at', 'createdAt') ?? item.createdAt ?? '').trim() || nowIso;

    database.prepare(`
      INSERT INTO returns_remakes_comps (
        tenant_id, order_id, product_id, type, reason, qty, amount_mru, cost_value_mru, restock, approved_by, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(tenantId, orderId, productId, actionType, reason, qty, amountMru, costValueMru, actionType === 'RETURN' && p.restock ? 1 : 0, approvedBy, remakeCreatedAt);

    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_REMAKE',
      `POS Sync · ${actionType}`,
      `${reason || 'Exception cuisine'} · ${amountMru} MRU`,
      'remake',
      extId || orderRef || '-',
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  if (entityType === 'closing_z') {
    const extId = String(pick(p, 'id') ?? item.id ?? '').trim();
    if (extId) {
      const dup = database
        .prepare("SELECT id FROM audit_logs WHERE tenant_id = ? AND action = 'POS_SYNC_CLOSING_Z' AND entity_id = ? LIMIT 1")
        .get(tenantId, extId);
      if (dup) {
        insertAudit.run(tenantId, actor, 'POS_SYNC_CLOSING_Z_DEDUP', 'POS Sync · Clôture Z (dédupliquée)', extId, 'closing_z', extId, JSON.stringify(p), hm, 0, nowIso);
        return;
      }
    }
    const expectedMru = Math.round(Number(pick(p, 'expected_mru', 'expectedMru', 'expected_cash_mru', 'expectedCashMru') ?? 0)) || 0;
    const countedMru = Math.round(Number(pick(p, 'counted_mru', 'countedMru', 'counted_cash_mru', 'countedCashMru') ?? 0)) || 0;
    const explicitDigital = pick(p, 'digital_mru', 'digitalMru');
    const digitalMru = Math.round(Number(
      explicitDigital !== undefined
        ? explicitDigital
        : (
          Number(pick(p, 'expected_bankily_mru', 'expectedBankilyMru') ?? 0) +
          Number(pick(p, 'expected_masrivi_mru', 'expectedMasriviMru') ?? 0) +
          Number(pick(p, 'expected_sedad_mru', 'expectedSedadMru') ?? 0) +
          Number(pick(p, 'expected_bimbank_mru', 'expectedBimbankMru') ?? 0) +
          Number(pick(p, 'expected_click_mru', 'expectedClickMru') ?? 0) +
          Number(pick(p, 'expected_other_wallets_mru', 'expectedOtherWalletsMru') ?? 0)
        ),
    )) || 0;
    const varianceMru = Math.round(Number(
      pick(p, 'variance_mru', 'varianceMru', 'cash_variance_mru', 'cashVarianceMru') ?? (countedMru - expectedMru),
    )) || 0;
    const closedAt = String(pick(p, 'closed_at', 'closedAt') ?? nowIso);
    const openedAt = String(pick(p, 'opened_at', 'openedAt') ?? '');
    const approvedBy = String(pick(p, 'approved_by', 'approvedBy', 'cashier_name', 'cashierName') ?? actor);
    const notes = String(pick(p, 'notes', 'note') ?? '');

    database.prepare(`
      INSERT INTO cash_closings_z (
        tenant_id, expected_mru, counted_mru, digital_mru, variance_mru, approved_by, opened_at, closed_at, notes, is_training, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
    `).run(tenantId, expectedMru, countedMru, digitalMru, varianceMru, approvedBy, openedAt, closedAt, notes, nowIso);

    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_CLOSING_Z',
      'POS Sync · Clôture Z',
      `Compté ${countedMru} MRU · Écart ${varianceMru} MRU`,
      'closing_z',
      extId || closedAt,
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  if (entityType === 'karni') {
    const extId = String(pick(p, 'id') ?? item.id ?? '').trim();
    if (extId) {
      const dup = database
        .prepare("SELECT id FROM audit_logs WHERE tenant_id = ? AND action = 'POS_SYNC_KARNI' AND entity_id = ? LIMIT 1")
        .get(tenantId, extId);
      if (dup) {
        insertAudit.run(tenantId, actor, 'POS_SYNC_KARNI_DEDUP', 'POS Sync · Karni (dédupliqué)', extId, 'karni', extId, JSON.stringify(p), hm, 0, nowIso);
        return;
      }
    }
    const hasPaidField = pick(p, 'paid_mru', 'paidMru') !== undefined;
    const txType = String(pick(p, 'tx_type', 'txType') ?? (hasPaidField ? 'REPAYMENT' : 'CHARGE')).trim().toUpperCase();
    const rawAmount = pick(p, 'amount_mru', 'amountMru', 'paid_mru', 'paidMru');
    const rem = pick(p, 'remaining_balance_mru', 'remainingBalanceMru');
    let amountMru = 0;
    if (rawAmount !== undefined) {
      const parsedAmount = typeof rawAmount === 'boolean' || String(rawAmount).trim() === '' ? NaN : Number(rawAmount);
      if (!Number.isFinite(parsedAmount) || parsedAmount < 0) {
        throw createHttpError(400, 'Invalid Karni amountMru');
      }
      amountMru = Math.round(parsedAmount);
    } else if (rem === undefined) {
      throw createHttpError(400, 'Karni amountMru is required');
    }

    const cust = resolveKarniCustomer(database, tenantId, p, true);
    if (!cust) {
      throw createHttpError(400, 'Karni customer is required');
    }
    const curDebt = Number(cust.current_debt_mru || 0);
    let nextDebt = curDebt;
    if (txType === 'REPAYMENT') {
      nextDebt = Math.max(0, curDebt - amountMru);
    } else if (txType === 'CHARGE') {
      nextDebt = curDebt + amountMru;
      // Offline-First sync replay: do not reject already-completed offline Karni charges.
    } else {
      nextDebt = rem !== undefined ? Math.max(0, Math.round(Number(rem))) : Math.max(0, curDebt + amountMru);
    }
    database.prepare('UPDATE customer_credits_karni SET current_debt_mru = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ? AND tenant_id = ?')
      .run(nextDebt, cust.id, tenantId);
    database.prepare(`
      INSERT INTO karni_transactions (
        tenant_id, customer_id, tx_type, amount_mru, pay_method, ref, approved_by, notes, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(
      tenantId,
      cust.id,
      txType,
      amountMru,
      normalizePayMethod(pick(p, 'pay_method', 'payMethod') ?? 'Cash'),
      String(pick(p, 'ref', 'reference') ?? ''),
      actor,
      String(pick(p, 'notes', 'note') ?? ''),
      nowIso,
    );

    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_KARNI',
      `POS Sync · Karni (${txType})`,
      `${cust ? cust.customer_name : 'Client'} · ${amountMru} MRU`,
      'karni',
      extId || String(cust ? cust.id : '-'),
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  if (entityType === 'reservation') {
    const extId = String(pick(p, 'id') ?? item.id ?? '').trim();
    if (extId) {
      const dup = database
        .prepare("SELECT id FROM audit_logs WHERE tenant_id = ? AND action = 'POS_SYNC_RESERVATION' AND entity_id = ? LIMIT 1")
        .get(tenantId, extId);
      if (dup) {
        insertAudit.run(tenantId, actor, 'POS_SYNC_RESERVATION_DEDUP', 'POS Sync · Réservation (dédupliquée)', extId, 'reservation', extId, JSON.stringify(p), hm, 0, nowIso);
        return;
      }
    }
    const customerName = String(pick(p, 'customer_name', 'customerName', 'customer') ?? 'Client VIP').trim();
    const customerPhone = String(pick(p, 'customer_phone', 'customerPhone', 'phone') ?? '').trim();
    const tableLabel = String(pick(p, 'table_label', 'tableLabel', 'table_id', 'tableId') ?? '').trim();
    const guestsCount = Math.max(1, Math.round(Number(pick(p, 'guests_count', 'guestsCount', 'guests') ?? 2)));
    const reservedAt = String(pick(p, 'reserved_at', 'reservedAt') ?? nowIso);
    const depositMru = Math.round(Number(pick(p, 'deposit_mru', 'depositMru', 'arboun_mru', 'arbounMru') ?? 0)) || 0;
    const depositMethod = String(pick(p, 'deposit_method', 'depositMethod') ?? '');
    const status = String(pick(p, 'status') ?? 'CONFIRMED').trim().toUpperCase();
    const notes = String(pick(p, 'notes', 'note') ?? '');

    database.prepare(`
      INSERT INTO reservations_vip (
        tenant_id, table_label, customer_name, customer_phone, guests_count,
        reserved_at, deposit_mru, deposit_method, status, notes, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    `).run(tenantId, tableLabel, customerName, customerPhone, guestsCount, reservedAt, depositMru, depositMethod, status, notes, nowIso);

    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_RESERVATION',
      `POS Sync · Réservation VIP ${customerName}`,
      `Table ${tableLabel || '-'} · Arboun ${depositMru} MRU`,
      'reservation',
      extId || customerName,
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  if (entityType === 'stock_86') {
    const prod = resolveProductForTenant(database, tenantId, {
      product_id: pick(p, 'product_id', 'productId', 'id'),
      sku: pick(p, 'sku', 'product_sku', 'productSku'),
      name: pick(p, 'name', 'name_fr', 'nameFr'),
    });
    const rawOos = pick(p, 'is_out_of_stock', 'isOutOfStock');
    const rawAvail = pick(p, 'available');
    const outOfStock = rawOos !== undefined
      ? (rawOos === true || rawOos === 1 || rawOos === 'true' ? 1 : 0)
      : (rawAvail !== undefined ? (rawAvail === false || rawAvail === 0 || rawAvail === 'false' ? 1 : 0) : 1);
    if (prod) {
      database.prepare('UPDATE products SET is_out_of_stock = ?, updated_at = ? WHERE id = ? AND tenant_id = ?')
        .run(outOfStock, nowIso, prod.id, tenantId);
    }
    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_STOCK_86',
      `POS Sync · Rupture 86 (${outOfStock ? 'ÉPUISÉ' : 'DISPO'})`,
      prod ? `${prod.name_fr} (${prod.sku || prod.id})` : (externalId || '-'),
      'product',
      prod ? String(prod.id) : (externalId || '-'),
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  if (entityType === 'kds_ready') {
    const rawOrdKey = String(pick(p, 'order_id', 'orderId', 'order_code', 'orderCode', 'ticket_number', 'ticketNumber', 'id') ?? item.id ?? '').trim();
    const station = String(pick(p, 'station') ?? 'ALL').trim().toUpperCase() || 'ALL';
    let order = null;
    if (rawOrdKey) {
      if (/^\d+$/.test(rawOrdKey)) {
        order = database
          .prepare('SELECT id, order_code, status FROM orders WHERE tenant_id = ? AND COALESCE(is_training, 0) = 0 AND (id = ? OR order_code = ?) ORDER BY CASE WHEN id = ? THEN 0 ELSE 1 END LIMIT 1')
          .get(tenantId, Number(rawOrdKey), rawOrdKey, Number(rawOrdKey));
      } else {
        order = database
          .prepare('SELECT id, order_code, status FROM orders WHERE tenant_id = ? AND COALESCE(is_training, 0) = 0 AND order_code = ? LIMIT 1')
          .get(tenantId, rawOrdKey);
      }
    }
    if (order) {
      if (station === 'ALL') {
        database.prepare("UPDATE order_items SET kds_status = 'READY' WHERE order_id = ?").run(order.id);
      } else {
        database.prepare(`
          UPDATE order_items
          SET kds_status = 'READY'
          WHERE order_id = ?
            AND UPPER(COALESCE(
              NULLIF(kitchen_station, ''),
              (SELECT NULLIF(p.kitchen_station, '') FROM products p WHERE p.id = order_items.product_id),
              'KITCHEN'
            )) = ?
        `).run(order.id, station);
      }
      const { cnt: remaining } = database
        .prepare("SELECT COUNT(*) AS cnt FROM order_items WHERE order_id = ? AND UPPER(COALESCE(NULLIF(kds_status, ''), 'PENDING')) != 'READY'")
        .get(order.id);
      if (remaining === 0 && ['OPEN', 'KDS_PREP'].includes(String(order.status || '').toUpperCase())) {
        database.prepare("UPDATE orders SET status = 'READY' WHERE id = ? AND tenant_id = ?").run(order.id, tenantId);
      }
    }
    insertAudit.run(
      tenantId,
      actor,
      'POS_SYNC_KDS_READY',
      `POS Sync · KDS Prêt (${station})`,
      order ? order.order_code : (rawOrdKey || '-'),
      'order',
      order ? String(order.id) : (rawOrdKey || '-'),
      JSON.stringify(p),
      hm,
      0,
      nowIso,
    );
    return;
  }

  insertAudit.run(
    tenantId,
    actor,
    `POS_SYNC_${entityType.toUpperCase()}`,
    `POS Sync · ${entityType.toUpperCase()}`,
    externalId || 'Événement POS',
    entityType,
    externalId,
    JSON.stringify(p),
    hm,
    0,
    nowIso,
  );
}

function loadHistoricalOrdersForTenant(database, tenantId, limit = 1500) {
  ensureQrMenuSchema(database);
  const safeLimit = Math.max(1, Math.min(5000, Number(limit) || 1500));
  const orderRows = database
    .prepare(`
      SELECT o.*,
             r.pay_method AS receipt_pay_method,
             r.payment_ref AS receipt_ref,
             r.receipt_image_data AS receipt_image_data
      FROM orders o
      LEFT JOIN qr_payment_receipts r ON r.order_id = o.id
      WHERE o.tenant_id = ?
        AND COALESCE(o.is_training, 0) = 0
        AND UPPER(o.status) = 'PAID'
      ORDER BY o.created_at DESC, o.id DESC
      LIMIT ?
    `)
    .all(tenantId, safeLimit);

  if (orderRows.length === 0) return [];

  const auditRows = database
    .prepare(`
      SELECT entity_id, actor, after_json
      FROM audit_logs
      WHERE tenant_id = ?
        AND entity_type = 'order'
      ORDER BY id DESC
      LIMIT 3000
    `)
    .all(tenantId);

  const auditByCode = new Map();
  for (const a of auditRows) {
    const code = String(a.entity_id || '').trim();
    if (!code || auditByCode.has(code)) continue;
    const parsedAfter = parseJson(a.after_json, null);
    auditByCode.set(code, {
      actor: a.actor || '',
      payload: parsedAfter && typeof parsedAfter === 'object' ? parsedAfter : null,
    });
  }

  const getItemsStmt = database.prepare(`
    SELECT oi.*,
           p.sku,
           p.name_fr,
           p.name_ar,
           p.name_en,
           p.category_id,
           p.price_retail,
           p.kitchen_station AS prod_station
    FROM order_items oi
    LEFT JOIN products p ON p.id = oi.product_id
    WHERE oi.order_id = ?
    ORDER BY oi.id ASC
  `);

  return orderRows.map((o) => {
    const code = String(o.order_code || `ORD-${o.id}`).trim();
    const audit = auditByCode.get(code);
    const ap = audit && audit.payload ? audit.payload : {};

    const dbItems = getItemsStmt.all(o.id);
    const auditItems = Array.isArray(ap.items) ? ap.items : [];
    const totalMru = Number(o.total_mru ?? 0);
    const discountMru = Number(o.discount_mru ?? 0);

    let itemsSubtotal = 0;
    const mappedItems = dbItems.length > 0
      ? dbItems.map((it, idx) => {
          const aLine = auditItems[idx] && typeof auditItems[idx] === 'object' ? auditItems[idx] : {};
          const qty = Math.max(1, Number(it.qty ?? aLine.qty ?? 1));
          const unitPrice = Number(it.unit_price ?? aLine.unit_price ?? it.price_retail ?? 0);
          itemsSubtotal += qty * unitPrice;
          const mods = parseJson(it.modifiers_json, []);
          return {
            product_id: String(it.product_id ?? aLine.product_id ?? ''),
            sku: String(it.sku || aLine.sku || ''),
            category_id: it.category_id != null ? String(it.category_id) : String(aLine.category_id || ''),
            name: String(it.name_fr || aLine.name || 'Article'),
            name_fr: String(it.name_fr || aLine.name || 'Article'),
            name_ar: String(it.name_ar || it.name_fr || aLine.name || 'Article'),
            name_en: String(it.name_en || it.name_fr || aLine.name || 'Article'),
            qty,
            base_price: Number(it.price_retail ?? aLine.base_price ?? unitPrice),
            unit_price: unitPrice,
            is_comp: aLine.is_comp === true || aLine.isComp === true,
            is_takeaway: aLine.is_takeaway === true || aLine.isTakeaway === true,
            kitchen_station: String(it.kitchen_station || it.prod_station || aLine.kitchen_station || 'KITCHEN'),
            kitchen_note: String(it.kitchen_note || aLine.kitchen_note || ''),
            modifiers: Array.isArray(mods) ? mods : [],
          };
        })
      : (auditItems.length > 0
          ? auditItems.map((aLine, idx) => {
              const obj = aLine && typeof aLine === 'object' ? aLine : {};
              const qty = Math.max(1, Number(obj.qty ?? obj.quantity ?? 1));
              const unitPrice = Number(obj.unit_price ?? obj.unitPrice ?? obj.price_mru ?? obj.priceMru ?? (idx === 0 ? totalMru + discountMru : 0));
              itemsSubtotal += qty * unitPrice;
              const nm = String(obj.name_fr || obj.nameFr || obj.name || o.notes || `Ticket ${code}`).trim() || `Ticket ${code}`;
              return {
                product_id: String(obj.product_id ?? obj.productId ?? `srv-cloud-${o.id}-${idx}`),
                sku: String(obj.sku || code),
                category_id: String(obj.category_id || obj.categoryId || 'cat-market'),
                name: nm,
                name_fr: nm,
                name_ar: String(obj.name_ar || obj.nameAr || nm),
                name_en: String(obj.name_en || obj.nameEn || nm),
                qty,
                base_price: Number(obj.base_price ?? unitPrice),
                unit_price: unitPrice,
                is_comp: obj.is_comp === true || obj.isComp === true,
                is_takeaway: obj.is_takeaway === true || obj.isTakeaway === true,
                kitchen_station: String(obj.kitchen_station || obj.kitchenStation || 'CAISSE'),
                kitchen_note: String(obj.kitchen_note || obj.kitchenNote || ''),
                modifiers: Array.isArray(obj.modifiers) ? obj.modifiers : [],
              };
            })
          : [{
              product_id: `srv-cloud-${o.id}`,
              sku: code.split('#')[0],
              category_id: 'cat-market',
              name: String(o.notes || `Ticket ${code.split('#')[0]}`).trim(),
              name_fr: String(o.notes || `Ticket ${code.split('#')[0]}`).trim(),
              name_ar: String(o.notes || `Ticket ${code.split('#')[0]}`).trim(),
              name_en: String(o.notes || `Ticket ${code.split('#')[0]}`).trim(),
              qty: 1,
              base_price: totalMru + discountMru,
              unit_price: totalMru + discountMru,
              is_comp: false,
              is_takeaway: true,
              kitchen_station: 'CAISSE',
              kitchen_note: '',
              modifiers: [],
            }]);

    if (totalMru === 0 && discountMru === 0 && itemsSubtotal > 0 && mappedItems.every((l) => !l.is_comp)) {
      for (const l of mappedItems) l.is_comp = true;
    }

    const rawPayments = parseJson(o.payments_json, []);
    const payments = Array.isArray(rawPayments) && rawPayments.length > 0
      ? rawPayments
      : [{ method: o.pay_method || 'Cash', amount_mru: totalMru }];

    const explicitDiscPct = Number(ap.discount_percent ?? ap.discountPercent ?? 0);
    const computedDiscPct = explicitDiscPct > 0
      ? explicitDiscPct
      : (discountMru > 0 && itemsSubtotal > 0
        ? Number(((discountMru / itemsSubtotal) * 100).toFixed(2))
        : 0);

    const staffName = String(
      ap.cashier_name || ap.cashierName || ap.server_name || ap.serverName || ap.staff_name || ap.staffName || (audit && audit.actor) || 'Caisse',
    ).trim() || 'Caisse';
    const cashierName = String(ap.cashier_name || ap.cashierName || staffName).trim() || staffName;
    const serverName = String(ap.server_name || ap.serverName || '').trim();

    const createdAt = String(ap.created_at || ap.createdAt || o.created_at || '').trim();
    const paidAt = String(ap.paid_at || ap.paidAt || o.created_at || createdAt).trim();
    const receiptImg = String(o.receipt_image_data || ap.payment_receipt_url || ap.paymentReceiptUrl || '').trim();
    const receiptRef = String(o.receipt_ref || ap.payment_ref || ap.paymentRef || '').trim();
    const onlinePayMethod = String(o.receipt_pay_method || ap.online_pay_method || o.pay_method || '').trim();

    return {
      id: String(ap.id || `ORD-CLOUD-${o.id}`),
      ticket_number: String(ap.ticket_number || code),
      order_code: code,
      table_code: o.table_name || ap.table_code || 'COMPTOIR',
      staff_name: staffName,
      cashier_name: cashierName,
      ...(serverName ? { server_name: serverName } : {}),
      service_mode: o.service_mode || o.channel || ap.service_mode || 'DINE_IN',
      delivery_zone: o.delivery_zone || ap.delivery_zone || '',
      delivery_fee_mru: Number(o.delivery_fee_mru ?? ap.delivery_fee_mru ?? 0),
      customer_name: o.customer_name || ap.customer_name || '',
      customer_phone: o.customer_phone || ap.customer_phone || '',
      delivery_address: o.delivery_address || ap.delivery_address || '',
      delivery_driver: ap.delivery_driver || '',
      delivery_driver_phone: ap.delivery_driver_phone || '',
      notes: o.notes || ap.notes || '',
      discount_mru: discountMru,
      discount_percent: computedDiscPct,
      arboun_deposit_mru: Number(ap.arboun_mru ?? ap.arboun_deposit_mru ?? 0),
      total_mru: totalMru,
      tva_mru: Number(o.tva_mru ?? 0),
      pay_method: o.pay_method || 'Cash',
      ...(receiptImg ? { payment_receipt_url: receiptImg } : {}),
      ...(receiptRef ? { payment_ref: receiptRef } : {}),
      ...(onlinePayMethod ? { online_pay_method: onlinePayMethod } : {}),
      payments,
      status: 'paid',
      created_at: createdAt,
      paid_at: paidAt,
      is_training: false,
      items: mappedItems,
    };
  });
}

function loadHistoricalRemakesForTenant(database, tenantId, limit = 500) {
  const safeLimit = Math.max(1, Math.min(2000, Number(limit) || 500));
  return database
    .prepare(`
      SELECT rrc.*,
             o.order_code,
             p.name_fr AS product_name,
             p.sku AS product_sku
      FROM returns_remakes_comps rrc
      LEFT JOIN orders o ON o.id = rrc.order_id
      LEFT JOIN products p ON p.id = rrc.product_id
      WHERE rrc.tenant_id = ?
      ORDER BY rrc.created_at DESC, rrc.id DESC
      LIMIT ?
    `)
    .all(tenantId, safeLimit)
    .map((r) => ({
      id: `RRC-CLOUD-${r.id}`,
      type: String(r.type || 'REMAKE').toLowerCase(),
      orderTicket: String(r.order_code || (r.order_id ? `ORD-${r.order_id}` : '-')),
      itemName: String(r.product_name || 'Article'),
      sku: String(r.product_sku || ''),
      quantity: Math.max(1, Number(r.qty ?? 1)),
      amountMru: Number(r.amount_mru ?? 0),
      reason: String(r.reason || ''),
      staffName: String(r.approved_by || 'Caisse'),
      approvedBy: String(r.approved_by || 'Caisse'),
      createdAt: String(r.created_at || ''),
    }));
}

function createApp(options = {}) {
  const { database, dbPath, ownsDb } = resolveDatabase(options);
  const pgBackup = options.pgBackup || null;
  const effectiveJwtSecret =
    options.jwtSecret !== undefined
      ? options.jwtSecret
      : (process.env.JWT_SECRET || DEFAULT_JWT_SECRET);
  const standardLimit =
    options.maxBodyBytes !== undefined ? Number(options.maxBodyBytes) : 1 * 1024 * 1024;
  const catalogLimit =
    options.maxBodyBytes !== undefined ? Number(options.maxBodyBytes) : 10 * 1024 * 1024;

  let dbClosed = false;
  const closeDb = () => {
    if (!ownsDb || dbClosed) return;
    dbClosed = true;
    try {
      database.close();
    } catch {
      // ignore close errors
    }
  };

  const handler = async (req, res) => {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, CORS_HEADERS);
      return res.end();
    }

    if (pgBackup && ['POST', 'PATCH', 'PUT', 'DELETE'].includes(req.method)) {
      res.once('finish', () => {
        if (res.statusCode < 400) {
          pgBackup.schedulePush(database, dbPath);
        }
      });
    }

    const url = new URL(req.url || '/', 'http://localhost');
    const p = url.pathname;

    try {
      // 1. Health check (Public)
      if (req.method === 'GET' && (p === '/health' || p === '/healthz')) {
        const { cnt } = database.prepare('SELECT COUNT(*) AS cnt FROM tenants').get();
        const backups = listSqliteBackups(dbPath);
        return sendJson(res, 200, {
          ok: true,
          service: 'fulltek-cloud-api',
          dbPath,
          tenants: cnt,
          pgBackup: pgBackup ? pgBackup.getStatus() : { enabled: false },
          sqliteBackups: {
            count: backups.length,
            latestFile: backups[0]?.filename || null,
            latestAt: backups[0]?.createdAt || null,
          },
        });
      }

      // 1a. Shared Documents (Instant WhatsApp PDF A4 & Excel/CSV links)
      if (req.method === 'POST' && p === '/api/shared-docs') {
        database.exec(`
          CREATE TABLE IF NOT EXISTS shared_docs (
            token TEXT PRIMARY KEY,
            tenant_code TEXT DEFAULT '',
            kind TEXT NOT NULL,
            title TEXT DEFAULT '',
            filename TEXT DEFAULT '',
            content TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        `);
        const body = await readJsonBody(req, 2 * 1024 * 1024);
        const kind = body.kind === 'csv' ? 'csv' : 'pdf_html';
        const content = typeof body.content === 'string' ? body.content : '';
        if (!content.trim()) {
          return sendJson(res, 400, { error: 'Contenu du document vide.' });
        }
        const title = String(body.title || 'Document Full-Tek').slice(0, 180);
        const safeFilename = String(body.filename || (kind === 'csv' ? 'export.csv' : 'document.pdf'))
          .replace(/[^a-zA-Z0-9._-]/g, '_')
          .slice(0, 120);
        const tenantCode = String(body.tenantCode || '').slice(0, 64);
        const token = crypto.randomBytes(8).toString('hex');
        const nowIso = new Date().toISOString();
        database.prepare(
          'INSERT INTO shared_docs (token, tenant_code, kind, title, filename, content, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)'
        ).run(token, tenantCode, kind, title, safeFilename, content, nowIso);
        // Opportunistic cleanup of docs older than 90 days
        try {
          const cutoff = new Date(Date.now() - 90 * 24 * 3600 * 1000).toISOString();
          database.prepare('DELETE FROM shared_docs WHERE created_at < ?').run(cutoff);
        } catch (_) {}
        const proto = req.headers['x-forwarded-proto'] || 'https';
        const hostHeader = req.headers['x-forwarded-host'] || req.headers.host || 'api.full-tek.com';
        const ext = kind === 'csv' ? '.csv' : '';
        return sendJson(res, 200, {
          ok: true,
          token,
          url: `${proto}://${hostHeader}/d/${token}${ext}`,
        });
      }

      if (req.method === 'GET' && p.startsWith('/d/')) {
        database.exec(`
          CREATE TABLE IF NOT EXISTS shared_docs (
            token TEXT PRIMARY KEY,
            tenant_code TEXT DEFAULT '',
            kind TEXT NOT NULL,
            title TEXT DEFAULT '',
            filename TEXT DEFAULT '',
            content TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        `);
        const rawTok = p.slice(3).replace(/\.csv$/i, '').replace(/[^a-fA-F0-9]/g, '');
        if (!rawTok) {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
          res.end('Document introuvable.');
          return;
        }
        const doc = database.prepare('SELECT * FROM shared_docs WHERE token = ?').get(rawTok);
        if (!doc) {
          res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
          res.end('Document expiré ou introuvable.');
          return;
        }
        if (doc.kind === 'csv') {
          const fname = (doc.filename || 'export_fulltek.csv').endsWith('.csv')
            ? (doc.filename || 'export_fulltek.csv')
            : `${doc.filename}.csv`;
          const csvBody = doc.content.startsWith('\uFEFF') ? doc.content : `\uFEFF${doc.content}`;
          res.writeHead(200, {
            'Content-Type': 'text/csv; charset=utf-8',
            'Content-Disposition': `attachment; filename="${fname}"`,
            'Cache-Control': 'public, max-age=86400',
            'Access-Control-Allow-Origin': '*',
          });
          res.end(csvBody);
          return;
        }
        const escTitle = String(doc.title || 'Document Full-Tek')
          .replace(/&/g, '&amp;')
          .replace(/</g, '&lt;')
          .replace(/>/g, '&gt;');
        const trimmed = String(doc.content || '').trim();
        const isFullDoc = trimmed.toLowerCase().startsWith('<!doctype') || trimmed.toLowerCase().startsWith('<html');
        const htmlOut = isFullDoc ? trimmed : `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>${escTitle}</title>
<style>
  @page { size: A4 portrait; margin: 12mm; }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: 'Segoe UI', Arial, sans-serif; color: #0f172a; background: #f8fafc; font-size: 12.5px; line-height: 1.45; }
  .toolbar { position: sticky; top: 0; z-index: 20; display: flex; flex-wrap: wrap; gap: 10px; justify-content: space-between; align-items: center; padding: 12px 18px; background: #0f172a; color: #ffffff; box-shadow: 0 2px 8px rgba(0,0,0,0.18); }
  .toolbar button { background: #16a34a; color: #ffffff; border: none; border-radius: 8px; padding: 9px 18px; font-weight: 800; font-size: 13px; cursor: pointer; }
  .page { max-width: 210mm; margin: 16px auto; padding: 16px 20px 28px; background: #ffffff; box-shadow: 0 2px 14px rgba(15,23,42,0.08); border-radius: 8px; overflow-x: auto; }
  .header { display: flex; flex-wrap: wrap; justify-content: space-between; gap: 10px; border-bottom: 2px solid #0f172a; padding-bottom: 10px; margin-bottom: 14px; }
  .header h1 { margin: 0 0 4px; font-size: 18px; color: #0f172a; }
  .meta { font-size: 11px; color: #475569; }
  h2 { margin: 16px 0 6px; font-size: 13.5px; color: #0f172a; background: #f1f5f9; padding: 6px 10px; border-left: 4px solid #10b981; }
  table { width: 100%; border-collapse: collapse; margin-bottom: 10px; }
  th, td { border: 1px solid #cbd5e1; padding: 5px 8px; text-align: left; }
  th { background: #f8fafc; font-weight: 800; font-size: 11px; }
  td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
  .total-row td { font-weight: 900; background: #ecfdf5; }
  @media print {
    body { background: #ffffff; }
    .toolbar { display: none !important; }
    .page { margin: 0; padding: 0; box-shadow: none; border-radius: 0; max-width: none; }
  }
</style>
</head>
<body>
  <div class="toolbar">
    <div><b>${escTitle}</b> · Full-Tek ERP</div>
    <button onclick="window.print()">Télécharger / Imprimer PDF</button>
  </div>
  <div class="page">${doc.content}</div>
</body>
</html>`;
        res.writeHead(200, {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'public, max-age=86400',
          'Access-Control-Allow-Origin': '*',
        });
        res.end(htmlOut);
        return;
      }

      // 1b. Public Full-Tek Print Bridge Downloads (100% Native Windows 1-click installer, zero Node.js)
      if (req.method === 'GET' && p === '/public/print-bridge/agent.ps1') {
        const psPath = path.join(__dirname, 'print_bridge_agent.ps1');
        if (!fs.existsSync(psPath)) {
          return sendJson(res, 404, { error: 'Print Bridge agent Windows introuvable.' });
        }
        const rawContent = fs.readFileSync(psPath, 'utf8');
        // Always include UTF-8 BOM (\uFEFF) so Windows PowerShell 5.1 (-File) never misreads UTF-8 as CP1252!
        const content = rawContent.startsWith('\uFEFF') ? rawContent : '\uFEFF' + rawContent;
        res.writeHead(200, {
          'Content-Type': 'text/plain; charset=utf-8',
          'Content-Disposition': 'attachment; filename="fulltek-print-bridge.ps1"',
          'Cache-Control': 'no-store, no-cache, must-revalidate',
          'Access-Control-Allow-Origin': '*',
        });
        res.end(content);
        return;
      }

      if (req.method === 'GET' && p === '/public/print-bridge/server.js') {
        const agentPath = path.join(__dirname, 'print_bridge_agent.js');
        if (!fs.existsSync(agentPath)) {
          return sendJson(res, 404, { error: 'Print Bridge agent introuvable.' });
        }
        const content = fs.readFileSync(agentPath, 'utf8');
        res.writeHead(200, {
          'Content-Type': 'application/javascript; charset=utf-8',
          'Content-Disposition': 'attachment; filename="fulltek-print-bridge.js"',
          'Access-Control-Allow-Origin': '*',
        });
        res.end(content);
        return;
      }

      if (req.method === 'GET' && p === '/public/print-bridge/install.ps1') {
        const proto = req.headers['x-forwarded-proto'] || 'https';
        const hostHeader = req.headers['x-forwarded-host'] || req.headers.host || 'api.full-tek.com';
        const psUrl = `${proto}://${hostHeader}/public/print-bridge/agent.ps1`;
        const jsUrl = `${proto}://${hostHeader}/public/print-bridge/server.js`;
        const rawMod = String(url.searchParams.get('module') || '').trim().toLowerCase();
        const refHeader = String(req.headers.referer || '').toLowerCase();
        const appMod = rawMod === 'market' || (!rawMod && refHeader.includes('market.'))
          ? 'market'
          : (rawMod === 'hotel' || (!rawMod && refHeader.includes('hotel.')) ? 'hotel' : 'resto');
        const appUrl = appMod === 'market'
          ? 'https://market.full-tek.com/'
          : (appMod === 'hotel' ? 'https://hotel.full-tek.com/' : 'https://app.full-tek.com/');
        const appBanner = appMod === 'market'
          ? 'FULL-TEK MARKET'
          : (appMod === 'hotel' ? 'FULL-TEK HOTEL' : 'FULL-TEK RESTO');
        const shortcutName = appMod === 'market'
          ? 'Full-Tek Market Caisse'
          : (appMod === 'hotel' ? 'Full-Tek Hotel PMS' : 'Full-Tek Resto Caisse');
        const launcherFile = appMod === 'market'
          ? 'Launch-FullTek-Market-Caisse.ps1'
          : (appMod === 'hotel' ? 'Launch-FullTek-Hotel-PMS.ps1' : 'Launch-FullTek-Caisse.ps1');
        const installerPs1 = [
          "$ErrorActionPreference = 'Stop'",
          "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12",
          "",
          "Write-Host '============================================================' -ForegroundColor Cyan",
          `Write-Host '  ${appBanner} - PRINT BRIDGE & RELAIS LAN WI-FI (1-CLIC)' -ForegroundColor Cyan`,
          "Write-Host '  Impression directe + Synchro Multi-Caisses sans Internet' -ForegroundColor Cyan",
          "Write-Host '============================================================' -ForegroundColor Cyan",
          "Write-Host ''",
          "",
          "$ftDir = Join-Path $env:LOCALAPPDATA 'FullTekPrintBridge'",
          "if (-not (Test-Path $ftDir)) { New-Item -ItemType Directory -Path $ftDir -Force | Out-Null }",
          "$psPath = Join-Path $ftDir 'fulltek-print-bridge.ps1'",
          "$jsPath = Join-Path $ftDir 'fulltek-print-bridge.js'",
          "$startScript = Join-Path $ftDir 'start-bridge.ps1'",
          `$launcherScript = Join-Path $ftDir '${launcherFile}'`,
          "",
          "Write-Host '[1/4] Telechargement du pilote Full-Tek Print Bridge & Relais LAN...'",
          "try {",
          `  Invoke-WebRequest -UseBasicParsing -Uri '${psUrl}' -OutFile $psPath`,
          "} catch {",
          "  Write-Host ('[ERREUR] Impossible de telecharger agent.ps1 : ' + $_.Exception.Message) -ForegroundColor Red",
          "  exit 1",
          "}",
          "try {",
          `  Invoke-WebRequest -UseBasicParsing -Uri '${jsUrl}' -OutFile $jsPath`,
          "} catch {",
          "  Write-Host '[INFO] Mode PowerShell natif utilise (server.js optionnel).' -ForegroundColor Yellow",
          "}",
          "if (-not (Test-Path $psPath)) {",
          "  Write-Host '[ERREUR] Le fichier pilote est manquant apres telechargement.' -ForegroundColor Red",
          "  exit 1",
          "}",
          "",
          "Write-Host '[2/4] Configuration du demarrage automatique propre (sans wscript.exe)...'",
          "$oldVbs = Join-Path $env:APPDATA 'Microsoft\\Windows\\Start Menu\\Programs\\Startup\\FullTekPrintBridge.vbs'",
          "if (Test-Path $oldVbs) { Remove-Item -Path $oldVbs -Force -ErrorAction SilentlyContinue }",
          "",
          "$startBridgeCode = @'",
          "$ErrorActionPreference = 'SilentlyContinue'",
          "try {",
          "  $h = Invoke-RestMethod -Uri 'http://127.0.0.1:19100/health' -TimeoutSec 2",
          "  if ($h -and $h.ok) { exit 0 }",
          "} catch {}",
          "# Si un ancien processus bloque le port 19100 sans repondre, le nettoyer avant de relancer",
          "try {",
          "  Get-CimInstance Win32_Process | Where-Object {",
          "    $_.ProcessId -ne $PID -and ($_.CommandLine -like '*fulltek-print-bridge*')",
          "  } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }",
          "  Start-Sleep -Milliseconds 300",
          "} catch {}",
          "$dir = $PSScriptRoot",
          "$js = Join-Path $dir 'fulltek-print-bridge.js'",
          "$ps1 = Join-Path $dir 'fulltek-print-bridge.ps1'",
          "$nodeCmd = Get-Command node.exe -ErrorAction SilentlyContinue",
          "if ($nodeCmd -and (Test-Path $js)) {",
          "  Start-Process -FilePath $nodeCmd.Source -ArgumentList ('\"' + $js + '\"') -WorkingDirectory $dir -WindowStyle Hidden",
          "} elseif (Test-Path $ps1) {",
          "  Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-WindowStyle','Hidden','-ExecutionPolicy','Bypass','-File',$ps1) -WorkingDirectory $dir -WindowStyle Hidden",
          "}",
          "'@",
          "Set-Content -Path $startScript -Value $startBridgeCode -Encoding UTF8",
          "",
          "$runKey = 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Run'",
          "$runCmd = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"' + $startScript + '\"'",
          "try {",
          "  New-ItemProperty -Path $runKey -Name 'FullTekPrintBridge' -Value $runCmd -PropertyType String -Force | Out-Null",
          "} catch {}",
          "try {",
          "  $startupFolder = [Environment]::GetFolderPath('Startup')",
          "  if ($startupFolder -and (Test-Path $startupFolder)) {",
          "    $startupCmdPath = Join-Path $startupFolder 'FullTekPrintBridge.cmd'",
          "    $cmdLines = '@echo off' + \"`r`n\" + 'start \"\" /min powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"' + $startScript + '\"' + \"`r`n\"",
          "    [System.IO.File]::WriteAllText($startupCmdPath, $cmdLines, [System.Text.Encoding]::ASCII)",
          "  }",
          "} catch {}",
          "try {",
          "  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"' + $startScript + '\"')",
          "  $trigger = New-ScheduledTaskTrigger -AtLogOn",
          "  Register-ScheduledTask -TaskName 'FullTekPrintBridge' -Action $action -Trigger $trigger -Force -ErrorAction SilentlyContinue | Out-Null",
          "} catch {}",
          "",
          "Write-Host '[3/4] Autorisation reseau local Chrome/Edge + raccourci Caisse auto-bridge...'",
          "$policyPaths = @(",
          "  'HKCU:\\Software\\Policies\\Google\\Chrome\\LocalNetworkAccessAllowedForUrls',",
          "  'HKCU:\\Software\\Policies\\Google\\Chrome\\InsecurePrivateNetworkRequestsAllowedForUrls',",
          "  'HKCU:\\Software\\Policies\\Microsoft\\Edge\\LocalNetworkAccessAllowedForUrls',",
          "  'HKCU:\\Software\\Policies\\Microsoft\\Edge\\InsecurePrivateNetworkRequestsAllowedForUrls'",
          ")",
          "foreach ($regPath in $policyPaths) {",
          "  try {",
          "    if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }",
          "    New-ItemProperty -Path $regPath -Name '1' -Value 'https://app.full-tek.com' -PropertyType String -Force | Out-Null",
          "    New-ItemProperty -Path $regPath -Name '2' -Value 'https://market.full-tek.com' -PropertyType String -Force | Out-Null",
          "    New-ItemProperty -Path $regPath -Name '3' -Value 'https://hotel.full-tek.com' -PropertyType String -Force | Out-Null",
          "  } catch {}",
          "}",
          "try {",
          "  $fwExists = (netsh advfirewall firewall show rule name=\"FullTek LAN Relay 19100\" 2>$null | Out-String) -match 'FullTek LAN Relay 19100'",
          "  if (-not $fwExists) {",
          "    Write-Host '[INFO] Ouverture du port pare-feu Windows 19100 (LAN Multi-Caisses)...' -ForegroundColor Cyan",
          "    $fwCmd = 'advfirewall firewall add rule name=\"FullTek LAN Relay 19100\" dir=in action=allow protocol=TCP localport=19100 profile=any'",
          "    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)",
          "    if ($isAdmin) {",
          "      netsh advfirewall firewall add rule name=\"FullTek LAN Relay 19100\" dir=in action=allow protocol=TCP localport=19100 profile=any | Out-Null",
          "    } else {",
          "      Start-Process -FilePath 'netsh.exe' -ArgumentList $fwCmd -Verb RunAs -WindowStyle Hidden -Wait -ErrorAction SilentlyContinue",
          "    }",
          "  }",
          "} catch {}",
          "",
          "$launcherCode = @'",
          "$ErrorActionPreference = 'SilentlyContinue'",
          "$startScript = Join-Path $PSScriptRoot 'start-bridge.ps1'",
          "if (Test-Path $startScript) {",
          "  & $startScript",
          "  Start-Sleep -Milliseconds 800",
          "}",
          "$browsers = @(",
          "  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',",
          "  'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',",
          "  'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',",
          "  'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe'",
          ")",
          "$b = $browsers | Where-Object { Test-Path $_ } | Select-Object -First 1",
          "if ($b) {",
          `  Start-Process -FilePath $b -ArgumentList '--app=${appUrl} --disable-features=LocalNetworkAccessChecks,BlockInsecurePrivateNetworkRequests'`,
          "} else {",
          `  Start-Process '${appUrl}'`,
          "}",
          "'@",
          "Set-Content -Path $launcherScript -Value $launcherCode -Encoding UTF8",
          "",
          "try {",
          "  $browsers = @(",
          "    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',",
          "    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',",
          "    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',",
          "    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe'",
          "  )",
          "  $b = $browsers | Where-Object { Test-Path $_ } | Select-Object -First 1",
          "  $ws = New-Object -ComObject WScript.Shell",
          "  $desk = [Environment]::GetFolderPath('Desktop')",
          `  $sc = $ws.CreateShortcut((Join-Path $desk '${shortcutName}.lnk'))`,
          "  $sc.TargetPath = 'powershell.exe'",
          "  $sc.Arguments = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"' + $launcherScript + '\"'",
          "  if ($b) { $sc.IconLocation = $b + ',0' }",
          "  $sc.Save()",
          "} catch {",
          "  Write-Host ('[INFO] Raccourci Bureau ignore : ' + $_.Exception.Message) -ForegroundColor Yellow",
          "}",
          "",
          "Write-Host '[4/4] Demarrage du service Print Bridge & Relais LAN sur le port 19100...'",
          "try {",
          "  Get-CimInstance Win32_Process | Where-Object {",
          "    $_.ProcessId -ne $PID -and ($_.CommandLine -like '*fulltek-print-bridge*' -or $_.CommandLine -like '*FullTekPrintBridge*')",
          "  } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }",
          "} catch {}",
          "Start-Sleep -Seconds 1",
          "& $startScript",
          "",
          "$ready = $false",
          "for ($i = 0; $i -lt 8; $i++) {",
          "  Start-Sleep -Seconds 1",
          "  try {",
          "    $r = Invoke-RestMethod -Uri 'http://127.0.0.1:19100/health' -TimeoutSec 2",
          "    if ($r -and $r.ok) {",
          "      $ready = $true",
          "      Write-Host ('[OK] Full-Tek Print Bridge & Relais LAN ACTIF (v' + $r.version + ') sur port 19100 !') -ForegroundColor Green",
          "      if ($r.lanIps) {",
          "        Write-Host ('     Adresse Wi-Fi LAN pour Tablettes/KDS : http://' + ($r.lanIps -join ', http://') + ':19100') -ForegroundColor Cyan",
          "      }",
          "      break",
          "    }",
          "  } catch {}",
          "}",
          "if (-not $ready) {",
          "  Write-Host '[ERREUR] Le service ne repond pas encore sur 127.0.0.1:19100. Verifiez votre antivirus/pare-feu ou relancez.' -ForegroundColor Red",
          "}",
          "Write-Host ''",
          `Write-Host '[INFO] Raccourci "${shortcutName}" pret sur le Bureau Windows.' -ForegroundColor White`,
          `Write-Host '       Fermez Chrome puis ouvrez le raccourci "${shortcutName}" : Detecter marchera a 100% !' -ForegroundColor White`,
          "Write-Host ''",
        ].join('\r\n');
        res.writeHead(200, {
          'Content-Type': 'text/plain; charset=utf-8',
          'Content-Disposition': 'attachment; filename="fulltek-install.ps1"',
          'Access-Control-Allow-Origin': '*',
        });
        res.end(installerPs1);
        return;
      }

      if (req.method === 'GET' && p === '/public/print-bridge/install.bat') {
        const proto = req.headers['x-forwarded-proto'] || 'https';
        const hostHeader = req.headers['x-forwarded-host'] || req.headers.host || 'api.full-tek.com';
        const rawMod = String(url.searchParams.get('module') || '').trim().toLowerCase();
        const refHeader = String(req.headers.referer || '').toLowerCase();
        const appMod = rawMod === 'market' || (!rawMod && refHeader.includes('market.'))
          ? 'market'
          : (rawMod === 'hotel' || (!rawMod && refHeader.includes('hotel.')) ? 'hotel' : 'resto');
        const modLabel = appMod === 'market' ? 'Market' : (appMod === 'hotel' ? 'Hotel' : 'Resto');
        const installerUrl = `${proto}://${hostHeader}/public/print-bridge/install.ps1?module=${appMod}`;
        const bat = [
          '@echo off',
          `title Installation Full-Tek ${modLabel} Print Bridge & Relais LAN v2.7`,
          'set "INST=%TEMP%\\fulltek-install.ps1"',
          `powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri '${installerUrl}' -OutFile $env:INST"`,
          'if not exist "%INST%" (',
          '  echo [ERREUR] Impossible de telecharger l installeur. Verifiez votre connexion Internet.',
          '  pause',
          '  exit /b 1',
          ')',
          'powershell -NoProfile -ExecutionPolicy Bypass -File "%INST%"',
          'del /F /Q "%INST%" >nul 2>nul',
          'pause',
        ].join('\r\n');
        res.writeHead(200, {
          'Content-Type': 'application/octet-stream',
          'Content-Disposition': `attachment; filename="FullTek-${modLabel}-Print-Bridge-Install.bat"`,
          'Access-Control-Allow-Origin': '*',
        });
        res.end(bat);
        return;
      }

      // 2. Tenant Owner Login (Public)
      if (req.method === 'POST' && p === '/api/auth/login') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const loginId = String(b.username || '').trim();
        let row = database
          .prepare('SELECT * FROM tenants WHERE LOWER(username) = LOWER(?)')
          .get(loginId);
        let userRow = null;
        let isIndividualUserLogin = false;

        if (row && verifyPassword(b.password, row.password_hash)) {
          userRow = database
            .prepare('SELECT id, full_name, username, role, email, phone FROM users WHERE tenant_id = ? AND LOWER(username) = LOWER(?) LIMIT 1')
            .get(row.id, row.username);
        } else {
          // Also support individual user accounts created via /api/admin/tenants/:id/users
          const foundUser = database
            .prepare('SELECT id, tenant_id, full_name, username, pass_hash, role, email, phone FROM users WHERE LOWER(username) = LOWER(?) LIMIT 1')
            .get(loginId);
          if (!foundUser || !verifyPassword(b.password, foundUser.pass_hash)) {
            return sendJson(res, 401, { error: 'Identifiant ou mot de passe incorrect' });
          }
          row = database
            .prepare('SELECT * FROM tenants WHERE id = ?')
            .get(foundUser.tenant_id);
          if (!row) {
            return sendJson(res, 401, { error: 'Boutique introuvable pour ce compte' });
          }
          userRow = foundUser;
          isIndividualUserLogin = true;
        }

        if (row.status === 'locked') {
          return sendJson(res, 403, { error: 'Tenant account is locked' });
        }

        // Zero-Trust Device Allowlist (Parc d'Appareils Autorisés : MAC/HWID + Device ID)
        const devEval = evaluateLoginDevice(database, {
          tenant: row,
          deviceId: String(b.deviceId || req.headers['x-fulltek-device-id'] || '').trim(),
          hwid: String(b.hwid || req.headers['x-fulltek-hwid'] || '').trim(),
          macAddress: String(b.macAddress || req.headers['x-fulltek-mac'] || '').trim(),
          label: String(b.deviceName || b.terminalName || req.headers['x-fulltek-device-name'] || 'Poste POS').trim(),
          platform: String(b.platform || '').trim(),
          req,
        });
        if (!devEval.allowed) {
          return sendJson(res, 403, {
            error: devEval.error,
            code: devEval.code,
            device: devEval.device,
          });
        }

        // Anti-concurrent login lock for individual user accounts (or explicit account lock)
        const deviceId = String(b.deviceId || '').trim();
        const terminalName = String(b.terminalName || 'Poste POS').trim().slice(0, 120);
        const forceTakeover = Boolean(b.force);
        if (deviceId && (isIndividualUserLogin || Boolean(b.enforceAccountLock))) {
          const accountKey = `account:${String(userRow?.username || row.username || loginId).trim().toLowerCase()}`;
          const displayName = String(userRow?.full_name || userRow?.username || row.manager || row.username).trim();
          const claim = claimPosSession(database, {
            tenantId: row.id,
            sessionKey: accountKey,
            staffName: displayName,
            staffRole: String(userRow?.role || 'OWNER'),
            deviceId,
            terminalName,
            userAgent: String(req.headers['user-agent'] || '').slice(0, 200),
            force: forceTakeover,
          });
          if (!claim.ok) {
            const otherTerm = claim.conflict?.terminalName || 'un autre poste';
            return sendJson(res, 409, {
              error: 'SESSION_CONFLICT',
              message: `Ce compte (${displayName}) est déjà en cours d'utilisation sur un autre poste (${otherTerm}). Déconnectez l'autre poste d'abord.`,
              conflict: claim.conflict,
            });
          }
        }
        const token = signJwt(
          {
            tenantId: row.id,
            tenantCode: row.tenant_code,
            module: row.module,
            userId: userRow?.id ?? null,
            role: userRow?.role || 'OWNER',
          },
          90 * 86400, // 90 jours pour les terminaux POS caisse (évite HTTP 401 après 24h)
          effectiveJwtSecret,
        );
        return sendJson(res, 200, {
          token,
          tenant: serializeTenant(row, {
            includeOwnerPin: (userRow?.role || 'OWNER').toUpperCase() === 'OWNER',
          }),
          user: {
            id: userRow?.id ?? null,
            username: userRow?.username || row.username,
            fullName: userRow?.full_name || row.manager || row.name,
            role: userRow?.role || 'OWNER',
            email: userRow?.email || row.email || '',
            phone: userRow?.phone || row.phone || '',
          },
        });
      }

      let m;

      // 2a-hotel. Public Hotel Direct Booking Engine (/book/:tenantCode) & QR Guest Portal (/guest/:tenantCode/:room)
      if (
        p.startsWith('/book/') ||
        p.startsWith('/guest/') ||
        p.startsWith('/public/hotel/')
      ) {
        const handledHotel = await handlePublicHotelRoute({
          req,
          res,
          pathname: p,
          database,
          sendJson,
          readJsonBody,
          standardLimit,
        });
        if (handledHotel) return;
      }

      // 2a. Public QR Menu Web App (/m/:tenantCode) & Public Ordering APIs (/public/*)
      if (p.startsWith('/m/') || p.startsWith('/public/')) {
        const handledQr = await handlePublicQrRoute({
          req,
          res,
          url,
          pathname: p,
          database,
          sendJson,
          readJsonBody,
          DEFAULT_DELIVERY_ZONES,
          standardLimit,
        });
        if (handledQr) return;
      }

      // 2a-paybridge. Public Android PayBridge Device Ingest (Push Notifications + Merchant SMS)
      if (p === '/api/paybridge/ingest') {
        const handledPb = await handlePayBridgeRoute({
          req,
          res,
          url,
          pathname: p,
          database,
          currentTenant: null,
          sendJson,
          readJsonBody,
        });
        if (handledPb) return;
      }

      // 2b. Centralized Tenant JWT Auth Guard for ALL /api/pos/* routes
      let currentTenant = null;
      if (p === '/api/pos' || p.startsWith('/api/pos/')) {
        currentTenant = requireTenantAuth(req, res, database, {
          jwtSecret: effectiveJwtSecret,
          sendJson,
        });
        if (!currentTenant) return;

        // 2b-sec. Zero-Trust Device Allowlist enforcement & management routes
        const deviceOk = enforceRequestDeviceAuth(database, {
          tenant: currentTenant,
          req,
          res,
          sendJson,
        });
        if (!deviceOk) return;

        if (p.startsWith('/api/pos/security/')) {
          const handledSec = await handlePosSecurityRoute({
            req,
            res,
            pathname: p,
            database,
            currentTenant,
            sendJson,
            readJsonBody,
          });
          if (handledSec) return;
        }

        // 2b-qr. POS QR Menu Settings, Incoming QR Orders, Kiosk Orders & Waiter Alerts
        if (p.startsWith('/api/pos/qr/') || p.startsWith('/api/pos/kiosk/')) {
          const handledPosQr = await handlePosQrRoute({
            req,
            res,
            pathname: p,
            database,
            currentTenant,
            sendJson,
            readJsonBody,
            standardLimit,
          });
          if (handledPosQr) return;
        }

        // 2b-paybridge. POS PayBridge Config, Live Verification & Anti-Replay Claim
        if (p.startsWith('/api/pos/paybridge/')) {
          const handledPbPos = await handlePayBridgeRoute({
            req,
            res,
            url,
            pathname: p,
            database,
            currentTenant,
            sendJson,
            readJsonBody,
          });
          if (handledPbPos) return;
        }

        // 2b-session. Single-Session Anti-Concurrent Login Lock (Resto / Market / Hotel)
        if (req.method === 'POST' && p === '/api/pos/session/claim') {
          const b = (await readJsonBody(req, 16 * 1024)) || {};
          const sessionKey = String(b.sessionKey || '').trim().toLowerCase().slice(0, 120);
          const deviceId = String(b.deviceId || '').trim().slice(0, 120);
          const staffName = String(b.staffName || 'Utilisateur').trim().slice(0, 120);
          const staffRole = String(b.staffRole || 'CASHIER').trim().slice(0, 40);
          const terminalName = String(b.terminalName || 'Poste POS').trim().slice(0, 120);
          const force = Boolean(b.force);
          if (!sessionKey || !deviceId) {
            return sendJson(res, 400, { error: 'sessionKey et deviceId requis' });
          }
          const claim = claimPosSession(database, {
            tenantId: currentTenant.id,
            sessionKey,
            staffName,
            staffRole,
            deviceId,
            terminalName,
            userAgent: String(req.headers['user-agent'] || '').slice(0, 200),
            force,
          });
          if (!claim.ok) {
            const otherTerm = claim.conflict?.terminalName || 'un autre poste';
            return sendJson(res, 409, {
              error: 'SESSION_CONFLICT',
              message: `Cet utilisateur (${staffName}) est déjà en cours d'utilisation sur un autre poste (${otherTerm}). Déconnectez l'autre poste d'abord ou forcez la déconnexion.`,
              conflict: claim.conflict,
            });
          }
          return sendJson(res, 200, {
            ok: true,
            sessionKey,
            deviceId,
            terminalName,
            kickedOther: Boolean(claim.kickedOther),
            ttlSeconds: Math.round(POS_SESSION_TTL_MS / 1000),
          });
        }

        if (req.method === 'POST' && p === '/api/pos/session/heartbeat') {
          const b = (await readJsonBody(req, 16 * 1024)) || {};
          const sessionKey = String(b.sessionKey || '').trim().toLowerCase().slice(0, 120);
          const deviceId = String(b.deviceId || '').trim().slice(0, 120);
          const terminalName = String(b.terminalName || '').trim().slice(0, 120);
          if (!sessionKey || !deviceId) {
            return sendJson(res, 400, { error: 'sessionKey et deviceId requis' });
          }
          const hb = heartbeatPosSession(database, {
            tenantId: currentTenant.id,
            sessionKey,
            deviceId,
            terminalName,
          });
          if (!hb.ok) {
            const otherTerm = hb.takenOverBy || 'un autre poste';
            return sendJson(res, 409, {
              error: 'SESSION_TAKEN_OVER',
              message: `Votre session a été reprise sur un autre poste (${otherTerm}). Ce poste a été verrouillé pour protéger votre caisse X/Z.`,
              takenOverBy: otherTerm,
            });
          }
          return sendJson(res, 200, { ok: true });
        }

        if (req.method === 'POST' && p === '/api/pos/session/release') {
          const b = (await readJsonBody(req, 16 * 1024)) || {};
          const sessionKey = String(b.sessionKey || '*').trim().toLowerCase().slice(0, 120);
          const deviceId = String(b.deviceId || '').trim().slice(0, 120);
          if (!deviceId) {
            return sendJson(res, 400, { error: 'deviceId requis' });
          }
          const released = releasePosSession(database, {
            tenantId: currentTenant.id,
            sessionKey,
            deviceId,
          });
          return sendJson(res, 200, { ok: true, released });
        }

        if (req.method === 'GET' && p === '/api/pos/session/active') {
          const sessions = listActivePosSessions(database, currentTenant.id);
          return sendJson(res, 200, { ok: true, sessions });
        }

        // 2b-market-sync. Full·Tek Market Cloud MDM & Stock Sync (Articles, Familles, Lots, BR, Stock)
        const loadTenantPurgeEvents = () => {
          try {
            const tRow = database
              .prepare('SELECT erp_financial_state_json FROM tenants WHERE id = ? LIMIT 1')
              .get(currentTenant.id);
            const erp = JSON.parse((tRow && tRow.erp_financial_state_json) || '{}') || {};
            return Array.isArray(erp.purgeEvents) ? erp.purgeEvents : [];
          } catch (_) {
            return [];
          }
        };

        if (req.method === 'GET' && p === '/api/pos/market/state') {
          ensureMarketMdmStateTable(database);
          const purgeEvents = loadTenantPurgeEvents();
          const sinceRev = Number(url.searchParams.get('sinceRev') || 0);
          if (sinceRev > 0) {
            const meta = database
              .prepare('SELECT rev, updated_by, updated_at FROM market_mdm_state WHERE tenant_id = ? LIMIT 1')
              .get(currentTenant.id);
            if (meta && Number(meta.rev || 1) === sinceRev) {
              return sendJson(res, 200, {
                ok: true,
                notModified: true,
                hasData: true,
                rev: Number(meta.rev || 1),
                updatedBy: meta.updated_by || '',
                updatedAt: meta.updated_at || '',
                purgeEvents,
              });
            }
          }
          const row = database
            .prepare('SELECT payload_json, rev, updated_by, updated_at FROM market_mdm_state WHERE tenant_id = ? LIMIT 1')
            .get(currentTenant.id);
          if (!row || !row.payload_json) {
            return sendJson(res, 200, { ok: true, hasData: false, rev: 0, payload: null, purgeEvents });
          }
          let payload = null;
          try {
            payload = JSON.parse(row.payload_json);
            if (payload && typeof payload === 'object') {
              payload.purgeEvents = purgeEvents;
            }
          } catch {
            payload = null;
          }
          return sendJsonGzip(req, res, 200, {
            ok: true,
            hasData: Boolean(payload && typeof payload === 'object'),
            rev: Number(row.rev || 1),
            updatedBy: row.updated_by || '',
            updatedAt: row.updated_at || '',
            purgeEvents,
            payload,
          });
        }

        // 2a-chunk. Atomic SQLite-Staged Chunked & Delta bulk articles upload (1000 articles ~350KB per request)
        // Stages multi-chunk uploads in SQLite `market_chunk_staging` and commits ONLY when ALL chunks arrive
        // so C2/C3 can NEVER see a partial 2,000-article state and restarts cannot drop staged chunks!
        if (req.method === 'POST' && p === '/api/pos/market/articles/chunk') {
          ensureMarketMdmStateTable(database);
          database.exec(`
            CREATE TABLE IF NOT EXISTS market_chunk_staging (
              tenant_id INTEGER NOT NULL,
              upload_id TEXT NOT NULL,
              chunk_index INTEGER NOT NULL,
              total_chunks INTEGER NOT NULL,
              articles_json TEXT NOT NULL,
              meta_json TEXT NOT NULL DEFAULT '{}',
              created_at_ms INTEGER NOT NULL,
              PRIMARY KEY (tenant_id, upload_id, chunk_index)
            );
          `);
          const b = (await readJsonBody(req, 6 * 1024 * 1024)) || {};
          const chunkIndex = Math.max(0, Number(b.chunkIndex || 0));
          const totalChunks = Math.max(1, Number(b.totalChunks || 1));
          const uploadId = String(b.uploadId || `legacy_${currentTenant.id}`).trim().slice(0, 120);
          const inArts = Array.isArray(b.articles) ? b.articles : [];
          const replaceAll = b.replaceAll === true;
          const updatedBy = String(b.terminalName || b.deviceId || 'POS Market').trim().slice(0, 120);
          const nowIso = new Date().toISOString();
          const nowMs = Date.now();

          // Purge expired incomplete uploads (> 15 min old)
          database
            .prepare('DELETE FROM market_chunk_staging WHERE created_at_ms < ?')
            .run(nowMs - 15 * 60 * 1000);

          let readyArticles = inArts;
          let stagedMeta = b;
          if (totalChunks > 1) {
            const metaToStore = chunkIndex === 0
              ? {
                  replaceAll,
                  catalogUpdatedAtMs: b.catalogUpdatedAtMs,
                  taxonomy: b.taxonomy,
                  brands: b.brands,
                  promotions: b.promotions,
                  deletedArticleIds: b.deletedArticleIds,
                }
              : {
                  catalogUpdatedAtMs: b.catalogUpdatedAtMs,
                  deletedArticleIds: b.deletedArticleIds,
                };
            database
              .prepare(`
                INSERT INTO market_chunk_staging (tenant_id, upload_id, chunk_index, total_chunks, articles_json, meta_json, created_at_ms)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(tenant_id, upload_id, chunk_index)
                DO UPDATE SET articles_json = excluded.articles_json, meta_json = excluded.meta_json, created_at_ms = excluded.created_at_ms
              `)
              .run(
                currentTenant.id,
                uploadId,
                chunkIndex,
                totalChunks,
                JSON.stringify(inArts),
                JSON.stringify(metaToStore),
                nowMs,
              );

            const cntRow = database
              .prepare('SELECT COUNT(*) AS cnt FROM market_chunk_staging WHERE tenant_id = ? AND upload_id = ?')
              .get(currentTenant.id, uploadId);
            const receivedCount = Number((cntRow && cntRow.cnt) || 0);
            if (receivedCount < totalChunks) {
              return sendJson(res, 200, {
                ok: true,
                staged: true,
                chunkIndex,
                receivedChunks: receivedCount,
                totalChunks,
              });
            }

            // All chunks received! Assemble in order and commit atomically once.
            const rows = database
              .prepare('SELECT chunk_index, articles_json, meta_json FROM market_chunk_staging WHERE tenant_id = ? AND upload_id = ? ORDER BY chunk_index ASC')
              .all(currentTenant.id, uploadId);
            readyArticles = [];
            stagedMeta = { replaceAll: false };
            for (const r of rows) {
              try {
                const part = JSON.parse(r.articles_json || '[]');
                if (Array.isArray(part)) readyArticles.push(...part);
              } catch (_) {}
              try {
                const m = JSON.parse(r.meta_json || '{}');
                if (m && typeof m === 'object') {
                  if (Array.isArray(m.taxonomy) && m.taxonomy.length > 0) stagedMeta.taxonomy = m.taxonomy;
                  if (Array.isArray(m.brands) && m.brands.length > 0) stagedMeta.brands = m.brands;
                  if (Array.isArray(m.promotions)) stagedMeta.promotions = m.promotions;
                  if (m.catalogUpdatedAtMs) stagedMeta.catalogUpdatedAtMs = m.catalogUpdatedAtMs;
                  if (Array.isArray(m.deletedArticleIds)) stagedMeta.deletedArticleIds = m.deletedArticleIds;
                  if (m.replaceAll === true) stagedMeta.replaceAll = true;
                }
              } catch (_) {}
            }
            database
              .prepare('DELETE FROM market_chunk_staging WHERE tenant_id = ? AND upload_id = ?')
              .run(currentTenant.id, uploadId);
          }

          const existing = database
            .prepare('SELECT payload_json, rev FROM market_mdm_state WHERE tenant_id = ? LIMIT 1')
            .get(currentTenant.id);
          let stateObj = {};
          if (existing && existing.payload_json) {
            try {
              const parsed = JSON.parse(existing.payload_json);
              if (parsed && typeof parsed === 'object') stateObj = parsed;
            } catch (_) {}
          }

          if (Array.isArray(stagedMeta.taxonomy) && stagedMeta.taxonomy.length > 0) {
            stateObj.taxonomy = stagedMeta.taxonomy;
          }
          if (Array.isArray(stagedMeta.brands) && stagedMeta.brands.length > 0) {
            stateObj.brands = stagedMeta.brands;
          }
          if (Array.isArray(stagedMeta.promotions)) {
            stateObj.promotions = stagedMeta.promotions;
          }
          if (stagedMeta.catalogUpdatedAtMs) {
            stateObj.catalogUpdatedAtMs = Math.max(
              Number(stateObj.catalogUpdatedAtMs || 0),
              Number(stagedMeta.catalogUpdatedAtMs || 0),
            );
          }

          const delSet = new Set(
            [
              ...(Array.isArray(stateObj.deletedArticleIds) ? stateObj.deletedArticleIds : []),
              ...(Array.isArray(stagedMeta.deletedArticleIds) ? stagedMeta.deletedArticleIds : []),
            ].map((x) => String(x || '').trim()).filter(Boolean),
          );
          if (delSet.size > 0) {
            stateObj.deletedArticleIds = Array.from(delSet);
          }

          const baseArts = replaceAll
            ? []
            : (Array.isArray(stateObj.articles) ? stateObj.articles : []);
          const byId = new Map();
          for (const a of baseArts) {
            if (a && a.id && !delSet.has(String(a.id))) byId.set(String(a.id), a);
          }
          for (const a of readyArticles) {
            if (a && a.id && !delSet.has(String(a.id))) byId.set(String(a.id), a);
          }
          stateObj.articles = Array.from(byId.values());
          stateObj.serverUpdatedAtMs = Date.now();

          const serialized = JSON.stringify(stateObj);
          const curRev = existing ? Number(existing.rev || 1) : 1;
          const nextRev = curRev + 1;

          if (existing) {
            database
              .prepare('UPDATE market_mdm_state SET payload_json = ?, rev = ?, updated_by = ?, updated_at = ? WHERE tenant_id = ?')
              .run(serialized, nextRev, updatedBy, nowIso, currentTenant.id);
          } else {
            database
              .prepare('INSERT INTO market_mdm_state (tenant_id, payload_json, rev, updated_by, updated_at) VALUES (?, ?, ?, ?, ?)')
              .run(currentTenant.id, serialized, nextRev, updatedBy, nowIso);
          }
          return sendJson(res, 200, {
            ok: true,
            committed: true,
            chunkIndex,
            totalChunks,
            rev: nextRev,
            totalArticles: stateObj.articles.length,
          });
        }

        if (req.method === 'GET' && p === '/api/pos/market/repair-audits') {
          ensureTenantRepairAuditsTable(database);
          const rows = database
            .prepare(`
              SELECT id, repair_uid, actor, reason, affected_count, before_json, after_json, created_at
              FROM tenant_repair_audits
              WHERE tenant_id = ?
              ORDER BY id DESC
              LIMIT 50
            `)
            .all(currentTenant.id)
            .map((r) => ({
              id: r.id,
              repairUid: r.repair_uid,
              actor: r.actor,
              reason: r.reason,
              affectedCount: Number(r.affected_count || 0),
              before: parseJson(r.before_json, []),
              after: parseJson(r.after_json, []),
              createdAt: r.created_at,
            }));
          return sendJson(res, 200, { ok: true, audits: rows });
        }

        if (req.method === 'POST' && p === '/api/pos/market/repair-audits') {
          ensureTenantRepairAuditsTable(database);
          const b = (await readJsonBody(req, 10 * 1024 * 1024)) || {};
          const repairUid = String(b.repairUid || '').trim().slice(0, 120);
          if (!repairUid) {
            return sendJson(res, 400, { error: 'repairUid requis' });
          }
          const dup = database
            .prepare('SELECT id, created_at FROM tenant_repair_audits WHERE tenant_id = ? AND repair_uid = ? LIMIT 1')
            .get(currentTenant.id, repairUid);
          if (dup) {
            return sendJson(res, 200, { ok: true, alreadyApplied: true, id: dup.id, createdAt: dup.created_at });
          }
          const actor = String(b.actor || 'Gérant').trim().slice(0, 120);
          const reason = String(b.reason || 'Diagnostic & Réparation de Stock').trim().slice(0, 240);
          const beforeArr = Array.isArray(b.before) ? b.before : [];
          const afterArr = Array.isArray(b.after) ? b.after : [];
          const affectedCount = Math.max(Number(b.affectedCount || 0), afterArr.length, beforeArr.length);
          const ins = database
            .prepare(`
              INSERT INTO tenant_repair_audits (
                tenant_id, repair_uid, actor, reason, affected_count, before_json, after_json, created_at
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            `)
            .run(
              currentTenant.id,
              repairUid,
              actor,
              reason,
              affectedCount,
              JSON.stringify(beforeArr),
              JSON.stringify(afterArr),
              new Date().toISOString(),
            );
          try {
            database
              .prepare(`
                INSERT INTO audit_logs (
                  tenant_id, actor, action, title, subtitle, entity_type, entity_id, time_label
                ) VALUES (?, ?, 'STOCK_REPAIR_AUDIT', ?, ?, 'market_stock_repair', ?, ?)
              `)
              .run(
                currentTenant.id,
                actor,
                `Réparation Stock (${affectedCount} article(s))`,
                `${reason} · Réf ${repairUid}`,
                repairUid,
                nowHM(),
              );
          } catch (_) {}
          return sendJson(res, 200, { ok: true, id: Number(ins.lastInsertRowid || 0), repairUid });
        }

        if ((req.method === 'POST' || req.method === 'PUT') && p === '/api/pos/market/state') {
          ensureMarketMdmStateTable(database);
          const b = (await readJsonBody(req, 30 * 1024 * 1024)) || {};
          const payload = b.payload && typeof b.payload === 'object' ? b.payload : null;
          if (!payload) {
            return sendJson(res, 400, { error: 'payload objet requis' });
          }
          const updatedBy = String(b.terminalName || b.deviceId || 'POS Market').trim().slice(0, 120);
          const nowIso = new Date().toISOString();
          const existing = database
            .prepare('SELECT payload_json, rev, updated_at FROM market_mdm_state WHERE tenant_id = ? LIMIT 1')
            .get(currentTenant.id);

          // Multi-Caisse Safe Union Merge: NEVER let one terminal (C1) wipe another terminal's (C2) sales/movements/receipts!
          let prevPayload = null;
          if (existing && existing.payload_json) {
            try {
              const pObj = JSON.parse(existing.payload_json);
              if (pObj && typeof pObj === 'object') prevPayload = pObj;
            } catch (_) {}
          }

          // Purge Epoch Guard: refuse stale pre-purge Market pushes from terminals that haven't applied the latest purge yet!
          const curPurgeEvents = loadTenantPurgeEvents();
          const appliedIds = new Set(
            Array.isArray(b.appliedPurgeIds) ? b.appliedPurgeIds.map((x) => String(x)) : [],
          );
          const unackedMarketPurge = curPurgeEvents.some((ev) => {
            if (!ev || !ev.id || appliedIds.has(String(ev.id))) return false;
            const o = ev.options || {};
            return Boolean(o.purgeSales || o.zeroStock || o.purgePurchasesExpenses || o.purgeCatalog);
          });
          if (unackedMarketPurge && prevPayload) {
            prevPayload.purgeEvents = curPurgeEvents;
            return sendJson(res, 200, {
              ok: true,
              staleRejected: true,
              rev: Number(existing.rev || 1),
              updatedAt: existing.updated_at || nowIso,
              purgeEvents: curPurgeEvents,
              payload: prevPayload,
            });
          }
          const unionById = (prevArr, nextArr, maxLen, dateField) => {
            const byId = new Map();
            const addAll = (arr) => {
              if (!Array.isArray(arr)) return;
              for (const item of arr) {
                if (!item || typeof item !== 'object') continue;
                const key = String(item.id || `${item.ticketNumber || ''}_${item.articleId || ''}_${item[dateField] || ''}`).trim();
                if (!key) continue;
                byId.set(key, item);
              }
            };
            addAll(prevArr);
            addAll(nextArr);
            const list = Array.from(byId.values());
            if (dateField) {
              list.sort((a, c) => (Date.parse(c[dateField] || '') || 0) - (Date.parse(a[dateField] || '') || 0));
            }
            return list.slice(0, maxLen);
          };

          const mergedPayload = { ...payload };
          if (prevPayload && payload.explicitEmpty !== true) {
            mergedPayload.saleRecords = unionById(prevPayload.saleRecords, payload.saleRecords, 1500, 'soldAt');
            mergedPayload.movements = unionById(prevPayload.movements, payload.movements, 3000, 'createdAt');
            mergedPayload.receipts = unionById(prevPayload.receipts, payload.receipts, 300, 'receivedAt');
            mergedPayload.inventorySessions = unionById(prevPayload.inventorySessions, payload.inventorySessions, 250, 'countedAt');
            mergedPayload.voidLogs = unionById(prevPayload.voidLogs, payload.voidLogs, 400, 'createdAt');
            // Anti-resurrection: a ticket present in voidLogs (SALE_REFUND) must NEVER reappear in saleRecords
            const refundedTickets = new Set(
              (Array.isArray(mergedPayload.voidLogs) ? mergedPayload.voidLogs : [])
                .filter((v) => v && String(v.type || '').toUpperCase() === 'SALE_REFUND')
                .map((v) => String(v.refDoc || '').trim().toUpperCase())
                .filter(Boolean),
            );
            if (refundedTickets.size > 0 && Array.isArray(mergedPayload.saleRecords)) {
              mergedPayload.saleRecords = mergedPayload.saleRecords.filter(
                (sr) => !refundedTickets.has(String((sr && sr.ticketNumber) || '').trim().toUpperCase()),
              );
            }

            // Safe Multi-PC Catalog Merge (Taxonomy, Brands, Promotions, Articles):
            // A cashier PC that only made POS sales (older catalogUpdatedAtMs) can NEVER revert
            // renamed or newly added Families / Brands / Articles created on another PC!
            const prevCatTs = Number(prevPayload.catalogUpdatedAtMs || 0);
            const inCatTs = Number(payload.catalogUpdatedAtMs || 0);
            const incomingCatalogWins = inCatTs > prevCatTs;
            const unionSet = (a, b) => Array.from(new Set([
              ...(Array.isArray(a) ? a : []),
              ...(Array.isArray(b) ? b : []),
            ].map((x) => String(x || '').trim()).filter(Boolean)));
            const delTax = new Set(unionSet(prevPayload.deletedTaxonomyIds, payload.deletedTaxonomyIds));
            const delBr = new Set(unionSet(prevPayload.deletedBrandIds, payload.deletedBrandIds));
            const delArt = new Set(unionSet(prevPayload.deletedArticleIds, payload.deletedArticleIds));
            const delPr = new Set(unionSet(prevPayload.deletedPromoIds, payload.deletedPromoIds));

            const mergeCatalogById = (prevArr, nextArr, delSet, inWins) => {
              const byId = new Map();
              const first = inWins ? prevArr : nextArr;
              const second = inWins ? nextArr : prevArr;
              for (const item of Array.isArray(first) ? first : []) {
                if (!item || typeof item !== 'object' || !item.id) continue;
                const k = String(item.id);
                if (!delSet.has(k)) byId.set(k, item);
              }
              for (const item of Array.isArray(second) ? second : []) {
                if (!item || typeof item !== 'object' || !item.id) continue;
                const k = String(item.id);
                if (!delSet.has(k)) byId.set(k, item);
              }
              return Array.from(byId.values());
            };

            mergedPayload.taxonomy = mergeCatalogById(prevPayload.taxonomy, payload.taxonomy, delTax, incomingCatalogWins);
            mergedPayload.brands = mergeCatalogById(prevPayload.brands, payload.brands, delBr, incomingCatalogWins);
            mergedPayload.promotions = mergeCatalogById(prevPayload.promotions, payload.promotions, delPr, incomingCatalogWins);
            // For articles: if client sent omitArticles:true (large catalog synced via /articles/chunk),
            // preserve prevPayload.articles and apply ONLY genuinely unapplied movement stock deltas!
            const prevMovesArr = Array.isArray(prevPayload.movements) ? prevPayload.movements : [];
            let oldestPrevMoveMs = 0;
            if (prevMovesArr.length >= 750) {
              for (const pm of prevMovesArr) {
                const ms = Date.parse((pm && pm.createdAt) || '') || 0;
                if (ms > 0 && (oldestPrevMoveMs === 0 || ms < oldestPrevMoveMs)) {
                  oldestPrevMoveMs = ms;
                }
              }
            }
            const chunkSyncedSet = new Set(
              Array.isArray(b.chunkSyncedArticleIds)
                ? b.chunkSyncedArticleIds.map((x) => String(x || '').trim()).filter(Boolean)
                : [],
            );
            const isMoveAlreadyReflected = (art, mv, delta) => {
              if (!art || art.trackStock === false) return true;
              const curStock = Number(art.currentStockBaseUnit || 0);
              const afterStock = Number(mv && mv.stockAfterBase);
              if (Number.isFinite(afterStock)) {
                if (Math.abs(curStock - afterStock) < 0.001) return true;
                const mType = String((mv && mv.type) || '').toUpperCase();
                if ((mType === 'RECEPTION' || mType === 'OPENING') && delta > 0 && curStock >= afterStock - 0.001) {
                  return true;
                }
              }
              return false;
            };

            if (b.omitArticles === true && Array.isArray(prevPayload.articles)) {
              const prevMoveIds = new Set(
                prevMovesArr
                  .filter((m) => m && m.id)
                  .map((m) => String(m.id)),
              );
              const prevArtLookup = new Map();
              for (const pa of prevPayload.articles) {
                if (pa && pa.id) prevArtLookup.set(String(pa.id), pa);
              }
              const newMoveDeltaByArt = new Map();
              for (const nm of Array.isArray(payload.movements) ? payload.movements : []) {
                if (!nm || !nm.id || !nm.articleId) continue;
                if (prevMoveIds.has(String(nm.id))) continue;
                const aid = String(nm.articleId);
                // If this article was just uploaded via /articles/chunk in the same sync cycle, its stock ALREADY includes nm!
                if (chunkSyncedSet.has(aid)) continue;
                const nmMs = Date.parse(nm.createdAt || '') || 0;
                if (oldestPrevMoveMs > 0 && nmMs > 0 && nmMs < oldestPrevMoveMs - 60000) continue;
                const d = Number(nm.qtyDeltaBase || 0);
                if (Number.isFinite(d) && Math.abs(d) > 0.00001) {
                  const prevArt = prevArtLookup.get(aid);
                  if (prevArt && isMoveAlreadyReflected(prevArt, nm, d)) continue;
                  newMoveDeltaByArt.set(aid, (newMoveDeltaByArt.get(aid) || 0) + d);
                }
              }
              mergedPayload.articles = prevPayload.articles
                .filter((a) => a && a.id && !delArt.has(String(a.id)))
                .map((a) => {
                  const delta = newMoveDeltaByArt.get(String(a.id)) || 0;
                  if (delta === 0 || a.trackStock === false) return a;
                  return {
                    ...a,
                    currentStockBaseUnit: Number(a.currentStockBaseUnit || 0) + delta,
                  };
                });
            } else if (Array.isArray(prevPayload.articles) || Array.isArray(payload.articles)) {
              // Compute stock deltas of movements that existed on Cloud (e.g. from PC3)
              // but were NOT yet known to the pushing terminal (e.g. PC1) so its stock never overwrites them!
              const inMovesArr = Array.isArray(payload.movements) ? payload.movements : [];
              let oldestInMoveMs = 0;
              if (inMovesArr.length >= 750) {
                for (const im of inMovesArr) {
                  const ms = Date.parse((im && im.createdAt) || '') || 0;
                  if (ms > 0 && (oldestInMoveMs === 0 || ms < oldestInMoveMs)) {
                    oldestInMoveMs = ms;
                  }
                }
              }
              const inMoveIds = new Set(
                inMovesArr
                  .filter((m) => m && m.id)
                  .map((m) => String(m.id)),
              );
              const inArtLookup = new Map();
              for (const ia of Array.isArray(payload.articles) ? payload.articles : []) {
                if (ia && ia.id) inArtLookup.set(String(ia.id), ia);
              }
              const missingPrevDeltaByArt = new Map();
              for (const pm of prevMovesArr) {
                if (!pm || !pm.id || !pm.articleId) continue;
                if (inMoveIds.has(String(pm.id))) continue;
                const pmMs = Date.parse(pm.createdAt || '') || 0;
                if (oldestInMoveMs > 0 && pmMs > 0 && pmMs < oldestInMoveMs - 60000) continue;
                const d = Number(pm.qtyDeltaBase || 0);
                if (Number.isFinite(d) && Math.abs(d) > 0.00001) {
                  const aid = String(pm.articleId);
                  const inArt = inArtLookup.get(aid);
                  if (inArt && isMoveAlreadyReflected(inArt, pm, d)) continue;
                  missingPrevDeltaByArt.set(aid, (missingPrevDeltaByArt.get(aid) || 0) + d);
                }
              }

              const prevArtById = new Map();
              for (const a of Array.isArray(prevPayload.articles) ? prevPayload.articles : []) {
                if (a && a.id && !delArt.has(String(a.id))) prevArtById.set(String(a.id), a);
              }
              const inArtById = new Map();
              for (const a of Array.isArray(payload.articles) ? payload.articles : []) {
                if (a && a.id && !delArt.has(String(a.id))) inArtById.set(String(a.id), a);
              }
              const allArtIds = new Set([...prevArtById.keys(), ...inArtById.keys()]);
              const mergedArts = [];
              for (const aid of allArtIds) {
                const pa = prevArtById.get(aid);
                const ia = inArtById.get(aid);
                const missingDelta = missingPrevDeltaByArt.get(aid) || 0;
                if (pa && !ia) {
                  mergedArts.push(pa);
                } else if (!pa && ia) {
                  mergedArts.push(ia);
                } else if (incomingCatalogWins) {
                  const baseStock = Number(ia.currentStockBaseUnit ?? pa.currentStockBaseUnit ?? 0);
                  mergedArts.push({
                    ...ia,
                    currentStockBaseUnit: ia.trackStock === false ? baseStock : (baseStock + missingDelta),
                  });
                } else {
                  const baseStock = Number(ia.currentStockBaseUnit ?? pa.currentStockBaseUnit ?? 0);
                  mergedArts.push({
                    ...pa,
                    currentStockBaseUnit: pa.trackStock === false ? baseStock : (baseStock + missingDelta),
                  });
                }
              }
              mergedPayload.articles = mergedArts;
            }
            mergedPayload.catalogUpdatedAtMs = Math.max(prevCatTs, inCatTs);
            mergedPayload.deletedTaxonomyIds = Array.from(delTax);
            mergedPayload.deletedBrandIds = Array.from(delBr);
            mergedPayload.deletedArticleIds = Array.from(delArt);
            mergedPayload.deletedPromoIds = Array.from(delPr);

            // Preserve monotonic nextTicketSeq per terminal across C1 / C2 / C3 so another PC never resets a terminal's counter!
            const maxSeqByCode = new Map();
            for (const sr of Array.isArray(mergedPayload.saleRecords) ? mergedPayload.saleRecords : []) {
              const tk = String((sr && sr.ticketNumber) || '').trim().toUpperCase();
              const dash = tk.lastIndexOf('-');
              if (dash > 0) {
                const code = tk.slice(0, dash);
                const num = parseInt(tk.slice(dash + 1), 10);
                if (!Number.isNaN(num) && num > (maxSeqByCode.get(code) || 0)) {
                  maxSeqByCode.set(code, num);
                }
              }
            }
            if (Array.isArray(prevPayload.terminals) || Array.isArray(payload.terminals)) {
              const termById = new Map();
              for (const t of Array.isArray(prevPayload.terminals) ? prevPayload.terminals : []) {
                if (t && t.id) termById.set(String(t.id), { ...t });
              }
              for (const t of Array.isArray(payload.terminals) ? payload.terminals : []) {
                if (!t || !t.id) continue;
                const id = String(t.id);
                const prevT = termById.get(id);
                const code = String(t.code || (prevT && prevT.code) || '').trim().toUpperCase();
                const usedMax = maxSeqByCode.get(code) || 1000;
                const nextSeq = Math.max(
                  Number((prevT && prevT.nextTicketSeq) || 1001),
                  Number(t.nextTicketSeq || 1001),
                  usedMax + 1,
                );
                termById.set(id, { ...(prevT || {}), ...t, nextTicketSeq: nextSeq });
              }
              for (const [id, t] of termById.entries()) {
                const code = String(t.code || '').trim().toUpperCase();
                const usedMax = maxSeqByCode.get(code) || 1000;
                if (Number(t.nextTicketSeq || 1001) <= usedMax) {
                  termById.set(id, { ...t, nextTicketSeq: usedMax + 1 });
                }
              }
              mergedPayload.terminals = Array.from(termById.values());
            }
          }
          mergedPayload.purgeEvents = curPurgeEvents;
          mergedPayload.serverUpdatedAtMs = Date.now();
          const serialized = JSON.stringify(mergedPayload);
          const nextRev = existing ? Number(existing.rev || 1) + 1 : 1;
          if (existing) {
            database
              .prepare(`
                UPDATE market_mdm_state
                SET payload_json = ?, rev = ?, updated_by = ?, updated_at = ?
                WHERE tenant_id = ?
              `)
              .run(serialized, nextRev, updatedBy, nowIso, currentTenant.id);
          } else {
            database
              .prepare(`
                INSERT INTO market_mdm_state (tenant_id, payload_json, rev, updated_by, updated_at)
                VALUES (?, ?, ?, ?, ?)
              `)
              .run(currentTenant.id, serialized, nextRev, updatedBy, nowIso);
          }
          const compactEcho =
            b.compactResponse === true &&
            Array.isArray(mergedPayload.articles) &&
            mergedPayload.articles.length > 2000;
          const respPayload = compactEcho
            ? { ...mergedPayload, articles: undefined }
            : mergedPayload;
          return sendJson(res, 200, {
            ok: true,
            rev: nextRev,
            updatedAt: nowIso,
            bytes: serialized.length,
            compactResponse: compactEcho,
            purgeEvents: curPurgeEvents,
            payload: respPayload,
          });
        }

        // 2b-consumables-sync. Consommables & Contrôle Anti-Vol Cloud Sync (Market & Resto)
        if (req.method === 'GET' && p === '/api/pos/consumables/state') {
          ensureMarketMdmStateTable(database);
          database.exec(`
            CREATE TABLE IF NOT EXISTS consumables_state (
              tenant_id INTEGER PRIMARY KEY REFERENCES tenants(id) ON DELETE CASCADE,
              payload_json TEXT NOT NULL DEFAULT '{}',
              updated_at TEXT NOT NULL
            );
          `);
          const row = database
            .prepare('SELECT payload_json, updated_at FROM consumables_state WHERE tenant_id = ? LIMIT 1')
            .get(currentTenant.id);
          if (!row || !row.payload_json) {
            return sendJson(res, 200, { ok: true, hasData: false, payload: null });
          }
          let payload = null;
          try {
            payload = JSON.parse(row.payload_json);
          } catch {
            payload = null;
          }
          return sendJson(res, 200, {
            ok: true,
            hasData: Boolean(payload && typeof payload === 'object'),
            updatedAt: row.updated_at || '',
            payload,
          });
        }

        if ((req.method === 'POST' || req.method === 'PUT') && p === '/api/pos/consumables/state') {
          database.exec(`
            CREATE TABLE IF NOT EXISTS consumables_state (
              tenant_id INTEGER PRIMARY KEY REFERENCES tenants(id) ON DELETE CASCADE,
              payload_json TEXT NOT NULL DEFAULT '{}',
              updated_at TEXT NOT NULL
            );
          `);
          const b = (await readJsonBody(req, 2 * 1024 * 1024)) || {};
          const payload = b.payload && typeof b.payload === 'object' ? b.payload : null;
          if (!payload) return sendJson(res, 400, { error: 'payload requis' });
          const nowIso = new Date().toISOString();
          const serialized = JSON.stringify(payload);
          const existing = database
            .prepare('SELECT tenant_id FROM consumables_state WHERE tenant_id = ? LIMIT 1')
            .get(currentTenant.id);
          if (existing) {
            database
              .prepare('UPDATE consumables_state SET payload_json = ?, updated_at = ? WHERE tenant_id = ?')
              .run(serialized, nowIso, currentTenant.id);
          } else {
            database
              .prepare('INSERT INTO consumables_state (tenant_id, payload_json, updated_at) VALUES (?, ?, ?)')
              .run(currentTenant.id, serialized, nowIso);
          }
          return sendJson(res, 200, { ok: true, updatedAt: nowIso });
        }
      }

      // 2b-ai-translate. POST /api/pos/translate — Instant FR <-> AR <-> EN Menu Translation
      if (req.method === 'POST' && p === '/api/pos/translate') {
        const body = await readJsonBody(req, 16 * 1024);
        const text = String(body.text || '').trim();
        const sl = ['fr', 'ar', 'en', 'auto'].includes(String(body.sourceLang || '').toLowerCase())
          ? String(body.sourceLang).toLowerCase()
          : 'auto';
        const tl = ['fr', 'ar', 'en'].includes(String(body.targetLang || '').toLowerCase())
          ? String(body.targetLang).toLowerCase()
          : 'ar';
        if (!text) return sendJson(res, 400, { error: 'Texte vide.' });
        if (text.length > 240) return sendJson(res, 400, { error: 'Texte trop long.' });

        global.__ftTranslateCache = global.__ftTranslateCache || new Map();
        const cacheKey = `${sl}|${tl}|${text.toLowerCase()}`;
        if (global.__ftTranslateCache.has(cacheKey)) {
          return sendJson(res, 200, {
            ok: true,
            translatedText: global.__ftTranslateCache.get(cacheKey),
            sourceLang: sl,
            targetLang: tl,
            cached: true,
          });
        }

        let translated = '';
        // Provider 1: Google Translate public gtx endpoint (fast, accurate for Arabic/French dishes)
        try {
          const gUrl = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=${encodeURIComponent(sl)}&tl=${encodeURIComponent(tl)}&dt=t&q=${encodeURIComponent(text)}`;
          const gRes = await fetch(gUrl, { signal: AbortSignal.timeout(3500) });
          if (gRes.ok) {
            const gJson = await gRes.json();
            if (Array.isArray(gJson) && Array.isArray(gJson[0])) {
              translated = gJson[0].map((seg) => (Array.isArray(seg) ? String(seg[0] || '') : '')).join('').trim();
            }
          }
        } catch (_) {}

        // Provider 2: MyMemory fallback
        if (!translated) {
          try {
            const pairSl = sl === 'auto' ? (/[\u0600-\u06FF]/.test(text) ? 'ar' : 'fr') : sl;
            const mUrl = `https://api.mymemory.translated.net/get?q=${encodeURIComponent(text)}&langpair=${pairSl}|${tl}`;
            const mRes = await fetch(mUrl, { signal: AbortSignal.timeout(3500) });
            if (mRes.ok) {
              const mJson = await mRes.json();
              const cand = String(mJson?.responseData?.translatedText || '').trim();
              if (cand && cand.toLowerCase() !== text.toLowerCase()) translated = cand;
            }
          } catch (_) {}
        }

        if (!translated) {
          return sendJson(res, 502, { ok: false, error: 'Service de traduction indisponible.' });
        }
        if (global.__ftTranslateCache.size > 1000) {
          const firstKey = global.__ftTranslateCache.keys().next().value;
          if (firstKey) global.__ftTranslateCache.delete(firstKey);
        }
        global.__ftTranslateCache.set(cacheKey, translated);
        return sendJson(res, 200, {
          ok: true,
          translatedText: translated,
          sourceLang: sl,
          targetLang: tl,
        });
      }

      // 2b-notif. GET /api/pos/notifications & POST /api/pos/notifications/:id/read
      if (req.method === 'GET' && p === '/api/pos/notifications') {
        const tenantId = currentTenant.id;
        const rows = database.prepare(`
          SELECT n.id, n.tenant_id, n.title, n.message, n.severity, n.category,
                 n.target_audience, n.expires_at, n.created_by, n.created_at,
                 r.read_at
          FROM tenant_notifications n
          LEFT JOIN tenant_notification_reads r
            ON r.notification_id = n.id AND r.tenant_id = ?
          WHERE n.is_active = 1
            AND (n.tenant_id IS NULL OR n.tenant_id = ?)
            AND (n.expires_at IS NULL OR n.expires_at = '' OR datetime(n.expires_at) >= datetime('now'))
          ORDER BY n.id DESC
          LIMIT 50
        `).all(tenantId, tenantId);

        const list = rows.map((n) => ({
          id: String(n.id),
          tenantId: n.tenant_id,
          title: n.title,
          message: n.message,
          severity: n.severity || 'info',
          category: n.category || 'custom',
          targetAudience: n.target_audience || 'owner',
          createdBy: n.created_by || 'Full·Tek Admin',
          createdAt: n.created_at,
          isRead: Boolean(n.read_at),
          isBroadcast: n.tenant_id == null,
        }));

        // Smart automatic subscription expiry alert (<= 5 days remaining)
        const expRaw = currentTenant.expires_at || currentTenant.expires || '';
        if (expRaw) {
          const expMs = Date.parse(String(expRaw));
          if (!Number.isNaN(expMs)) {
            const daysLeft = Math.ceil((expMs - Date.now()) / (24 * 60 * 60 * 1000));
            if (daysLeft <= 5) {
              const autoId = `auto-expiry-${String(expRaw).slice(0, 10)}`;
              const isExpired = daysLeft <= 0;
              const isLastDay = daysLeft === 1;
              list.unshift({
                id: autoId,
                tenantId,
                title: isExpired
                  ? '🚨 Forfait expiré — Renouvellement urgent'
                  : (isLastDay
                      ? '🚨 Dernier jour de votre forfait Full·Tek !'
                      : `⏰ Fin de forfait dans ${daysLeft} jour${daysLeft > 1 ? 's' : ''}`),
                message: isExpired
                  ? `Votre forfait (${currentTenant.plan || 'Pro'}) a expiré le ${String(expRaw).slice(0, 10)}. Merci de contacter l'administration Full·Tek pour renouveler votre licence.`
                  : (isLastDay
                      ? `Attention : aujourd'hui est le dernier jour de votre forfait (${currentTenant.plan || 'Pro'}). Pensez à renouveler dès maintenant pour éviter toute interruption.`
                      : `Votre abonnement Full·Tek (${currentTenant.plan || 'Pro'}) arrive à échéance le ${String(expRaw).slice(0, 10)} (il reste ${daysLeft} jours).`),
                severity: daysLeft <= 1 ? 'urgent' : 'warning',
                category: 'billing',
                targetAudience: 'owner',
                createdBy: 'Système Full·Tek',
                createdAt: new Date().toISOString(),
                isRead: false,
                isBroadcast: false,
                isAuto: true,
              });
            }
          }
        }

        return sendJson(res, 200, { ok: true, notifications: list });
      }

      const notifReadMatch = p.match(/^\/api\/pos\/notifications\/(\d+)\/read$/);
      if (req.method === 'POST' && notifReadMatch) {
        const notifId = Number(notifReadMatch[1]);
        const tenantId = currentTenant.id;
        database.prepare(`
          INSERT INTO tenant_notification_reads (notification_id, tenant_id, read_at)
          VALUES (?, ?, datetime('now'))
          ON CONFLICT(notification_id, tenant_id) DO UPDATE SET read_at = datetime('now')
        `).run(notifId, tenantId);
        return sendJson(res, 200, { ok: true, id: String(notifId) });
      }

      // 2b-live. Real-Time Multi-Device Sync (Tables, Open Orders & KDS) over Cloud API
      if (req.method === 'GET' && p === '/api/pos/live-state') {
        const tenantId = currentTenant.id;
        touchPosHeartbeat(database, tenantId);
        const sinceRaw = url.searchParams.get('since');
        const since = sinceRaw != null ? Number(sinceRaw) : -1;
        const bucket = getLiveTenantBucket(tenantId);
        if (since >= 0 && since === bucket.rev) {
          return sendJson(res, 200, { ok: true, unchanged: true, rev: bucket.rev });
        }
        return sendJson(res, 200, {
          ok: true,
          rev: bucket.rev,
          updatedAt: bucket.updatedAt,
          updatedBy: bucket.updatedBy,
          openOrders: bucket.openOrders,
          tables: bucket.tables,
          kdsTickets: bucket.kdsTickets,
          closedOrderIds: bucket.closedOrderIds,
        });
      }

      if (req.method === 'POST' && p === '/api/pos/live-state') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const merged = mergeLiveTenantPush(currentTenant.id, b);
        return sendJson(res, 200, {
          ok: true,
          rev: merged.rev,
          updatedAt: merged.updatedAt,
          updatedBy: merged.updatedBy,
          openOrders: merged.openOrders,
          tables: merged.tables,
          kdsTickets: merged.kdsTickets,
          closedOrderIds: merged.closedOrderIds,
        });
      }

      // 2c. GET /api/pos/catalog — Full POS Bootstrap Catalog (Tenant-scoped)
      if (req.method === 'GET' && p === '/api/pos/catalog') {
        const tenantId = currentTenant.id;
        const enabledThemes = parseJson(currentTenant.enabled_themes, DEFAULT_ENABLED_THEMES);
        const payMethods = parseJson(currentTenant.pay_methods, DEFAULT_PAY_METHODS);
        const parsedDz = parseJson(currentTenant.delivery_zones_json, []);
        const deliveryZones = parsedDz.length > 0 ? parsedDz : (currentTenant.module === 'resto' ? DEFAULT_DELIVERY_ZONES : []);

        const categories = database
          .prepare('SELECT * FROM categories WHERE tenant_id = ? AND active = 1 ORDER BY sort_order ASC, id ASC')
          .all(tenantId)
          .map((c) => ({
            id: c.id,
            code: String(c.name_fr || '')
              .normalize('NFD')
              .replace(/[\u0300-\u036f]/g, '')
              .toUpperCase()
              .replace(/[^A-Z0-9]+/g, '_')
              .replace(/^_+|_+$/g, ''),
            nameFr: c.name_fr,
            nameAr: c.name_ar || '',
            nameEn: c.name_en || '',
            icon: c.icon || '🍽️',
            imageUrl: c.image_url || '',
            sortOrder: Number(c.sort_order ?? 0),
            active: Boolean(c.active),
          }));

        const products = database
          .prepare(`
            SELECT p.*
            FROM products p
            LEFT JOIN categories c ON c.id = p.category_id
            WHERE p.tenant_id = ? AND p.active = 1
            ORDER BY COALESCE(c.sort_order, 999) ASC, p.id ASC
          `)
          .all(tenantId)
          .map((prod) => ({
            id: prod.id,
            categoryId: prod.category_id ?? null,
            sku: prod.sku || '',
            barcode: prod.barcode || '',
            nameFr: prod.name_fr,
            nameAr: prod.name_ar || '',
            nameEn: prod.name_en || '',
            icon: prod.icon || '🍽️',
            imageUrl: prod.image_url || '',
            priceMru: Number(prod.price_retail ?? 0),
            priceCostMru: Number(prod.price_cost ?? 0),
            kitchenStation: String(prod.kitchen_station || 'KITCHEN').toUpperCase(),
            manualPrice: Boolean(prod.manual_price),
            isTop: Boolean(prod.is_top),
            isOutOfStock: Boolean(prod.is_out_of_stock),
            available: !Boolean(prod.is_out_of_stock),
            modifiers: parseJson(prod.modifiers_json, []),
          }));

        const diningZones = database
          .prepare('SELECT * FROM dining_zones WHERE tenant_id = ? AND active = 1 ORDER BY id ASC')
          .all(tenantId)
          .map((z) => {
            const rawTables = parseJson(z.tables_json, []);
            const tables = rawTables.length > 0 ? rawTables : synthesizeTablesForZone(z);
            return {
              id: z.id,
              nameFr: z.name_fr,
              nameAr: z.name_ar || '',
              nameEn: z.name_en || z.name_fr,
              zoneType: z.zone_type || 'SALLE',
              isVip: Boolean(z.is_vip),
              minSpendMru: Number(z.min_spend_mru ?? 0),
              hourlyFeeMru: Number(z.hourly_fee_mru ?? 0),
              tables,
            };
          });

        const reservationsVip = database
          .prepare("SELECT * FROM reservations_vip WHERE tenant_id = ? AND status NOT IN ('CANCELLED', 'COMPLETED') ORDER BY reserved_at ASC, id ASC")
          .all(tenantId)
          .map((r) => ({
            id: r.id,
            zoneId: r.zone_id,
            tableLabel: r.table_label || '',
            customerName: r.customer_name,
            customerPhone: r.customer_phone || '',
            phone: r.customer_phone || '',
            guestsCount: Number(r.guests_count ?? 2),
            guests: Number(r.guests_count ?? 2),
            reservedAt: r.reserved_at,
            timeSlot: String(r.reserved_at || '').includes('T') ? String(r.reserved_at).slice(11, 16) : '20:30',
            durationMin: Number(r.duration_min ?? 120),
            depositMru: Number(r.deposit_mru ?? 0),
            arbounMru: Number(r.deposit_mru ?? 0),
            depositMethod: r.deposit_method || '',
            depositDeducted: Boolean(r.deposit_deducted),
            minSpendMru: Number(r.min_spend_mru ?? 0),
            status: r.status || 'CONFIRMED',
            isCatering: Boolean(r.is_catering),
            notes: r.notes || '',
            note: r.notes || '',
          }));

        const ingredients = database
          .prepare('SELECT * FROM ingredients WHERE tenant_id = ? ORDER BY id ASC')
          .all(tenantId)
          .map((ing) => ({
            id: ing.id,
            sku: ing.sku || '',
            nameFr: ing.name_fr,
            nameAr: ing.name_ar || '',
            nameEn: ing.name_en || '',
            unit: ing.unit || 'kg',
            pmpCostMru: Number(ing.pmp_cost_mru ?? 0),
            currentStock: Number(ing.current_stock ?? 0),
            minStock: Number(ing.min_stock ?? 0),
          }));

        const recipesBom = database
          .prepare(`
            SELECT rb.*, p.sku AS product_sku, i.sku AS ingredient_sku
            FROM recipes_bom rb
            JOIN products p ON p.id = rb.product_id
            JOIN ingredients i ON i.id = rb.ingredient_id
            WHERE rb.tenant_id = ?
            ORDER BY rb.id ASC
          `)
          .all(tenantId)
          .map((rb) => ({
            id: rb.id,
            productId: rb.product_id,
            productSku: rb.product_sku || '',
            ingredientId: rb.ingredient_id,
            ingredientSku: rb.ingredient_sku || '',
            qtyPerUnit: Number(rb.qty_per_unit ?? 0),
            unit: rb.unit || 'g',
            conditionChannel: rb.condition_channel || 'ALL',
            modifierKey: rb.modifier_key || '',
          }));

        const karniCustomers = database
          .prepare("SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND status != 'archived' ORDER BY id ASC")
          .all(tenantId)
          .map((k) => ({
            id: k.id,
            accountRef: k.account_ref || '',
            name: k.customer_name,
            phone: k.phone_whatsapp || '',
            cardCode: k.card_code || '',
            accountType: k.account_type || 'POSTPAID',
            prepaidBalanceMru: Number(k.prepaid_balance_mru ?? 0),
            paymentTermDays: Number(k.payment_term_days ?? 30),
            companyName: k.company_name || '',
            isB2b: Boolean(k.is_b2b),
            creditLimitMru: Number(k.credit_limit_mru ?? 0),
            balanceDueMru: Number(k.current_debt_mru ?? 0),
            lastActivity: k.updated_at || k.created_at || new Date().toISOString(),
            status: k.status || 'active',
          }));

        const staffRows = database
          .prepare('SELECT id, full_name, username, pin_code, role, profile_id, badge_uid, active FROM users WHERE tenant_id = ? ORDER BY id ASC')
          .all(tenantId)
          .map((u) => ({
            id: String(u.id),
            name: u.full_name || u.username,
            username: u.username,
            pinCode: u.pin_code || '',
            role: u.role || 'CASHIER',
            profileId: u.profile_id || '',
            badgeUid: u.badge_uid || '',
            isActive: Number(u.active ?? 1) === 1,
          }));
        if (staffRows.length === 0) {
          staffRows.push({
            id: `owner-${currentTenant.id}`,
            name: String(currentTenant.manager || '').trim() || `${currentTenant.name} (Master)`,
            username: currentTenant.username || 'master',
            pinCode: currentTenant.owner_pin || '4242',
            role: 'OWNER',
            profileId: 'PROF-OWNER',
            badgeUid: '',
            isActive: true,
          });
        }

        const closingsZ = database
          .prepare('SELECT * FROM cash_closings_z WHERE tenant_id = ? AND is_training = 0 ORDER BY id DESC LIMIT 30')
          .all(tenantId)
          .map((z) => ({
            id: `Z-${z.id}`,
            closedAt: z.closed_at || z.created_at,
            cashierName: z.approved_by || 'Caissier',
            expectedCashMru: Number(z.expected_mru ?? 0),
            countedCashMru: Number(z.counted_mru ?? 0),
            digitalMru: Number(z.digital_mru ?? 0),
            varianceMru: Number(z.variance_mru ?? 0),
          }));

        const orders = loadHistoricalOrdersForTenant(database, tenantId, 500);
        const remakes = loadHistoricalRemakesForTenant(database, tenantId, 300);

        return sendJson(res, 200, {
          ok: true,
          tenantId,
          tenant: {
            id: currentTenant.id,
            code: currentTenant.tenant_code,
            name: currentTenant.name,
            module: currentTenant.module,
            defaultLang: currentTenant.default_lang || 'fr',
            enabledThemes,
            payMethods,
            daysLeft: Number(currentTenant.days_left ?? 0),
            ownerPin: currentTenant.owner_pin || '4242',
            deliveryZones,
            freeDeliveryAboveMru: Number(currentTenant.free_delivery_above_mru ?? 1500),
            city: currentTenant.city || '',
            address: currentTenant.address || '',
            phone: currentTenant.phone || '',
            nif: currentTenant.nif || '',
            status: currentTenant.status || 'active',
          },
          categories,
          products,
          diningZones,
          reservationsVip,
          ingredients,
          recipesBom,
          karniCustomers,
          staff: staffRows,
          closingsZ,
          orders,
          remakes,
        });
      }

      // 2c-0. POS Staff / Users CRUD (Tenant-scoped)
      if (req.method === 'POST' && p === '/api/pos/staff') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const name = typeof b.name === 'string' ? b.name.trim() : '';
        const pinCode = typeof b.pinCode === 'string' ? b.pinCode.trim() : '';
        const role = (typeof b.role === 'string' ? b.role : 'CASHIER').trim().toUpperCase();
        const profileId = typeof b.profileId === 'string' ? b.profileId.trim() : '';
        const badgeUid = typeof b.badgeUid === 'string' ? b.badgeUid.trim() : '';
        const isActive = b.isActive === false ? 0 : 1;
        if (!name || pinCode.length < 4) {
          return sendJson(res, 400, { error: 'Nom et code PIN (4 caractères min.) requis.' });
        }
        const slug = name.toLowerCase().replace(/[^a-z0-9]+/g, '.').replace(/^\.+|\.+$/g, '') || 'user';
        const username = `${slug}.${currentTenant.id}.${Date.now().toString().slice(-4)}`;
        const passHash = hashPassword(pinCode);
        const ins = database.prepare(`
          INSERT INTO users (tenant_id, full_name, username, pass_hash, pin_code, role, profile_id, badge_uid, active, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(currentTenant.id, name, username, passHash, pinCode, role, profileId, badgeUid, isActive, new Date().toISOString());
        const created = database
          .prepare('SELECT id, full_name, username, pin_code, role, profile_id, badge_uid, active FROM users WHERE id = ?')
          .get(Number(ins.lastInsertRowid));
        return sendJson(res, 201, {
          ok: true,
          staff: {
            id: String(created.id),
            name: created.full_name,
            username: created.username,
            pinCode: created.pin_code,
            role: created.role,
            profileId: created.profile_id || '',
            badgeUid: created.badge_uid || '',
            isActive: Number(created.active ?? 1) === 1,
          },
        });
      }

      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/staff\/(\d+)$/))) {
        const staffId = Number(m[1]);
        const cur = database.prepare('SELECT * FROM users WHERE id = ? AND tenant_id = ?').get(staffId, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Utilisateur introuvable' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const name = typeof b.name === 'string' && b.name.trim() ? b.name.trim() : cur.full_name;
        const pinCode = typeof b.pinCode === 'string' && b.pinCode.trim().length >= 4 ? b.pinCode.trim() : cur.pin_code;
        const role = typeof b.role === 'string' && b.role.trim() ? b.role.trim().toUpperCase() : cur.role;
        const profileId = typeof b.profileId === 'string' ? b.profileId.trim() : (cur.profile_id || '');
        const badgeUid = typeof b.badgeUid === 'string' ? b.badgeUid.trim() : (cur.badge_uid || '');
        const active = typeof b.isActive === 'boolean' ? (b.isActive ? 1 : 0) : Number(cur.active ?? 1);
        const passHash = pinCode !== cur.pin_code ? hashPassword(pinCode) : cur.pass_hash;
        database.prepare(`
          UPDATE users
          SET full_name = ?, pin_code = ?, pass_hash = ?, role = ?, profile_id = ?, badge_uid = ?, active = ?, updated_at = ?
          WHERE id = ? AND tenant_id = ?
        `).run(name, pinCode, passHash, role, profileId, badgeUid, active, new Date().toISOString(), staffId, currentTenant.id);
        return sendJson(res, 200, {
          ok: true,
          staff: {
            id: String(staffId),
            name,
            username: cur.username,
            pinCode,
            role,
            profileId,
            badgeUid,
            isActive: active === 1,
          },
        });
      }

      // 2c-bis. POS Categories / Familles CRUD
      if (req.method === 'POST' && p === '/api/pos/categories') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nameFr = typeof b.nameFr === 'string' ? b.nameFr.trim() : '';
        if (!nameFr) return sendJson(res, 400, { error: 'nameFr is required' });
        const nameAr = typeof b.nameAr === 'string' && b.nameAr.trim() ? b.nameAr.trim() : nameFr;
        const nameEn = typeof b.nameEn === 'string' && b.nameEn.trim() ? b.nameEn.trim() : nameFr;
        const icon = typeof b.icon === 'string' && b.icon.trim() ? b.icon.trim() : '🍽';
        const imageUrl = typeof b.imageUrl === 'string' ? b.imageUrl.trim() : '';
        const sortOrder = Number.isFinite(Number(b.sortOrder)) ? Number(b.sortOrder) : 99;
        const ins = database.prepare(`
          INSERT INTO categories (tenant_id, name_fr, name_ar, name_en, icon, image_url, sort_order, active, created_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?)
        `).run(currentTenant.id, nameFr, nameAr, nameEn, icon, imageUrl, sortOrder, new Date().toISOString());
        const created = database.prepare('SELECT * FROM categories WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, category: created });
      }

      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/categories\/(\d+)$/))) {
        const catId = Number(m[1]);
        const cur = database.prepare('SELECT * FROM categories WHERE id = ? AND tenant_id = ? AND active = 1').get(catId, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Category not found' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nameFr = typeof b.nameFr === 'string' && b.nameFr.trim() ? b.nameFr.trim() : cur.name_fr;
        const nameAr = typeof b.nameAr === 'string' && b.nameAr.trim() ? b.nameAr.trim() : cur.name_ar;
        const nameEn = typeof b.nameEn === 'string' && b.nameEn.trim() ? b.nameEn.trim() : cur.name_en;
        const icon = typeof b.icon === 'string' && b.icon.trim() ? b.icon.trim() : cur.icon;
        const imageUrl = typeof b.imageUrl === 'string' ? b.imageUrl.trim() : (cur.image_url || '');
        database.prepare('UPDATE categories SET name_fr = ?, name_ar = ?, name_en = ?, icon = ?, image_url = ? WHERE id = ? AND tenant_id = ?')
          .run(nameFr, nameAr, nameEn, icon, imageUrl, catId, currentTenant.id);
        const updated = database.prepare('SELECT * FROM categories WHERE id = ?').get(catId);
        return sendJson(res, 200, { ok: true, category: updated });
      }

      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/categories\/(\d+)$/))) {
        const catId = Number(m[1]);
        const cur = database.prepare('SELECT * FROM categories WHERE id = ? AND tenant_id = ? AND active = 1').get(catId, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Category not found' });
        const movRow = database.prepare(`
          SELECT COUNT(*) AS cnt
          FROM order_items oi
          JOIN orders o ON o.id = oi.order_id
          JOIN products pr ON pr.id = oi.product_id
          WHERE o.tenant_id = ? AND COALESCE(o.is_training, 0) = 0 AND pr.category_id = ?
        `).get(currentTenant.id, catId);
        const movCount = Number(movRow?.cnt || 0);
        if (movCount > 0) {
          return sendJson(res, 409, {
            error: `Suppression impossible : la famille « ${cur.name_fr} » est déjà mouvementée (${movCount} ligne(s) de vente enregistrée(s)).`,
            code: 'ENTITY_HAS_MOVEMENTS',
            movementsCount: movCount,
          });
        }
        database.prepare('UPDATE categories SET active = 0 WHERE id = ? AND tenant_id = ?').run(catId, currentTenant.id);
        return sendJson(res, 200, { ok: true, categoryId: catId });
      }

      // 2d. PATCH /api/pos/products/:id/availability — Stock-86 / ÉPUISÉ toggle
      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/products\/([^/]+)\/availability$/))) {
        let rawKey;
        try {
          rawKey = decodeURIComponent(m[1]).trim();
        } catch {
          return sendJson(res, 400, { error: 'Invalid product identifier' });
        }
        if (!rawKey) {
          return sendJson(res, 400, { error: 'Invalid product identifier' });
        }

        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const hasAvail = typeof b.available === 'boolean';
        const oosVal = typeof b.isOutOfStock === 'boolean' ? b.isOutOfStock : b.is_out_of_stock;
        const hasOos = typeof oosVal === 'boolean';
        if (!hasAvail && !hasOos) {
          return sendJson(res, 400, { error: 'Boolean available or isOutOfStock is required' });
        }
        if (hasAvail && hasOos && b.available === oosVal) {
          return sendJson(res, 400, { error: 'Conflicting available and isOutOfStock values' });
        }
        const nextOutOfStock = hasAvail ? (b.available ? 0 : 1) : (oosVal ? 1 : 0);

        const product = /^\d+$/.test(rawKey)
          ? database
              .prepare(`
                SELECT * FROM products
                WHERE tenant_id = ? AND (id = ? OR sku = ?)
                ORDER BY CASE WHEN id = ? THEN 0 ELSE 1 END
                LIMIT 1
              `)
              .get(currentTenant.id, Number(rawKey), rawKey, Number(rawKey))
          : database
              .prepare('SELECT * FROM products WHERE tenant_id = ? AND sku = ? LIMIT 1')
              .get(currentTenant.id, rawKey);

        if (!product) {
          return sendJson(res, 404, { error: 'Product not found' });
        }

        const nowIso = new Date().toISOString();
        database
          .prepare('UPDATE products SET is_out_of_stock = ?, updated_at = ? WHERE id = ? AND tenant_id = ?')
          .run(nextOutOfStock, nowIso, product.id, currentTenant.id);

        database.prepare(`
          INSERT INTO audit_logs (
            tenant_id, actor, action, title, subtitle, entity_type, entity_id, after_json, time_label, created_at
          ) VALUES (?, ?, 'STOCK_86_UPDATE', ?, ?, 'product', ?, ?, ?, ?)
        `).run(
          currentTenant.id,
          currentTenant.manager || currentTenant.name,
          `Rupture 86 · ${product.name_fr}`,
          nextOutOfStock ? 'Marqué ÉPUISÉ (bloqué caisse)' : 'Remis disponible',
          String(product.id),
          JSON.stringify({ productId: product.id, sku: product.sku, isOutOfStock: nextOutOfStock === 1 }),
          nowHM(),
          nowIso,
        );

        return sendJson(res, 200, {
          ok: true,
          productId: product.id,
          sku: product.sku || '',
          available: nextOutOfStock === 0,
          isOutOfStock: nextOutOfStock === 1,
        });
      }

      // 2d-bis. POST /api/pos/products — Create new menu item (Tenant Owner/Manager)
      if (req.method === 'POST' && p === '/api/pos/products') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nameFr = typeof b.nameFr === 'string' ? b.nameFr.trim() : (typeof b.name_fr === 'string' ? b.name_fr.trim() : '');
        if (!nameFr) {
          return sendJson(res, 400, { error: 'nameFr is required' });
        }
        const priceRetail = Math.round(Number(b.priceMru ?? b.price_retail ?? 0));
        if (!Number.isFinite(priceRetail) || priceRetail < 0) {
          return sendJson(res, 400, { error: 'Valid priceMru is required' });
        }
        const nameAr = typeof b.nameAr === 'string' ? b.nameAr.trim() : (typeof b.name_ar === 'string' ? b.name_ar.trim() : nameFr);
        const nameEn = typeof b.nameEn === 'string' ? b.nameEn.trim() : (typeof b.name_en === 'string' ? b.name_en.trim() : nameFr);
        const kitchenStation = (typeof b.kitchenStation === 'string' ? b.kitchenStation : 'KITCHEN').trim().toUpperCase();
        const icon = typeof b.icon === 'string' && b.icon.trim() ? b.icon.trim() : '🍽';
        const imageUrl = typeof b.imageUrl === 'string' ? b.imageUrl.trim() : (typeof b.image_url === 'string' ? b.image_url.trim() : '');
        const manualPrice = b.manualPrice === true ? 1 : 0;
        const isTop = b.isTop === true ? 1 : 0;
        const isOutOfStock = b.available === false ? 1 : 0;

        let categoryId = null;
        if (b.categoryId != null && /^\d+$/.test(String(b.categoryId))) {
          const catRow = database.prepare('SELECT id FROM categories WHERE id = ? AND tenant_id = ?').get(Number(b.categoryId), currentTenant.id);
          if (catRow) categoryId = catRow.id;
        }
        if (categoryId == null && typeof b.categoryName === 'string' && b.categoryName.trim()) {
          const catName = b.categoryName.trim();
          const existingCat = database.prepare('SELECT id FROM categories WHERE tenant_id = ? AND LOWER(name_fr) = LOWER(?) LIMIT 1').get(currentTenant.id, catName);
          if (existingCat) {
            categoryId = existingCat.id;
          } else {
            const insCat = database.prepare('INSERT INTO categories (tenant_id, name_fr, name_ar, name_en, icon, active, created_at) VALUES (?, ?, ?, ?, ?, 1, ?)').run(currentTenant.id, catName, catName, catName, '🍽', new Date().toISOString());
            categoryId = Number(insCat.lastInsertRowid);
          }
        }
        if (categoryId == null) {
          const firstCat = database.prepare('SELECT id FROM categories WHERE tenant_id = ? AND active = 1 ORDER BY sort_order, id LIMIT 1').get(currentTenant.id);
          if (firstCat) categoryId = firstCat.id;
        }

        const skuRaw = typeof b.sku === 'string' && b.sku.trim() ? b.sku.trim() : `SKU-${Date.now().toString().slice(-6)}`;
        const modifiersJson = JSON.stringify(Array.isArray(b.modifiers) ? b.modifiers : []);
        const nowIso = new Date().toISOString();
        const ins = database.prepare(`
          INSERT INTO products (
            tenant_id, category_id, sku, name_fr, name_ar, name_en, icon, image_url,
            unit, price_retail, kitchen_station, manual_price, is_top, is_out_of_stock,
            modifiers_json, active, created_at, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'portion', ?, ?, ?, ?, ?, ?, 1, ?, ?)
        `).run(currentTenant.id, categoryId, skuRaw, nameFr, nameAr, nameEn, icon, imageUrl, priceRetail, kitchenStation, manualPrice, isTop, isOutOfStock, modifiersJson, nowIso, nowIso);
        const created = database.prepare('SELECT * FROM products WHERE id = ?').get(ins.lastInsertRowid);

        database.prepare(`
          INSERT INTO audit_logs (
            tenant_id, actor, action, title, subtitle, entity_type, entity_id, after_json, time_label, created_at
          ) VALUES (?, ?, 'PRODUCT_CREATED', ?, ?, 'product', ?, ?, ?, ?)
        `).run(currentTenant.id, currentTenant.manager || currentTenant.name, `Plat ajouté · ${nameFr}`, `${priceRetail} MRU (${kitchenStation})`, String(created.id), JSON.stringify(created), nowHM(), nowIso);

        return sendJson(res, 201, { ok: true, product: created });
      }

      // 2d-ter. PATCH /api/pos/products/:id — Update menu item
      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/products\/([^/]+)$/))) {
        let rawKey;
        try { rawKey = decodeURIComponent(m[1]).trim(); } catch { return sendJson(res, 400, { error: 'Invalid id' }); }
        const product = /^\d+$/.test(rawKey)
          ? database.prepare('SELECT * FROM products WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(rawKey), rawKey)
          : database.prepare('SELECT * FROM products WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, rawKey);
        if (!product) return sendJson(res, 404, { error: 'Product not found' });

        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nameFr = typeof b.nameFr === 'string' && b.nameFr.trim() ? b.nameFr.trim() : product.name_fr;
        const nameAr = typeof b.nameAr === 'string' && b.nameAr.trim() ? b.nameAr.trim() : product.name_ar;
        const nameEn = typeof b.nameEn === 'string' && b.nameEn.trim() ? b.nameEn.trim() : product.name_en;
        const priceRetail = b.priceMru != null ? Math.round(Number(b.priceMru)) : product.price_retail;
        if (!Number.isFinite(priceRetail) || priceRetail < 0) return sendJson(res, 400, { error: 'Invalid priceMru' });
        const kitchenStation = typeof b.kitchenStation === 'string' && b.kitchenStation.trim() ? b.kitchenStation.trim().toUpperCase() : product.kitchen_station;
        const icon = typeof b.icon === 'string' && b.icon.trim() ? b.icon.trim() : product.icon;
        const imageUrl = typeof b.imageUrl === 'string' ? b.imageUrl.trim() : (typeof b.image_url === 'string' ? b.image_url.trim() : (product.image_url || ''));
        const manualPrice = typeof b.manualPrice === 'boolean' ? (b.manualPrice ? 1 : 0) : Number(product.manual_price || 0);
        const isTop = typeof b.isTop === 'boolean' ? (b.isTop ? 1 : 0) : product.is_top;
        const isOutOfStock = typeof b.available === 'boolean' ? (b.available ? 0 : 1) : product.is_out_of_stock;
        let categoryId = product.category_id;
        if (b.categoryId != null && /^\d+$/.test(String(b.categoryId))) {
          const catRow = database.prepare('SELECT id FROM categories WHERE id = ? AND tenant_id = ?').get(Number(b.categoryId), currentTenant.id);
          if (catRow) categoryId = catRow.id;
        }
        const modifiersJson = Array.isArray(b.modifiers)
          ? JSON.stringify(b.modifiers)
          : (product.modifiers_json || '[]');
        const nowIso = new Date().toISOString();
        database.prepare(`
          UPDATE products SET name_fr = ?, name_ar = ?, name_en = ?, price_retail = ?,
            category_id = ?, kitchen_station = ?, icon = ?, image_url = ?, manual_price = ?, is_top = ?, is_out_of_stock = ?, modifiers_json = ?, updated_at = ?
          WHERE id = ? AND tenant_id = ?
        `).run(nameFr, nameAr, nameEn, priceRetail, categoryId, kitchenStation, icon, imageUrl, manualPrice, isTop, isOutOfStock, modifiersJson, nowIso, product.id, currentTenant.id);
        const updated = database.prepare('SELECT * FROM products WHERE id = ?').get(product.id);
        return sendJson(res, 200, { ok: true, product: updated });
      }

      // 2d-quater. DELETE /api/pos/products/:id — Block if moved, else deactivate
      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/products\/([^/]+)$/))) {
        let rawKey;
        try { rawKey = decodeURIComponent(m[1]).trim(); } catch { return sendJson(res, 400, { error: 'Invalid id' }); }
        const product = /^\d+$/.test(rawKey)
          ? database.prepare('SELECT * FROM products WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(rawKey), rawKey)
          : database.prepare('SELECT * FROM products WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, rawKey);
        if (!product) return sendJson(res, 404, { error: 'Product not found' });
        const salesRow = database.prepare(`
          SELECT COUNT(*) AS cnt
          FROM order_items oi
          JOIN orders o ON o.id = oi.order_id
          WHERE o.tenant_id = ? AND COALESCE(o.is_training, 0) = 0 AND oi.product_id = ?
        `).get(currentTenant.id, product.id);
        const rrcRow = database.prepare(`
          SELECT COUNT(*) AS cnt
          FROM returns_remakes_comps
          WHERE tenant_id = ? AND product_id = ?
        `).get(currentTenant.id, product.id);
        const movCount = Number(salesRow?.cnt || 0) + Number(rrcRow?.cnt || 0);
        if (movCount > 0) {
          return sendJson(res, 409, {
            error: `Suppression impossible : l'article « ${product.name_fr} » est déjà mouvementé (${movCount} mouvement(s) enregistré(s)). Désactivez-le (Rupture 86) à la place.`,
            code: 'ENTITY_HAS_MOVEMENTS',
            movementsCount: movCount,
          });
        }
        database.prepare('UPDATE products SET active = 0, updated_at = ? WHERE id = ? AND tenant_id = ?').run(new Date().toISOString(), product.id, currentTenant.id);
        return sendJson(res, 200, { ok: true, productId: product.id, active: false });
      }

      // 2d-5. POST /api/pos/ingredients — Create ingredient
      if (req.method === 'POST' && p === '/api/pos/ingredients') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nameFr = typeof b.nameFr === 'string' ? b.nameFr.trim() : '';
        if (!nameFr) return sendJson(res, 400, { error: 'nameFr is required' });
        const nameAr = typeof b.nameAr === 'string' && b.nameAr.trim() ? b.nameAr.trim() : nameFr;
        const nameEn = typeof b.nameEn === 'string' && b.nameEn.trim() ? b.nameEn.trim() : nameFr;
        const unit = typeof b.unit === 'string' && b.unit.trim() ? b.unit.trim() : 'kg';
        const currentStock = Number(b.currentStock ?? 0);
        const minStock = Number(b.minStock ?? b.minThreshold ?? 0);
        const pmpCost = Number(b.pmpCostMru ?? 0);
        const sku = typeof b.sku === 'string' && b.sku.trim() ? b.sku.trim() : `ING-${Date.now().toString().slice(-6)}`;
        const nowIso = new Date().toISOString();
        const ins = database.prepare(`
          INSERT INTO ingredients (tenant_id, sku, name_fr, name_ar, name_en, unit, pmp_cost_mru, current_stock, min_stock, created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(currentTenant.id, sku, nameFr, nameAr, nameEn, unit, pmpCost, currentStock, minStock, nowIso, nowIso);
        const created = database.prepare('SELECT * FROM ingredients WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, ingredient: created });
      }

      // 2d-6. POST /api/pos/ingredients/:id/restock — Stock entry / inventory adjustment
      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/ingredients\/([^/]+)\/restock$/))) {
        let rawKey;
        try { rawKey = decodeURIComponent(m[1]).trim(); } catch { return sendJson(res, 400, { error: 'Invalid id' }); }
        const ing = /^\d+$/.test(rawKey)
          ? database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(rawKey), rawKey)
          : database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, rawKey);
        if (!ing) return sendJson(res, 404, { error: 'Ingredient not found' });

        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const oldStock = Number(ing.current_stock || 0);
        const oldPmp = Number(ing.pmp_cost_mru || 0);
        let nextStock = oldStock;
        let nextPmp = oldPmp;

        if (b.newStock != null && Number.isFinite(Number(b.newStock))) {
          nextStock = Math.max(0, Number(b.newStock));
        } else if (b.deltaQty != null && Number.isFinite(Number(b.deltaQty))) {
          const delta = Number(b.deltaQty);
          nextStock = Math.max(0, oldStock + delta);
          if (delta > 0 && b.unitCostMru != null && Number(b.unitCostMru) > 0) {
            const unitCost = Number(b.unitCostMru);
            nextPmp = (oldStock + delta) > 0
              ? ((oldStock * oldPmp) + (delta * unitCost)) / (oldStock + delta)
              : unitCost;
          }
        } else {
          return sendJson(res, 400, { error: 'deltaQty or newStock is required' });
        }

        const nextMin = b.minStock != null && Number.isFinite(Number(b.minStock)) ? Number(b.minStock) : ing.min_stock;
        const nowIso = new Date().toISOString();
        database.prepare('UPDATE ingredients SET current_stock = ?, pmp_cost_mru = ?, min_stock = ?, updated_at = ? WHERE id = ? AND tenant_id = ?')
          .run(nextStock, nextPmp, nextMin, nowIso, ing.id, currentTenant.id);
        const updated = database.prepare('SELECT * FROM ingredients WHERE id = ?').get(ing.id);

        database.prepare(`
          INSERT INTO audit_logs (
            tenant_id, actor, action, title, subtitle, entity_type, entity_id, after_json, time_label, created_at
          ) VALUES (?, ?, 'INGREDIENT_RESTOCK', ?, ?, 'ingredient', ?, ?, ?, ?)
        `).run(currentTenant.id, currentTenant.manager || currentTenant.name, `Stock · ${ing.name_fr}`, `${oldStock.toFixed(2)} → ${nextStock.toFixed(2)} ${ing.unit}`, String(ing.id), JSON.stringify(updated), nowHM(), nowIso);

        return sendJson(res, 200, { ok: true, ingredient: updated });
      }

      // 2d-7. POST /api/pos/zones — Create dining zone (blocks duplicate zone names)
      if (req.method === 'POST' && p === '/api/pos/zones') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nameFr = typeof b.nameFr === 'string' ? b.nameFr.trim() : '';
        if (!nameFr) return sendJson(res, 400, { error: 'nameFr is required' });
        const existingDup = database.prepare(
          'SELECT * FROM dining_zones WHERE tenant_id = ? AND active = 1 AND LOWER(name_fr) = LOWER(?) LIMIT 1',
        ).get(currentTenant.id, nameFr);
        if (existingDup) {
          return sendJson(res, 409, { error: `Une zone « ${nameFr} » existe déjà.` });
        }
        const nameAr = typeof b.nameAr === 'string' && b.nameAr.trim() ? b.nameAr.trim() : nameFr;
        const nameEn = typeof b.nameEn === 'string' && b.nameEn.trim() ? b.nameEn.trim() : nameFr;
        const isVip = b.isVip === true ? 1 : 0;
        const zoneType = isVip ? 'VIP' : 'SALLE';
        const ins = database.prepare(`
          INSERT INTO dining_zones (tenant_id, name_fr, name_ar, name_en, zone_type, is_vip, table_count, tables_json, active)
          VALUES (?, ?, ?, ?, ?, ?, 0, '[]', 1)
        `).run(currentTenant.id, nameFr, nameAr, nameEn, zoneType, isVip);
        const created = database.prepare('SELECT * FROM dining_zones WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, zone: created });
      }

      // 2d-7b. PATCH /api/pos/zones/:id — Rename / update dining zone
      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/zones\/(\d+)$/))) {
        const zid = Number(m[1]);
        const cur = database.prepare(
          'SELECT * FROM dining_zones WHERE id = ? AND tenant_id = ? AND active = 1',
        ).get(zid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Zone introuvable' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const nextFr = typeof b.nameFr === 'string' && b.nameFr.trim() ? b.nameFr.trim() : cur.name_fr;
        const dup = database.prepare(
          'SELECT id FROM dining_zones WHERE tenant_id = ? AND active = 1 AND id != ? AND LOWER(name_fr) = LOWER(?) LIMIT 1',
        ).get(currentTenant.id, zid, nextFr);
        if (dup) {
          return sendJson(res, 409, { error: `Une zone « ${nextFr} » existe déjà.` });
        }
        const nextAr = typeof b.nameAr === 'string' && b.nameAr.trim() ? b.nameAr.trim() : (b.nameFr ? nextFr : cur.name_ar);
        const nextEn = typeof b.nameEn === 'string' && b.nameEn.trim() ? b.nameEn.trim() : (b.nameFr ? nextFr : cur.name_en);
        const nextVip = b.isVip !== undefined ? (b.isVip === true ? 1 : 0) : cur.is_vip;
        const nextType = nextVip ? 'VIP' : 'SALLE';
        database.prepare(`
          UPDATE dining_zones SET name_fr = ?, name_ar = ?, name_en = ?, is_vip = ?, zone_type = ?
          WHERE id = ? AND tenant_id = ?
        `).run(nextFr, nextAr, nextEn, nextVip, nextType, zid, currentTenant.id);
        const updated = database.prepare('SELECT * FROM dining_zones WHERE id = ?').get(zid);
        return sendJson(res, 200, { ok: true, zone: updated });
      }

      // 2d-7c. DELETE /api/pos/zones/:id — Delete empty/unmoved dining zone
      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/zones\/(\d+)$/))) {
        const zid = Number(m[1]);
        const cur = database.prepare(
          'SELECT * FROM dining_zones WHERE id = ? AND tenant_id = ? AND active = 1',
        ).get(zid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Zone introuvable' });

        const { cnt: activeZonesCount } = database.prepare(
          'SELECT COUNT(*) AS cnt FROM dining_zones WHERE tenant_id = ? AND active = 1',
        ).get(currentTenant.id);
        if (activeZonesCount <= 1) {
          return sendJson(res, 409, { error: 'Suppression refusée : impossible de supprimer la dernière zone de salle.' });
        }

        const rawTables = parseJson(cur.tables_json, []);
        const currentTables = rawTables.length > 0 ? rawTables : synthesizeTablesForZone(cur);
        if (currentTables.length > 0) {
          return sendJson(res, 409, {
            error: `Suppression refusée : la zone « ${cur.name_fr} » contient encore ${currentTables.length} table(s). Déplacez ou supprimez ses tables d'abord.`,
          });
        }

        const { cnt: movedOrders } = database.prepare(
          'SELECT COUNT(*) AS cnt FROM orders WHERE tenant_id = ? AND COALESCE(is_training, 0) = 0 AND zone_id = ?',
        ).get(currentTenant.id, zid);
        if (movedOrders > 0) {
          return sendJson(res, 409, {
            error: `Suppression refusée : la zone « ${cur.name_fr} » est déjà mouvementée (${movedOrders} commande(s) enregistrée(s)).`,
          });
        }

        database.prepare('UPDATE dining_zones SET active = 0 WHERE id = ? AND tenant_id = ?')
          .run(zid, currentTenant.id);
        return sendJson(res, 200, { ok: true, zoneId: zid });
      }

      // 2d-8. POST /api/pos/tables — Add dining table to zone
      if (req.method === 'POST' && p === '/api/pos/tables') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const code = typeof b.code === 'string' ? b.code.trim() : '';
        if (!code) return sendJson(res, 400, { error: 'Table code is required' });
        const capacity = Math.max(1, Math.round(Number(b.capacity ?? 4)));
        const shape = typeof b.shape === 'string' && b.shape.trim() ? b.shape.trim().toLowerCase() : 'square';

        let zone = null;
        if (b.zoneId != null && /^\d+$/.test(String(b.zoneId))) {
          zone = database.prepare('SELECT * FROM dining_zones WHERE id = ? AND tenant_id = ? AND active = 1').get(Number(b.zoneId), currentTenant.id);
        }
        if (!zone && typeof b.zoneName === 'string' && b.zoneName.trim()) {
          zone = database.prepare('SELECT * FROM dining_zones WHERE tenant_id = ? AND active = 1 AND LOWER(name_fr) = LOWER(?) LIMIT 1').get(currentTenant.id, b.zoneName.trim());
          if (!zone) {
            const zn = b.zoneName.trim();
            const insZ = database.prepare(`
              INSERT INTO dining_zones (tenant_id, name_fr, name_ar, name_en, zone_type, is_vip, table_count, tables_json, active)
              VALUES (?, ?, ?, ?, 'SALLE', 0, 0, '[]', 1)
            `).run(currentTenant.id, zn, zn, zn);
            zone = database.prepare('SELECT * FROM dining_zones WHERE id = ?').get(insZ.lastInsertRowid);
          }
        }
        if (!zone) {
          zone = database.prepare('SELECT * FROM dining_zones WHERE tenant_id = ? AND active = 1 ORDER BY id ASC LIMIT 1').get(currentTenant.id);
        }
        if (!zone) {
          const insZ = database.prepare(`
            INSERT INTO dining_zones (tenant_id, name_fr, name_ar, name_en, zone_type, is_vip, table_count, tables_json, active)
            VALUES (?, 'Salle Principale', 'القاعة الرئيسية', 'Main Hall', 'SALLE', 0, 0, '[]', 1)
          `).run(currentTenant.id);
          zone = database.prepare('SELECT * FROM dining_zones WHERE id = ?').get(insZ.lastInsertRowid);
        }

        const rawTables = parseJson(zone.tables_json, []);
        const currentTables = rawTables.length > 0 ? rawTables : synthesizeTablesForZone(zone);
        const tableId = typeof b.id === 'string' && b.id.trim() ? b.id.trim() : `TBL-${Date.now()}`;
        const posX = b.x != null && Number.isFinite(Number(b.x)) ? Math.max(0, Math.min(1, Number(b.x))) : 0;
        const posY = b.y != null && Number.isFinite(Number(b.y)) ? Math.max(0, Math.min(1, Number(b.y))) : 0;
        const newTable = { id: tableId, code, capacity, shape, status: 'free', x: posX, y: posY };
        currentTables.push(newTable);
        database.prepare('UPDATE dining_zones SET tables_json = ?, table_count = ? WHERE id = ? AND tenant_id = ?')
          .run(JSON.stringify(currentTables), currentTables.length, zone.id, currentTenant.id);
        return sendJson(res, 201, { ok: true, table: { ...newTable, zoneId: zone.id } });
      }

      // 2d-9. PATCH /api/pos/tables/:id — Update table (including optional zoneId move)
      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/tables\/([^/]+)$/))) {
        let targetId;
        try { targetId = decodeURIComponent(m[1]).trim(); } catch { return sendJson(res, 400, { error: 'Invalid table id' }); }
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const zonesList = database.prepare('SELECT * FROM dining_zones WHERE tenant_id = ? AND active = 1').all(currentTenant.id);
        for (const z of zonesList) {
          const rawTables = parseJson(z.tables_json, []);
          const currentTables = rawTables.length > 0 ? rawTables : synthesizeTablesForZone(z);
          const idx = currentTables.findIndex((t) => String(t.id) === targetId || String(t.code) === targetId);
          if (idx !== -1) {
            const cur = currentTables[idx];
            const nextX = b.x != null && Number.isFinite(Number(b.x))
              ? Math.max(0, Math.min(1, Number(b.x)))
              : (typeof cur.x === 'number' ? cur.x : 0);
            const nextY = b.y != null && Number.isFinite(Number(b.y))
              ? Math.max(0, Math.min(1, Number(b.y)))
              : (typeof cur.y === 'number' ? cur.y : 0);
            const updatedTable = {
              ...cur,
              code: typeof b.code === 'string' && b.code.trim() ? b.code.trim() : cur.code,
              capacity: b.capacity != null ? Math.max(1, Math.round(Number(b.capacity))) : cur.capacity,
              shape: typeof b.shape === 'string' && b.shape.trim() ? b.shape.trim().toLowerCase() : (cur.shape || 'square'),
              x: nextX,
              y: nextY,
            };
            const destZoneId = b.zoneId != null && /^\d+$/.test(String(b.zoneId)) ? Number(b.zoneId) : z.id;
            const destZone = zonesList.find((dz) => dz.id === destZoneId) || z;
            if (destZone.id !== z.id) {
              currentTables.splice(idx, 1);
              database.prepare('UPDATE dining_zones SET tables_json = ?, table_count = ? WHERE id = ? AND tenant_id = ?')
                .run(JSON.stringify(currentTables), currentTables.length, z.id, currentTenant.id);
              const destRaw = parseJson(destZone.tables_json, []);
              const destTables = destRaw.length > 0 ? destRaw : synthesizeTablesForZone(destZone);
              destTables.push(updatedTable);
              database.prepare('UPDATE dining_zones SET tables_json = ?, table_count = ? WHERE id = ? AND tenant_id = ?')
                .run(JSON.stringify(destTables), destTables.length, destZone.id, currentTenant.id);
            } else {
              currentTables[idx] = updatedTable;
              database.prepare('UPDATE dining_zones SET tables_json = ?, table_count = ? WHERE id = ? AND tenant_id = ?')
                .run(JSON.stringify(currentTables), currentTables.length, z.id, currentTenant.id);
            }
            return sendJson(res, 200, { ok: true, table: { ...updatedTable, zoneId: destZone.id } });
          }
        }
        return sendJson(res, 404, { error: 'Table not found' });
      }

      // 2d-10. DELETE /api/pos/tables/:id — Remove table
      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/tables\/([^/]+)$/))) {
        let targetId;
        try { targetId = decodeURIComponent(m[1]).trim(); } catch { return sendJson(res, 400, { error: 'Invalid table id' }); }
        const zonesList = database.prepare('SELECT * FROM dining_zones WHERE tenant_id = ? AND active = 1').all(currentTenant.id);
        for (const z of zonesList) {
          const rawTables = parseJson(z.tables_json, []);
          const currentTables = rawTables.length > 0 ? rawTables : synthesizeTablesForZone(z);
          const nextTables = currentTables.filter((t) => String(t.id) !== targetId && String(t.code) !== targetId);
          if (nextTables.length !== currentTables.length) {
            database.prepare('UPDATE dining_zones SET tables_json = ?, table_count = ? WHERE id = ? AND tenant_id = ?')
              .run(JSON.stringify(nextTables), nextTables.length, z.id, currentTenant.id);
            return sendJson(res, 200, { ok: true, tableId: targetId });
          }
        }
        return sendJson(res, 404, { error: 'Table not found' });
      }

      // 2d-11. PATCH /api/pos/tenant-profile — Update restaurant basic info, receipt header & enabled payMethods/wallets
      if (req.method === 'PATCH' && p === '/api/pos/tenant-profile') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const name = typeof b.name === 'string' && b.name.trim() ? b.name.trim() : currentTenant.name;
        const address = typeof b.address === 'string' ? b.address.trim() : (currentTenant.address || '');
        const city = typeof b.city === 'string' && b.city.trim() ? b.city.trim() : (currentTenant.city || '');
        const phone = typeof b.phone === 'string' && b.phone.trim() ? b.phone.trim() : (currentTenant.phone || '');
        const nif = typeof b.nif === 'string' ? b.nif.trim() : (currentTenant.nif || '');
        const rc = typeof b.rc === 'string' ? b.rc.trim() : (currentTenant.rc || '');
        let nextPayMethodsJson = currentTenant.pay_methods;
        if (Array.isArray(b.payMethods)) {
          const clean = b.payMethods
            .map((x) => String(x || '').trim())
            .filter((x) => x.length > 0);
          if (clean.length > 0) {
            nextPayMethodsJson = JSON.stringify([...new Set(clean)]);
          }
        }
        let nextWalletQrJson = currentTenant.wallet_merchant_qr_json || '{}';
        if (b.walletMerchantQr && typeof b.walletMerchantQr === 'object' && !Array.isArray(b.walletMerchantQr)) {
          nextWalletQrJson = JSON.stringify(b.walletMerchantQr);
        }
        try {
          database.exec("ALTER TABLE tenants ADD COLUMN wallet_merchant_qr_json TEXT NOT NULL DEFAULT '{}'");
        } catch {}
        database.prepare(`
          UPDATE tenants SET name = ?, address = ?, city = ?, phone = ?, nif = ?, rc = ?, pay_methods = ?, wallet_merchant_qr_json = ?
          WHERE id = ?
        `).run(name, address, city, phone, nif, rc, nextPayMethodsJson, nextWalletQrJson, currentTenant.id);
        const updated = database.prepare('SELECT * FROM tenants WHERE id = ?').get(currentTenant.id);
        return sendJson(res, 200, { ok: true, tenant: serializeTenant(updated) });
      }

      // 2e. GET /api/pos/kds[?station=ALL|GRILL|KITCHEN|BAR]
      if (req.method === 'GET' && p === '/api/pos/kds') {
        const station = (url.searchParams.get('station') || 'ALL').trim().toUpperCase();
        if (!VALID_KDS_STATIONS.has(station)) {
          return sendJson(res, 400, { error: 'Invalid station parameter (expected ALL, GRILL, KITCHEN, or BAR)' });
        }

        const rows = database.prepare(`
          SELECT
            o.id AS order_id,
            o.order_code,
            o.table_name,
            o.channel,
            COALESCE(NULLIF(o.service_mode, ''), NULLIF(o.channel, ''), 'dine_in') AS service_mode,
            COALESCE(o.delivery_zone, '') AS delivery_zone,
            o.status AS order_status,
            o.notes AS order_notes,
            COALESCE(NULLIF(o.kds_sent_at, ''), o.created_at) AS sent_at,
            oi.id AS item_id,
            oi.product_id,
            oi.qty,
            oi.unit_price,
            COALESCE(oi.modifiers_json, '[]') AS modifiers_json,
            COALESCE(oi.kitchen_note, '') AS kitchen_note,
            UPPER(COALESCE(NULLIF(oi.kitchen_station, ''), NULLIF(p.kitchen_station, ''), 'KITCHEN')) AS effective_station,
            UPPER(COALESCE(NULLIF(oi.kds_status, ''), 'PENDING')) AS item_kds_status,
            COALESCE(p.sku, '') AS product_sku,
            p.name_fr,
            COALESCE(p.name_ar, '') AS name_ar,
            COALESCE(p.name_en, '') AS name_en
          FROM orders o
          JOIN order_items oi ON oi.order_id = o.id
          JOIN products p ON p.id = oi.product_id
          WHERE o.tenant_id = ?
            AND COALESCE(o.is_training, 0) = 0
            AND UPPER(o.status) IN ('OPEN', 'KDS_PREP', 'PAID')
            AND UPPER(COALESCE(NULLIF(oi.kds_status, ''), 'PENDING')) IN ('PENDING', 'PREPARING')
          ORDER BY sent_at ASC, o.id ASC, oi.id ASC
        `).all(currentTenant.id);

        const nowMs = Date.now();
        const ticketMap = new Map();
        for (const r of rows) {
          if (station !== 'ALL' && r.effective_station !== station) continue;
          let ticket = ticketMap.get(r.order_id);
          if (!ticket) {
            const sentAtIso = toUtcIso(r.sent_at);
            const sentMs = Date.parse(sentAtIso);
            const elapsedMinutes = Number.isNaN(sentMs) ? 0 : Math.max(0, Math.floor((nowMs - sentMs) / 60000));
            const urgency = elapsedMinutes < 10 ? 'GREEN' : (elapsedMinutes <= 20 ? 'ORANGE' : 'RED');
            ticket = {
              orderId: r.order_id,
              orderCode: r.order_code,
              tableName: r.table_name || '',
              serviceMode: r.service_mode,
              deliveryZone: r.delivery_zone || '',
              status: r.order_status,
              notes: r.order_notes || '',
              sentAt: sentAtIso,
              elapsedMinutes,
              urgency,
              items: [],
            };
            ticketMap.set(r.order_id, ticket);
          }
          ticket.items.push({
            id: r.item_id,
            productId: r.product_id,
            sku: r.product_sku,
            nameFr: r.name_fr,
            nameAr: r.name_ar,
            nameEn: r.name_en,
            qty: Number(r.qty),
            station: r.effective_station,
            kdsStatus: r.item_kds_status,
            kitchenNote: r.kitchen_note || '',
            modifiers: parseJson(r.modifiers_json, []),
          });
        }

        return sendJson(res, 200, {
          ok: true,
          tenantId: currentTenant.id,
          station,
          tickets: Array.from(ticketMap.values()),
        });
      }

      // 2f. PATCH /api/pos/kds/:orderId — Mark KDS order/station READY or PREPARING
      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/kds\/([^/]+)$/))) {
        let rawOrderKey;
        try {
          rawOrderKey = decodeURIComponent(m[1]).trim();
        } catch {
          return sendJson(res, 400, { error: 'Invalid order identifier' });
        }
        if (!rawOrderKey) {
          return sendJson(res, 400, { error: 'Invalid order identifier' });
        }

        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const targetStatus = String(b.status || 'READY').trim().toUpperCase();
        if (targetStatus !== 'READY' && targetStatus !== 'PREPARING') {
          return sendJson(res, 400, { error: 'Invalid KDS status (expected READY or PREPARING)' });
        }
        const station = String(b.station || 'ALL').trim().toUpperCase();
        if (!VALID_KDS_STATIONS.has(station)) {
          return sendJson(res, 400, { error: 'Invalid station (expected ALL, GRILL, KITCHEN, or BAR)' });
        }

        const order = /^\d+$/.test(rawOrderKey)
          ? database
              .prepare(`
                SELECT * FROM orders
                WHERE tenant_id = ? AND COALESCE(is_training, 0) = 0 AND (id = ? OR order_code = ?)
                ORDER BY CASE WHEN id = ? THEN 0 ELSE 1 END
                LIMIT 1
              `)
              .get(currentTenant.id, Number(rawOrderKey), rawOrderKey, Number(rawOrderKey))
          : database
              .prepare('SELECT * FROM orders WHERE tenant_id = ? AND COALESCE(is_training, 0) = 0 AND order_code = ? LIMIT 1')
              .get(currentTenant.id, rawOrderKey);

        if (!order) {
          return sendJson(res, 404, { error: 'Order not found' });
        }
        if (String(order.status || '').toUpperCase() === 'VOID') {
          return sendJson(res, 400, { error: 'Cannot update KDS status of voided order' });
        }

        let updatedItems = 0;
        let remaining = 0;
        let nextOrderStatus = order.status;

        database.exec('BEGIN IMMEDIATE');
        try {
          if (station === 'ALL') {
            const info = database.prepare('UPDATE order_items SET kds_status = ? WHERE order_id = ?').run(targetStatus, order.id);
            updatedItems = Number(info.changes || 0);
          } else {
            const info = database.prepare(`
              UPDATE order_items
              SET kds_status = ?
              WHERE order_id = ?
                AND UPPER(COALESCE(
                  NULLIF(kitchen_station, ''),
                  (SELECT NULLIF(p.kitchen_station, '') FROM products p WHERE p.id = order_items.product_id),
                  'KITCHEN'
                )) = ?
            `).run(targetStatus, order.id, station);
            updatedItems = Number(info.changes || 0);
          }

          remaining = database
            .prepare("SELECT COUNT(*) AS cnt FROM order_items WHERE order_id = ? AND UPPER(COALESCE(NULLIF(kds_status, ''), 'PENDING')) != 'READY'")
            .get(order.id).cnt;

          if (remaining === 0 && ['OPEN', 'KDS_PREP'].includes(String(order.status || '').toUpperCase())) {
            database.prepare("UPDATE orders SET status = 'READY' WHERE id = ? AND tenant_id = ?").run(order.id, currentTenant.id);
            nextOrderStatus = 'READY';
          }
          database.exec('COMMIT');
        } catch (err) {
          database.exec('ROLLBACK');
          throw err;
        }

        return sendJson(res, 200, {
          ok: true,
          orderId: order.id,
          orderCode: order.order_code,
          station,
          status: targetStatus,
          orderStatus: nextOrderStatus,
          updatedItems,
          remainingPendingItems: remaining,
        });
      }

      // 2g. GET /api/pos/kpis — Owner Live Daily KPIs (strictly excluding is_training = 1)
      if (req.method === 'GET' && p === '/api/pos/kpis') {
        const rawDate = url.searchParams.get('date');
        const targetDate = rawDate ? rawDate.trim() : new Date().toISOString().slice(0, 10);
        if (!/^\d{4}-\d{2}-\d{2}$/.test(targetDate)) {
          return sendJson(res, 400, { error: 'Invalid date format (expected YYYY-MM-DD)' });
        }

        const paidOrders = database.prepare(`
          SELECT id, total_mru, pay_method, payments_json, service_mode, channel
          FROM orders
          WHERE tenant_id = ?
            AND COALESCE(is_training, 0) = 0
            AND UPPER(status) = 'PAID'
            AND substr(created_at, 1, 10) = ?
          ORDER BY id ASC
        `).all(currentTenant.id, targetDate);

        const todayTicketsCount = paidOrders.length;
        const todayRevenueMru = paidOrders.reduce((s, o) => s + Number(o.total_mru || 0), 0);
        const averageBasketMru = todayTicketsCount > 0 ? Math.round(todayRevenueMru / todayTicketsCount) : 0;

        const paymentBreakdown = {
          cash: 0,
          bankily: 0,
          masrivi: 0,
          sedad: 0,
          bimbank: 0,
          click: 0,
          karni: 0,
        };

        for (const o of paidOrders) {
          const entries = parseJson(o.payments_json, []);
          if (entries.length > 0) {
            const orderPay = {};
            let totalTendered = 0;
            for (const e of entries) {
              const key = normalizePayKey(e?.method);
              const amt = Number(e?.amount_mru ?? e?.amountMru ?? e?.amount ?? 0);
              if (key && Number.isFinite(amt) && amt > 0) {
                orderPay[key] = (orderPay[key] || 0) + amt;
                totalTendered += amt;
              }
            }
            const netOrderTotal = Number(o.total_mru || 0);
            if (totalTendered > netOrderTotal && (orderPay.cash || 0) > 0) {
              orderPay.cash -= Math.min(orderPay.cash, totalTendered - netOrderTotal);
            }
            for (const [k, v] of Object.entries(orderPay)) {
              paymentBreakdown[k] += v;
            }
          } else {
            const key = normalizePayKey(o.pay_method);
            if (key) {
              paymentBreakdown[key] += Number(o.total_mru || 0);
            }
          }
        }

        const orderItems = database.prepare(`
          SELECT oi.product_id, oi.qty, oi.modifiers_json,
                 COALESCE(NULLIF(o.service_mode, ''), NULLIF(o.channel, ''), 'dine_in') AS service_mode,
                 p.price_cost
          FROM order_items oi
          JOIN orders o ON o.id = oi.order_id
          JOIN products p ON p.id = oi.product_id
          WHERE o.tenant_id = ?
            AND COALESCE(o.is_training, 0) = 0
            AND UPPER(o.status) = 'PAID'
            AND substr(o.created_at, 1, 10) = ?
        `).all(currentTenant.id, targetDate);

        const bomAll = database.prepare(`
          SELECT rb.product_id, rb.qty_per_unit, rb.condition_channel, rb.modifier_key,
                 i.sku AS ing_sku, i.name_fr AS ing_name, i.pmp_cost_mru
          FROM recipes_bom rb
          JOIN ingredients i ON i.id = rb.ingredient_id
          WHERE rb.tenant_id = ?
        `).all(currentTenant.id);
        const bomByProduct = new Map();
        for (const rb of bomAll) {
          if (!bomByProduct.has(rb.product_id)) bomByProduct.set(rb.product_id, []);
          bomByProduct.get(rb.product_id).push(rb);
        }

        let foodCostMru = 0;
        for (const oi of orderItems) {
          const bomRows = bomByProduct.get(oi.product_id) || [];
          const qty = Number(oi.qty || 0);
          if (bomRows.length > 0) {
            const selectedModKeys = extractModifierKeys(oi.modifiers_json);
            const { channel: chUpper } = normalizeServiceMode(oi.service_mode);
            const isTakeawayOrDelivery = chUpper === 'TAKEAWAY' || chUpper === 'DELIVERY';
            let unitBomCost = 0;
            for (const rb of bomRows) {
              const condCh = String(rb.condition_channel || 'ALL').trim().toUpperCase();
              const chOk = condCh === 'ALL' || condCh === '' || condCh === chUpper || (condCh === 'TAKEAWAY_DELIVERY' && isTakeawayOrDelivery);
              if (!chOk) continue;
              const mk = String(rb.modifier_key || '').trim().toLowerCase();
              if (mk !== '') {
                if (!selectedModKeys.has(mk)) continue;
              } else {
                const exclSku = `-${String(rb.ing_sku || '').trim().toLowerCase()}`;
                const exclName = `-${String(rb.ing_name || '').trim().toLowerCase()}`;
                if ((rb.ing_sku && selectedModKeys.has(exclSku)) || (rb.ing_name && selectedModKeys.has(exclName))) continue;
              }
              unitBomCost += Number(rb.qty_per_unit || 0) * Number(rb.pmp_cost_mru || 0);
            }
            foodCostMru += unitBomCost * qty;
          } else {
            foodCostMru += Number(oi.price_cost || 0) * qty;
          }
        }

        const { waste_mru: wasteMru } = database.prepare(`
          SELECT COALESCE(SUM(cost_value_mru), 0) AS waste_mru
          FROM returns_remakes_comps
          WHERE tenant_id = ? AND UPPER(type) = 'REMAKE' AND substr(created_at, 1, 10) = ?
        `).get(currentTenant.id, targetDate);

        foodCostMru = Number((foodCostMru + Number(wasteMru || 0)).toFixed(2));
        const grossMarginPercent = todayRevenueMru > 0
          ? Number((((todayRevenueMru - foodCostMru) / todayRevenueMru) * 100).toFixed(2))
          : 0;

        const lowStockAlerts = database.prepare(`
          SELECT id, sku, name_fr, name_ar, name_en, unit, pmp_cost_mru, current_stock, min_stock
          FROM ingredients
          WHERE tenant_id = ? AND current_stock <= min_stock
          ORDER BY (current_stock - min_stock) ASC, id ASC
        `).all(currentTenant.id).map((ing) => ({
          id: ing.id,
          sku: ing.sku || '',
          nameFr: ing.name_fr,
          nameAr: ing.name_ar || '',
          nameEn: ing.name_en || '',
          unit: ing.unit || 'kg',
          currentStock: Number(ing.current_stock ?? 0),
          minStock: Number(ing.min_stock ?? 0),
          pmpCostMru: Number(ing.pmp_cost_mru ?? 0),
        }));

        return sendJson(res, 200, {
          ok: true,
          date: targetDate,
          todayRevenueMru,
          todayTicketsCount,
          averageBasketMru,
          paymentBreakdown,
          foodCostMru,
          grossMarginPercent,
          lowStockAlerts,
        });
      }

      // 2h. POST /api/pos/sync — Transactional Offline-First SyncQueue Endpoint
      if (req.method === 'POST' && p === '/api/pos/sync') {
        const parsed = await readJsonBody(req, standardLimit);
        const items = parsed && Array.isArray(parsed.items) ? parsed.items : null;
        if (!items) {
          return sendJson(res, 400, { error: 'items array is required' });
        }

        const tenantId = currentTenant.id;
        const insertAudit = database.prepare(`
          INSERT INTO audit_logs (
            tenant_id, actor, action, title, subtitle, entity_type, entity_id, after_json, time_label, is_training, created_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `);
        const nowIso = new Date().toISOString();

        database.exec('BEGIN IMMEDIATE');
        try {
          for (const item of items) {
            handlePosSyncItem(database, tenantId, item, nowIso, insertAudit);
          }
          database.exec('COMMIT');
        } catch (err) {
          try {
            database.exec('ROLLBACK');
          } catch {
            // ignore rollback error
          }
          throw err;
        }

        return sendJson(res, 200, {
          ok: true,
          tenantId,
          synced: items.length,
          syncedAt: nowIso,
        });
      }

      // Helper: strict sequential numbering (FAC-1001, FAC-1002, BL-1001, DEV-1001, AVO-1001, ACH-1001, RET-1001)
      // Ignores legacy 5- or 6-digit random timestamp suffixes (e.g. FAC-25508, FAC-587285) so the sequence stays clean & contiguous.
      const nextSequentialDocNumber = (tableName, prefix, startAt = 1001) => {
        let maxNum = startAt - 1;
        try {
          const rows = database
            .prepare(`SELECT doc_number FROM ${tableName} WHERE tenant_id = ? AND doc_number LIKE ?`)
            .all(currentTenant.id, `${prefix}-%`);
          const ignoreThreshold = rows.length < 50 ? 10000 : 100000;
          const re = new RegExp(`^${prefix}-(\\d+)$`, 'i');
          for (const r of rows) {
            const m = re.exec(String((r && r.doc_number) || '').trim());
            if (m) {
              const n = parseInt(m[1], 10);
              if (!Number.isNaN(n) && n < ignoreThreshold && n > maxNum) {
                maxNum = n;
              }
            }
          }
        } catch (_) {}
        return `${prefix}-${maxNum + 1}`;
      };

      // 2h-bis. Resto Back-Office ERP Routes (/api/pos/backoffice/*) — Tenant-scoped
      if (req.method === 'GET' && p === '/api/pos/backoffice/summary') {
        const tenantId = currentTenant.id;
        const suppliers = database
          .prepare('SELECT * FROM resto_suppliers WHERE tenant_id = ? AND active = 1 ORDER BY id DESC')
          .all(tenantId);
        const purchases = database
          .prepare('SELECT * FROM resto_purchases WHERE tenant_id = ? ORDER BY id DESC LIMIT 200')
          .all(tenantId)
          .map((r) => ({ ...r, items: parseJson(r.items_json, []) }));
        const expenses = database
          .prepare('SELECT * FROM resto_expenses WHERE tenant_id = ? ORDER BY id DESC LIMIT 200')
          .all(tenantId);
        const invoices = database
          .prepare('SELECT * FROM resto_b2b_invoices WHERE tenant_id = ? ORDER BY id DESC LIMIT 200')
          .all(tenantId)
          .map((r) => ({ ...r, items: parseJson(r.items_json, []) }));
        const orders = loadHistoricalOrdersForTenant(database, tenantId, 2000);
        const remakes = loadHistoricalRemakesForTenant(database, tenantId, 500);
        const karniCustomers = database
          .prepare("SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND status != 'archived' ORDER BY id DESC")
          .all(tenantId);
        let purgeEvents = [];
        try {
          const tRow = database
            .prepare('SELECT erp_financial_state_json FROM tenants WHERE id = ? LIMIT 1')
            .get(tenantId);
          const erp = JSON.parse((tRow && tRow.erp_financial_state_json) || '{}') || {};
          if (Array.isArray(erp.purgeEvents)) purgeEvents = erp.purgeEvents;
        } catch (_) {}
        return sendJson(res, 200, {
          ok: true,
          suppliers,
          purchases,
          expenses,
          invoices,
          karniCustomers,
          orders,
          remakes,
          purgeEvents,
        });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/karni-customers') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const name = String(b.name || b.customer_name || '').trim();
        if (!name) return sendJson(res, 400, { error: 'Nom du client requis' });
        const phone = String(b.phone || b.phone_whatsapp || '').trim();
        const accountRef = String(b.accountRef || b.account_ref || '').trim();
        const cardCode = String(b.cardCode || b.card_code || '').trim();
        const accountType = String(b.accountType || b.account_type || 'POSTPAID').toUpperCase() === 'PREPAID' ? 'PREPAID' : 'POSTPAID';
        const prepaidBalanceMru = Number(b.prepaidBalanceMru ?? b.prepaid_balance_mru ?? 0) || 0;
        const paymentTermDays = Math.max(0, Math.round(Number(b.paymentTermDays ?? b.payment_term_days ?? 30) || 30));
        const creditLimitMru = Math.max(0, Math.round(Number(b.creditLimitMru ?? b.credit_limit_mru ?? 50000) || 0));
        const balanceDueMru = Math.max(0, Math.round(Number(b.balanceDueMru ?? b.current_debt_mru ?? 0) || 0));
        const tenantId = currentTenant.id;

        let existing = null;
        const numericId = Number(b.cloudId || b.id);
        if (Number.isInteger(numericId) && numericId > 0) {
          existing = database
            .prepare('SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND id = ? LIMIT 1')
            .get(tenantId, numericId);
        }
        if (!existing && accountRef) {
          existing = database
            .prepare("SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND account_ref = ? AND status != 'archived' LIMIT 1")
            .get(tenantId, accountRef);
        }
        if (!existing) {
          existing = database
            .prepare("SELECT * FROM customer_credits_karni WHERE tenant_id = ? AND LOWER(customer_name) = LOWER(?) AND phone_whatsapp = ? AND status != 'archived' LIMIT 1")
            .get(tenantId, name, phone);
        }

        let row;
        if (existing) {
          database.prepare(`
            UPDATE customer_credits_karni
            SET customer_name = ?, phone_whatsapp = ?, account_ref = ?, card_code = ?,
                account_type = ?, prepaid_balance_mru = ?, payment_term_days = ?,
                credit_limit_mru = ?, current_debt_mru = ?, updated_at = CURRENT_TIMESTAMP
            WHERE id = ? AND tenant_id = ?
          `).run(
            name, phone, accountRef || existing.account_ref || '', cardCode,
            accountType, prepaidBalanceMru, paymentTermDays,
            creditLimitMru, balanceDueMru, existing.id, tenantId,
          );
          row = database.prepare('SELECT * FROM customer_credits_karni WHERE id = ?').get(existing.id);
        } else {
          const ins = database.prepare(`
            INSERT INTO customer_credits_karni (
              tenant_id, customer_name, phone_whatsapp, account_ref, card_code,
              account_type, prepaid_balance_mru, payment_term_days,
              credit_limit_mru, current_debt_mru, status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active')
          `).run(
            tenantId, name, phone, accountRef, cardCode,
            accountType, prepaidBalanceMru, paymentTermDays,
            creditLimitMru, balanceDueMru,
          );
          row = database.prepare('SELECT * FROM customer_credits_karni WHERE id = ?').get(ins.lastInsertRowid);
        }
        return sendJson(res, 200, { ok: true, customer: row });
      }

      if (req.method === 'GET' && p === '/api/pos/backoffice/erp-state') {
        const tenantRow = database
          .prepare('SELECT erp_financial_state_json FROM tenants WHERE id = ? LIMIT 1')
          .get(currentTenant.id);
        let parsed = {};
        try {
          parsed = JSON.parse((tenantRow && tenantRow.erp_financial_state_json) || '{}') || {};
        } catch (_) {
          parsed = {};
        }
        return sendJson(res, 200, {
          ok: true,
          thirdPartySettlements: Array.isArray(parsed.thirdPartySettlements) ? parsed.thirdPartySettlements : [],
          treasuryMovements: Array.isArray(parsed.treasuryMovements) ? parsed.treasuryMovements : [],
          payrollEmployees: Array.isArray(parsed.payrollEmployees) ? parsed.payrollEmployees : [],
          payrollTransactions: Array.isArray(parsed.payrollTransactions) ? parsed.payrollTransactions : [],
          deliveryDrivers: Array.isArray(parsed.deliveryDrivers) ? parsed.deliveryDrivers : [],
          capitalSocialMru: Number(parsed.capitalSocialMru || 0),
          capitalSocialUpdatedAt: parsed.capitalSocialUpdatedAt || null,
          fixedAssets: Array.isArray(parsed.fixedAssets) ? parsed.fixedAssets : [],
          customAssetCategories: Array.isArray(parsed.customAssetCategories) ? parsed.customAssetCategories : [],
          waiterOrdersRequireCashierApproval: parsed.waiterOrdersRequireCashierApproval === true,
          waiterApprovalUpdatedAt: parsed.waiterApprovalUpdatedAt || null,
          lastZClosedAt: parsed.lastZClosedAt || null,
          closedOrderIdsInZ: Array.isArray(parsed.closedOrderIdsInZ) ? parsed.closedOrderIdsInZ : [],
          closingsZ: Array.isArray(parsed.closingsZ) ? parsed.closingsZ : [],
          purgeEvents: Array.isArray(parsed.purgeEvents) ? parsed.purgeEvents : [],
          updatedAt: parsed.updatedAt || null,
        });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/erp-state') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const tenantRow = database
          .prepare('SELECT erp_financial_state_json FROM tenants WHERE id = ? LIMIT 1')
          .get(currentTenant.id);
        let cur = {};
        try {
          cur = JSON.parse((tenantRow && tenantRow.erp_financial_state_json) || '{}') || {};
        } catch (_) {
          cur = {};
        }

        // Safe merge-by-ID helper: NEVER wipes existing Cloud records when another device pushes []
        const mergeById = (existingArr, incomingArr, { preferResolved = false, maxItems = 500, sortByDate = true } = {}) => {
          const map = new Map();
          for (const item of Array.isArray(existingArr) ? existingArr : []) {
            if (item && item.id != null && String(item.id).trim()) {
              map.set(String(item.id), item);
            }
          }
          for (const item of Array.isArray(incomingArr) ? incomingArr : []) {
            if (!item || item.id == null || !String(item.id).trim()) continue;
            const id = String(item.id);
            const prev = map.get(id);
            if (!prev) {
              map.set(id, item);
            } else if (preferResolved) {
              if (prev.status === 'RESOLVED' && item.status !== 'RESOLVED') {
                continue;
              }
              map.set(id, { ...prev, ...item });
            } else {
              map.set(id, { ...prev, ...item });
            }
          }
          const out = Array.from(map.values());
          if (sortByDate) {
            out.sort((a, c) => (Date.parse(c.createdAt || '') || 0) - (Date.parse(a.createdAt || '') || 0));
          }
          return maxItems > 0 ? out.slice(0, maxItems) : out;
        };

        const deletedEmpIds = new Set(
          Array.isArray(b.deletedPayrollEmployeeIds)
            ? b.deletedPayrollEmployeeIds.map((x) => String(x))
            : [],
        );
        const mergedEmployees = mergeById(cur.payrollEmployees, b.payrollEmployees, {
          maxItems: 500,
          sortByDate: false,
        }).filter((e) => !deletedEmpIds.has(String(e.id)));

        const deletedDriverIds = new Set(
          Array.isArray(b.deletedDeliveryDriverIds)
            ? b.deletedDeliveryDriverIds.map((x) => String(x))
            : [],
        );
        const mergedDrivers = mergeById(cur.deliveryDrivers, b.deliveryDrivers, {
          maxItems: 200,
          sortByDate: false,
        }).filter((d) => !deletedDriverIds.has(String(d.id)));

        const deletedAssetIds = new Set(
          Array.isArray(b.deletedFixedAssetIds)
            ? b.deletedFixedAssetIds.map((x) => String(x))
            : [],
        );
        const mergedFixedAssets = mergeById(cur.fixedAssets, b.fixedAssets, {
          maxItems: 500,
          sortByDate: false,
        }).filter((a) => !deletedAssetIds.has(String(a.id)));

        // Safe timestamped merge for Capital Social (never overwritten by an older 0 from another device)
        const curCap = Number(cur.capitalSocialMru || 0);
        const curCapTs = Date.parse(cur.capitalSocialUpdatedAt || '') || 0;
        const incCapHasValue = b.capitalSocialMru != null;
        const incCap = incCapHasValue ? Math.max(0, Number(b.capitalSocialMru || 0)) : curCap;
        const incCapTs = Date.parse(b.capitalSocialUpdatedAt || '') || 0;
        let nextCapitalSocialMru = curCap;
        let nextCapitalSocialUpdatedAt = cur.capitalSocialUpdatedAt || null;
        if (incCapHasValue) {
          if (incCapTs > curCapTs || (curCapTs === 0 && incCap > 0 && curCap === 0)) {
            nextCapitalSocialMru = incCap;
            nextCapitalSocialUpdatedAt = b.capitalSocialUpdatedAt || new Date().toISOString();
          }
        }

        // Union of custom asset categories
        const mergedAssetCats = Array.from(
          new Set([
            ...(Array.isArray(cur.customAssetCategories) ? cur.customAssetCategories : []),
            ...(Array.isArray(b.customAssetCategories) ? b.customAssetCategories : []),
          ].map((x) => String(x || '').trim()).filter(Boolean)),
        );

        // Safe timestamped merge for waiterOrdersRequireCashierApproval
        const curWaiterApproval = cur.waiterOrdersRequireCashierApproval === true;
        const curWaiterTs = Date.parse(cur.waiterApprovalUpdatedAt || '') || 0;
        const incWaiterTs = Date.parse(b.waiterApprovalUpdatedAt || '') || 0;
        let nextWaiterApproval = curWaiterApproval;
        let nextWaiterApprovalUpdatedAt = cur.waiterApprovalUpdatedAt || null;
        if (typeof b.waiterOrdersRequireCashierApproval === 'boolean' && incWaiterTs >= curWaiterTs && incWaiterTs > 0) {
          nextWaiterApproval = b.waiterOrdersRequireCashierApproval;
          nextWaiterApprovalUpdatedAt = b.waiterApprovalUpdatedAt;
        }

        // Purge Epoch Guard: ignore stale arrays from terminals that haven't applied server purges yet
        const curPurgeEvents = Array.isArray(cur.purgeEvents) ? cur.purgeEvents : [];
        const senderApplied = new Set(
          Array.isArray(b.appliedPurgeIds) ? b.appliedPurgeIds.map((x) => String(x)) : [],
        );
        const unacked = curPurgeEvents.filter((ev) => ev && ev.id && !senderApplied.has(String(ev.id)));
        const blockTreasury = unacked.some((ev) => ev.options && ev.options.purgeTreasury);
        const blockPayroll = unacked.some((ev) => ev.options && (ev.options.purgePayroll || ev.options.purgeEmployees));
        const blockEmployees = unacked.some((ev) => ev.options && ev.options.purgeEmployees);
        const blockAccounting = unacked.some((ev) => ev.options && ev.options.purgeAccounting);

        // Safe merge for multi-terminal X/Z synchronization (lastZClosedAt, closedOrderIdsInZ, closingsZ)
        const curLastZTs = Date.parse(cur.lastZClosedAt || '') || 0;
        const incLastZTs = Date.parse(b.lastZClosedAt || '') || 0;
        const nextLastZClosedAt = blockTreasury
          ? (cur.lastZClosedAt || null)
          : (incLastZTs > curLastZTs ? b.lastZClosedAt : (cur.lastZClosedAt || b.lastZClosedAt || null));
        const nextClosedOrderIdsInZ = blockTreasury
          ? (Array.isArray(cur.closedOrderIdsInZ) ? cur.closedOrderIdsInZ : [])
          : Array.from(
              new Set([
                ...(Array.isArray(cur.closedOrderIdsInZ) ? cur.closedOrderIdsInZ : []),
                ...(Array.isArray(b.closedOrderIdsInZ) ? b.closedOrderIdsInZ : []),
              ].map((x) => String(x || '').trim()).filter(Boolean)),
            ).slice(-800);
        const nextClosingsZ = blockTreasury
          ? (Array.isArray(cur.closingsZ) ? cur.closingsZ : [])
          : mergeById(cur.closingsZ, b.closingsZ, {
              maxItems: 80,
              sortByDate: false,
            }).sort((a, c) => (Date.parse((c && (c.closed_at || c.closedAt)) || '') || 0) - (Date.parse((a && (a.closed_at || a.closedAt)) || '') || 0));

        const nextState = {
          thirdPartySettlements: blockTreasury
            ? (Array.isArray(cur.thirdPartySettlements) ? cur.thirdPartySettlements : [])
            : mergeById(cur.thirdPartySettlements, b.thirdPartySettlements, {
                maxItems: 500,
                sortByDate: true,
              }),
          treasuryMovements: blockTreasury
            ? (Array.isArray(cur.treasuryMovements) ? cur.treasuryMovements : [])
            : mergeById(cur.treasuryMovements, b.treasuryMovements, {
                preferResolved: true,
                maxItems: 500,
                sortByDate: true,
              }),
          payrollEmployees: blockEmployees
            ? (Array.isArray(cur.payrollEmployees) ? cur.payrollEmployees : [])
            : mergedEmployees,
          payrollTransactions: blockPayroll
            ? (Array.isArray(cur.payrollTransactions) ? cur.payrollTransactions : [])
            : mergeById(cur.payrollTransactions, b.payrollTransactions, {
                maxItems: 600,
                sortByDate: true,
              }),
          deliveryDrivers: mergedDrivers,
          capitalSocialMru: blockAccounting ? Number(cur.capitalSocialMru || 0) : nextCapitalSocialMru,
          capitalSocialUpdatedAt: blockAccounting
            ? (cur.capitalSocialUpdatedAt || null)
            : nextCapitalSocialUpdatedAt,
          fixedAssets: blockAccounting
            ? (Array.isArray(cur.fixedAssets) ? cur.fixedAssets : [])
            : mergedFixedAssets,
          customAssetCategories: blockAccounting
            ? (Array.isArray(cur.customAssetCategories) ? cur.customAssetCategories : [])
            : mergedAssetCats,
          waiterOrdersRequireCashierApproval: nextWaiterApproval,
          waiterApprovalUpdatedAt: nextWaiterApprovalUpdatedAt,
          lastZClosedAt: nextLastZClosedAt,
          closedOrderIdsInZ: nextClosedOrderIdsInZ,
          closingsZ: nextClosingsZ,
          purgeEvents: curPurgeEvents,
          updatedAt: new Date().toISOString(),
        };
        database
          .prepare('UPDATE tenants SET erp_financial_state_json = ? WHERE id = ?')
          .run(JSON.stringify(nextState), currentTenant.id);
        return sendJson(res, 200, {
          ok: true,
          ...nextState,
        });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/purge') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const tenantId = currentTenant.id;
        ensureQrMenuSchema(database);

        const purgeSales = b.purgeSales === true;
        const zeroStock = b.zeroStock === true;
        const purgePurchasesExpenses = b.purgePurchasesExpenses === true;
        const purgeTreasury = b.purgeTreasury === true;
        const purgePayroll = b.purgePayroll === true;
        const purgeEmployees = b.purgeEmployees === true;
        const purgeAccounting = b.purgeAccounting === true;
        const purgeParkingKids = b.purgeParkingKids === true;
        const purgeClients = b.purgeClients === true;
        const purgeSuppliers = b.purgeSuppliers === true;
        const purgeCatalog = b.purgeCatalog === true;
        const purgeAtMs = Number(b.atMs) > 0 ? Number(b.atMs) : Date.now();
        const purgeId = String(b.purgeId || `PURGE-${purgeAtMs}-${Math.random().toString(36).slice(2, 6)}`).trim();
        const purgeEvent = {
          id: purgeId,
          atMs: purgeAtMs,
          atIso: new Date(purgeAtMs).toISOString(),
          byDeviceId: String(b.byDeviceId || '').trim(),
          byTerminal: String(b.byTerminal || 'POS').trim(),
          options: {
            purgeSales,
            zeroStock,
            purgePurchasesExpenses,
            purgeTreasury,
            purgePayroll,
            purgeEmployees,
            purgeAccounting,
            purgeParkingKids,
            purgeClients,
            purgeSuppliers,
            purgeCatalog,
          },
        };

        let nextPurgeEvents = [];
        database.exec('BEGIN IMMEDIATE');
        try {
          // Check idempotency if an offline purge is replayed later
          const tRowPre = database
            .prepare('SELECT erp_financial_state_json FROM tenants WHERE id = ?')
            .get(tenantId);
          let erp = {};
          try {
            erp = JSON.parse((tRowPre && tRowPre.erp_financial_state_json) || '{}') || {};
          } catch (_) {
            erp = {};
          }
          const existingPurges = Array.isArray(erp.purgeEvents) ? erp.purgeEvents : [];
          if (existingPurges.some((ev) => ev && String(ev.id) === purgeId)) {
            database.exec('COMMIT');
            return sendJson(res, 200, { ok: true, alreadyApplied: true, purgeEvents: existingPurges });
          }

          if (purgeSales) {
            database.prepare('DELETE FROM order_items WHERE order_id IN (SELECT id FROM orders WHERE tenant_id = ?)').run(tenantId);
            database.prepare('DELETE FROM qr_payment_receipts WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM qr_order_driver WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM qr_alerts WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM returns_remakes_comps WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM orders WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM cash_closings_z WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM audit_logs WHERE tenant_id = ?').run(tenantId);
          }
          if (zeroStock) {
            database.prepare('UPDATE ingredients SET current_stock = 0, updated_at = CURRENT_TIMESTAMP WHERE tenant_id = ?').run(tenantId);
            database.prepare('UPDATE products SET is_out_of_stock = 0, updated_at = CURRENT_TIMESTAMP WHERE tenant_id = ?').run(tenantId);
          }
          if (purgePurchasesExpenses) {
            database.prepare('DELETE FROM resto_purchases WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM resto_expenses WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM resto_b2b_invoices WHERE tenant_id = ?').run(tenantId);
            if (!purgeSuppliers) {
              database.prepare('UPDATE resto_suppliers SET balance_due_mru = 0 WHERE tenant_id = ?').run(tenantId);
            }
          }
          if (purgeClients) {
            database.prepare('DELETE FROM karni_transactions WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM customer_credits_karni WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM reservations_vip WHERE tenant_id = ?').run(tenantId);
          } else if (purgeSales || purgeTreasury) {
            database.prepare('DELETE FROM karni_transactions WHERE tenant_id = ?').run(tenantId);
            database.prepare('UPDATE customer_credits_karni SET current_debt_mru = 0, prepaid_balance_mru = 0 WHERE tenant_id = ?').run(tenantId);
          }
          if (purgeSuppliers) {
            database.prepare('DELETE FROM resto_suppliers WHERE tenant_id = ?').run(tenantId);
          }
          if (purgeCatalog) {
            database.prepare('DELETE FROM recipes_bom WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM order_items WHERE order_id IN (SELECT id FROM orders WHERE tenant_id = ?)').run(tenantId);
            database.prepare('DELETE FROM products WHERE tenant_id = ?').run(tenantId);
            database.prepare('DELETE FROM categories WHERE tenant_id = ?').run(tenantId);
          }
          if (purgeTreasury) {
            erp.treasuryMovements = [];
            erp.thirdPartySettlements = [];
          }
          if (purgeEmployees) {
            erp.payrollEmployees = [];
            erp.payrollTransactions = [];
          } else if (purgePayroll) {
            erp.payrollTransactions = [];
            if (Array.isArray(erp.payrollEmployees)) {
              erp.payrollEmployees = erp.payrollEmployees.map((emp) => ({
                ...emp,
                monthlyBonusMru: 0,
                monthlyDeductionMru: 0,
                currentMonthAdvancesMru: 0,
                activeLoanBalanceMru: 0,
                monthlyLoanInstallmentMru: 0,
                parallelLoans: [],
                lastPaidMonth: '',
              }));
            }
          }
          if (purgeAccounting) {
            erp.capitalSocialMru = 0;
            erp.capitalSocialUpdatedAt = new Date().toISOString();
            erp.fixedAssets = [];
            erp.customAssetCategories = [];
          }
          nextPurgeEvents = [purgeEvent, ...existingPurges.filter((ev) => ev && String(ev.id) !== purgeId)].slice(0, 30);
          erp.purgeEvents = nextPurgeEvents;
          erp.updatedAt = new Date().toISOString();
          database
            .prepare('UPDATE tenants SET erp_financial_state_json = ? WHERE id = ?')
            .run(JSON.stringify(erp), tenantId);

          if (purgeSales || zeroStock || purgePurchasesExpenses || purgeCatalog) {
            ensureMarketMdmStateTable(database);
            const mRow = database
              .prepare('SELECT payload_json, rev FROM market_mdm_state WHERE tenant_id = ? LIMIT 1')
              .get(tenantId);
            if (mRow && mRow.payload_json) {
              let mPayload = null;
              try {
                mPayload = JSON.parse(mRow.payload_json);
              } catch (_) {
                mPayload = null;
              }
              if (mPayload && typeof mPayload === 'object') {
                if (purgeSales) {
                  mPayload.saleRecords = [];
                  mPayload.kioskTickets = [];
                  mPayload.parkedTickets = [];
                  mPayload.draftOrders = [];
                  mPayload.voidLogs = [];
                }
                if (zeroStock) {
                  mPayload.lots = [];
                  mPayload.movements = [];
                  mPayload.inventorySessions = [];
                  if (Array.isArray(mPayload.articles)) {
                    mPayload.articles = mPayload.articles.map((a) => ({
                      ...a,
                      currentStockBaseUnit: 0,
                    }));
                  }
                }
                if (purgePurchasesExpenses) {
                  mPayload.receipts = [];
                  mPayload.inventorySessions = [];
                  if (Array.isArray(mPayload.movements)) {
                    mPayload.movements = mPayload.movements.filter(
                      (mv) =>
                        mv &&
                        mv.type !== 'RECEPTION' &&
                        mv.type !== 'RECEIPT' &&
                        mv.type !== 'INVENTORY' &&
                        mv.type !== 'RETURN_SUPPLIER',
                    );
                  }
                }
                if (purgeCatalog) {
                  mPayload.articles = [];
                  mPayload.taxonomy = [];
                  mPayload.brands = [];
                  mPayload.promotions = [];
                  mPayload.lots = [];
                  mPayload.movements = [];
                  mPayload.receipts = [];
                  mPayload.inventorySessions = [];
                }
                const nowIso = new Date().toISOString();
                mPayload.purgeEvents = nextPurgeEvents;
                mPayload.updatedAt = nowIso;
                mPayload.updatedAtMs = purgeAtMs;
                const nextRev = Number(mRow.rev || 0) + 1;
                database
                  .prepare(
                    'UPDATE market_mdm_state SET payload_json = ?, rev = ?, updated_by = ?, updated_at = ? WHERE tenant_id = ?',
                  )
                  .run(JSON.stringify(mPayload), nextRev, 'PURGE', nowIso, tenantId);
              }
            }
          }
          database.exec('COMMIT');
        } catch (err) {
          try { database.exec('ROLLBACK'); } catch {}
          throw err;
        }
        return sendJson(res, 200, { ok: true, purgeEvent, purgeEvents: nextPurgeEvents });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/suppliers') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const name = String(b.name || '').trim();
        if (!name) return sendJson(res, 400, { error: 'Nom du fournisseur requis' });
        const ins = database.prepare(`
          INSERT INTO resto_suppliers (tenant_id, name, phone, category, nif, address, balance_due_mru, notes, active)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1)
        `).run(
          currentTenant.id,
          name,
          String(b.phone || '').trim(),
          String(b.category || 'Alimentaire').trim(),
          String(b.nif || '').trim(),
          String(b.address || '').trim(),
          Number(b.balanceDueMru || 0),
          String(b.notes || '').trim(),
        );
        const created = database.prepare('SELECT * FROM resto_suppliers WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, supplier: created });
      }

      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/backoffice\/suppliers\/(\d+)$/))) {
        const sid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_suppliers WHERE id = ? AND tenant_id = ? AND active = 1').get(sid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Fournisseur introuvable' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        database.prepare(`
          UPDATE resto_suppliers SET name = ?, phone = ?, category = ?, nif = ?, address = ?, notes = ?
          WHERE id = ? AND tenant_id = ?
        `).run(
          String(b.name ?? cur.name).trim(),
          String(b.phone ?? cur.phone).trim(),
          String(b.category ?? cur.category).trim(),
          String(b.nif ?? cur.nif).trim(),
          String(b.address ?? cur.address).trim(),
          String(b.notes ?? cur.notes).trim(),
          sid,
          currentTenant.id,
        );
        const updated = database.prepare('SELECT * FROM resto_suppliers WHERE id = ?').get(sid);
        return sendJson(res, 200, { ok: true, supplier: updated });
      }

      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/backoffice\/suppliers\/(\d+)$/))) {
        const sid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_suppliers WHERE id = ? AND tenant_id = ? AND active = 1').get(sid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Fournisseur introuvable ou déjà supprimé.' });
        const invCnt = database
          .prepare('SELECT COUNT(*) AS c FROM resto_purchases WHERE tenant_id = ? AND supplier_id = ?')
          .get(currentTenant.id, sid)?.c || 0;
        const bal = Number(cur.balance_due_mru || 0);
        if (invCnt > 0 || Math.abs(bal) > 0.01) {
          return sendJson(res, 409, {
            error: `Impossible de supprimer « ${cur.name} » : fournisseur déjà mouvementé (${invCnt} facture(s), solde ${Math.round(bal)} MRU). Intégrité comptable protégée.`,
          });
        }
        database.prepare('UPDATE resto_suppliers SET active = 0 WHERE id = ? AND tenant_id = ?').run(sid, currentTenant.id);
        return sendJson(res, 200, { ok: true, id: sid });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/purchases') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const supplierId = b.supplierId ? Number(b.supplierId) : null;
        let supplierName = String(b.supplierName || '').trim();
        if (supplierId) {
          const sup = database.prepare('SELECT id, name FROM resto_suppliers WHERE id = ? AND tenant_id = ?').get(supplierId, currentTenant.id);
          if (sup) supplierName = sup.name;
        }
        if (!supplierName) return sendJson(res, 400, { error: 'Fournisseur requis' });
        const rawItems = Array.isArray(b.items) ? b.items : [];
        const freightMru = Math.max(0, Number(b.freightMru || 0));
        let computedItemsTotal = 0;
        for (const it of rawItems) {
          const q = Number(it.qty || 0);
          const u = Number(it.unitCostMru || 0);
          if (q > 0 && u >= 0) computedItemsTotal += q * u;
        }
        const isReturn = b.isReturn === true || String(b.status || '').toUpperCase() === 'RETURNED';
        const rawTotalAbs = Math.abs(Number(b.totalTtcMru || 0)) > 0
          ? Math.abs(Number(b.totalTtcMru))
          : (computedItemsTotal + freightMru);
        if (!Number.isFinite(rawTotalAbs) || rawTotalAbs <= 0) return sendJson(res, 400, { error: 'Montant invalide' });
        const includeTva = b.includeTva === true;
        const absTva = includeTva ? Math.round((rawTotalAbs * 16) / 116) : 0;
        const absHt = rawTotalAbs - absTva;
        const totalTtc = isReturn ? -rawTotalAbs : rawTotalAbs;
        const tvaMru = isReturn ? -absTva : absTva;
        const subtotalHt = isReturn ? -absHt : absHt;
        const paidMru = isReturn ? 0 : Math.min(rawTotalAbs, Math.max(0, Number(b.paidMru || 0)));
        const status = isReturn
          ? 'RETURNED'
          : (paidMru >= rawTotalAbs ? 'PAID' : (paidMru > 0 ? 'PARTIAL' : 'UNPAID'));
        const requestedDoc = String(b.docNumber || '').trim();
        const docDate = String(b.docDate || '').trim() || new Date().toISOString().slice(0, 10);
        let docNumber = requestedDoc ||
          nextSequentialDocNumber('resto_purchases', isReturn ? 'RET' : 'ACH', 1001);
        if (requestedDoc) {
          const dupPur = database
            .prepare('SELECT * FROM resto_purchases WHERE tenant_id = ? AND UPPER(doc_number) = UPPER(?) LIMIT 1')
            .get(currentTenant.id, requestedDoc);
          if (dupPur) {
            const sameSup = String(dupPur.supplier_name || '').trim().toLowerCase() === supplierName.toLowerCase();
            const sameDate = String(dupPur.doc_date || '').trim() === docDate;
            const sameTotal = Math.abs(Number(dupPur.total_ttc_mru || 0) - totalTtc) < 1;
            if (sameSup && sameDate && sameTotal) {
              return sendJson(res, 200, { ok: true, purchase: { ...dupPur, items: parseJson(dupPur.items_json, []) } });
            }
            docNumber = nextSequentialDocNumber('resto_purchases', isReturn ? 'RET' : 'ACH', 1001);
          }
        }
        const itemsJson = JSON.stringify(rawItems);
        const ins = database.prepare(`
          INSERT INTO resto_purchases (
            tenant_id, doc_number, supplier_id, supplier_name, doc_date, status,
            subtotal_ht_mru, tva_mru, total_ttc_mru, paid_mru, pay_method, items_json, notes
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(
          currentTenant.id, docNumber, supplierId, supplierName, docDate, status,
          subtotalHt, tvaMru, totalTtc, paidMru, String(b.payMethod || (isReturn ? 'Avoir Fournisseur' : 'Cash')), itemsJson, String(b.notes || '').trim(),
        );
        if (isReturn && supplierId) {
          database
            .prepare('UPDATE resto_suppliers SET balance_due_mru = MAX(0, balance_due_mru - ?) WHERE id = ? AND tenant_id = ?')
            .run(rawTotalAbs, supplierId, currentTenant.id);
        }
        // Auto-restock linked ingredients with weighted PMP (including proportional freight)
        for (const it of rawItems) {
          const ingKey = String(it.ingredientId ?? '').trim();
          const qty = Number(it.qty || 0);
          const unitCost = Number(it.unitCostMru || 0);
          if (!ingKey || qty <= 0 || unitCost < 0) continue;
          const ing = /^\d+$/.test(ingKey)
            ? database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(ingKey), ingKey)
            : database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, ingKey);
          if (!ing) continue;
          const shareRatio = computedItemsTotal > 0 ? ((qty * unitCost) / computedItemsTotal) : 0;
          const lineFreight = freightMru * shareRatio;
          const effectiveUnitCost = unitCost + (lineFreight / qty);
          const oldStock = Math.max(0, Number(ing.current_stock || 0));
          const oldPmp = Math.max(0, Number(ing.pmp_cost_mru || 0));
          const newStock = oldStock + qty;
          const newPmp = newStock > 0
            ? Math.round(((oldStock * oldPmp + qty * effectiveUnitCost) / newStock) * 100) / 100
            : effectiveUnitCost;
          database.prepare('UPDATE ingredients SET current_stock = ?, pmp_cost_mru = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ? AND tenant_id = ?')
            .run(newStock, newPmp, ing.id, currentTenant.id);
        }
        const remaining = totalTtc - paidMru;
        if (supplierId && remaining > 0) {
          database.prepare('UPDATE resto_suppliers SET balance_due_mru = balance_due_mru + ? WHERE id = ? AND tenant_id = ?')
            .run(remaining, supplierId, currentTenant.id);
        }
        const created = database.prepare('SELECT * FROM resto_purchases WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, purchase: { ...created, items: parseJson(created.items_json, []) } });
      }

      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/backoffice\/purchases\/(\d+)\/pay$/))) {
        const pid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_purchases WHERE id = ? AND tenant_id = ?').get(pid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Achat introuvable' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const amount = Number(b.amountMru || 0);
        if (!Number.isFinite(amount) || amount <= 0) return sendJson(res, 400, { error: 'Montant invalide' });
        const remaining = Math.max(0, Number(cur.total_ttc_mru) - Number(cur.paid_mru));
        const applied = Math.min(remaining, amount);
        const nextPaid = Number(cur.paid_mru) + applied;
        const nextStatus = nextPaid >= Number(cur.total_ttc_mru) ? 'PAID' : 'PARTIAL';
        database.prepare('UPDATE resto_purchases SET paid_mru = ?, status = ?, pay_method = ? WHERE id = ? AND tenant_id = ?')
          .run(nextPaid, nextStatus, String(b.payMethod || cur.pay_method || 'Cash'), pid, currentTenant.id);
        if (cur.supplier_id && applied > 0) {
          database.prepare('UPDATE resto_suppliers SET balance_due_mru = MAX(0, balance_due_mru - ?) WHERE id = ? AND tenant_id = ?')
            .run(applied, cur.supplier_id, currentTenant.id);
        }
        const updated = database.prepare('SELECT * FROM resto_purchases WHERE id = ?').get(pid);
        return sendJson(res, 200, { ok: true, purchase: { ...updated, items: parseJson(updated.items_json, []) } });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/expenses') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const label = String(b.label || '').trim();
        const amount = Number(b.amountMru || 0);
        if (!label || !Number.isFinite(amount) || amount <= 0) {
          return sendJson(res, 400, { error: 'Libellé et montant positif requis' });
        }
        const includeTva = b.includeTva === true;
        const tvaMru = includeTva ? Math.round((amount * 16) / 116) : 0;
        const expDate = String(b.expenseDate || '').trim() || new Date().toISOString().slice(0, 10);
        const ins = database.prepare(`
          INSERT INTO resto_expenses (tenant_id, category, label, amount_mru, tva_mru, pay_method, expense_date, ref, notes)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(
          currentTenant.id,
          String(b.category || 'Loyer').trim(),
          label,
          amount,
          tvaMru,
          String(b.payMethod || 'Cash').trim(),
          expDate,
          String(b.ref || '').trim(),
          String(b.notes || '').trim(),
        );
        const created = database.prepare('SELECT * FROM resto_expenses WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, expense: created });
      }

      if (req.method === 'PATCH' && (m = p.match(/^\/api\/pos\/backoffice\/expenses\/(\d+)$/))) {
        const eid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_expenses WHERE id = ? AND tenant_id = ?').get(eid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Charge introuvable' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const label = String(b.label ?? cur.label ?? '').trim();
        const amount = Number(b.amountMru ?? cur.amount_mru ?? 0);
        if (!label || !Number.isFinite(amount) || amount < 0) {
          return sendJson(res, 400, { error: 'Libellé et montant valide requis' });
        }
        const includeTva = b.includeTva === true;
        const tvaMru = includeTva ? Math.round((amount * 16) / 116) : 0;
        database.prepare(`
          UPDATE resto_expenses
          SET category = ?, label = ?, amount_mru = ?, tva_mru = ?, pay_method = ?, notes = ?
          WHERE id = ? AND tenant_id = ?
        `).run(
          String(b.category ?? cur.category ?? 'Loyer').trim(),
          label,
          amount,
          tvaMru,
          String(b.payMethod ?? cur.pay_method ?? 'Cash').trim(),
          String(b.notes ?? cur.notes ?? '').trim(),
          eid,
          currentTenant.id,
        );
        const updated = database.prepare('SELECT * FROM resto_expenses WHERE id = ?').get(eid);
        return sendJson(res, 200, { ok: true, expense: updated });
      }

      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/backoffice\/expenses\/(\d+)\/cancel$/))) {
        const eid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_expenses WHERE id = ? AND tenant_id = ?').get(eid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Charge introuvable' });
        if (String(cur.notes || '').includes('[ANNULÉE')) {
          return sendJson(res, 409, { error: 'Cette charge est déjà annulée.' });
        }
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const reason = String(b.reason || 'Erreur de saisie').trim();
        const cancelNote = `[ANNULÉE · Montant initial: ${Number(cur.amount_mru || 0)} MRU · Motif: ${reason}]${cur.notes ? ` · ${cur.notes}` : ''}`;
        database.prepare('UPDATE resto_expenses SET amount_mru = 0, tva_mru = 0, notes = ? WHERE id = ? AND tenant_id = ?')
          .run(cancelNote, eid, currentTenant.id);
        const updated = database.prepare('SELECT * FROM resto_expenses WHERE id = ?').get(eid);
        return sendJson(res, 200, { ok: true, expense: updated });
      }

      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/backoffice\/expenses\/(\d+)$/))) {
        const eid = Number(m[1]);
        const cur = database.prepare('SELECT id FROM resto_expenses WHERE id = ? AND tenant_id = ?').get(eid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Charge introuvable' });
        database.prepare('DELETE FROM resto_expenses WHERE id = ? AND tenant_id = ?').run(eid, currentTenant.id);
        return sendJson(res, 200, { ok: true, id: eid });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/invoices') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const clientName = String(b.clientName || '').trim();
        if (!clientName) return sendJson(res, 400, { error: 'Nom du client requis' });
        const docType = String(b.docType || 'FACTURE').toUpperCase();
        const items = Array.isArray(b.items) ? b.items : [];
        let totalTtc = Number(b.totalTtcMru || 0);
        if (totalTtc <= 0 && items.length > 0) {
          totalTtc = items.reduce((s, it) => s + Number(it.qty || 1) * Number(it.unitPriceMru || 0), 0);
        }
        if (!Number.isFinite(totalTtc) || totalTtc <= 0) {
          return sendJson(res, 400, { error: 'Montant de facture invalide' });
        }
        const includeTva = b.includeTva !== false;
        const isAvoir = docType === 'AVOIR';
        const rawTva = includeTva ? Math.round((totalTtc * 16) / 116) : 0;
        const rawSub = totalTtc - rawTva;
        const rawPaid = Math.min(totalTtc, Math.max(0, Number(b.paidMru || 0)));
        const tvaMru = isAvoir ? -Math.abs(rawTva) : rawTva;
        const subtotalHt = isAvoir ? -Math.abs(rawSub) : rawSub;
        const finalTotalTtc = isAvoir ? -Math.abs(totalTtc) : totalTtc;
        const paidMru = isAvoir ? (rawPaid > 0 ? -Math.abs(rawPaid) : 0) : rawPaid;
        const status = isAvoir
          ? 'CREDITED'
          : (docType === 'DEVIS' ? 'DRAFT' : (paidMru >= finalTotalTtc ? 'PAID' : (paidMru > 0 ? 'PARTIAL' : 'UNPAID')));
        const prefix = isAvoir ? 'AVO' : (docType === 'DEVIS' ? 'DEV' : (docType === 'BL' ? 'BL' : 'FAC'));
        const requestedDoc = String(b.docNumber || '').trim();
        const docDate = String(b.docDate || '').trim() || new Date().toISOString().slice(0, 10);
        let docNumber = requestedDoc ||
          nextSequentialDocNumber('resto_b2b_invoices', prefix, 1001);
        if (requestedDoc) {
          const dupInv = database
            .prepare('SELECT * FROM resto_b2b_invoices WHERE tenant_id = ? AND UPPER(doc_number) = UPPER(?) LIMIT 1')
            .get(currentTenant.id, requestedDoc);
          if (dupInv) {
            const sameClient = String(dupInv.client_name || '').trim().toLowerCase() === clientName.toLowerCase();
            const sameDate = String(dupInv.doc_date || '').trim() === docDate;
            const sameTotal = Math.abs(Number(dupInv.total_ttc_mru || 0) - finalTotalTtc) < 1;
            if (sameClient && sameDate && sameTotal) {
              return sendJson(res, 200, { ok: true, invoice: { ...dupInv, items: parseJson(dupInv.items_json, []) } });
            }
            docNumber = nextSequentialDocNumber('resto_b2b_invoices', prefix, 1001);
          }
        }
        const sourceInvoiceId = Number(b.sourceInvoiceId || 0);
        let srcDoc = null;
        if (Number.isInteger(sourceInvoiceId) && sourceInvoiceId > 0) {
          srcDoc = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ? AND tenant_id = ?').get(sourceInvoiceId, currentTenant.id);
          if (!srcDoc) return sendJson(res, 404, { error: 'Document source introuvable' });
          if (String(srcDoc.status || '').toUpperCase() === 'CONVERTED') {
            return sendJson(res, 409, { error: 'Ce document a déjà été converti et ne peut pas être reconverti.' });
          }
        }
        const ins = database.prepare(`
          INSERT INTO resto_b2b_invoices (
            tenant_id, doc_type, doc_number, client_name, client_phone, client_nif, doc_date,
            status, subtotal_ht_mru, tva_mru, total_ttc_mru, paid_mru, pay_method, items_json, notes
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(
          currentTenant.id, docType, docNumber, clientName,
          String(b.clientPhone || '').trim(), String(b.clientNif || '').trim(),
          docDate, status, subtotalHt, tvaMru, finalTotalTtc, paidMru,
          String(b.payMethod || 'Bankily'), JSON.stringify(items), String(b.notes || '').trim(),
        );
        if (srcDoc) {
          const updatedSrcNotes = `${srcDoc.notes ? `${srcDoc.notes} · ` : ''}[Converti → ${docNumber}]`;
          database.prepare("UPDATE resto_b2b_invoices SET status = 'CONVERTED', notes = ? WHERE id = ? AND tenant_id = ?")
            .run(updatedSrcNotes, srcDoc.id, currentTenant.id);
        }
        const created = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 201, { ok: true, invoice: { ...created, items: parseJson(created.items_json, []) } });
      }

      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/backoffice\/invoices\/(\d+)\/pay$/))) {
        const iid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ? AND tenant_id = ?').get(iid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Facture introuvable' });
        const curType = String(cur.doc_type || '').toUpperCase();
        const curStatus = String(cur.status || '').toUpperCase();
        if (curType === 'DEVIS' || curType === 'AVOIR' || curStatus === 'CONVERTED' || curStatus === 'CREDITED') {
          return sendJson(res, 409, { error: 'Ce document ne peut pas être encaissé (Devis, Avoir, Converti ou Annulé).' });
        }
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const amount = Number(b.amountMru || 0);
        if (!Number.isFinite(amount) || amount <= 0) return sendJson(res, 400, { error: 'Montant invalide' });
        const remaining = Math.max(0, Number(cur.total_ttc_mru) - Number(cur.paid_mru));
        const applied = Math.min(remaining, amount);
        const nextPaid = Number(cur.paid_mru) + applied;
        const nextStatus = nextPaid >= Number(cur.total_ttc_mru) - 0.01 ? 'PAID' : 'PARTIAL';
        const nextDocType = curType === 'BL' ? 'BL' : 'FACTURE';
        database.prepare('UPDATE resto_b2b_invoices SET doc_type = ?, paid_mru = ?, status = ?, pay_method = ? WHERE id = ? AND tenant_id = ?')
          .run(nextDocType, nextPaid, nextStatus, String(b.payMethod || cur.pay_method || 'Bankily'), iid, currentTenant.id);
        const updated = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ?').get(iid);
        return sendJson(res, 200, { ok: true, invoice: { ...updated, items: parseJson(updated.items_json, []) } });
      }

      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/backoffice\/invoices\/(\d+)\/convert$/))) {
        const iid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ? AND tenant_id = ?').get(iid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Document introuvable' });
        const curType = String(cur.doc_type || '').toUpperCase();
        const curStatus = String(cur.status || '').toUpperCase();
        if (curStatus === 'CONVERTED' || curType === 'FACTURE' || curType === 'AVOIR' || curStatus === 'CREDITED') {
          return sendJson(res, 409, { error: 'Ce document a déjà été converti ou annulé et ne peut pas être reconverti.' });
        }
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const targetType = String(b.targetDocType || 'FACTURE').toUpperCase() === 'BL' ? 'BL' : 'FACTURE';
        if (curType === 'BL' && targetType === 'BL') {
          return sendJson(res, 400, { error: 'Ce document est déjà un Bon de Livraison.' });
        }
        const prefix = targetType === 'BL' ? 'BL' : 'FAC';
        const nextNum = nextSequentialDocNumber('resto_b2b_invoices', prefix, 1001);
        const today = new Date().toISOString().slice(0, 10);
        const newNotes = `Issu de ${cur.doc_number}${cur.notes ? ` · ${cur.notes}` : ''}`;
        const carriedPaid = Math.min(Math.max(0, Number(cur.total_ttc_mru || 0)), Math.max(0, Number(cur.paid_mru || 0)));
        const nextStatus = carriedPaid >= Number(cur.total_ttc_mru || 0) - 0.01 ? 'PAID' : (carriedPaid > 0 ? 'PARTIAL' : 'UNPAID');
        const nextPayMethod = carriedPaid > 0 ? (cur.pay_method || 'À terme (Crédit Client)') : 'À terme (Crédit Client)';
        const ins = database.prepare(`
          INSERT INTO resto_b2b_invoices (
            tenant_id, doc_type, doc_number, client_name, client_phone, client_nif, doc_date,
            status, subtotal_ht_mru, tva_mru, total_ttc_mru, paid_mru, pay_method, items_json, notes
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(
          currentTenant.id, targetType, nextNum, cur.client_name, cur.client_phone, cur.client_nif,
          today, nextStatus, cur.subtotal_ht_mru, cur.tva_mru, cur.total_ttc_mru, carriedPaid,
          nextPayMethod, cur.items_json, newNotes,
        );
        const updatedSrcNotes = `${cur.notes ? `${cur.notes} · ` : ''}[Converti → ${nextNum}]`;
        database.prepare("UPDATE resto_b2b_invoices SET status = 'CONVERTED', notes = ? WHERE id = ? AND tenant_id = ?")
          .run(updatedSrcNotes, iid, currentTenant.id);
        const created = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 200, { ok: true, invoice: { ...created, items: parseJson(created.items_json, []) } });
      }

      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/backoffice\/invoices\/(\d+)\/credit-note$/))) {
        const iid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ? AND tenant_id = ?').get(iid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Facture introuvable' });
        const curType = String(cur.doc_type || '').toUpperCase();
        const curStatus = String(cur.status || '').toUpperCase();
        if (curType === 'DEVIS' || curStatus === 'CONVERTED') {
          return sendJson(res, 409, { error: 'Un Devis ou un document déjà converti ne peut pas recevoir d\'avoir : émettez l\'avoir sur la Facture finale.' });
        }
        if (curType === 'AVOIR' || curStatus === 'CREDITED') {
          return sendJson(res, 409, { error: 'Un avoir a déjà été émis pour ce document.' });
        }
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const reason = String(b.reason || 'Annulation / Retour client').trim();
        const refundPayment = b.refundPayment !== false;
        const origPaid = Math.abs(Number(cur.paid_mru || 0));
        const avoPaidMru = refundPayment && origPaid > 0 ? -origPaid : 0;
        const avoPayMethod = refundPayment && origPaid > 0
          ? String(b.refundMethod || cur.pay_method || 'Cash').trim()
          : (origPaid > 0 ? 'Avoir Compte Client 411' : (cur.pay_method || 'À terme (Crédit Client)'));
        const avoNum = nextSequentialDocNumber('resto_b2b_invoices', 'AVO', 1001);
        const today = new Date().toISOString().slice(0, 10);
        const avoNotes = `Avoir sur ${cur.doc_number} · ${reason}${!refundPayment && origPaid > 0 ? ' · [Crédit conservé Compte Client 411]' : ''}`;
        const ins = database.prepare(`
          INSERT INTO resto_b2b_invoices (
            tenant_id, doc_type, doc_number, client_name, client_phone, client_nif, doc_date,
            status, subtotal_ht_mru, tva_mru, total_ttc_mru, paid_mru, pay_method, items_json, notes
          ) VALUES (?, 'AVOIR', ?, ?, ?, ?, ?, 'CREDITED', ?, ?, ?, ?, ?, ?, ?)
        `).run(
          currentTenant.id, avoNum, cur.client_name, cur.client_phone, cur.client_nif, today,
          -Math.abs(Number(cur.subtotal_ht_mru || 0)),
          -Math.abs(Number(cur.tva_mru || 0)),
          -Math.abs(Number(cur.total_ttc_mru || 0)),
          avoPaidMru,
          avoPayMethod,
          cur.items_json,
          avoNotes,
        );
        const updatedSrcNotes = `${cur.notes ? `${cur.notes} · ` : ''}[Avoir → ${avoNum}]`;
        database.prepare("UPDATE resto_b2b_invoices SET status = 'CREDITED', notes = ? WHERE id = ? AND tenant_id = ?")
          .run(updatedSrcNotes, iid, currentTenant.id);
        const created = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 200, { ok: true, creditNote: { ...created, items: parseJson(created.items_json, []) } });
      }

      if (req.method === 'POST' && (m = p.match(/^\/api\/pos\/backoffice\/purchases\/(\d+)\/return$/))) {
        const pid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_purchases WHERE id = ? AND tenant_id = ?').get(pid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Facture d\'achat introuvable' });
        if (String(cur.status || '').toUpperCase() === 'RETURNED') {
          return sendJson(res, 409, { error: 'Un retour/annulation a déjà été émis pour cette réception.' });
        }
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const reason = String(b.reason || 'Retour marchandise fournisseur').trim();
        const items = parseJson(cur.items_json, []);
        for (const it of items) {
          const qty = Number(it.qty || 0);
          const ingKey = String(it.ingredientId || '').trim();
          if (qty > 0 && ingKey) {
            if (/^\d+$/.test(ingKey)) {
              database.prepare('UPDATE ingredients SET current_stock = MAX(0, current_stock - ?) WHERE tenant_id = ? AND (id = ? OR sku = ?)')
                .run(qty, currentTenant.id, Number(ingKey), ingKey);
            } else {
              database.prepare('UPDATE ingredients SET current_stock = MAX(0, current_stock - ?) WHERE tenant_id = ? AND sku = ?')
                .run(qty, currentTenant.id, ingKey);
            }
          }
        }
        const remaining = Math.max(0, Number(cur.total_ttc_mru || 0) - Number(cur.paid_mru || 0));
        if (cur.supplier_id && remaining > 0) {
          database.prepare('UPDATE resto_suppliers SET balance_due_mru = MAX(0, balance_due_mru - ?) WHERE id = ? AND tenant_id = ?')
            .run(remaining, cur.supplier_id, currentTenant.id);
        }
        const retNum = nextSequentialDocNumber('resto_purchases', 'RET', 1001);
        const today = new Date().toISOString().slice(0, 10);
        const retNotes = `Retour/Annulation sur ${cur.doc_number} · ${reason}`;
        const ins = database.prepare(`
          INSERT INTO resto_purchases (
            tenant_id, supplier_id, supplier_name, doc_number, doc_date, status,
            subtotal_ht_mru, tva_mru, total_ttc_mru, paid_mru, pay_method, items_json, notes
          ) VALUES (?, ?, ?, ?, ?, 'RETURNED', ?, ?, ?, ?, ?, ?, ?)
        `).run(
          currentTenant.id, cur.supplier_id, cur.supplier_name, retNum, today,
          -Math.abs(Number(cur.subtotal_ht_mru || 0)),
          -Math.abs(Number(cur.tva_mru || 0)),
          -Math.abs(Number(cur.total_ttc_mru || 0)),
          -Math.abs(Number(cur.paid_mru || 0)),
          cur.pay_method || 'À terme (Crédit Fournisseur)',
          cur.items_json,
          retNotes,
        );
        const updatedSrcNotes = `${cur.notes ? `${cur.notes} · ` : ''}[Retour → ${retNum}]`;
        database.prepare("UPDATE resto_purchases SET status = 'RETURNED', notes = ? WHERE id = ? AND tenant_id = ?")
          .run(updatedSrcNotes, pid, currentTenant.id);
        const created = database.prepare('SELECT * FROM resto_purchases WHERE id = ?').get(ins.lastInsertRowid);
        return sendJson(res, 200, { ok: true, returnPurchase: { ...created, items: parseJson(created.items_json, []) } });
      }

      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/backoffice\/invoices\/(\d+)$/))) {
        const iid = Number(m[1]);
        const cur = database.prepare('SELECT * FROM resto_b2b_invoices WHERE id = ? AND tenant_id = ?').get(iid, currentTenant.id);
        if (!cur) return sendJson(res, 404, { error: 'Document introuvable' });
        const forceDelete = urlObj.searchParams.get('force') === '1';
        const curType = String(cur.doc_type || '').toUpperCase();
        const curStatus = String(cur.status || '').toUpperCase();
        if (!forceDelete && (curType === 'FACTURE' || curType === 'AVOIR' || curStatus === 'CONVERTED' || curStatus === 'CREDITED')) {
          return sendJson(res, 403, { error: 'Document validé/converti verrouillé (conformité fiscale) : utilisez Facture d\'Avoir.' });
        }
        database.prepare('DELETE FROM resto_b2b_invoices WHERE id = ? AND tenant_id = ?').run(iid, currentTenant.id);
        return sendJson(res, 200, { ok: true, id: iid });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/recipes') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const prodKey = String(b.productId ?? '').trim();
        const ingKey = String(b.ingredientId ?? '').trim();
        const qty = Number(b.qtyPerUnit || 0);
        if (!prodKey || !ingKey || !Number.isFinite(qty) || qty <= 0) {
          return sendJson(res, 400, { error: 'Plat, ingrédient et quantité valide requis' });
        }
        const prod = /^\d+$/.test(prodKey)
          ? database.prepare('SELECT * FROM products WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(prodKey), prodKey)
          : database.prepare('SELECT * FROM products WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, prodKey);
        const ing = /^\d+$/.test(ingKey)
          ? database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(ingKey), ingKey)
          : database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, ingKey);
        if (!prod || !ing) {
          return sendJson(res, 404, { error: 'Plat ou ingrédient introuvable en base' });
        }
        const channel = String(b.conditionChannel || 'ALL').trim() || 'ALL';
        const modKey = String(b.modifierKey || '').trim();
        database.prepare(`
          INSERT INTO recipes_bom (tenant_id, product_id, ingredient_id, qty_per_unit, unit, condition_channel, modifier_key)
          VALUES (?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(product_id, ingredient_id, condition_channel, modifier_key)
          DO UPDATE SET qty_per_unit = excluded.qty_per_unit
        `).run(currentTenant.id, prod.id, ing.id, qty, ing.unit || 'kg', channel, modKey);
        return sendJson(res, 201, { ok: true });
      }

      if (req.method === 'DELETE' && (m = p.match(/^\/api\/pos\/backoffice\/recipes\/([^/]+)$/))) {
        const rawId = decodeURIComponent(m[1]).trim();
        if (/^\d+$/.test(rawId)) {
          database.prepare('DELETE FROM recipes_bom WHERE id = ? AND tenant_id = ?').run(Number(rawId), currentTenant.id);
        }
        return sendJson(res, 200, { ok: true });
      }

      if (req.method === 'POST' && p === '/api/pos/backoffice/inventory-adjust') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const ingKey = String(b.ingredientId ?? '').trim();
        const ing = /^\d+$/.test(ingKey)
          ? database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND (id = ? OR sku = ?) LIMIT 1').get(currentTenant.id, Number(ingKey), ingKey)
          : database.prepare('SELECT * FROM ingredients WHERE tenant_id = ? AND sku = ? LIMIT 1').get(currentTenant.id, ingKey);
        if (!ing) return sendJson(res, 404, { error: 'Ingrédient introuvable' });
        const oldStock = Number(ing.current_stock || 0);
        const newStock = b.newStock != null
          ? Math.max(0, Number(b.newStock))
          : Math.max(0, oldStock - Math.max(0, Number(b.wasteQty || 0)));
        database.prepare('UPDATE ingredients SET current_stock = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ? AND tenant_id = ?')
          .run(newStock, ing.id, currentTenant.id);
        const lossQty = oldStock > newStock ? (oldStock - newStock) : 0;
        const lossCostMru = Math.round(lossQty * Number(ing.pmp_cost_mru || 0));
        if (b.recordAsExpense === true && lossCostMru > 0) {
          const reason = String(b.reason || 'Perte / Écart inventaire').trim();
          database.prepare(`
            INSERT INTO resto_expenses (tenant_id, category, label, amount_mru, tva_mru, pay_method, expense_date, ref, notes)
            VALUES (?, 'Pertes & Casse Stock', ?, ?, 0, 'Stock', ?, 'INV', ?)
          `).run(
            currentTenant.id,
            `${reason} · ${ing.name_fr} (-${lossQty.toStringAsFixed(2)} ${ing.unit})`,
            lossCostMru,
            new Date().toISOString().slice(0, 10),
            reason,
          );
        }
        return sendJson(res, 200, { ok: true, ingredientId: ing.id, oldStock, newStock, lossCostMru });
      }

      // 2i. Centralized Tenant JWT Auth Guard & Router for ALL /api/commercial/* routes
      if (p === '/api/commercial' || p.startsWith('/api/commercial/')) {
        currentTenant = requireTenantAuth(req, res, database, {
          jwtSecret: effectiveJwtSecret,
          sendJson,
        });
        if (!currentTenant) return;

        // 2b-sec. Zero-Trust Device Allowlist enforcement & management routes
        const deviceOk = enforceRequestDeviceAuth(database, {
          tenant: currentTenant,
          req,
          res,
          sendJson,
        });
        if (!deviceOk) return;

        if (p.startsWith('/api/pos/security/')) {
          const handledSec = await handlePosSecurityRoute({
            req,
            res,
            pathname: p,
            database,
            currentTenant,
            sendJson,
            readJsonBody,
          });
          if (handledSec) return;
        }

        if (currentTenant.module !== 'commercial') {
          return sendJson(res, 403, { error: 'Commercial module is not enabled for this tenant' });
        }

        ensureCommercialDefaults(database, currentTenant.id);

        const handled = await handleCommercialRoute({
          req,
          res,
          url,
          pathname: p,
          database,
          currentTenant,
          standardLimit,
          readJsonBody,
          readRawBody,
          sendJson,
          createHttpError,
          pick,
          parseJson,
          nowHM,
          serializeTenant,
        });
        if (handled) return;
        return sendJson(res, 404, { error: 'Route not found' });
      }

      // 2j. Full-Tek Hotel PMS State Sync (Multi-Device Réception / Resto / Housekeeping)
      if (p === '/api/hotel/state') {
        currentTenant = requireTenantAuth(req, res, database, {
          jwtSecret: effectiveJwtSecret,
          sendJson,
        });
        if (!currentTenant) return;

        // 2b-sec. Zero-Trust Device Allowlist enforcement & management routes
        const deviceOk = enforceRequestDeviceAuth(database, {
          tenant: currentTenant,
          req,
          res,
          sendJson,
        });
        if (!deviceOk) return;

        if (p.startsWith('/api/pos/security/')) {
          const handledSec = await handlePosSecurityRoute({
            req,
            res,
            pathname: p,
            database,
            currentTenant,
            sendJson,
            readJsonBody,
          });
          if (handledSec) return;
        }

        database.exec(`
          CREATE TABLE IF NOT EXISTS hotel_pms_state (
            tenant_id INTEGER PRIMARY KEY,
            state_json TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        `);

        if (req.method === 'GET') {
          const row = database
            .prepare('SELECT state_json, updated_at FROM hotel_pms_state WHERE tenant_id = ?')
            .get(currentTenant.id);
          if (!row) {
            return sendJson(res, 200, { ok: true, state: null, updatedAt: null });
          }
          return sendJson(res, 200, {
            ok: true,
            state: parseJson(row.state_json, null),
            updatedAt: row.updated_at,
          });
        }

        if (req.method === 'PUT' || req.method === 'POST') {
          const body = await readJsonBody(req, 4 * 1024 * 1024);
          const stateObj = body && body.state && typeof body.state === 'object' ? body.state : body;
          const nowIso = new Date().toISOString();
          database
            .prepare(`
              INSERT INTO hotel_pms_state (tenant_id, state_json, updated_at)
              VALUES (?, ?, ?)
              ON CONFLICT(tenant_id) DO UPDATE SET
                state_json = excluded.state_json,
                updated_at = excluded.updated_at
            `)
            .run(currentTenant.id, JSON.stringify(stateObj || {}), nowIso);
          return sendJson(res, 200, { ok: true, updatedAt: nowIso });
        }

        return sendJson(res, 405, { error: 'Method not allowed' });
      }

      // 3. Public Ed25519 License Key & Verification Endpoints
      if (req.method === 'GET' && p === '/api/licenses/public-key') {
        const keyId = url.searchParams.get('keyId');
        const pub = getPublicKey(database, keyId);
        if (!pub) {
          return sendJson(res, 404, { error: 'Signing key not found' });
        }
        return sendJson(res, 200, {
          ok: true,
          keyId: pub.keyId,
          algorithm: pub.algorithm,
          publicKey: pub.publicKey,
        });
      }

      if (req.method === 'POST' && p === '/api/licenses/verify') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const leaseToken = b.leaseToken;
        let publicKeyPem;
        if (b.publicKey !== undefined && b.publicKey !== null) {
          publicKeyPem = b.publicKey;
        } else {
          const peekedKeyId = peekLeaseKeyId(leaseToken);
          const pub = (peekedKeyId ? getPublicKey(database, peekedKeyId) : null) || getPublicKey(database);
          publicKeyPem = pub ? pub.publicKey : '';
        }
        const result = verifyOfflineLicense(leaseToken, publicKeyPem, {
          now: b.now,
          lastVerifiedAt: b.lastVerifiedAt,
          allowGrace: b.allowGrace,
          requireHardwareMatch: b.requireHardwareMatch,
          hardwareFingerprint: b.hardwareFingerprint,
          registerCode: b.registerCode,
        });
        return sendJson(res, 200, result);
      }

      // 4. Super-Admin JWT Login Endpoints (Unprotected)
      if (req.method === 'POST' && (p === '/api/admin/login' || p === '/api/admin/auth/login')) {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const identifier =
          typeof b.username === 'string' && b.username.trim() !== ''
            ? b.username
            : b.email;
        const result = authenticateSuperAdmin(database, identifier, b.password, {
          jwtSecret: effectiveJwtSecret,
          ipAddress: req.socket?.remoteAddress || '',
        });
        if (!result.ok) {
          return sendJson(res, result.status, { error: result.error });
        }
        return sendJson(res, 200, {
          ok: true,
          token: result.token,
          expiresIn: result.expiresIn,
          admin: result.admin,
        });
      }

      // 5. Centralized Super-Admin Auth Guard for ALL /api/admin/* routes
      let currentAdmin = null;
      if (p === '/api/admin' || p.startsWith('/api/admin/')) {
        currentAdmin = requireSuperAdmin(req, res, database, {
          jwtSecret: effectiveJwtSecret,
          sendJson,
        });
        if (!currentAdmin) return;
      }

      // 6. Super-Admin Session Profile
      if (req.method === 'GET' && p === '/api/admin/me') {
        return sendJson(res, 200, {
          ok: true,
          admin: {
            id: currentAdmin.id,
            username: currentAdmin.username,
            email: currentAdmin.email,
            fullName: currentAdmin.fullName,
            role: currentAdmin.role,
          },
        });
      }

      // 7. Super-Admin Dashboard
      if (req.method === 'GET' && p === '/api/admin/dashboard') {
        const tenants = database
          .prepare('SELECT * FROM tenants ORDER BY id DESC')
          .all()
          .map((r) => serializeTenant(r, { includeSecrets: true }));
        const payments = database.prepare(`
          SELECT p.pay_code AS id, p.tenant_id AS storeId, t.name AS storeName,
                 p.method, p.ref, p.amount, p.time_label AS time
          FROM saas_payments p
          JOIN tenants t ON t.id = p.tenant_id
          WHERE p.status = 'pending'
          ORDER BY p.id DESC
        `).all();
        const audits = database.prepare(`
          SELECT id, title, subtitle, time_label AS time
          FROM audit_logs ORDER BY id DESC LIMIT 50
        `).all();
        return sendJson(res, 200, { stores: tenants, payments, audits });
      }

      // 7b. Super-Admin Notifications (Push custom messages / suggestions to owners in Caisse & Back-Office)
      if (req.method === 'GET' && p === '/api/admin/notifications') {
        const rows = database.prepare(`
          SELECT n.id, n.tenant_id, t.name AS tenant_name, n.title, n.message,
                 n.severity, n.category, n.target_audience, n.is_active,
                 n.expires_at, n.created_by, n.created_at,
                 (SELECT COUNT(*) FROM tenant_notification_reads r WHERE r.notification_id = n.id) AS read_count
          FROM tenant_notifications n
          LEFT JOIN tenants t ON t.id = n.tenant_id
          ORDER BY n.id DESC
          LIMIT 100
        `).all();
        return sendJson(res, 200, {
          ok: true,
          notifications: rows.map((r) => ({
            id: r.id,
            tenantId: r.tenant_id,
            tenantName: r.tenant_name || 'Tous les restaurants',
            title: r.title,
            message: r.message,
            severity: r.severity || 'info',
            category: r.category || 'custom',
            targetAudience: r.target_audience || 'owner',
            isActive: Boolean(r.is_active),
            expiresAt: r.expires_at || null,
            createdBy: r.created_by || 'Super-Admin',
            createdAt: r.created_at,
            readCount: Number(r.read_count || 0),
          })),
        });
      }

      if (req.method === 'POST' && p === '/api/admin/notifications') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const title = String(b.title || '').trim();
        const message = String(b.message || '').trim();
        if (!title || !message) {
          return sendJson(res, 400, { error: 'Le titre et le message sont requis.' });
        }
        const tenantId = b.tenantId != null && String(b.tenantId).trim() !== '' && Number(b.tenantId) > 0
          ? Number(b.tenantId)
          : null;
        const severity = ['info', 'warning', 'urgent', 'success'].includes(String(b.severity || 'info'))
          ? String(b.severity)
          : 'info';
        const category = String(b.category || 'custom').trim() || 'custom';
        const targetAudience = ['owner', 'all'].includes(String(b.targetAudience || 'owner'))
          ? String(b.targetAudience)
          : 'owner';
        const expiresAt = b.expiresAt ? String(b.expiresAt).trim() : null;
        const createdBy = (currentAdmin && (currentAdmin.fullName || currentAdmin.username)) || 'Super-Admin';

        const info = database.prepare(`
          INSERT INTO tenant_notifications (tenant_id, title, message, severity, category, target_audience, is_active, expires_at, created_by)
          VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)
        `).run(tenantId, title, message, severity, category, targetAudience, expiresAt, createdBy);

        return sendJson(res, 201, {
          ok: true,
          id: Number(info.lastInsertRowid),
        });
      }

      const adminNotifDelMatch = p.match(/^\/api\/admin\/notifications\/(\d+)$/);
      if (req.method === 'DELETE' && adminNotifDelMatch) {
        const nid = Number(adminNotifDelMatch[1]);
        database.prepare('DELETE FROM tenant_notifications WHERE id = ?').run(nid);
        return sendJson(res, 200, { ok: true, deleted: nid });
      }

      // 7b. GET /api/admin/tenants/:id/activity?period=today|yesterday|7d|30d|all
      // Super-Admin Read-Only Live Observer for a client's POS transactions, Z-closings, purchases, expenses, B2B invoices & audit logs
      const adminActivityMatch = p.match(/^\/api\/admin\/tenants\/([^/]+)\/activity$/);
      if (req.method === 'GET' && adminActivityMatch) {
        const key = decodeURIComponent(adminActivityMatch[1]);
        const tenant = database
          .prepare('SELECT * FROM tenants WHERE tenant_code = ? OR CAST(id AS TEXT) = ? LIMIT 1')
          .get(key, key);
        if (!tenant) return sendJson(res, 404, { error: 'Tenant not found' });

        const period = (url.searchParams.get('period') || 'today').trim().toLowerCase();
        const now = new Date();
        const pad2 = (n) => String(n).padStart(2, '0');
        const ymd = (d) => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
        let startDate = null;
        let endDate = null;
        if (period === 'today') {
          startDate = ymd(now);
        } else if (period === 'yesterday') {
          const y = new Date(now.getTime() - 86400000);
          startDate = ymd(y);
          endDate = ymd(now);
        } else if (period === '7d') {
          startDate = ymd(new Date(now.getTime() - 6 * 86400000));
        } else if (period === '30d') {
          startDate = ymd(new Date(now.getTime() - 29 * 86400000));
        }

        const inDateRange = (rawDate) => {
          if (!startDate) return true;
          const s = String(rawDate || '').slice(0, 10);
          if (!s) return true;
          if (s < startDate) return false;
          if (endDate && s >= endDate) return false;
          return true;
        };

        const rawOrders = database.prepare(`
          SELECT o.*, u.full_name AS cashier_full_name, u.username AS cashier_username
          FROM orders o
          LEFT JOIN users u ON u.id = o.user_id
          WHERE o.tenant_id = ? AND COALESCE(o.is_training, 0) = 0
          ORDER BY o.created_at DESC, o.id DESC
          LIMIT 500
        `).all(tenant.id);

        const orders = rawOrders.filter((o) => inDateRange(o.created_at));
        const orderIds = orders.slice(0, 120).map((o) => o.id);
        const itemsByOrder = new Map();
        if (orderIds.length > 0) {
          const placeholders = orderIds.map(() => '?').join(',');
          const itemRows = database.prepare(`
            SELECT oi.order_id, oi.qty, oi.unit_price, oi.kitchen_station,
                   COALESCE(pr.name_fr, 'Article') AS product_name
            FROM order_items oi
            LEFT JOIN products pr ON pr.id = oi.product_id
            WHERE oi.order_id IN (${placeholders})
          `).all(...orderIds);
          for (const it of itemRows) {
            if (!itemsByOrder.has(it.order_id)) itemsByOrder.set(it.order_id, []);
            itemsByOrder.get(it.order_id).push({
              name: it.product_name,
              qty: Number(it.qty || 0),
              unitPriceMru: Number(it.unit_price || 0),
              station: it.kitchen_station || 'KITCHEN',
            });
          }
        }

        const byPaymentMethod = {};
        const byChannel = {};
        let totalRevenueMru = 0;
        let totalDiscountsMru = 0;
        let totalTvaMru = 0;
        const formattedOrders = orders.slice(0, 150).map((o) => {
          const tot = Number(o.total_mru || 0);
          const disc = Number(o.discount_mru || 0);
          const tva = Number(o.tva_mru || 0);
          const status = String(o.status || 'PAID').toUpperCase();
          if (status !== 'VOIDED' && status !== 'CANCELLED') {
            totalRevenueMru += tot;
            totalDiscountsMru += disc;
            totalTvaMru += tva;
            const ch = String(o.service_mode || o.channel || 'dine_in').toLowerCase();
            byChannel[ch] = (byChannel[ch] || 0) + tot;
            const pays = parseJson(o.payments_json, []);
            if (Array.isArray(pays) && pays.length > 0) {
              for (const pe of pays) {
                const pm = normalizePayMethod(pe.walletLabel || pe.method || o.pay_method || 'Cash');
                byPaymentMethod[pm] = (byPaymentMethod[pm] || 0) + Number(pe.amountMru ?? pe.amount ?? 0);
              }
            } else {
              const pm = normalizePayMethod(o.pay_method || 'Cash');
              byPaymentMethod[pm] = (byPaymentMethod[pm] || 0) + tot;
            }
          }
          return {
            id: o.id,
            orderCode: o.order_code,
            tableName: o.table_name || '',
            serviceMode: o.service_mode || 'dine_in',
            status,
            payMethod: o.pay_method || 'Cash',
            totalMru: tot,
            tvaMru: tva,
            discountMru: disc,
            cashierName: o.cashier_full_name || o.cashier_username || 'Caissier',
            customerName: o.customer_name || '',
            customerPhone: o.customer_phone || '',
            notes: o.notes || '',
            createdAt: o.created_at || '',
            items: itemsByOrder.get(o.id) || [],
          };
        });

        const closingsZ = database.prepare(`
          SELECT z.*, u.full_name AS cashier_full_name
          FROM cash_closings_z z
          LEFT JOIN users u ON u.id = z.user_id
          WHERE z.tenant_id = ? AND COALESCE(z.is_training, 0) = 0
          ORDER BY z.created_at DESC, z.id DESC
          LIMIT 60
        `).all(tenant.id).filter((z) => inDateRange(z.closed_at || z.created_at)).map((z) => ({
          id: z.id,
          expectedMru: Number(z.expected_mru || 0),
          countedMru: Number(z.counted_mru || 0),
          digitalMru: Number(z.digital_mru || 0),
          varianceMru: Number(z.variance_mru || 0),
          cashierName: z.cashier_full_name || z.approved_by || 'Staff',
          closedAt: z.closed_at || z.created_at || '',
          notes: z.notes || '',
        }));

        const purchases = database.prepare(`
          SELECT * FROM resto_purchases
          WHERE tenant_id = ?
          ORDER BY doc_date DESC, id DESC
          LIMIT 80
        `).all(tenant.id).filter((r) => inDateRange(r.doc_date || r.created_at)).map((r) => ({
          id: r.id,
          docNumber: r.doc_number,
          supplierName: r.supplier_name,
          docDate: r.doc_date,
          status: r.status,
          totalTtcMru: Number(r.total_ttc_mru || 0),
          paidMru: Number(r.paid_mru || 0),
          payMethod: r.pay_method,
        }));

        const expenses = database.prepare(`
          SELECT * FROM resto_expenses
          WHERE tenant_id = ?
          ORDER BY expense_date DESC, id DESC
          LIMIT 80
        `).all(tenant.id).filter((r) => inDateRange(r.expense_date || r.created_at)).map((r) => ({
          id: r.id,
          category: r.category,
          label: r.label,
          amountMru: Number(r.amount_mru || 0),
          payMethod: r.pay_method,
          expenseDate: r.expense_date,
        }));

        const invoices = database.prepare(`
          SELECT * FROM resto_b2b_invoices
          WHERE tenant_id = ?
          ORDER BY doc_date DESC, id DESC
          LIMIT 80
        `).all(tenant.id).filter((r) => inDateRange(r.doc_date || r.created_at)).map((r) => ({
          id: r.id,
          docType: r.doc_type,
          docNumber: r.doc_number,
          clientName: r.client_name,
          docDate: r.doc_date,
          status: r.status,
          totalTtcMru: Number(r.total_ttc_mru || 0),
          paidMru: Number(r.paid_mru || 0),
          payMethod: r.pay_method,
        }));

        const auditLogs = database.prepare(`
          SELECT * FROM audit_logs
          WHERE tenant_id = ? AND COALESCE(is_training, 0) = 0
          ORDER BY created_at DESC, id DESC
          LIMIT 100
        `).all(tenant.id).filter((a) => inDateRange(a.created_at)).map((a) => ({
          id: a.id,
          actor: a.actor || 'Staff',
          action: a.action || '',
          title: a.title || '',
          subtitle: a.subtitle || '',
          entityType: a.entity_type || '',
          timeLabel: a.time_label || '',
          createdAt: a.created_at || '',
        }));

        const latestOrderAt = rawOrders.length > 0 ? rawOrders[0].created_at : null;
        const latestAuditAt = auditLogs.length > 0 ? auditLogs[0].createdAt : null;
        const lastActivityAt = [latestOrderAt, latestAuditAt].filter(Boolean).sort().reverse()[0] || null;

        return sendJson(res, 200, {
          ok: true,
          period,
          tenant: serializeTenant(tenant),
          kpis: {
            totalRevenueMru,
            ordersCount: formattedOrders.length,
            avgTicketMru: formattedOrders.length > 0 ? Math.round(totalRevenueMru / formattedOrders.length) : 0,
            totalDiscountsMru,
            totalTvaMru,
            purchasesTotalMru: purchases.reduce((s, x) => s + x.totalTtcMru, 0),
            expensesTotalMru: expenses.reduce((s, x) => s + x.amountMru, 0),
            invoicesTotalMru: invoices.reduce((s, x) => s + x.totalTtcMru, 0),
            closingsCount: closingsZ.length,
            byPaymentMethod,
            byChannel,
            lastActivityAt,
          },
          orders: formattedOrders,
          closingsZ,
          purchases,
          expenses,
          invoices,
          auditLogs,
        });
      }

      // 8. Create Tenant
      if (req.method === 'POST' && p === '/api/admin/tenants') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        if (!b.name || !b.phone || !b.username || !b.accountPassword) {
          return sendJson(res, 400, { error: 'name, phone, username and accountPassword are required' });
        }
        const pwHash = hashPassword(b.accountPassword);
        const tenantCode = b.tenantId || `FT-${1000 + Math.floor(Math.random() * 9000)}`;
        const mod = b.module || 'resto';
        const deliveryZonesJson = JSON.stringify(
          Array.isArray(b.deliveryZones)
            ? b.deliveryZones
            : (mod === 'resto' ? DEFAULT_DELIVERY_ZONES : []),
        );
        const freeDeliveryAboveMru = Number(b.freeDeliveryAboveMru ?? 1500);

        const payMethodsList =
          Array.isArray(b.payMethods) && b.payMethods.length > 0 ? b.payMethods : DEFAULT_PAY_METHODS;

        const info = database.prepare(`
          INSERT INTO tenants (
            tenant_code, name, module, sub_type, city, district, address, legal_name,
            nif, rc, phone, email, manager, default_lang, plan, billing, mrr, tills,
            days_left, status, enabled_themes, features, pay_methods, delivery_zones_json,
            free_delivery_above_mru, hardware, notes,
            username, password_hash, account_password, owner_pin,
            initial_pay_method, initial_pay_ref, initial_offline_code
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        `).run(
          tenantCode, b.name, mod, b.subType || '', b.city || 'Tevragh Zeina',
          b.district || '', b.address || '', b.legalName || '', b.nif || '', b.rc || '',
          b.phone, b.email || '', b.manager || '', b.defaultLang || 'fr',
          b.plan || 'Pro', b.billing || 'monthly', Number(b.mrr ?? 3000), Number(b.tills ?? 1),
          Number(b.daysLeft ?? 30), b.status || 'active',
          JSON.stringify(b.enabledThemes || DEFAULT_ENABLED_THEMES),
          JSON.stringify(b.features || []),
          JSON.stringify(payMethodsList),
          deliveryZonesJson,
          freeDeliveryAboveMru,
          JSON.stringify(b.hardware || []),
          b.notes || '', b.username, pwHash, String(b.accountPassword), String(b.ownerPin || '4242'),
          b.initialPayMethod || '', b.initialPayRef || '', b.initialOfflineCode || '',
        );
        const id = Number(info.lastInsertRowid);
        database.prepare(`
          INSERT INTO users (tenant_id, full_name, username, pass_hash, pin_code, role)
          VALUES (?, ?, ?, ?, ?, 'OWNER')
        `).run(id, b.manager || b.name, b.username, pwHash, String(b.ownerPin || '4242'));

        if (mod === 'commercial') {
          ensureCommercialDefaults(database, id);
        }

        if (b.initialPayMethod) {
          database.prepare(`
            INSERT INTO saas_payments (pay_code, tenant_id, method, ref, amount, status, time_label)
            VALUES (?, ?, ?, ?, ?, 'approved', ?)
          `).run(`P-${Date.now().toString().slice(-5)}`, id, b.initialPayMethod, b.initialPayRef || 'INITIAL', Number(b.mrr ?? 0), nowHM());
        }

        database.prepare(`
          INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)
        `).run(
          id,
          currentAdmin.fullName || currentAdmin.username,
          `Nouveau client · ${b.name}`,
          `Full·Tek ${b.module || 'resto'} · ${tenantCode} · ${Number(b.tills ?? 1)} caisses`,
          nowHM(),
        );

        const created = database.prepare('SELECT * FROM tenants WHERE id = ?').get(id);
        return sendJson(res, 201, serializeTenant(created, { includeSecrets: true }));
      }

      // 9. Update Tenant
      if (req.method === 'PATCH' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)$/))) {
        const id = Number(m[1]);
        const cur = database.prepare('SELECT * FROM tenants WHERE id = ?').get(id);
        if (!cur) return sendJson(res, 404, { error: 'Not found' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};

        const newPw = b.accountPassword && String(b.accountPassword).trim() !== ''
          ? String(b.accountPassword).trim()
          : cur.account_password;
        const newHash = b.accountPassword && String(b.accountPassword).trim() !== ''
          ? hashPassword(newPw)
          : cur.password_hash;

        const nextPayMethods =
          b.payMethods !== undefined
            ? JSON.stringify(
                Array.isArray(b.payMethods) && b.payMethods.length > 0
                  ? b.payMethods
                  : DEFAULT_PAY_METHODS,
              )
            : cur.pay_methods;

        database.prepare(`
          UPDATE tenants SET
            name = ?, legal_name = ?, manager = ?, phone = ?, city = ?, district = ?, nif = ?, rc = ?,
            notes = ?, username = ?, account_password = ?, password_hash = ?, owner_pin = ?,
            tills = ?, enabled_themes = ?, pay_methods = ?, updated_at = CURRENT_TIMESTAMP
          WHERE id = ?
        `).run(
          b.name ?? cur.name,
          b.legalName ?? cur.legal_name,
          b.manager ?? cur.manager,
          b.phone ?? cur.phone,
          b.city ?? cur.city,
          b.district ?? cur.district,
          b.nif ?? cur.nif,
          b.rc ?? cur.rc,
          b.notes ?? cur.notes,
          b.username ?? cur.username,
          newPw,
          newHash,
          b.ownerPin ?? cur.owner_pin,
          b.tills !== undefined ? Number(b.tills) : cur.tills,
          b.enabledThemes !== undefined ? JSON.stringify(b.enabledThemes) : cur.enabled_themes,
          nextPayMethods,
          id,
        );
        database.prepare('INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)')
          .run(id, currentAdmin.fullName || currentAdmin.username, `Modification · ${b.name ?? cur.name}`, 'M. Taha · Fiche client mise à jour', nowHM());
        const updated = database.prepare('SELECT * FROM tenants WHERE id = ?').get(id);
        return sendJson(res, 200, serializeTenant(updated, { includeSecrets: true }));
      }

      // 9b. List Tenant User Accounts
      if (req.method === 'GET' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/users$/))) {
        const tenantId = Number(m[1]);
        const cur = database.prepare('SELECT id FROM tenants WHERE id = ?').get(tenantId);
        if (!cur) return sendJson(res, 404, { error: 'Tenant not found' });
        const rows = database
          .prepare('SELECT id, tenant_id, full_name, username, pin_code, role, created_at FROM users WHERE tenant_id = ? ORDER BY id ASC')
          .all(tenantId);
        return sendJson(res, 200, {
          users: rows.map((u) => ({
            id: u.id,
            tenantId: u.tenant_id,
            fullName: u.full_name || '',
            username: u.username,
            pinCode: u.pin_code || '',
            role: u.role || 'CASHIER',
            createdAt: u.created_at || '',
          })),
        });
      }

      // 9c. Create Tenant User Account
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/users$/))) {
        const tenantId = Number(m[1]);
        const cur = database.prepare('SELECT id, name FROM tenants WHERE id = ?').get(tenantId);
        if (!cur) return sendJson(res, 404, { error: 'Tenant not found' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const username = String(b.username || '').trim().toLowerCase();
        const password = String(b.password || '').trim();
        const fullName = String(b.fullName || username).trim();
        const role = String(b.role || 'CASHIER').trim().toUpperCase();
        const pinCode = String(b.pinCode || '1234').trim();
        if (!username || !password) {
          return sendJson(res, 400, { error: 'username and password are required' });
        }
        if (password.length < 4) {
          return sendJson(res, 400, { error: 'Le mot de passe doit contenir au moins 4 caractères' });
        }
        const exists = database.prepare('SELECT id FROM users WHERE LOWER(username) = ?').get(username);
        if (exists) {
          return sendJson(res, 409, { error: `L'identifiant "${username}" est déjà utilisé` });
        }
        const pwHash = hashPassword(password);
        const info = database
          .prepare('INSERT INTO users (tenant_id, full_name, username, pass_hash, pin_code, role) VALUES (?, ?, ?, ?, ?, ?)')
          .run(tenantId, fullName, username, pwHash, pinCode, role);
        database
          .prepare('INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)')
          .run(
            tenantId,
            currentAdmin.fullName || currentAdmin.username,
            `Nouveau compte · ${username}`,
            `${fullName} (${role}) · ${cur.name}`,
            nowHM(),
          );
        const created = database
          .prepare('SELECT id, tenant_id, full_name, username, pin_code, role, created_at FROM users WHERE id = ?')
          .get(Number(info.lastInsertRowid));
        return sendJson(res, 201, {
          user: {
            id: created.id,
            tenantId: created.tenant_id,
            fullName: created.full_name || '',
            username: created.username,
            pinCode: created.pin_code || '',
            role: created.role || 'CASHIER',
            createdAt: created.created_at || '',
          },
        });
      }

      // 9d. Delete Tenant User Account (blocked if user already has movements)
      if (req.method === 'DELETE' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/users\/(\d+)$/))) {
        const tenantId = Number(m[1]);
        const userId = Number(m[2]);
        const target = database
          .prepare('SELECT id, full_name, username, role FROM users WHERE id = ? AND tenant_id = ?')
          .get(userId, tenantId);
        if (!target) return sendJson(res, 404, { error: 'User not found' });
        const countRow = database.prepare('SELECT COUNT(*) AS cnt FROM users WHERE tenant_id = ?').get(tenantId);
        if (Number(countRow.cnt) <= 1) {
          return sendJson(res, 400, { error: 'Impossible de supprimer le dernier compte de la boutique' });
        }
        const ordRow = database.prepare('SELECT COUNT(*) AS cnt FROM orders WHERE tenant_id = ? AND user_id = ? AND COALESCE(is_training, 0) = 0').get(tenantId, userId);
        const zRow = database.prepare('SELECT COUNT(*) AS cnt FROM cash_closings_z WHERE tenant_id = ? AND (user_id = ? OR LOWER(approved_by) = LOWER(?)) AND COALESCE(is_training, 0) = 0').get(tenantId, userId, target.full_name || target.username);
        const movCount = Number(ordRow?.cnt || 0) + Number(zRow?.cnt || 0);
        if (movCount > 0) {
          return sendJson(res, 409, {
            error: `Suppression impossible : le compte « ${target.full_name || target.username} » est déjà mouvementé (${movCount} opération(s)). Désactivez-le à la place.`,
            code: 'ENTITY_HAS_MOVEMENTS',
            movementsCount: movCount,
          });
        }
        database.prepare('DELETE FROM users WHERE id = ? AND tenant_id = ?').run(userId, tenantId);
        return sendJson(res, 200, { deleted: true, id: userId });
      }

      // 10. Extend Tenant License
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/extend$/))) {
        const id = Number(m[1]);
        const cur = database.prepare('SELECT * FROM tenants WHERE id = ?').get(id);
        if (!cur) return sendJson(res, 404, { error: 'Not found' });
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const days = Number(b.days || 30);
        database.prepare("UPDATE tenants SET days_left = ?, status = 'active', updated_at = CURRENT_TIMESTAMP WHERE id = ?")
          .run(cur.days_left + days, id);
        database.prepare('INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)')
          .run(id, currentAdmin.fullName || currentAdmin.username, `Licence +${days}j · ${cur.name}`, 'M. Taha · Prolongation Cloud', nowHM());
        return sendJson(res, 200, serializeTenant(database.prepare('SELECT * FROM tenants WHERE id = ?').get(id), { includeSecrets: true }));
      }

      // 11. Toggle Tenant Lock
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/toggle-lock$/))) {
        const id = Number(m[1]);
        const cur = database.prepare('SELECT * FROM tenants WHERE id = ?').get(id);
        if (!cur) return sendJson(res, 404, { error: 'Not found' });
        await readRawBody(req, standardLimit);
        const nextStatus = cur.status === 'locked' ? (cur.days_left > 5 ? 'active' : 'warn') : 'locked';
        database.prepare('UPDATE tenants SET status = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?').run(nextStatus, id);
        database.prepare('INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)')
          .run(id, currentAdmin.fullName || currentAdmin.username, `${nextStatus === 'locked' ? 'Suspension' : 'Réactivation'} · ${cur.name}`, 'M. Taha · Verrouillage distant', nowHM());
        return sendJson(res, 200, serializeTenant(database.prepare('SELECT * FROM tenants WHERE id = ?').get(id), { includeSecrets: true }));
      }

      // 11a. GET & POST /api/admin/system/backups — Rolling SQLite backups & tenant stock repair audits
      if (req.method === 'GET' && p === '/api/admin/system/backups') {
        ensureTenantRepairAuditsTable(database);
        const backups = listSqliteBackups(dbPath).map(({ fullPath, mtimeMs, ...rest }) => rest);
        const recentRepairs = database
          .prepare(`
            SELECT tra.id, tra.tenant_id, t.tenant_code AS tenant_code, t.name AS tenant_name,
                   tra.repair_uid, tra.actor, tra.reason, tra.affected_count, tra.created_at
            FROM tenant_repair_audits tra
            LEFT JOIN tenants t ON t.id = tra.tenant_id
            ORDER BY tra.id DESC
            LIMIT 50
          `)
          .all();
        return sendJson(res, 200, { ok: true, backups, recentRepairs });
      }

      if (req.method === 'POST' && p === '/api/admin/system/backups/restore-tenant') {
        const body = (await readJsonBody(req, standardLimit)) || {};
        try {
          const result = restoreTenantFromSqliteBackup(database, {
            dbPath,
            backupFilename: body.backupFilename || body.filename,
            tenantId: body.tenantId,
            tenantCode: body.tenantCode,
            dryRun: body.dryRun !== false,
            actor: body.actor || currentAdmin.fullName || currentAdmin.username,
          });
          if (!result.dryRun) {
            try {
              database
                .prepare(`
                  INSERT INTO audit_logs (
                    tenant_id, actor, action, title, subtitle, entity_type, entity_id, time_label
                  ) VALUES (?, ?, 'TENANT_SQLITE_RESTORE', ?, ?, 'sqlite_backup', ?, ?)
                `)
                .run(
                  result.tenant.id,
                  currentAdmin.fullName || currentAdmin.username,
                  `Restauration ciblée ${result.tenant.code} (${result.restoredRows} lignes)`,
                  `Source : ${result.backup.filename} · Pré-backup : ${result.preBackup?.filename || 'N/A'}`,
                  result.repairUid,
                  nowHM(),
                );
            } catch (_) {}
          }
          return sendJson(res, 200, result);
        } catch (err) {
          return sendJson(res, err?.statusCode || 400, {
            error: err?.message || 'Erreur lors de la restauration ciblée',
          });
        }
      }

      if (req.method === 'POST' && p === '/api/admin/system/backups') {
        await readRawBody(req, standardLimit);
        const backup = createSqliteBackup(database, {
          dbPath,
          reason: 'superadmin-manual',
          minIntervalMs: 0,
        });
        if (!backup) {
          return sendJson(res, 400, { error: 'Sauvegarde SQLite indisponible (base mémoire ou introuvable)' });
        }
        try {
          database
            .prepare(`
              INSERT INTO audit_logs (
                tenant_id, actor, action, title, subtitle, entity_type, entity_id, time_label
              ) VALUES (NULL, ?, 'SYSTEM_SQLITE_BACKUP', ?, ?, 'sqlite_backup', ?, ?)
            `)
            .run(
              currentAdmin.fullName || currentAdmin.username,
              `Backup SQLite manuel (${backup.filename})`,
              `${Math.round((backup.sizeBytes || 0) / 1024)} Ko · ${backup.method}`,
              backup.filename,
              nowHM(),
            );
        } catch (_) {}
        const { fullPath, mtimeMs, ...publicBackup } = backup;
        return sendJson(res, 200, { ok: true, backup: publicBackup });
      }

      // 11b. POST /api/admin/system/reset-production — Wipe all demo/operational data for a clean virgin production DB
      if (req.method === 'POST' && p === '/api/admin/system/reset-production') {
        const parsed = await readJsonBody(req, standardLimit);
        const b = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        if (b.confirm !== 'RESET_PRODUCTION_EMPTY') {
          return sendJson(res, 400, { error: 'Confirmation token RESET_PRODUCTION_EMPTY is required' });
        }
        const summary = resetDatabaseForProduction(database);
        if (pgBackup) {
          await pgBackup.pushNow(database, dbPath).catch(() => {});
        }
        return sendJson(res, 200, {
          ok: true,
          clearedTables: summary.clearedTables,
          tenants: 0,
          message: 'Base de données réinitialisée à zéro pour la production.',
        });
      }

      // 12. Issue Ed25519 Signed Offline License Code
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/offline-code$/))) {
        const id = Number(m[1]);
        const parsed = await readJsonBody(req, standardLimit);
        const opts = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
        const result = issueOfflineLicense(database, id, opts);
        database.prepare(`
          INSERT INTO audit_logs (
            tenant_id, actor, action, title, subtitle, entity_type, entity_id, time_label
          ) VALUES (?, ?, 'OFFLINE_LICENSE_ISSUE', ?, ?, 'offline_lease_token', ?, ?)
        `).run(
          id,
          currentAdmin.fullName || currentAdmin.username,
          `Code Offline ${result.code} · ${result.storeName}`,
          `+${result.days}j (grâce ${result.graceDays}j) · ${result.keyId}`,
          result.code,
          nowHM(),
        );
        return sendJson(res, 200, result);
      }

      // 13. Support Diagnostic Audit
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/support$/))) {
        const id = Number(m[1]);
        const cur = database.prepare('SELECT * FROM tenants WHERE id = ?').get(id);
        if (!cur) return sendJson(res, 404, { error: 'Not found' });
        await readRawBody(req, standardLimit);
        database.prepare('INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)')
          .run(id, currentAdmin.fullName || currentAdmin.username, `Support Sécurisé · ${cur.name}`, `Diagnostic distant ouvert (${cur.city})`, nowHM());
        return sendJson(res, 200, { ok: true });
      }

      // 14. Approve SaaS Payment
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/payments\/([^/]+)\/approve$/))) {
        const payCode = decodeURIComponent(m[1]);
        await readRawBody(req, standardLimit);
        const pay = database.prepare(`
          SELECT p.*, t.name AS tenant_name, t.days_left
          FROM saas_payments p JOIN tenants t ON t.id = p.tenant_id
          WHERE p.pay_code = ?
        `).get(payCode);
        if (!pay) return sendJson(res, 404, { error: 'Payment not found' });
        database.exec('BEGIN');
        try {
          database.prepare("UPDATE saas_payments SET status = 'approved' WHERE pay_code = ?").run(payCode);
          database.prepare("UPDATE tenants SET days_left = ?, status = 'active', updated_at = CURRENT_TIMESTAMP WHERE id = ?")
            .run(pay.days_left + 30, pay.tenant_id);
          database.prepare('INSERT INTO audit_logs (tenant_id, actor, title, subtitle, time_label) VALUES (?, ?, ?, ?, ?)')
            .run(pay.tenant_id, currentAdmin.fullName || currentAdmin.username, `Paiement ${pay.method} · ${pay.tenant_name}`, `Réf. ${pay.ref} · +${pay.amount} MRU`, nowHM());
          database.exec('COMMIT');
        } catch (e) {
          database.exec('ROLLBACK');
          throw e;
        }
        return sendJson(res, 200, { ok: true });
      }

      // 15. 1-Click Catalog CSV / XLSX / JSON Import
      if (req.method === 'POST' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/catalog\/import$/))) {
        const id = Number(m[1]);
        const rawBuffer = await readRawBody(req, catalogLimit);
        const result = importCatalog(database, id, {
          buffer: rawBuffer,
          contentType: req.headers['content-type'] || '',
          filename: url.searchParams.get('filename') || '',
          actor: currentAdmin.fullName || currentAdmin.username,
        });
        return sendJson(res, 200, result);
      }

      // 16. Read Tenant Catalog
      if (req.method === 'GET' && (m = p.match(/^\/api\/admin\/tenants\/(\d+)\/catalog$/))) {
        const id = Number(m[1]);
        const tenant = database.prepare('SELECT id FROM tenants WHERE id = ?').get(id);
        if (!tenant) return sendJson(res, 404, { error: 'Tenant not found' });

        const categories = database
          .prepare('SELECT * FROM categories WHERE tenant_id = ? ORDER BY sort_order ASC, id ASC')
          .all(id);
        const products = database
          .prepare(`
            SELECT p.*, COALESCE(c.name_fr, '') AS category_name
            FROM products p
            LEFT JOIN categories c ON c.id = p.category_id
            WHERE p.tenant_id = ?
            ORDER BY p.id ASC
          `)
          .all(id);
        return sendJson(res, 200, { ok: true, tenantId: id, categories, products });
      }

      return sendJson(res, 404, { error: 'Route not found' });
    } catch (err) {
      if (err && Number.isInteger(err.statusCode)) {
        const errBody = { error: err.message };
        if (Array.isArray(err.errors)) {
          errBody.errors = err.errors;
        }
        return sendJson(res, err.statusCode, errBody);
      }
      if (err && /UNIQUE constraint failed/i.test(err.message)) {
        return sendJson(res, 409, { error: err.message });
      }
      return sendJson(res, 500, { error: err?.message || 'Internal Server Error' });
    }
  };

  const server = http.createServer(handler);
  server.on('close', closeDb);

  const close = () =>
    new Promise((resolve) => {
      const finalize = async () => {
        if (pgBackup) {
          await pgBackup.flushAndClose(database, dbPath).catch(() => {});
        }
        closeDb();
        resolve();
      };
      if (!server.listening) {
        finalize();
        return;
      }
      server.closeAllConnections?.();
      server.close(() => {
        finalize();
      });
    });

  return { server, handler, db: database, dbPath, close };
}

async function startServer(options = {}) {
  const port = options.port !== undefined ? Number(options.port) : Number(process.env.PORT || 4000);
  const host = options.host || process.env.HOST || '0.0.0.0';
  let pgBackup = options.pgBackup || null;
  let initialNeedsPush = false;

  if (!pgBackup && !options.db && !options.dbPath && process.env.DATABASE_URL) {
    pgBackup = createPgBackupManager(process.env.DATABASE_URL);
    if (pgBackup) {
      const resolvedDbPath =
        process.env.DB_PATH || process.env.FULLTEK_DB_PATH || DEFAULT_DB_PATH;
      try {
        const { restored, hasRemoteSnapshot } =
          await pgBackup.restoreIfNeeded(resolvedDbPath);
        initialNeedsPush = !restored && !hasRemoteSnapshot;
      } catch (err) {
        console.error('[PG-SYNC] Startup restore failed:', err?.message || err);
      }
    }
  }

  const app = createApp(pgBackup ? { ...options, pgBackup } : options);
  if (pgBackup && initialNeedsPush) {
    await pgBackup.pushNow(app.db, app.dbPath).catch(() => {});
  }

  return new Promise((resolve, reject) => {
    const onError = (err) => {
      app.close().finally(() => reject(err));
    };
    app.server.once('error', onError);
    app.server.listen(port, host, () => {
      app.server.removeListener('error', onError);
      const addr = app.server.address();
      const actualPort = addr && typeof addr === 'object' ? addr.port : port;
      const displayHost = host === '0.0.0.0' ? '127.0.0.1' : host;
      if (options.quiet !== true && (require.main === module || options.logStartup === true)) {
        console.log(`Full·Tek Cloud API (SQLite WAL${pgBackup ? ' + PostgreSQL Sync' : ''}) running on http://${displayHost}:${actualPort} (DB: ${app.dbPath})`);
      }
      resolve({
        ...app,
        port: actualPort,
        url: `http://${displayHost}:${actualPort}`,
      });
    });
  });
}

if (require.main === module) {
  startServer()
    .then((app) => {
      const shutdown = () => {
        app.close().finally(() => process.exit(0));
      };
      process.once('SIGTERM', shutdown);
      process.once('SIGINT', shutdown);
    })
    .catch((err) => {
      console.error('Failed to start cloud-api server:', err);
      process.exit(1);
    });
}

module.exports = {
  createApp,
  startServer,
};
