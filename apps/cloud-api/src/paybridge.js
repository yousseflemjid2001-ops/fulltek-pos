/**
 * Full·Tek PayBridge — Confirmation Automatique Paiements Wallets Mauritanie
 * Hybride Double-Moteur :
 *  - Mode 1 : Notifications Push Android (Comptes sur Numéro de téléphone : Bankily, Bimbank, Sedad, Masrivi, Click)
 *  - Mode 2 : SMS Instantanés (Comptes Code Commerçant / Marchand qui reçoivent un SMS immédiat)
 *
 * Calibré sur les vraies notifications FR + AR de Bankily et Bimbank Mobile.
 */

const crypto = require('node:crypto');

const DEFAULT_WALLETS = ['BANKILY', 'BIMBANK', 'SEDAD', 'MASRIVI', 'CLICK'];

// In-memory state backed by SQLite table `paybridge_configs` & `paybridge_events`
function ensurePayBridgeSchema(database) {
  if (!database || typeof database.exec !== 'function') return;
  database.exec(`
    CREATE TABLE IF NOT EXISTS paybridge_configs (
      tenant_id TEXT PRIMARY KEY,
      bridge_key TEXT NOT NULL,
      enabled INTEGER NOT NULL DEFAULT 1,
      auto_validate INTEGER NOT NULL DEFAULT 0,
      wallets_json TEXT NOT NULL DEFAULT '{}',
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_paybridge_configs_key ON paybridge_configs(bridge_key);

    CREATE TABLE IF NOT EXISTS paybridge_events (
      id TEXT PRIMARY KEY,
      tenant_id TEXT NOT NULL,
      wallet TEXT NOT NULL,
      source TEXT NOT NULL,
      amount_mru REAL NOT NULL,
      sender_name TEXT NOT NULL DEFAULT '',
      sender_phone TEXT NOT NULL DEFAULT '',
      tx_ref TEXT NOT NULL DEFAULT '',
      dedup_key TEXT NOT NULL,
      raw_title TEXT NOT NULL DEFAULT '',
      raw_body TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'UNCLAIMED',
      claimed_ticket TEXT NOT NULL DEFAULT '',
      claimed_by TEXT NOT NULL DEFAULT '',
      claimed_at TEXT,
      received_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_paybridge_events_tenant_time
      ON paybridge_events(tenant_id, received_at DESC);
    CREATE UNIQUE INDEX IF NOT EXISTS idx_paybridge_events_dedup
      ON paybridge_events(tenant_id, dedup_key);
  `);
}

function defaultWalletsConfig() {
  return {
    BANKILY: { enabled: true, accountType: 'PHONE', channel: 'BOTH', label: 'Bankily' },
    BIMBANK: { enabled: true, accountType: 'PHONE', channel: 'BOTH', label: 'Bimbank' },
    SEDAD: { enabled: true, accountType: 'PHONE', channel: 'BOTH', label: 'Sedad' },
    MASRIVI: { enabled: true, accountType: 'PHONE', channel: 'BOTH', label: 'Masrivi' },
    CLICK: { enabled: true, accountType: 'PHONE', channel: 'BOTH', label: 'Click' },
  };
}

function generateBridgeKey() {
  const raw = crypto.randomBytes(6).toString('hex').toUpperCase();
  return `FTPB-${raw.slice(0, 4)}-${raw.slice(4, 8)}-${raw.slice(8, 12)}`;
}

function getOrCreateConfig(database, tenantId) {
  ensurePayBridgeSchema(database);
  const tid = String(tenantId);
  let row = database.prepare('SELECT * FROM paybridge_configs WHERE tenant_id = ?').get(tid);
  if (!row) {
    const key = generateBridgeKey();
    const now = new Date().toISOString();
    const wallets = defaultWalletsConfig();
    database
      .prepare(
        `INSERT INTO paybridge_configs (tenant_id, bridge_key, enabled, auto_validate, wallets_json, updated_at)
         VALUES (?, ?, 1, 0, ?, ?)`
      )
      .run(tid, key, JSON.stringify(wallets), now);
    row = database.prepare('SELECT * FROM paybridge_configs WHERE tenant_id = ?').get(tid);
  }
  let wallets = defaultWalletsConfig();
  try {
    const parsed = JSON.parse(row.wallets_json || '{}');
    if (parsed && typeof parsed === 'object') {
      wallets = { ...wallets, ...parsed };
    }
  } catch (_) {}
  return {
    tenantId: row.tenant_id,
    bridgeKey: row.bridge_key,
    enabled: Boolean(row.enabled),
    autoValidate: Boolean(row.auto_validate),
    wallets,
    updatedAt: row.updated_at,
  };
}

function normalizeArabicDigits(str) {
  return String(str || '').replace(/[٠-٩]/g, (d) => String('٠١٢٣٤٥٦٧٨٩'.indexOf(d)));
}

function normalizeWalletCode(raw) {
  const clean = String(raw || '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '');
  if (clean.includes('BIM')) return 'BIMBANK';
  if (clean.includes('BANKILY') || clean.includes('BPAY')) return 'BANKILY';
  if (clean.includes('SEDAD')) return 'SEDAD';
  if (clean.includes('MASRIVI')) return 'MASRIVI';
  if (clean.includes('CLICK')) return 'CLICK';
  return clean;
}

function detectWallet({ packageName = '', senderAddress = '', title = '', body = '', hintWallet = '' }) {
  const blob = `${hintWallet} ${packageName} ${senderAddress} ${title} ${body}`.toLowerCase();
  if (blob.includes('bankily') || blob.includes('بنكيلي') || blob.includes('bpm') || blob.includes('b-pay') || blob.includes('bpay')) {
    return 'BANKILY';
  }
  if (blob.includes('bimbank') || blob.includes('bim-bank') || blob.includes('بيم بنك') || blob.includes('بيمبنك') || blob.includes('bim ')) {
    return 'BIMBANK';
  }
  if (blob.includes('sedad') || blob.includes('سداد')) {
    return 'SEDAD';
  }
  if (blob.includes('masrivi') || blob.includes('مصرفي')) {
    return 'MASRIVI';
  }
  if (blob.includes('click') || blob.includes('كليك')) {
    return 'CLICK';
  }
  return '';
}

/**
 * Parse real Mauritanian Push Notifications & Merchant SMS (FR + AR).
 * Calibrated on verified screenshots:
 *  - Bankily AR:
 *      "تحويل أموال\nالمبلغ : 10 أوقية\nالمرسل : Taha Chouaib Slama, 36322225\n0926122115393709256"
 *  - Bankily FR:
 *      "Transfert d'argent\nMontant : 10 MRU\nExpediteur : AMINETOU SLAMA,37120105\n0826122115425389032"
 *  - Bimbank AR:
 *      "ENVOI\nوصلكم من طه شعيب اسلامه ( 36322225 ) مبلغ 10.0 أوقية جديدة"
 *  - Bimbank FR:
 *      "ENVOI\nVous avez reçu un transfert de 10.0 MRU de Aminetou Slama, 37120105."
 */
function parseMauritaniaWalletMessage({
  source = 'PUSH',
  packageName = '',
  senderAddress = '',
  title = '',
  body = '',
  hintWallet = '',
}) {
  const cleanTitle = normalizeArabicDigits(String(title || '').trim());
  const cleanBody = normalizeArabicDigits(String(body || '').trim());
  const fullText = `${cleanTitle}\n${cleanBody}`.trim();
  const wallet = detectWallet({ packageName, senderAddress, title: cleanTitle, body: cleanBody, hintWallet });

  if (!wallet) {
    return { ok: false, reason: 'WALLET_UNKNOWN' };
  }

  // Reject clearly outgoing notifications (merchant sending money out)
  const lower = fullText.toLowerCase();
  const isOutgoing =
    lower.includes('vous avez envoyé') ||
    lower.includes('vous avez envoye') ||
    lower.includes('transfert effectué vers') ||
    lower.includes('تم إرسال') ||
    lower.includes('لقد أرسلت') ||
    lower.includes('خصم مبلغ');
  const isIncoming =
    lower.includes('vous avez reçu') ||
    lower.includes('vous avez recu') ||
    lower.includes('reçu un transfert') ||
    lower.includes('paiement reçu') ||
    lower.includes('paiement marchand') ||
    lower.includes('expediteur') ||
    lower.includes('expéditeur') ||
    lower.includes('وصلكم') ||
    lower.includes('تم استلام') ||
    lower.includes('المرسل') ||
    lower.includes('transfert d\'argent') ||
    lower.includes('تحويل أموال');

  if (isOutgoing && !isIncoming) {
    return { ok: false, reason: 'OUTGOING_TRANSFER_IGNORED', wallet };
  }

  // 1. Extract Amount (MRU / أوقية / أوقية جديدة / UM)
  let amountMru = null;
  const amountPatterns = [
    /(?:montant|مبلغ|المبلغ)\s*[:：]?\s*([0-9][0-9\s.,]*)\s*(?:mru|um|أوقية(?:\s*جديدة)?)?/i,
    /([0-9][0-9\s.,]*)\s*(?:mru|um|أوقية\s*جديدة|أوقية)/i,
  ];
  for (const rx of amountPatterns) {
    const m = fullText.match(rx);
    if (m && m[1]) {
      const normalized = m[1].replace(/\s+/g, '').replace(',', '.');
      const v = Number(normalized);
      if (Number.isFinite(v) && v > 0 && v < 100000000) {
        amountMru = Math.round(v * 100) / 100;
        break;
      }
    }
  }

  if (amountMru === null) {
    return { ok: false, reason: 'AMOUNT_NOT_FOUND', wallet };
  }

  // 2. Extract Transaction Reference (long 12-26 digit Bankily/Sedad ID or Ref/ID token)
  let txRef = '';
  const refPatterns = [
    /(?:ref|réf|reference|id|tr|رقم\s*العملية|المرجع)\s*[:#：]?\s*([A-Z0-9-]{8,30})/i,
    /\b(\d{12,26})\b/,
  ];
  for (const rx of refPatterns) {
    const m = fullText.match(rx);
    if (m && m[1]) {
      txRef = m[1].trim();
      break;
    }
  }

  // 3. Extract Sender Phone (Mauritanian 8-digit mobile starting with 2, 3, or 4)
  let senderPhone = '';
  const phoneMatch = fullText.match(/(?:^|[^\d])([234]\d{7})(?:[^\d]|$)/);
  if (phoneMatch && phoneMatch[1]) {
    senderPhone = phoneMatch[1];
  }

  // 4. Extract Sender Name (Bankily FR/AR & Bimbank FR/AR)
  let senderName = '';
  const namePatterns = [
    /(?:exp[eé]diteur|المرسل)\s*[:：]\s*([^\n,،(]+)/i,
    /وصلكم\s+من\s+([^\n(]+?)\s*\(/i,
    /transfert\s+de\s+[0-9.,\s]+(?:mru|um)\s+de\s+([^\n,.]+)/i,
    /(?:de|from|من)\s*[:：]?\s*([A-Za-z\u0600-\u06FF][A-Za-z\u0600-\u06FF\s'-]{2,45}?)(?:\s*[,،(]|\s+[234]\d{7}|$)/i,
  ];
  for (const rx of namePatterns) {
    const m = fullText.match(rx);
    if (m && m[1]) {
      senderName = m[1].trim().replace(/\s+/g, ' ');
      break;
    }
  }

  return {
    ok: true,
    wallet,
    source: String(source || 'PUSH').toUpperCase() === 'SMS' ? 'SMS' : 'PUSH',
    amountMru,
    senderName,
    senderPhone,
    txRef,
  };
}

function rowToEventDto(row) {
  return {
    id: row.id,
    wallet: row.wallet,
    source: row.source,
    amountMru: Number(row.amount_mru || 0),
    senderName: row.sender_name || '',
    senderPhone: row.sender_phone || '',
    txRef: row.tx_ref || '',
    status: row.status || 'UNCLAIMED',
    claimedTicket: row.claimed_ticket || '',
    claimedBy: row.claimed_by || '',
    claimedAt: row.claimed_at || null,
    receivedAt: row.received_at,
  };
}

async function handlePayBridgeRoute({
  req,
  res,
  url,
  pathname,
  database,
  currentTenant,
  sendJson,
  readJsonBody,
}) {
  ensurePayBridgeSchema(database);

  // 1. PUBLIC DEVICE INGEST: POST /api/paybridge/ingest (auth via X-PayBridge-Key)
  if (req.method === 'POST' && pathname === '/api/paybridge/ingest') {
    const body = (await readJsonBody(req, 64 * 1024)) || {};
    const bridgeKey = String(
      req.headers['x-paybridge-key'] || body.bridgeKey || ''
    ).trim();
    if (!bridgeKey) {
      sendJson(res, 401, { ok: false, error: 'MISSING_BRIDGE_KEY' });
      return true;
    }
    const cfgRow = database
      .prepare('SELECT * FROM paybridge_configs WHERE bridge_key = ?')
      .get(bridgeKey);
    if (!cfgRow) {
      sendJson(res, 401, { ok: false, error: 'INVALID_BRIDGE_KEY' });
      return true;
    }
    if (!cfgRow.enabled) {
      sendJson(res, 200, { ok: false, ignored: true, reason: 'BRIDGE_DISABLED' });
      return true;
    }

    const parsed = parseMauritaniaWalletMessage({
      source: body.source || 'PUSH',
      packageName: body.packageName || '',
      senderAddress: body.senderAddress || '',
      title: body.title || '',
      body: body.body || body.text || '',
      hintWallet: body.wallet || '',
    });

    if (!parsed.ok) {
      sendJson(res, 200, { ok: false, ignored: true, reason: parsed.reason, wallet: parsed.wallet || null });
      return true;
    }

    // Check per-wallet channel policy (PUSH | SMS | BOTH)
    let walletsCfg = defaultWalletsConfig();
    try {
      walletsCfg = { ...walletsCfg, ...JSON.parse(cfgRow.wallets_json || '{}') };
    } catch (_) {}
    const wCfg = walletsCfg[parsed.wallet] || { enabled: true, channel: 'BOTH' };
    if (wCfg.enabled === false) {
      sendJson(res, 200, { ok: false, ignored: true, reason: 'WALLET_DISABLED', wallet: parsed.wallet });
      return true;
    }
    const allowedCh = String(wCfg.channel || 'BOTH').toUpperCase();
    if (allowedCh !== 'BOTH' && allowedCh !== parsed.source) {
      sendJson(res, 200, {
        ok: false,
        ignored: true,
        reason: `CHANNEL_${parsed.source}_NOT_ALLOWED_FOR_${parsed.wallet}`,
        wallet: parsed.wallet,
      });
      return true;
    }

    const nowIso = new Date().toISOString();
    const minuteBucket = Math.floor(Date.now() / 60000);
    const dedupKey = parsed.txRef
      ? `REF:${parsed.wallet}:${parsed.txRef}`
      : `SIG:${parsed.wallet}:${parsed.amountMru.toFixed(2)}:${parsed.senderPhone || parsed.senderName}:${minuteBucket}`;

    const existing = database
      .prepare('SELECT * FROM paybridge_events WHERE tenant_id = ? AND dedup_key = ?')
      .get(cfgRow.tenant_id, dedupKey);
    if (existing) {
      sendJson(res, 200, { ok: true, duplicate: true, event: rowToEventDto(existing) });
      return true;
    }

    const id = `PB-${crypto.randomBytes(6).toString('hex')}`;
    database
      .prepare(
        `INSERT INTO paybridge_events
         (id, tenant_id, wallet, source, amount_mru, sender_name, sender_phone, tx_ref, dedup_key, raw_title, raw_body, status, received_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'UNCLAIMED', ?)`
      )
      .run(
        id,
        cfgRow.tenant_id,
        parsed.wallet,
        parsed.source,
        parsed.amountMru,
        parsed.senderName,
        parsed.senderPhone,
        parsed.txRef,
        dedupKey,
        String(body.title || '').slice(0, 200),
        String(body.body || body.text || '').slice(0, 800),
        nowIso
      );

    const created = database.prepare('SELECT * FROM paybridge_events WHERE id = ?').get(id);
    sendJson(res, 201, { ok: true, event: rowToEventDto(created) });
    return true;
  }

  // 2. POS AUTHENTICATED ROUTES (/api/pos/paybridge/*)
  if (!currentTenant) return false;
  const tid = String(currentTenant.id);

  if (req.method === 'GET' && pathname === '/api/pos/paybridge/config') {
    const cfg = getOrCreateConfig(database, tid);
    sendJson(res, 200, { ok: true, config: cfg });
    return true;
  }

  if (req.method === 'POST' && pathname === '/api/pos/paybridge/config') {
    const cur = getOrCreateConfig(database, tid);
    const body = (await readJsonBody(req, 32 * 1024)) || {};
    const nextEnabled = body.enabled !== undefined ? (body.enabled ? 1 : 0) : (cur.enabled ? 1 : 0);
    const nextAuto = body.autoValidate !== undefined ? (body.autoValidate ? 1 : 0) : (cur.autoValidate ? 1 : 0);
    const nextKey = body.regenerateKey ? generateBridgeKey() : cur.bridgeKey;
    const nextWallets =
      body.wallets && typeof body.wallets === 'object'
        ? { ...cur.wallets, ...body.wallets }
        : cur.wallets;
    const now = new Date().toISOString();
    database
      .prepare(
        `UPDATE paybridge_configs
         SET bridge_key = ?, enabled = ?, auto_validate = ?, wallets_json = ?, updated_at = ?
         WHERE tenant_id = ?`
      )
      .run(nextKey, nextEnabled, nextAuto, JSON.stringify(nextWallets), now, tid);

    sendJson(res, 200, { ok: true, config: getOrCreateConfig(database, tid) });
    return true;
  }

  if (req.method === 'GET' && pathname === '/api/pos/paybridge/live') {
    const walletFilter = normalizeWalletCode(url.searchParams.get('wallet') || '');
    const expectedAmount = Number(url.searchParams.get('amount') || '0');
    const sinceSec = Math.min(3600, Math.max(15, Number(url.searchParams.get('sinceSec') || '300')));
    const cutoffIso = new Date(Date.now() - sinceSec * 1000).toISOString();

    const rows = database
      .prepare(
        `SELECT * FROM paybridge_events
         WHERE tenant_id = ? AND received_at >= ?
         ORDER BY received_at DESC LIMIT 40`
      )
      .all(tid, cutoffIso);

    const events = rows.map(rowToEventDto);
    const unclaimed = events.filter((e) => e.status === 'UNCLAIMED');
    let exactMatch = null;
    if (expectedAmount > 0) {
      exactMatch =
        unclaimed.find((e) => {
          const walletOk = !walletFilter || e.wallet === walletFilter;
          const amountOk = Math.abs(e.amountMru - expectedAmount) <= 0.51;
          return walletOk && amountOk;
        }) || null;
    }

    sendJson(res, 200, {
      ok: true,
      exactMatch,
      unclaimedCount: unclaimed.length,
      events,
    });
    return true;
  }

  if (req.method === 'POST' && pathname === '/api/pos/paybridge/claim') {
    const body = (await readJsonBody(req, 16 * 1024)) || {};
    const eventId = String(body.eventId || '').trim();
    const ticketNumber = String(body.ticketNumber || '').trim().slice(0, 60);
    const claimedBy = String(body.claimedBy || 'Caisse').trim().slice(0, 80);
    if (!eventId) {
      sendJson(res, 400, { ok: false, error: 'MISSING_EVENT_ID' });
      return true;
    }
    const now = new Date().toISOString();
    const info = database
      .prepare(
        `UPDATE paybridge_events
         SET status = 'CLAIMED', claimed_ticket = ?, claimed_by = ?, claimed_at = ?
         WHERE id = ? AND tenant_id = ? AND status = 'UNCLAIMED'`
      )
      .run(ticketNumber, claimedBy, now, eventId, tid);

    if (!info || info.changes === 0) {
      sendJson(res, 409, { ok: false, error: 'ALREADY_CLAIMED_OR_NOT_FOUND' });
      return true;
    }
    const updated = database.prepare('SELECT * FROM paybridge_events WHERE id = ?').get(eventId);
    sendJson(res, 200, { ok: true, event: rowToEventDto(updated) });
    return true;
  }

  if (req.method === 'POST' && pathname === '/api/pos/paybridge/simulate') {
    const body = (await readJsonBody(req, 16 * 1024)) || {};
    const wallet = String(body.wallet || 'BANKILY').trim().toUpperCase();
    const lang = String(body.lang || 'fr').trim().toLowerCase();
    const source = String(body.source || 'PUSH').trim().toUpperCase() === 'SMS' ? 'SMS' : 'PUSH';
    const amount = Number(body.amountMru || 10);
    const ref = `08${Date.now()}${Math.floor(Math.random() * 900 + 100)}`;

    let sampleTitle = 'Transfert d\'argent';
    let sampleBody = `Montant : ${amount} MRU\nExpediteur : CLIENT TEST,37120105\n${ref}`;
    if (wallet === 'BANKILY' && lang === 'ar') {
      sampleTitle = 'تحويل أموال';
      sampleBody = `المبلغ : ${amount} أوقية\nالمرسل : Taha Chouaib Slama, 36322225\n${ref}`;
    } else if (wallet === 'BIMBANK' && lang === 'ar') {
      sampleTitle = 'ENVOI';
      sampleBody = `وصلكم من طه شعيب اسلامه ( 36322225 ) مبلغ ${amount.toFixed(1)} أوقية جديدة`;
    } else if (wallet === 'BIMBANK') {
      sampleTitle = 'ENVOI';
      sampleBody = `Vous avez reçu un transfert de ${amount.toFixed(1)} MRU de Aminetou Slama, 37120105.`;
    } else if (wallet !== 'BANKILY') {
      sampleTitle = `${wallet} ${source}`;
      sampleBody = `Vous avez reçu ${amount} MRU de Client Test, 36322225. Ref: ${ref}`;
    }

    const parsed = parseMauritaniaWalletMessage({
      source,
      title: sampleTitle,
      body: sampleBody,
      hintWallet: wallet,
    });
    if (!parsed.ok) {
      sendJson(res, 400, { ok: false, error: parsed.reason });
      return true;
    }

    const id = `PB-${crypto.randomBytes(6).toString('hex')}`;
    const nowIso = new Date().toISOString();
    database
      .prepare(
        `INSERT INTO paybridge_events
         (id, tenant_id, wallet, source, amount_mru, sender_name, sender_phone, tx_ref, dedup_key, raw_title, raw_body, status, received_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'UNCLAIMED', ?)`
      )
      .run(
        id,
        tid,
        parsed.wallet,
        parsed.source,
        parsed.amountMru,
        parsed.senderName,
        parsed.senderPhone,
        parsed.txRef,
        `SIM:${id}`,
        sampleTitle,
        sampleBody,
        nowIso
      );
    const created = database.prepare('SELECT * FROM paybridge_events WHERE id = ?').get(id);
    sendJson(res, 201, { ok: true, event: rowToEventDto(created) });
    return true;
  }

  return false;
}

module.exports = {
  DEFAULT_WALLETS,
  ensurePayBridgeSchema,
  parseMauritaniaWalletMessage,
  handlePayBridgeRoute,
};
