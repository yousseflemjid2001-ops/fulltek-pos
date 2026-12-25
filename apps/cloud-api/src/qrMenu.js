/**
 * Full-Tek Resto — Module Menu QR Code, Commande en Ligne & Appel Serveur
 *
 * Routes Publiques (sans JWT) :
 *  - GET  /m/:tenantCode                       -> Web App Mobile Client bilingue FR/AR
 *  - GET  /public/menu/:tenantCode             -> Catalogue JSON temps reel, zones & config QR
 *  - POST /public/orders/:tenantCode           -> Creation commande QR Table / Emporter / Livraison
 *  - GET  /public/orders/:tenantCode/:code     -> Suivi temps reel statut commande client
 *  - POST /public/call-waiter/:tenantCode      -> Appel serveur / Demande d'addition depuis table
 *
 * Routes POS (JWT Tenant) :
 *  - GET  /api/pos/qr/settings                 -> Lire parametres Menu QR
 *  - PUT  /api/pos/qr/settings                 -> Sauvegarder parametres Menu QR
 *  - GET  /api/pos/qr/incoming                 -> Commandes QR en attente + appels serveur actifs
 *  - POST /api/pos/qr/orders/:code/accept      -> Accepter une commande QR dans la caisse
 *  - POST /api/pos/qr/orders/:code/reject      -> Refuser une commande QR
 *  - POST /api/pos/qr/alerts/:id/ack           -> Acquitter un appel serveur / addition
 */

const { handleAiOrderTurn, transcribeVoiceAudio } = require('./aiOrderAgent');

function parseJsonSafe(raw, fallback = []) {
  try {
    const v = JSON.parse(raw);
    return v ?? fallback;
  } catch {
    return fallback;
  }
}

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function ensureQrMenuSchema(database) {
  try {
    database.exec("ALTER TABLE tenants ADD COLUMN wallet_merchant_qr_json TEXT NOT NULL DEFAULT '{}'");
  } catch {}
  database.exec(`
    CREATE TABLE IF NOT EXISTS qr_settings (
      tenant_id INTEGER PRIMARY KEY,
      enabled INTEGER NOT NULL DEFAULT 1,
      allow_ordering INTEGER NOT NULL DEFAULT 1,
      require_pos_validation INTEGER NOT NULL DEFAULT 1,
      whatsapp_number TEXT NOT NULL DEFAULT '',
      welcome_fr TEXT NOT NULL DEFAULT 'Bienvenue ! Scannez, choisissez et commandez en un clic.',
      welcome_ar TEXT NOT NULL DEFAULT 'مرحباً بكم! تصفحوا القائمة واطلبوا بضغطة زر.',
      updated_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS qr_alerts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tenant_id INTEGER NOT NULL,
      table_name TEXT NOT NULL,
      kind TEXT NOT NULL DEFAULT 'waiter',
      note TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'OPEN',
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS qr_payment_receipts (
      order_id INTEGER PRIMARY KEY,
      tenant_id INTEGER NOT NULL,
      pay_method TEXT NOT NULL DEFAULT 'PENDING',
      payment_ref TEXT NOT NULL DEFAULT '',
      receipt_image_data TEXT NOT NULL DEFAULT '',
      verified INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS qr_order_driver (
      order_id INTEGER PRIMARY KEY,
      tenant_id INTEGER NOT NULL,
      driver_name TEXT NOT NULL DEFAULT '',
      driver_phone TEXT NOT NULL DEFAULT '',
      updated_at TEXT NOT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_qr_alerts_tenant_status
      ON qr_alerts (tenant_id, status, created_at DESC);
  `);
  // Safe additive migrations for online delivery/takeaway pause & offline watchdog
  const qrCols = database.prepare('PRAGMA table_info(qr_settings)').all().map((c) => c.name);
  const addCol = (name, defSql) => {
    if (!qrCols.includes(name)) {
      database.exec(`ALTER TABLE qr_settings ADD COLUMN ${name} ${defSql}`);
    }
  };
  addCol('allow_delivery', 'INTEGER NOT NULL DEFAULT 1');
  addCol('allow_takeaway', 'INTEGER NOT NULL DEFAULT 1');
  addCol('logo_data_url', "TEXT NOT NULL DEFAULT ''");
  addCol('pause_reason', "TEXT NOT NULL DEFAULT ''");
  addCol('auto_pause_offline_min', 'INTEGER NOT NULL DEFAULT 0');
  addCol('last_pos_heartbeat_at', "TEXT NOT NULL DEFAULT ''");
  addCol('ai_design_json', "TEXT NOT NULL DEFAULT ''");
}

const _lastHeartbeatWriteMs = new Map();
function touchPosHeartbeat(database, tenantId) {
  if (!tenantId) return;
  const now = Date.now();
  const prev = _lastHeartbeatWriteMs.get(tenantId) || 0;
  if (now - prev < 30000) return;
  _lastHeartbeatWriteMs.set(tenantId, now);
  try {
    ensureQrMenuSchema(database);
    const nowIso = new Date(now).toISOString();
    database
      .prepare('UPDATE qr_settings SET last_pos_heartbeat_at = ? WHERE tenant_id = ?')
      .run(nowIso, tenantId);
  } catch (_) {}
}

function getOrCreateQrSettings(database, tenant) {
  ensureQrMenuSchema(database);
  const row = database
    .prepare('SELECT * FROM qr_settings WHERE tenant_id = ?')
    .get(tenant.id);
  if (row) {
    const allowDelivery = row.allow_delivery == null ? true : Number(row.allow_delivery) === 1;
    const allowTakeaway = row.allow_takeaway == null ? true : Number(row.allow_takeaway) === 1;
    const pauseReason = String(row.pause_reason || '');
    const autoPauseOfflineMin = Math.max(0, Number(row.auto_pause_offline_min || 0));
    const lastPosHeartbeatAt = String(row.last_pos_heartbeat_at || '');
    let posOfflineAutoPaused = false;
    if (autoPauseOfflineMin > 0) {
      const hbTs = Date.parse(lastPosHeartbeatAt || '') || 0;
      if (!hbTs || (Date.now() - hbTs) > autoPauseOfflineMin * 60 * 1000) {
        posOfflineAutoPaused = true;
      }
    }
    return {
      enabled: Number(row.enabled) === 1,
      allowOrdering: Number(row.allow_ordering) === 1,
      requirePosValidation: Number(row.require_pos_validation) === 1,
      whatsappNumber: String(row.whatsapp_number || tenant.phone || ''),
      welcomeFr: String(row.welcome_fr || ''),
      welcomeAr: String(row.welcome_ar || ''),
      allowDelivery,
      allowTakeaway,
      pauseReason,
      autoPauseOfflineMin,
      lastPosHeartbeatAt,
      posOfflineAutoPaused,
      effectiveAllowDelivery: allowDelivery && !posOfflineAutoPaused,
      effectiveAllowTakeaway: allowTakeaway && !posOfflineAutoPaused,
      logoDataUrl: String(row.logo_data_url || ''),
      aiDesign: row.ai_design_json ? parseJsonSafe(row.ai_design_json, null) : null,
    };
  }
  const nowIso = new Date().toISOString();
  database
    .prepare(`
      INSERT OR IGNORE INTO qr_settings (tenant_id, enabled, allow_ordering, require_pos_validation, whatsapp_number, updated_at)
      VALUES (?, 1, 1, 1, ?, ?)
    `)
    .run(tenant.id, String(tenant.phone || ''), nowIso);
  return {
    enabled: true,
    allowOrdering: true,
    requirePosValidation: true,
    whatsappNumber: String(tenant.phone || ''),
    welcomeFr: 'Bienvenue ! Scannez, choisissez et commandez en un clic.',
    welcomeAr: 'مرحباً بكم! تصفحوا القائمة واطلبوا بضغطة زر.',
    allowDelivery: true,
    allowTakeaway: true,
    pauseReason: '',
    autoPauseOfflineMin: 0,
    lastPosHeartbeatAt: '',
    posOfflineAutoPaused: false,
    effectiveAllowDelivery: true,
    effectiveAllowTakeaway: true,
    logoDataUrl: '',
    aiDesign: null,
  };
}

function findTenantByCode(database, rawCode) {
  const clean = String(rawCode || '').trim();
  if (!clean) return null;
  return (
    database
      .prepare('SELECT * FROM tenants WHERE UPPER(tenant_code) = UPPER(?) LIMIT 1')
      .get(clean) ||
    database
      .prepare('SELECT * FROM tenants WHERE LOWER(username) = LOWER(?) LIMIT 1')
      .get(clean) ||
    null
  );
}

function buildPublicMenuPayload(database, tenant, DEFAULT_DELIVERY_ZONES) {
  const settings = getOrCreateQrSettings(database, tenant);
  const categories = database
    .prepare(
      'SELECT id, name_fr, name_ar, name_en, icon, image_url, sort_order FROM categories WHERE tenant_id = ? AND active = 1 ORDER BY sort_order ASC, id ASC'
    )
    .all(tenant.id)
    .map((c) => ({
      id: c.id,
      nameFr: c.name_fr,
      nameAr: c.name_ar || c.name_fr,
      nameEn: c.name_en || c.name_fr,
      icon: c.icon || '🍽',
      imageUrl: c.image_url || '',
    }));

  const products = database
    .prepare(
      `SELECT id, category_id, sku, name_fr, name_ar, name_en, price_retail, kitchen_station,
              is_out_of_stock, image_url, modifiers_json
       FROM products
       WHERE tenant_id = ? AND active = 1
       ORDER BY id ASC`
    )
    .all(tenant.id)
    .map((pr) => ({
      id: pr.id,
      categoryId: pr.category_id,
      sku: pr.sku,
      nameFr: pr.name_fr,
      nameAr: pr.name_ar || pr.name_fr,
      nameEn: pr.name_en || pr.name_fr,
      priceMru: Number(pr.price_retail || 0),
      kitchenStation: pr.kitchen_station || 'KITCHEN',
      available: Number(pr.is_out_of_stock || 0) === 0,
      imageUrl: pr.image_url || '',
      modifiers: parseJsonSafe(pr.modifiers_json, []),
    }));

  const parsedZones = parseJsonSafe(tenant.delivery_zones_json, []);
  const deliveryZones =
    Array.isArray(parsedZones) && parsedZones.length > 0
      ? parsedZones
      : DEFAULT_DELIVERY_ZONES;

  const parsedPayMethods = parseJsonSafe(tenant.pay_methods_json, []);
  const payMethods = Array.isArray(parsedPayMethods) && parsedPayMethods.length > 0
    ? parsedPayMethods
    : ['Cash', 'Bankily', 'Masrvi', 'Sedad', 'BIM-Bank', 'Click'];

  const zoneRows = database
    .prepare('SELECT id, name_fr, name_ar, zone_type, table_count, tables_json FROM dining_zones WHERE tenant_id = ? AND active = 1 ORDER BY id ASC')
    .all(tenant.id);
  const diningTables = [];
  const seenCodes = new Set();
  for (const zr of zoneRows) {
    const parsedTables = parseJsonSafe(zr.tables_json, []);
    if (Array.isArray(parsedTables) && parsedTables.length > 0) {
      for (const tb of parsedTables) {
        const code = String(tb.code || tb.name || tb.id || '').trim();
        if (code && !seenCodes.has(code.toLowerCase())) {
          seenCodes.add(code.toLowerCase());
          diningTables.push({
            code,
            zoneFr: zr.name_fr || 'Salle',
            zoneAr: zr.name_ar || zr.name_fr || 'القاعة',
            seats: Number(tb.seats || 4),
          });
        }
      }
    } else {
      const cnt = Math.max(1, Number(zr.table_count || 0));
      for (let i = 1; i <= cnt; i++) {
        const code = String(i);
        if (!seenCodes.has(code.toLowerCase())) {
          seenCodes.add(code.toLowerCase());
          diningTables.push({
            code,
            zoneFr: zr.name_fr || 'Salle',
            zoneAr: zr.name_ar || zr.name_fr || 'القاعة',
            seats: 4,
          });
        }
      }
    }
  }
  for (let i = 1; i <= 12; i++) {
    const numCode = String(i);
    if (!seenCodes.has(numCode) && !seenCodes.has('t-' + numCode.padStart(2, '0')) && !seenCodes.has('t' + numCode)) {
      seenCodes.add(numCode);
      diningTables.push({ code: numCode, zoneFr: 'Salle', zoneAr: 'القاعة', seats: 4 });
    }
  }

  return {
    tenant: {
      tenantCode: tenant.tenant_code,
      name: tenant.name,
      city: tenant.city || 'Nouakchott',
      district: tenant.district || '',
      address: tenant.address || '',
      phone: tenant.phone || '',
      freeDeliveryAboveMru: Number(tenant.free_delivery_above_mru ?? 1500),
      payMethods,
      walletMerchantQr: parseJsonSafe(tenant.wallet_merchant_qr_json, {}),
    },
    settings,
    deliveryZones,
    diningTables,
    categories,
    products,
  };
}

function renderMobileMenuHtml({ tenant, initialTable }) {
  const safeName = escapeHtml(tenant.name);
  const safeTable = escapeHtml(initialTable || '');
  const slug = encodeURIComponent(String(tenant.username || tenant.tenant_code || '').trim());

  return `<!DOCTYPE html>
<html lang="fr" dir="ltr" data-theme="dark">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no" />
  <meta name="theme-color" content="#10b981" />
  <meta name="mobile-web-app-capable" content="yes" />
  <meta name="apple-mobile-web-app-capable" content="yes" />
  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent" />
  <meta name="apple-mobile-web-app-title" content="${safeName}" />
  <link rel="manifest" href="/m/${slug}/manifest.webmanifest" />
  <link rel="icon" type="image/svg+xml" href="/m/${slug}/icon.svg" />
  <link rel="apple-touch-icon" href="/m/${slug}/icon.svg" />
  <title>${safeName} · Menu &amp; Livraison</title>
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link href="https://fonts.googleapis.com/css2?family=Cairo:wght@600;700;800;900&family=Plus+Jakarta+Sans:wght@500;600;700;800&display=swap" rel="stylesheet" />
  <style>
    :root {
      --bg: #070b14;
      --bg-hero: radial-gradient(circle at 14% 12%, rgba(245,158,11,0.24), transparent 46%),
                 radial-gradient(circle at 86% 16%, rgba(16,185,129,0.24), transparent 50%),
                 linear-gradient(165deg, #0d1629 0%, #070b14 100%);
      --surface: #10182b;
      --surface-alt: #18233d;
      --surface2: #141e35;
      --glass: rgba(9, 14, 26, 0.84);
      --border: rgba(148, 163, 184, 0.16);
      --text: #f8fafc;
      --muted: #94a3b8;
      --primary: #10b981;
      --primary-2: #059669;
      --primary-ink: #032215;
      --gold: #f59e0b;
      --danger: #ef4444;
      --shadow: 0 16px 36px rgba(0, 0, 0, 0.42);
      --ease-spring: cubic-bezier(0.34, 1.56, 0.64, 1);
      --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
    }
    [data-theme="light"] {
      --bg: #f6f8fc;
      --bg-hero: radial-gradient(circle at 14% 12%, rgba(245,158,11,0.18), transparent 46%),
                 radial-gradient(circle at 86% 16%, rgba(16,185,129,0.18), transparent 50%),
                 linear-gradient(165deg, #ffffff 0%, #edf2f8 100%);
      --surface: #ffffff;
      --surface-alt: #f1f5f9;
      --surface2: #f8fafc;
      --glass: rgba(255, 255, 255, 0.88);
      --border: rgba(15, 23, 42, 0.09);
      --text: #0f172a;
      --muted: #64748b;
      --primary: #059669;
      --primary-2: #047857;
      --primary-ink: #ffffff;
      --gold: #d97706;
      --danger: #dc2626;
      --shadow: 0 12px 28px rgba(15, 23, 42, 0.08);
    }
    * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
    html { scroll-behavior: smooth; }
    body {
      margin: 0;
      font-family: 'Plus Jakarta Sans', 'Cairo', -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif;
      background: var(--bg);
      color: var(--text);
      padding-bottom: 108px;
      transition: background 0.28s ease, color 0.28s ease;
      overflow-x: hidden;
    }
    [dir="rtl"] body { font-family: 'Cairo', 'Plus Jakarta Sans', sans-serif; }
    .shell { max-width: 860px; margin: 0 auto; }

    /* Keyframes */
    @keyframes auraFloat {
      0%, 100% { transform: translate3d(0, 0, 0) scale(1); opacity: 0.75; }
      50% { transform: translate3d(14px, -10px, 0) scale(1.08); opacity: 1; }
    }
    @keyframes livePulse {
      0% { box-shadow: 0 0 0 0 rgba(16, 185, 129, 0.65); }
      70% { box-shadow: 0 0 0 7px rgba(16, 185, 129, 0); }
      100% { box-shadow: 0 0 0 0 rgba(16, 185, 129, 0); }
    }
    @keyframes shimmerSweep {
      0% { transform: translateX(-140%) rotate(22deg); }
      45%, 100% { transform: translateX(220%) rotate(22deg); }
    }
    @keyframes cardIn {
      from { opacity: 0; transform: translateY(16px) scale(0.96); }
      to { opacity: 1; transform: translateY(0) scale(1); }
    }
    @keyframes popIn {
      0% { transform: scale(0.5); opacity: 0; }
      75% { transform: scale(1.12); opacity: 1; }
      100% { transform: scale(1); opacity: 1; }
    }
    @keyframes slideUpSpring {
      from { opacity: 0; transform: translate(-50%, 34px) scale(0.95); }
      to { opacity: 1; transform: translate(-50%, 0) scale(1); }
    }
    @keyframes cartBump {
      0% { transform: translateX(-50%) scale(1); }
      35% { transform: translateX(-50%) scale(1.045); }
      100% { transform: translateX(-50%) scale(1); }
    }
    @keyframes backdropIn {
      from { opacity: 0; }
      to { opacity: 1; }
    }
    @keyframes sheetUp {
      from { transform: translateY(100%); opacity: 0.6; }
      to { transform: translateY(0); opacity: 1; }
    }
    @keyframes toastDrop {
      from { opacity: 0; transform: translate(-50%, -18px) scale(0.94); }
      to { opacity: 1; transform: translate(-50%, 0) scale(1); }
    }

    /* Hero Header */
    .hero {
      position: relative;
      overflow: hidden;
      background: var(--bg-hero);
      border-bottom: 1px solid var(--border);
      padding: 20px 16px 18px;
    }
    .hero::before {
      content: '';
      position: absolute; top: -45px; right: -45px; width: 190px; height: 190px;
      border-radius: 50%;
      background: radial-gradient(circle, rgba(16,185,129,0.28), transparent 68%);
      pointer-events: none;
      animation: auraFloat 7s ease-in-out infinite;
    }
    .hero::after {
      content: '';
      position: absolute; bottom: -55px; left: -35px; width: 170px; height: 170px;
      border-radius: 50%;
      background: radial-gradient(circle, rgba(245,158,11,0.20), transparent 70%);
      pointer-events: none;
      animation: auraFloat 9s ease-in-out infinite reverse;
    }
    .hero-top { position: relative; z-index: 2; display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; }
    .brand { display: flex; align-items: center; gap: 13px; min-width: 0; }
    .brand-mark {
      position: relative; overflow: hidden;
      width: 54px; height: 54px; border-radius: 17px;
      background: linear-gradient(135deg, #10b981 0%, #059669 60%, #f59e0b 145%);
      display: flex; align-items: center; justify-content: center;
      font-size: 26px; color: #fff; flex-shrink: 0;
      box-shadow: 0 10px 24px rgba(16,185,129,0.36), inset 0 1px 1px rgba(255,255,255,0.4);
    }
    .brand-mark::after {
      content: '';
      position: absolute; top: -30%; left: -40%; width: 42%; height: 160%;
      background: linear-gradient(90deg, transparent, rgba(255,255,255,0.42), transparent);
      animation: shimmerSweep 4.5s ease-in-out infinite;
    }
    .brand-title {
      font-weight: 900; font-size: 20px; letter-spacing: -0.3px; line-height: 1.2;
    }
    .brand-meta {
      display: flex; align-items: center; gap: 8px; flex-wrap: wrap;
      margin-top: 5px; font-size: 12px; color: var(--muted); font-weight: 600;
    }
    .open-dot {
      display: inline-flex; align-items: center; gap: 6px;
      background: rgba(16,185,129,0.16); color: #34d399;
      padding: 3px 10px; border-radius: 999px; font-size: 11px; font-weight: 800;
      border: 1px solid rgba(16,185,129,0.32);
    }
    .open-dot::before {
      content: ''; width: 7px; height: 7px; border-radius: 50%;
      background: #10b981; animation: livePulse 2s infinite;
    }
    [data-theme="light"] .open-dot { color: #047857; }
    .hero-controls { display: flex; gap: 7px; flex-shrink: 0; }
    .pill-btn {
      background: var(--surface); color: var(--text);
      border: 1px solid var(--border); border-radius: 13px;
      padding: 8px 12px; font-weight: 800; font-size: 12px; cursor: pointer;
      box-shadow: 0 4px 12px rgba(0,0,0,0.12);
      transition: transform 0.16s var(--ease-spring), border-color 0.2s ease, background 0.2s ease;
    }
    .pill-btn:hover { border-color: var(--primary); transform: translateY(-1px); }
    .pill-btn:active { transform: scale(0.94); }
    .welcome-msg {
      position: relative; z-index: 2;
      margin: 13px 0 0; font-size: 13px; color: var(--muted); line-height: 1.5;
    }

    /* Table / Service Card */
    .table-bar {
      position: relative; z-index: 2;
      margin-top: 13px; display: flex; align-items: center; justify-content: space-between; gap: 10px;
      background: linear-gradient(135deg, rgba(16,185,129,0.16), rgba(245,158,11,0.10));
      border: 1px solid rgba(16,185,129,0.40);
      border-radius: 15px; padding: 10px 13px; flex-wrap: wrap;
      backdrop-filter: blur(10px);
    }
    .table-pill { font-weight: 900; color: var(--primary); font-size: 13.5px; }
    .table-actions { display: flex; gap: 7px; }
    .action-chip {
      background: var(--surface); color: var(--text); border: 1px solid var(--border);
      border-radius: 11px; padding: 7px 12px; font-size: 12px; font-weight: 800; cursor: pointer;
      transition: transform 0.14s var(--ease-spring), border-color 0.18s ease;
    }
    .action-chip:hover { border-color: var(--primary); transform: translateY(-1px); }
    .action-chip:active { transform: scale(0.95); }
    .action-chip.gold { border-color: rgba(245,158,11,0.55); color: var(--gold); }

    /* Quick Service Mode Switcher */
    .quick-modes {
      position: relative; z-index: 2;
      margin-top: 14px; display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px;
      background: var(--surface); padding: 5px; border-radius: 15px; border: 1px solid var(--border);
      box-shadow: inset 0 1px 3px rgba(0,0,0,0.18);
    }
    .qmode {
      border: none; background: transparent; color: var(--muted);
      padding: 9px 6px; border-radius: 11px; font-weight: 800; font-size: 12.2px; cursor: pointer;
      transition: all 0.24s var(--ease-spring);
    }
    .qmode.active {
      background: linear-gradient(135deg, var(--primary), var(--primary-2));
      color: var(--primary-ink);
      box-shadow: 0 6px 16px rgba(16,185,129,0.34);
      transform: translateY(-1px);
    }

    /* Sticky Search + Categories */
    .sticky-nav {
      position: sticky; top: 0; z-index: 30;
      background: var(--glass); backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px);
      border-bottom: 1px solid var(--border);
      padding: 11px 0 9px;
    }
    .search-wrap { padding: 0 14px 9px; position: relative; }
    .search-input {
      width: 100%; background: var(--surface); color: var(--text);
      border: 1px solid var(--border); border-radius: 15px;
      padding: 11px 15px; font-size: 14px; outline: none; font-weight: 600;
      transition: border-color 0.2s ease, box-shadow 0.2s ease;
    }
    .search-input:focus {
      border-color: var(--primary);
      box-shadow: 0 0 0 3px rgba(16,185,129,0.18);
    }
    .cats {
      display: flex; gap: 8px; overflow-x: auto; padding: 2px 14px 3px;
      scrollbar-width: none;
    }
    .cats::-webkit-scrollbar { display: none; }
    .cat-chip {
      flex-shrink: 0; background: var(--surface); color: var(--muted);
      border: 1px solid var(--border); border-radius: 999px;
      padding: 8px 15px; font-weight: 800; font-size: 12.5px; cursor: pointer;
      transition: all 0.22s var(--ease-spring);
    }
    .cat-chip:hover { border-color: rgba(16,185,129,0.45); color: var(--text); }
    .cat-chip.active {
      background: linear-gradient(135deg, var(--primary), var(--primary-2));
      color: var(--primary-ink); border-color: transparent;
      box-shadow: 0 6px 18px rgba(16,185,129,0.34);
      transform: scale(1.03);
    }

    /* Menu Grid & Editorial Cards */
    .section-title {
      padding: 16px 16px 6px; font-size: 16px; font-weight: 900;
      display: flex; align-items: center; justify-content: space-between;
      letter-spacing: -0.2px;
    }
    .section-count {
      font-size: 11.5px; color: var(--muted); font-weight: 800;
      background: var(--surface); border: 1px solid var(--border);
      padding: 3px 10px; border-radius: 999px;
    }
    .grid {
      display: grid; grid-template-columns: repeat(auto-fill, minmax(170px, 1fr));
      gap: 14px; padding: 8px 14px 20px;
    }
    .card {
      background: var(--surface); border: 1px solid var(--border);
      border-radius: 20px; overflow: hidden; display: flex; flex-direction: column;
      box-shadow: var(--shadow);
      transition: transform 0.24s var(--ease-out), border-color 0.2s ease, box-shadow 0.24s ease;
      cursor: pointer;
      animation: cardIn 0.42s var(--ease-out) both;
    }
    .card:hover {
      transform: translateY(-4px);
      border-color: rgba(16,185,129,0.42);
      box-shadow: 0 18px 40px rgba(0,0,0,0.38);
    }
    .card:active { transform: scale(0.97); }
    .card.in-cart {
      border-color: var(--primary);
      box-shadow: 0 12px 30px rgba(16,185,129,0.22);
    }
    .card.oos { opacity: 0.54; cursor: default; filter: grayscale(0.35); }
    .card.oos:hover { transform: none; }
    .card-img {
      aspect-ratio: 4 / 3; width: 100%;
      background: linear-gradient(135deg, var(--surface-alt), rgba(16,185,129,0.14));
      display: flex; align-items: center; justify-content: center;
      font-size: 44px; position: relative; overflow: hidden;
    }
    .card-img img {
      width: 100%; height: 100%; object-fit: cover; display: block;
      transition: transform 0.48s var(--ease-out);
    }
    .card:hover .card-img img { transform: scale(1.07); }
    .card-img::after {
      content: ''; position: absolute; inset: 0;
      background: linear-gradient(180deg, transparent 48%, rgba(4,8,18,0.68) 100%);
      pointer-events: none;
    }
    .price-pill {
      position: absolute; bottom: 9px; left: 9px; z-index: 2;
      background: rgba(7,11,20,0.86); color: #34d399;
      padding: 4px 10px; border-radius: 10px; font-weight: 900; font-size: 12.5px;
      border: 1px solid rgba(52,211,153,0.40);
      backdrop-filter: blur(8px);
      box-shadow: 0 4px 12px rgba(0,0,0,0.28);
    }
    [dir="rtl"] .price-pill { left: auto; right: 9px; }
    .cart-qty-pill {
      position: absolute; top: 9px; left: 9px; z-index: 2;
      background: linear-gradient(135deg, var(--primary), var(--primary-2));
      color: var(--primary-ink);
      min-width: 26px; height: 26px; padding: 0 7px; border-radius: 999px;
      display: flex; align-items: center; justify-content: center;
      font-size: 12px; font-weight: 900;
      box-shadow: 0 6px 14px rgba(16,185,129,0.45);
      animation: popIn 0.28s var(--ease-spring);
    }
    [dir="rtl"] .cart-qty-pill { left: auto; right: 9px; }
    .oos-tag {
      position: absolute; top: 9px; right: 9px; z-index: 2;
      background: rgba(239,68,68,0.95); color: #fff;
      font-size: 10px; font-weight: 900; padding: 4px 9px; border-radius: 8px;
      letter-spacing: 0.5px;
    }
    .card-body { padding: 12px; flex: 1; display: flex; flex-direction: column; justify-content: space-between; gap: 9px; }
    .card-name { font-weight: 900; font-size: 14px; line-height: 1.28; }
    .card-alt { font-size: 11.5px; color: var(--muted); margin-top: 2px; font-weight: 600; }
    .card-foot { display: flex; align-items: center; justify-content: flex-end; gap: 6px; margin-top: 2px; }
    .add-btn {
      width: 100%; background: var(--surface-alt); color: var(--primary);
      border: 1px solid rgba(16,185,129,0.42); border-radius: 12px;
      padding: 9px 10px; font-weight: 900; font-size: 12.5px; cursor: pointer;
      transition: all 0.18s var(--ease-spring);
    }
    .add-btn:hover:not(:disabled) {
      background: var(--primary); color: var(--primary-ink); border-color: transparent;
      box-shadow: 0 6px 16px rgba(16,185,129,0.3);
    }
    .add-btn:active:not(:disabled) { transform: scale(0.95); }
    .add-btn:disabled { opacity: 0.5; cursor: not-allowed; }
    .qty-box {
      width: 100%; display: flex; align-items: center; justify-content: space-between;
      background: rgba(16,185,129,0.14); border: 1px solid var(--primary);
      border-radius: 12px; padding: 3px;
      animation: popIn 0.24s var(--ease-spring);
    }
    .qty-b {
      width: 32px; height: 29px; border-radius: 9px; border: none;
      background: var(--primary); color: var(--primary-ink);
      font-weight: 900; font-size: 16px; cursor: pointer;
      transition: transform 0.14s var(--ease-spring);
    }
    .qty-b:active { transform: scale(0.86); }

    /* Floating Cart Bar */
    .cart-bar {
      position: fixed; left: 50%; transform: translateX(-50%); bottom: 16px; z-index: 40;
      width: calc(100% - 28px); max-width: 540px;
      background: linear-gradient(135deg, #10b981 0%, #059669 100%);
      color: #032215; border: 1px solid rgba(255,255,255,0.22); border-radius: 19px;
      padding: 14px 18px; display: flex; align-items: center; justify-content: space-between;
      font-weight: 900; font-size: 15px;
      box-shadow: 0 16px 40px rgba(5,150,105,0.48), 0 0 0 1px rgba(16,185,129,0.25);
      cursor: pointer;
      animation: slideUpSpring 0.36s var(--ease-spring) both;
      transition: transform 0.18s var(--ease-spring);
    }
    .cart-bar.bump { animation: cartBump 0.32s var(--ease-spring); }
    .cart-bar:active { transform: translateX(-50%) scale(0.97); }
    .cart-badge {
      background: rgba(3,34,21,0.2); padding: 4px 11px; border-radius: 999px; font-size: 13px;
    }
    .hidden { display: none !important; }

    /* Bottom Sheet Modals */
    .modal-bg {
      position: fixed; inset: 0; z-index: 60;
      background: rgba(2,6,23,0.76); backdrop-filter: blur(8px);
      display: flex; align-items: flex-end; justify-content: center;
      animation: backdropIn 0.22s ease both;
    }
    .sheet {
      width: 100%; max-width: 540px; max-height: 92vh; overflow-y: auto;
      background: var(--surface); border-top-left-radius: 26px; border-top-right-radius: 26px;
      border: 1px solid var(--border); padding: 18px;
      box-shadow: 0 -14px 48px rgba(0,0,0,0.48);
      animation: sheetUp 0.32s var(--ease-out) both;
    }
    .sheet-handle {
      width: 44px; height: 4.5px; border-radius: 999px;
      background: var(--border); margin: 0 auto 14px;
    }
    .mode-row { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-bottom: 12px; }
    .mode-btn {
      background: var(--surface-alt); color: var(--muted); border: 1px solid var(--border);
      border-radius: 12px; padding: 10px 6px; font-weight: 800; font-size: 12px; cursor: pointer;
      transition: all 0.2s var(--ease-spring);
    }
    .mode-btn.active {
      background: rgba(16,185,129,0.18); border-color: var(--primary); color: var(--primary);
      box-shadow: 0 4px 12px rgba(16,185,129,0.16);
    }
    .field {
      width: 100%; background: var(--bg); color: var(--text);
      border: 1px solid var(--border); border-radius: 13px;
      padding: 11px 13px; font-size: 13.5px; margin-bottom: 8px; outline: none;
      transition: border-color 0.2s ease, box-shadow 0.2s ease;
    }
    .field:focus { border-color: var(--primary); box-shadow: 0 0 0 3px rgba(16,185,129,0.15); }
    .cart-line {
      display: flex; align-items: center; justify-content: space-between; gap: 10px;
      padding: 10px 0; border-bottom: 1px solid var(--border);
    }
    .free-bar {
      background: rgba(245,158,11,0.12); border: 1px solid rgba(245,158,11,0.35);
      color: var(--gold); border-radius: 13px; padding: 9px 12px;
      font-size: 12px; font-weight: 800; margin-bottom: 10px;
    }
    .free-progress-track {
      height: 5px; border-radius: 999px; background: rgba(245,158,11,0.2);
      margin-top: 6px; overflow: hidden;
    }
    .free-progress-fill {
      height: 100%; border-radius: 999px;
      background: linear-gradient(90deg, #f59e0b, #10b981);
      transition: width 0.45s var(--ease-out);
    }
    .submit-btn {
      width: 100%; background: linear-gradient(135deg, #10b981, #059669);
      color: #032215; border: none; border-radius: 16px; padding: 15px;
      font-weight: 900; font-size: 15.5px; cursor: pointer; margin-top: 10px;
      box-shadow: 0 10px 26px rgba(16,185,129,0.38);
      transition: transform 0.16s var(--ease-spring), box-shadow 0.2s ease;
    }
    .submit-btn:hover:not(:disabled) { transform: translateY(-1px); box-shadow: 0 14px 30px rgba(16,185,129,0.46); }
    .submit-btn:active:not(:disabled) { transform: scale(0.98); }

    /* 4-Step Live Order Tracker */
    .tracker {
      margin: 14px 14px 4px; background: var(--surface);
      border: 1px solid rgba(16,185,129,0.45);
      border-radius: 18px; padding: 16px; box-shadow: var(--shadow);
      animation: cardIn 0.35s var(--ease-out) both;
    }
    .steps {
      display: grid; grid-template-columns: repeat(4, 1fr); gap: 6px; margin: 12px 0;
    }
    .step {
      text-align: center; font-size: 10.5px; font-weight: 800; color: var(--muted);
    }
    .step-bar {
      height: 5px; border-radius: 999px; background: var(--surface-alt); margin-bottom: 5px;
      transition: background 0.3s ease;
    }
    .step.done .step-bar { background: var(--primary); box-shadow: 0 0 10px rgba(16,185,129,0.5); }
    .step.done { color: var(--primary); }

    .toast {
      position: fixed; top: 18px; left: 50%; transform: translateX(-50%); z-index: 90;
      background: linear-gradient(135deg, #10b981, #059669); color: #032215;
      padding: 11px 18px; border-radius: 15px;
      font-weight: 900; font-size: 13px; box-shadow: 0 12px 30px rgba(0,0,0,0.42);
      max-width: 90vw; text-align: center;
      animation: toastDrop 0.3s var(--ease-spring) both;
    }
    .footer-brand {
      text-align: center; padding: 20px 14px 30px; font-size: 11.5px; color: var(--muted);
    }
    @media (prefers-reduced-motion: reduce) {
      *, *::before, *::after { animation: none !important; transition-duration: 0.01ms !important; }
    }
  </style>
</head>
<body>
  <div id="toast" class="toast hidden"></div>

  <div class="shell">
    <section class="hero">
      <div class="hero-top">
        <div class="brand">
          <div id="brandLogoMark" class="brand-mark">🍽</div>
          <div>
            <div id="restName" class="brand-title">${safeName}</div>
            <div class="brand-meta">
              <span class="open-dot" id="openBadge">● Ouvert</span>
              <span id="restSub">Menu QR · Commande directe</span>
            </div>
          </div>
        </div>
        <div class="hero-controls">
          <button id="themeBtn" class="pill-btn" onclick="toggleTheme()" title="Mode clair/sombre">☀️</button>
          <button id="langBtn" class="pill-btn" onclick="toggleLang()">العربية</button>
        </div>
      </div>

      <p id="welcomeMsg" class="welcome-msg">Bienvenue ! Découvrez notre carte fraîche du jour et commandez en un clic.</p>

      <div id="tableBar" class="table-bar ${safeTable ? '' : 'hidden'}">
        <div id="tableLabel" class="table-pill">🍽 Table : ${safeTable}</div>
        <div class="table-actions">
          <button class="action-chip gold" onclick="callWaiter('waiter')" id="btnCallWaiter">🔔 Serveur</button>
          <button class="action-chip" onclick="callWaiter('bill')" id="btnCallBill">🧾 Addition</button>
        </div>
      </div>

      <div id="quickModes" class="quick-modes ${safeTable ? 'hidden' : ''}">
        <button class="qmode ${safeTable ? '' : 'hidden'}" data-mode="dine_in" onclick="setMode('dine_in')">🍽 Sur place</button>
        <button class="qmode" data-mode="takeaway" onclick="setMode('takeaway')">🛍 Emporter</button>
        <button class="qmode active" data-mode="delivery" onclick="setMode('delivery')">🛵 Livraison</button>
      </div>
    </section>

    <div id="pauseBanner" class="hidden" style="margin:10px 0;padding:12px 14px;border-radius:12px;background:rgba(239,68,68,0.16);border:1px solid rgba(239,68,68,0.5);color:#fecaca;font-size:13px;font-weight:800;line-height:1.4;"></div>
    <div id="servicePausedOverlay" class="hidden" style="position:fixed;inset:0;z-index:99999;background:rgba(11,18,32,0.96);backdrop-filter:blur(12px);display:flex;align-items:center;justify-content:center;padding:24px;text-align:center;">
      <div style="max-width:460px;width:100%;background:linear-gradient(160deg,#16233a 0%,#0f172a 100%);border:1px solid rgba(239,68,68,0.45);border-radius:22px;padding:30px 24px;box-shadow:0 24px 60px rgba(0,0,0,0.65);color:#f8fafc;">
        <div style="width:68px;height:68px;margin:0 auto 16px;border-radius:50%;background:rgba(239,68,68,0.16);border:2px solid rgba(239,68,68,0.55);display:flex;align-items:center;justify-content:center;font-size:32px;">⏸️</div>
        <div id="pausedRestoName" style="font-size:20px;font-weight:900;letter-spacing:0.3px;margin-bottom:10px;color:#ffffff;"></div>
        <div id="pausedCustomMsg" class="hidden" style="margin:0 0 16px;padding:10px 14px;border-radius:12px;background:rgba(245,158,11,0.16);border:1px solid rgba(245,158,11,0.45);color:#fde68a;font-size:14px;font-weight:800;line-height:1.45;"></div>
        <div style="display:flex;flex-direction:column;gap:12px;margin-bottom:22px;">
          <div style="padding:10px 12px;border-radius:12px;background:rgba(255,255,255,0.05);font-size:14px;font-weight:700;line-height:1.45;color:#e2e8f0;">
            🇫🇷 Le service de commande en ligne est momentanément suspendu. Merci de réessayer plus tard.
          </div>
          <div dir="rtl" style="padding:10px 12px;border-radius:12px;background:rgba(255,255,255,0.05);font-size:15px;font-weight:800;line-height:1.55;color:#f8fafc;">
            🇲🇷 خدمة الطلب عبر الإنترنت متوقفة مؤقتاً الآن. يرجى المحاولة لاحقاً.
          </div>
          <div style="padding:10px 12px;border-radius:12px;background:rgba(255,255,255,0.05);font-size:13.5px;font-weight:700;line-height:1.45;color:#cbd5e1;">
            🇬🇧 Online ordering service is temporarily paused right now. Please try again later.
          </div>
        </div>
        <button type="button" onclick="location.reload()" style="width:100%;padding:13px 18px;border:none;border-radius:14px;background:linear-gradient(135deg,#e4572e,#f97316);color:#fff;font-size:14px;font-weight:900;cursor:pointer;">
          🔄 Actualiser · تحديث · Refresh
        </button>
      </div>
    </div>
    <div id="trackerBox" class="tracker hidden"></div>

    <div class="sticky-nav">
      <div class="search-wrap">
        <input id="searchInput" class="search-input" type="search" placeholder="🔍 Rechercher un plat, grillade, boisson..." oninput="renderGrid()" />
      </div>
      <div id="catsBar" class="cats"></div>
    </div>

    <div class="section-title">
      <span id="activeCatTitle">Notre Carte</span>
      <span id="activeCatCount" class="section-count"></span>
    </div>
    <main id="menuGrid" class="grid"></main>

    <div class="footer-brand">Propulsé par <b>Full·Tek Resto</b> · Menu QR & Commande Directe</div>
  </div>

  <button id="aiFabBtn" class="hidden" onclick="openAiModal()" style="display:none;position:fixed;right:16px;bottom:84px;z-index:55;align-items:center;gap:8px;padding:11px 16px;border-radius:999px;border:1.5px solid rgba(212,175,55,.65);background:linear-gradient(135deg,#091326,#102a4c);color:#f8fafc;font-weight:800;font-size:13px;box-shadow:0 12px 28px rgba(0,0,0,.38);cursor:pointer;">
    <span style="width:24px;height:24px;border-radius:50%;background:rgba(212,175,55,.22);color:#d4af37;display:inline-flex;align-items:center;justify-content:center;font-weight:900;font-size:12px;">AI</span>
    <span id="aiFabLabel">Commander par IA</span>
  </button>

  <!-- AI Ordering Assistant Modal (Chat + Voice) -->
  <div id="aiModal" class="modal-bg hidden" onclick="if(event.target===this) closeAiModal()">
    <div class="sheet" style="max-height:86vh;display:flex;flex-direction:column;">
      <div class="sheet-handle"></div>
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
        <div>
          <h3 id="aiModalTitle" style="margin:0;font-size:17px;font-weight:900;">Assistant Commande IA</h3>
          <div id="aiModalSub" style="font-size:11.5px;color:var(--muted);">🎙 Parlez en Hassaniya, العربية ou Français — envoi direct en caisse</div>
        </div>
        <button class="action-chip" onclick="closeAiModal()">✕</button>
      </div>
      <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px;">
        <button class="action-chip" style="font-size:11.5px;" onclick="sendAiQuick(lang==='ar'?'اقترح لي أفضل الأطباق':'Quels sont vos plats populaires ?')">Menu populaire</button>
        <button class="action-chip" style="font-size:11.5px;" onclick="sendAiQuick(lang==='ar'?'أريد الطلب للتوصيل':'Je veux commander en livraison')">Livraison</button>
        <button class="action-chip" style="font-size:11.5px;" onclick="sendAiQuick(lang==='ar'?'نعم أكد الطلب وأرسله':'Oui, valide et envoie ma commande')">Valider commande</button>
      </div>
      <div id="aiChatList" style="flex:1;min-height:220px;max-height:46vh;overflow-y:auto;padding:10px;border-radius:12px;background:rgba(15,23,42,.45);border:1px solid var(--border);display:flex;flex-direction:column;gap:8px;margin-bottom:10px;"></div>
      <div style="display:flex;gap:8px;align-items:center;">
        <button id="aiMicBtn" type="button" onclick="toggleAiVoice()" title="Parler (Micro)" style="width:42px;height:42px;border-radius:12px;border:1px solid var(--border);background:rgba(212,175,55,.16);color:#d4af37;font-weight:900;font-size:16px;cursor:pointer;flex-shrink:0;">🎙</button>
        <input id="aiMsgInput" type="text" placeholder="Ex: 2 chawarma et 1 jus table 4..." onkeydown="if(event.key==='Enter') sendAiMessage()" style="flex:1;padding:11px 12px;border-radius:12px;border:1px solid var(--border);background:var(--card);color:var(--text);font-size:13.5px;" />
        <button id="aiSendBtn" type="button" onclick="sendAiMessage()" style="padding:0 16px;height:42px;border-radius:12px;border:none;background:var(--primary);color:#fff;font-weight:900;font-size:13px;cursor:pointer;">Envoyer</button>
      </div>
    </div>
  </div>

  <button id="cartBar" class="cart-bar hidden" onclick="openCart()">
    <span id="cartCountLabel" class="cart-badge">🛒 0</span>
    <span id="cartActionLabel">Voir ma commande</span>
    <span id="cartTotalLabel">0 MRU →</span>
  </button>

  <!-- Dish Detail Sheet -->
  <div id="dishModal" class="modal-bg hidden" onclick="if(event.target===this) closeDish()">
    <div class="sheet" id="dishSheetContent"></div>
  </div>

  <!-- Checkout Cart Sheet -->
  <div id="cartModal" class="modal-bg hidden" onclick="if(event.target===this) closeCart()">
    <div class="sheet">
      <div class="sheet-handle"></div>
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:12px;">
        <h3 id="cartTitle" style="margin:0;font-size:18px;font-weight:900;">Votre commande</h3>
        <button class="action-chip" onclick="closeCart()">✕</button>
      </div>
      <div id="modeRow" class="mode-row">
        <button class="mode-btn ${safeTable ? '' : 'hidden'}" data-mode="dine_in" onclick="setMode('dine_in')">🍽 Sur place</button>
        <button class="mode-btn" data-mode="takeaway" onclick="setMode('takeaway')">🛍 Emporter</button>
        <button class="mode-btn" data-mode="delivery" onclick="setMode('delivery')">🛵 Livraison</button>
      </div>
      <div id="freeDeliveryHint" class="free-bar hidden"></div>
      <div id="tableInputWrap">
        <div id="tableSelectLabel" style="font-size:12px;font-weight:900;color:var(--gold);margin-bottom:6px;">🪑 Choisissez votre Table * :</div>
        <div id="tableQuickChips" style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:8px;max-height:110px;overflow-y:auto;"></div>
        <input id="tableInput" class="field" placeholder="N° de table * (ex: 1, T-01, Khaima 1)" value="${safeTable}" oninput="highlightActiveTableChip()" />
      </div>
      <div id="customerFields" class="hidden">
        <input id="custName" class="field" placeholder="Votre nom *" />
        <input id="custPhone" class="field" type="tel" placeholder="Téléphone / WhatsApp (ex: 46 XX XX XX) *" />
      </div>
      <div id="deliveryFields" class="hidden">
        <select id="zoneSelect" class="field" onchange="renderCartSheet()"></select>
        <input id="custAddr" class="field" placeholder="Adresse / Quartier / Repère *" />
        <div style="margin-bottom:8px;">
          <button type="button" id="shareGpsBtn" class="action-chip" style="width:100%;justify-content:center;display:flex;align-items:center;gap:6px;padding:10px 14px;border-color:rgba(16,185,129,0.45);background:rgba(16,185,129,0.12);color:var(--primary);font-size:13px;" onclick="shareMyGpsLocation()">
            📍 <span id="shareGpsLabel">Partager ma position GPS exacte</span>
          </button>
          <div id="gpsStatusBox" class="hidden" style="margin-top:6px;padding:8px 11px;border-radius:10px;background:rgba(16,185,129,0.14);border:1px solid rgba(16,185,129,0.35);font-size:12px;display:flex;justify-content:space-between;align-items:center;gap:8px;">
            <span id="gpsStatusText" style="font-weight:800;color:var(--primary);"></span>
            <div style="display:flex;gap:6px;align-items:center;">
              <a id="gpsMapLink" href="#" target="_blank" rel="noopener" style="color:var(--gold);font-weight:800;text-decoration:underline;">Google Maps ↗</a>
              <button type="button" class="action-chip" style="padding:3px 8px;font-size:11px;" onclick="clearGpsLocation()">✕</button>
            </div>
          </div>
        </div>
      </div>
      <div id="cartItemsList"></div>
      <input id="orderNote" class="field" style="margin-top:10px;" placeholder="Note cuisine globale (ex: sans piment, bien cuit...)" />

      <!-- Mode de paiement & Reçu de paiement en ligne -->
      <div style="margin-top:10px;padding:10px;border-radius:12px;border:1px solid var(--border);background:var(--surface2);">
        <div id="paySectionTitle" style="font-size:12.5px;font-weight:900;margin-bottom:8px;">💳 Paiement</div>
        <div class="mode-row" style="margin-bottom:8px;">
          <button type="button" class="mode-btn active" data-paytype="later" onclick="setPaymentType('later')" id="payLaterBtn">💵 À la livraison / caisse</button>
          <button type="button" class="mode-btn" data-paytype="online" onclick="setPaymentType('online')" id="payOnlineBtn">📱 Paiement en ligne</button>
        </div>
        <div id="onlinePayFields" class="hidden">
          <div id="merchantPayInfo" style="font-size:11.5px;color:var(--primary);font-weight:800;margin-bottom:6px;"></div>
          <select id="payWalletSelect" class="field" onchange="renderSelectedWalletMerchant()"></select>
          <div id="walletMerchantCard" class="hidden" style="margin-bottom:10px;padding:11px;border-radius:12px;border:1.5px solid rgba(16,185,129,0.5);background:rgba(16,185,129,0.10);"></div>
          <input id="payRefInput" class="field" placeholder="N° de transaction / Référence (optionnel)" />
          <label for="payReceiptFile" class="action-chip" style="width:100%;display:flex;justify-content:center;align-items:center;gap:6px;padding:10px;border:1.5px dashed rgba(16,185,129,0.55);background:rgba(16,185,129,0.10);color:var(--primary);cursor:pointer;font-size:12.5px;">
            🧾 <span id="payReceiptBtnLabel">Joindre le reçu de paiement (capture d'écran)</span>
          </label>
          <input id="payReceiptFile" type="file" accept="image/*" class="hidden" onchange="onReceiptFilePicked(event)" />
          <div id="payReceiptPreviewBox" class="hidden" style="margin-top:8px;display:flex;align-items:center;gap:10px;padding:8px;border-radius:10px;border:1px solid var(--border);background:var(--surface);">
            <img id="payReceiptThumb" src="" alt="Reçu" style="width:52px;height:52px;object-fit:cover;border-radius:8px;border:1px solid var(--border);" />
            <div style="flex:1;min-width:0;">
              <div id="payReceiptReadyLbl" style="font-size:12px;font-weight:900;color:var(--primary);">✅ Reçu joint</div>
              <div style="font-size:11px;color:var(--muted);">Sera vérifié par la caisse</div>
            </div>
            <button type="button" class="action-chip" style="padding:4px 9px;font-size:11px;" onclick="clearReceiptFile()">✕</button>
          </div>
        </div>
      </div>

      <div id="cartSummary" style="display:flex;justify-content:space-between;font-weight:900;font-size:17px;margin-top:10px;"></div>
      <button id="submitOrderBtn" class="submit-btn" onclick="submitOrder()">Confirmer la commande</button>
    </div>
  </div>

  <!-- Customer Online Receipt Modal -->
  <div id="receiptModal" class="modal-bg hidden" onclick="if(event.target===this) closeReceiptModal()">
    <div class="sheet" id="receiptSheetContent"></div>
  </div>

  <script>
    const TENANT_CODE = ${JSON.stringify(tenant.tenant_code)};
    const INITIAL_TABLE = ${JSON.stringify(initialTable || '')};
    let lang = 'fr';
    let menuData = null;
    let activeCatId = 'all';
    let cart = {}; // productId -> { qty, note }
    let serviceMode = INITIAL_TABLE ? 'dine_in' : 'delivery';
    let activeOrderCode = localStorage.getItem('ft_qr_order_' + TENANT_CODE) || '';
    let pollTimer = null;
    let deliveryGps = null; // { lat, lng, url }
    let paymentType = 'later'; // later | online
    let paymentReceiptDataUrl = '';
    let lastTrackedOrder = null;

    function setPaymentType(kind) {
      paymentType = kind === 'online' ? 'online' : 'later';
      document.querySelectorAll('[data-paytype]').forEach((b) => {
        b.classList.toggle('active', b.dataset.paytype === paymentType);
      });
      const box = document.getElementById('onlinePayFields');
      if (box) box.classList.toggle('hidden', paymentType !== 'online');
    }

    function onReceiptFilePicked(ev) {
      const file = ev?.target?.files?.[0];
      if (!file) return;
      const reader = new FileReader();
      reader.onload = () => {
        const img = new Image();
        img.onload = () => {
          const maxDim = 900;
          let w = img.width;
          let h = img.height;
          if (w > maxDim || h > maxDim) {
            if (w >= h) { h = Math.round(h * maxDim / w); w = maxDim; }
            else { w = Math.round(w * maxDim / h); h = maxDim; }
          }
          const canvas = document.createElement('canvas');
          canvas.width = w;
          canvas.height = h;
          const ctx = canvas.getContext('2d');
          ctx.drawImage(img, 0, 0, w, h);
          paymentReceiptDataUrl = canvas.toDataURL('image/jpeg', 0.72);
          document.getElementById('payReceiptThumb').src = paymentReceiptDataUrl;
          document.getElementById('payReceiptPreviewBox').classList.remove('hidden');
          document.getElementById('payReceiptBtnLabel').textContent =
            lang === 'fr' ? 'Changer le reçu joint' : 'تغيير إيصال الدفع';
        };
        img.src = reader.result;
      };
      reader.readAsDataURL(file);
    }

    function clearReceiptFile() {
      paymentReceiptDataUrl = '';
      const inp = document.getElementById('payReceiptFile');
      if (inp) inp.value = '';
      document.getElementById('payReceiptPreviewBox').classList.add('hidden');
      document.getElementById('payReceiptBtnLabel').textContent =
        lang === 'fr' ? "Joindre le reçu de paiement (capture d'écran)" : 'إرفاق إيصال الدفع (لقطة شاشة)';
    }

    function shareMyGpsLocation() {
      const btn = document.getElementById('shareGpsBtn');
      const lbl = document.getElementById('shareGpsLabel');
      if (!navigator.geolocation) {
        showToast(lang === 'fr' ? 'Géolocalisation non supportée par ce navigateur.' : 'الموقع الجغرافي غير مدعوم في هذا المتصفح');
        return;
      }
      btn.disabled = true;
      let bestPos = null;
      let watchId = null;
      let done = false;
      const startTime = Date.now();
      lbl.textContent = lang === 'fr'
        ? '🛰️ Calibration satellite GPS haute précision (3s)...'
        : '🛰️ جاري معايرة موقعك بدقة عالية عبر الأقمار الصناعية...';

      const finalizeGps = () => {
        if (done) return;
        done = true;
        if (watchId !== null) {
          try { navigator.geolocation.clearWatch(watchId); } catch {}
        }
        btn.disabled = false;
        if (!bestPos) {
          lbl.textContent = lang === 'fr' ? 'Partager ma position GPS exacte' : 'مشاركة موقعي الجغرافي GPS';
          showToast(lang === 'fr'
            ? 'Autorisez la localisation GPS dans votre navigateur ou collez un lien Maps dans Adresse.'
            : 'يرجى السماح بتحديد الموقع الجغرافي في المتصفح');
          return;
        }
        const lat = Number(bestPos.coords.latitude.toFixed(6));
        const lng = Number(bestPos.coords.longitude.toFixed(6));
        const acc = Math.max(1, Math.round(bestPos.coords.accuracy || 15));
        const url = 'https://maps.google.com/?q=' + lat + ',' + lng;
        deliveryGps = { lat, lng, accuracy: acc, url };
        lbl.textContent = lang === 'fr' ? '🔄 Recalibrer ma position GPS (±' + acc + 'm)' : '🔄 إعادة معايرة موقعي (±' + acc + 'م)';
        const box = document.getElementById('gpsStatusBox');
        box.classList.remove('hidden');
        document.getElementById('gpsStatusText').textContent =
          (lang === 'fr' ? '✅ GPS précis ±' + acc + 'm (' : '✅ موقع دقيق ±' + acc + 'م (') + lat.toFixed(5) + ', ' + lng.toFixed(5) + ')';
        document.getElementById('gpsMapLink').href = url;
        showToast(lang === 'fr' ? '📍 Position GPS haute précision (±' + acc + 'm) verrouillée !' : '📍 تم تثبيت موقعك بدقة عالية!');
      };

      watchId = navigator.geolocation.watchPosition(
        (pos) => {
          const acc = Number(pos.coords.accuracy || 9999);
          if (!bestPos || acc <= Number(bestPos.coords.accuracy || 9999)) {
            bestPos = pos;
          }
          const bestAcc = Math.max(1, Math.round(bestPos.coords.accuracy || 50));
          lbl.textContent = lang === 'fr'
            ? '🛰️ Calibration GPS en cours... (±' + bestAcc + 'm)'
            : '🛰️ معايرة GPS... (±' + bestAcc + 'م)';
          if (bestAcc <= 16 && (Date.now() - startTime) >= 1200) {
            finalizeGps();
          }
        },
        () => {
          if (bestPos) finalizeGps();
        },
        { enableHighAccuracy: true, timeout: 12000, maximumAge: 0 }
      );
      setTimeout(finalizeGps, 3800);
    }

    function clearGpsLocation() {
      deliveryGps = null;
      document.getElementById('gpsStatusBox').classList.add('hidden');
      document.getElementById('shareGpsLabel').textContent =
        lang === 'fr' ? 'Partager ma position GPS exacte' : 'مشاركة موقعي الجغرافي GPS';
    }

    function toggleTheme() {
      const root = document.documentElement;
      const next = root.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
      root.setAttribute('data-theme', next);
      document.getElementById('themeBtn').textContent = next === 'light' ? '🌙' : '☀️';
    }

    function showToast(msg) {
      const t = document.getElementById('toast');
      t.textContent = msg;
      t.classList.remove('hidden');
      setTimeout(() => t.classList.add('hidden'), 3200);
    }

    function escapeAttr(s) {
      return String(s || '').replace(/"/g, '&quot;').replace(/</g, '&lt;');
    }

    function toggleLang() {
      lang = lang === 'fr' ? 'ar' : 'fr';
      document.documentElement.lang = lang;
      document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr';
      document.getElementById('langBtn').textContent = lang === 'fr' ? 'العربية' : 'Français';
      document.getElementById('openBadge').textContent = lang === 'fr' ? '● Ouvert' : '● مفتوح الآن';
      document.getElementById('searchInput').placeholder = lang === 'fr' ? '🔍 Rechercher un plat, grillade, boisson...' : '🔍 ابحث عن طبق أو مشروب...';
      document.getElementById('btnCallWaiter').textContent = lang === 'fr' ? '🔔 Serveur' : '🔔 نداء النادل';
      document.getElementById('btnCallBill').textContent = lang === 'fr' ? '🧾 Addition' : '🧾 الحساب';
      document.getElementById('cartActionLabel').textContent = lang === 'fr' ? 'Voir ma commande' : 'عرض طلبي';
      const gpsLbl = document.getElementById('shareGpsLabel');
      if (gpsLbl) {
        gpsLbl.textContent = deliveryGps
          ? (lang === 'fr' ? 'Actualiser ma position GPS' : 'تحديث موقعي الجغرافي GPS')
          : (lang === 'fr' ? 'Partager ma position GPS exacte' : 'مشاركة موقعي الجغرافي GPS');
      }
      if (menuData?.settings) {
        document.getElementById('welcomeMsg').textContent = lang === 'ar'
          ? (menuData.settings.welcomeAr || '')
          : (menuData.settings.welcomeFr || '');
      }
      renderCats();
      renderGrid();
      renderCartBar();
    }

    function labelOf(obj) {
      return lang === 'ar' ? (obj.nameAr || obj.nameFr) : obj.nameFr;
    }
    function altLabelOf(obj) {
      const alt = lang === 'ar' ? obj.nameFr : obj.nameAr;
      return alt && alt !== labelOf(obj) ? alt : '';
    }

    async function loadMenu() {
      try {
        const res = await fetch('/public/menu/' + encodeURIComponent(TENANT_CODE));
        menuData = await res.json();
        if (!res.ok) throw new Error(menuData.error || 'Menu indisponible');
        document.getElementById('restName').textContent = menuData.tenant.name;
        document.getElementById('restSub').textContent =
          (menuData.tenant.city || 'Nouakchott') + (menuData.tenant.phone ? ' · ' + menuData.tenant.phone : '');
        const brandLogoEl = document.getElementById('brandLogoMark');
        const rawLogo = String(menuData.settings?.logoDataUrl || '').trim();
        if (brandLogoEl && (rawLogo.startsWith('data:image/') || rawLogo.startsWith('https://') || rawLogo.startsWith('http://'))) {
          brandLogoEl.style.padding = '0';
          brandLogoEl.style.overflow = 'hidden';
          brandLogoEl.style.background = '#ffffff';
          brandLogoEl.innerHTML = '<img src="' + escapeAttr(rawLogo) + '" alt="Logo" style="width:100%;height:100%;object-fit:cover;border-radius:inherit;display:block;" />';
        }
        if (menuData.settings?.welcomeFr) {
          document.getElementById('welcomeMsg').textContent = menuData.settings.welcomeFr;
        }
        // Application en direct du Design Menu IA personnalisé du restaurant
        if (menuData.settings?.aiDesign && menuData.settings.aiDesign.enabled) {
          const d = menuData.settings.aiDesign;
          const root = document.documentElement;
          root.setAttribute('data-theme', d.isDark === false ? 'light' : 'dark');
          if (d.bgHex) root.style.setProperty('--bg', d.bgHex);
          if (d.surfaceHex) {
            root.style.setProperty('--surface', d.surfaceHex);
            root.style.setProperty('--surface2', d.surfaceHex);
            root.style.setProperty('--surface-alt', d.surfaceHex);
          }
          if (d.primaryHex) {
            root.style.setProperty('--primary', d.primaryHex);
            root.style.setProperty('--primary-2', d.primaryHex);
          }
          if (d.accentHex) root.style.setProperty('--gold', d.accentHex);
          if (d.textHex) root.style.setProperty('--text', d.textHex);
          if (d.mutedHex) root.style.setProperty('--muted', d.mutedHex);
          if (d.bgHex && d.surfaceHex) {
            root.style.setProperty(
              '--bg-hero',
              'linear-gradient(165deg, ' + d.surfaceHex + ' 0%, ' + d.bgHex + ' 100%)'
            );
          }
          if (d.taglineFr && !menuData.settings?.welcomeFr) {
            document.getElementById('welcomeMsg').textContent = lang === 'ar' ? (d.taglineAr || d.taglineFr) : d.taglineFr;
          } else if (d.taglineFr) {
            document.getElementById('welcomeMsg').textContent = lang === 'ar' ? (d.taglineAr || d.taglineFr) : d.taglineFr;
          }
        }
        const zSel = document.getElementById('zoneSelect');
        zSel.innerHTML = (menuData.deliveryZones || []).map(z =>
          '<option value="' + escapeAttr(z.nameFr) + '" data-fee="' + Number(z.feeMru || 0) + '">' + escapeAttr(z.nameFr) + ' (+' + Number(z.feeMru || 0) + ' MRU)</option>'
        ).join('');
        const wSel = document.getElementById('payWalletSelect');
        if (wSel) {
          const rawMethods = Array.isArray(menuData.tenant?.payMethods) ? menuData.tenant.payMethods : [];
          const wallets = rawMethods.filter(m => !['cash', 'karni', 'especes'].includes(String(m).toLowerCase()));
          const list = wallets.length > 0 ? wallets : ['Bankily', 'Masrvi', 'Sedad', 'BIM-Bank', 'Click'];
          wSel.innerHTML = list.map(w => '<option value="' + escapeAttr(w) + '">📱 ' + escapeAttr(w) + '</option>').join('');
        }
        const mInfo = document.getElementById('merchantPayInfo');
        if (mInfo) {
          mInfo.textContent = lang === 'fr'
            ? 'Choisissez votre portefeuille pour afficher le numéro marchand :'
            : 'اختر المحفظة لعرض رقم التاجر مباشرة:';
        }
        renderSelectedWalletMerchant();
        renderTableQuickChips();
        renderCats();
        renderGrid();
        applyOnlineChannelGuards();
        setMode(serviceMode);
        if (activeOrderCode) pollOrderStatus();
      } catch (e) {
        document.getElementById('menuGrid').innerHTML = '<p style="padding:24px;color:#ef4444;font-weight:800;">' + escapeAttr(e.message) + '</p>';
      }
    }

    function renderSelectedWalletMerchant() {
      const card = document.getElementById('walletMerchantCard');
      const sel = document.getElementById('payWalletSelect');
      if (!card || !sel || !menuData) return;
      const wallet = String(sel.value || 'Bankily').trim();
      const map = (menuData.tenant && typeof menuData.tenant.walletMerchantQr === 'object')
        ? menuData.tenant.walletMerchantQr
        : {};
      const normKey = wallet.toUpperCase().replace(/[^A-Z0-9]/g, '');
      let cfg = map[wallet.toUpperCase()] || map[normKey] || null;
      if (!cfg) {
        for (const [k, v] of Object.entries(map)) {
          if (k.toUpperCase().replace(/[^A-Z0-9]/g, '') === normKey) {
            cfg = v;
            break;
          }
        }
      }
      const accountNumber = String(cfg?.accountNumber || menuData.tenant?.phone || '').trim();
      const accountHolder = String(cfg?.accountHolder || menuData.tenant?.name || '').trim();
      const qrImg = String(cfg?.qrImageDataUrl || '').trim();
      if (!accountNumber && !qrImg) {
        card.classList.add('hidden');
        card.innerHTML = '';
        return;
      }
      card.classList.remove('hidden');
      const copyLbl = lang === 'fr' ? '📋 Copier' : '📋 نسخ';
      const sendHint = lang === 'fr'
        ? 'Envoyez le montant sur ce compte ' + escapeAttr(wallet) + ' puis joignez le reçu :'
        : 'أرسل المبلغ إلى حساب ' + escapeAttr(wallet) + ' ثم أرفق الإيصال:';
      card.innerHTML =
        '<div style="font-size:11.5px;color:var(--muted);font-weight:700;margin-bottom:6px;">' + sendHint + '</div>' +
        (accountNumber
          ? '<div style="display:flex;align-items:center;justify-content:space-between;gap:8px;background:var(--surface);padding:9px 11px;border-radius:10px;border:1px solid var(--border);">' +
              '<div>' +
                '<div style="font-size:17px;font-weight:900;letter-spacing:1px;color:var(--primary);">📱 ' + escapeAttr(accountNumber) + '</div>' +
                (accountHolder ? '<div style="font-size:11.5px;color:var(--muted);font-weight:700;">' + escapeAttr(accountHolder) + '</div>' : '') +
              '</div>' +
              '<button type="button" class="action-chip" style="padding:7px 11px;font-size:12px;font-weight:900;background:var(--primary);color:#04130d;border-color:var(--primary);" onclick="copyMerchantNumber(\\'' + escapeAttr(accountNumber).replace(/'/g, '') + '\\', this)">' + copyLbl + '</button>' +
            '</div>'
          : '') +
        (qrImg
          ? '<div style="margin-top:8px;text-align:center;"><img src="' + escapeAttr(qrImg) + '" alt="QR ' + escapeAttr(wallet) + '" style="max-width:170px;max-height:170px;border-radius:10px;border:2px solid var(--border);background:#fff;padding:4px;" /></div>'
          : '');
    }

    function copyMerchantNumber(num, btn) {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(num).then(() => {
          if (btn) {
            const old = btn.textContent;
            btn.textContent = lang === 'fr' ? '✅ Copié' : '✅ تم النسخ';
            setTimeout(() => { btn.textContent = old; }, 1800);
          }
          showToast(lang === 'fr' ? 'Numéro copié : ' + num : 'تم نسخ الرقم: ' + num);
        }).catch(() => {});
      }
    }

    function renderTableQuickChips() {
      const box = document.getElementById('tableQuickChips');
      if (!box) return;
      const list = Array.isArray(menuData?.diningTables) && menuData.diningTables.length > 0
        ? menuData.diningTables
        : Array.from({ length: 12 }, (_, i) => ({ code: String(i + 1) }));
      const cur = (document.getElementById('tableInput')?.value || '').trim().toLowerCase();
      box.innerHTML = list.map(t => {
        const code = String(t.code || '').trim();
        const isNum = /^\\d+$/.test(code);
        const label = isNum ? ((lang === 'fr' ? 'Table ' : 'طاولة ') + code) : code;
        const active = cur === code.toLowerCase() || (isNum && cur === ('table ' + code).toLowerCase());
        return '<button type="button" class="action-chip ' + (active ? 'gold' : '') + '" data-table-code="' + escapeAttr(code) + '" style="padding:6px 11px;font-size:12px;font-weight:900;' + (active ? 'background:var(--primary);color:#04130d;border-color:var(--primary);' : '') + '" onclick="pickTableChip(this.dataset.tableCode)">🪑 ' + escapeAttr(label) + '</button>';
      }).join('');
    }

    function pickTableChip(code) {
      const inp = document.getElementById('tableInput');
      if (inp) inp.value = code;
      renderTableQuickChips();
    }

    function highlightActiveTableChip() {
      renderTableQuickChips();
    }

    function renderCats() {
      if (!menuData) return;
      const bar = document.getElementById('catsBar');
      const allLabel = (lang === 'fr' ? '🍽 Tout' : '🍽 الكل') + ' (' + menuData.products.length + ')';
      let html = '<button class="cat-chip ' + (activeCatId === 'all' ? 'active' : '') + '" onclick="selectCat(\\'all\\')">' + allLabel + '</button>';
      for (const c of menuData.categories) {
        const cnt = menuData.products.filter(p => String(p.categoryId) === String(c.id)).length;
        html += '<button class="cat-chip ' + (String(activeCatId) === String(c.id) ? 'active' : '') + '" onclick="selectCat(' + c.id + ')">' + (c.icon || '') + ' ' + escapeAttr(labelOf(c)) + ' (' + cnt + ')</button>';
      }
      bar.innerHTML = html;
    }

    function selectCat(id) {
      activeCatId = id;
      renderCats();
      renderGrid();
    }

    function renderGrid() {
      if (!menuData) return;
      const q = (document.getElementById('searchInput').value || '').trim().toLowerCase();
      const allowOrder = menuData.settings?.allowOrdering !== false;
      const items = menuData.products.filter(p => {
        if (activeCatId !== 'all' && String(p.categoryId) !== String(activeCatId)) return false;
        if (!q) return true;
        return (p.nameFr || '').toLowerCase().includes(q) || (p.nameAr || '').toLowerCase().includes(q);
      });
      const activeCat = menuData.categories.find(c => String(c.id) === String(activeCatId));
      document.getElementById('activeCatTitle').textContent = activeCat
        ? labelOf(activeCat)
        : (lang === 'fr' ? 'Notre Carte' : 'القائمة الكاملة');
      document.getElementById('activeCatCount').textContent = items.length + (lang === 'fr' ? ' plat(s)' : ' صنف');

      const grid = document.getElementById('menuGrid');
      if (items.length === 0) {
        grid.innerHTML = '<div style="grid-column:1/-1;text-align:center;color:var(--muted);padding:36px;font-weight:700;">' + (lang === 'fr' ? 'Aucun article trouvé.' : 'لا توجد نتائج') + '</div>';
        return;
      }
      grid.innerHTML = items.map((p, idx) => {
        const entry = cart[p.id];
        const qty = entry ? entry.qty : 0;
        const imgHtml = p.imageUrl ? '<img src="' + escapeAttr(p.imageUrl) + '" alt="" loading="lazy" />' : '🍽';
        const oosTag = !p.available ? '<span class="oos-tag">' + (lang === 'fr' ? 'ÉPUISÉ' : 'نفذ') + '</span>' : '';
        const qtyPill = (p.available && qty > 0) ? '<span class="cart-qty-pill">' + qty + '</span>' : '';
        const alt = altLabelOf(p);
        const delayMs = Math.min(idx, 10) * 32;
        let actionHtml = '';
        if (allowOrder) {
          if (qty > 0) {
            actionHtml = '<div class="qty-box" onclick="event.stopPropagation()"><button class="qty-b" onclick="changeQty(' + p.id + ',-1)">−</button><b>' + qty + '</b><button class="qty-b" onclick="changeQty(' + p.id + ',1)">+</button></div>';
          } else {
            actionHtml = '<button class="add-btn" ' + (!p.available ? 'disabled' : '') + ' onclick="event.stopPropagation();changeQty(' + p.id + ',1)">' + (lang === 'fr' ? '+ Ajouter' : '+ إضافة') + '</button>';
          }
        }
        return '<div class="card ' + (!p.available ? 'oos' : (qty > 0 ? 'in-cart' : '')) + '" style="animation-delay:' + delayMs + 'ms;" onclick="' + (p.available ? 'openDish(' + p.id + ')' : '') + '">' +
          '<div class="card-img">' + imgHtml + qtyPill + oosTag + '<span class="price-pill">' + Number(p.priceMru).toFixed(0) + ' MRU</span></div>' +
          '<div class="card-body">' +
            '<div><div class="card-name">' + escapeAttr(labelOf(p)) + '</div>' +
            (alt ? '<div class="card-alt">' + escapeAttr(alt) + '</div>' : '') + '</div>' +
            '<div class="card-foot">' + actionHtml + '</div>' +
          '</div></div>';
      }).join('');
    }

    function openDish(prodId) {
      if (!menuData || menuData.settings?.allowOrdering === false) return;
      const p = menuData.products.find(x => String(x.id) === String(prodId));
      if (!p || !p.available) return;
      const existing = cart[p.id] || { qty: 1, note: '' };
      const imgHtml = p.imageUrl
        ? '<img src="' + escapeAttr(p.imageUrl) + '" style="width:100%;height:190px;object-fit:cover;border-radius:16px;margin-bottom:12px;" />'
        : '';
      document.getElementById('dishSheetContent').innerHTML =
        '<div class="sheet-handle"></div>' + imgHtml +
        '<div style="display:flex;justify-content:space-between;align-items:flex-start;gap:10px;">' +
          '<div><h3 style="margin:0;font-size:19px;font-weight:900;">' + escapeAttr(labelOf(p)) + '</h3>' +
          '<div style="color:var(--muted);font-size:13px;margin-top:2px;">' + escapeAttr(altLabelOf(p)) + '</div></div>' +
          '<div style="font-weight:900;font-size:18px;color:var(--primary);white-space:nowrap;">' + Number(p.priceMru).toFixed(0) + ' MRU</div>' +
        '</div>' +
        '<input id="dishNoteInput" class="field" style="margin-top:14px;" placeholder="' + (lang === 'fr' ? 'Instruction cuisine (ex: sans oignons, bien cuit...)' : 'ملاحظة للمطبخ (بدون بصل...)') + '" value="' + escapeAttr(existing.note || '') + '" />' +
        '<button class="submit-btn" onclick="saveDishFromModal(' + p.id + ')">' + (lang === 'fr' ? 'Ajouter au panier · ' : 'أضف إلى السلة · ') + Number(p.priceMru).toFixed(0) + ' MRU</button>';
      document.getElementById('dishModal').classList.remove('hidden');
    }

    function closeDish() {
      document.getElementById('dishModal').classList.add('hidden');
    }

    function saveDishFromModal(prodId) {
      const note = (document.getElementById('dishNoteInput')?.value || '').trim();
      const cur = cart[prodId];
      cart[prodId] = { qty: cur ? cur.qty + 1 : 1, note };
      closeDish();
      renderGrid();
      renderCartBar();
    }

    function changeQty(prodId, delta) {
      const cur = cart[prodId] || { qty: 0, note: '' };
      const next = cur.qty + delta;
      if (next <= 0) delete cart[prodId];
      else cart[prodId] = { qty: next, note: cur.note };
      renderGrid();
      renderCartBar();
      if (!document.getElementById('cartModal').classList.contains('hidden')) renderCartSheet();
    }

    function cartSubtotal() {
      if (!menuData) return 0;
      let sum = 0;
      for (const [id, entry] of Object.entries(cart)) {
        const pr = menuData.products.find(p => String(p.id) === String(id));
        if (pr) sum += pr.priceMru * entry.qty;
      }
      return sum;
    }

    function renderCartBar() {
      const count = Object.values(cart).reduce((a, b) => a + b.qty, 0);
      const bar = document.getElementById('cartBar');
      if (count <= 0) { bar.classList.add('hidden'); return; }
      bar.classList.remove('hidden');
      bar.classList.remove('bump');
      void bar.offsetWidth;
      bar.classList.add('bump');
      document.getElementById('cartCountLabel').textContent = '🛒 ' + count;
      document.getElementById('cartTotalLabel').textContent = cartSubtotal().toFixed(0) + ' MRU →';
    }

    function applyOnlineChannelGuards() {
      const s = menuData?.settings || {};
      const canDeliv = s.effectiveAllowDelivery !== false;
      const canTake = s.effectiveAllowTakeaway !== false;
      document.querySelectorAll('[data-mode="delivery"]').forEach(b => {
        b.style.display = canDeliv ? '' : 'none';
      });
      document.querySelectorAll('[data-mode="takeaway"]').forEach(b => {
        b.style.display = canTake ? '' : 'none';
      });
      if (serviceMode === 'delivery' && !canDeliv) {
        serviceMode = canTake ? 'takeaway' : 'dine_in';
      } else if (serviceMode === 'takeaway' && !canTake) {
        serviceMode = canDeliv ? 'delivery' : 'dine_in';
      }
      const overlay = document.getElementById('servicePausedOverlay');
      const fullServiceSuspended = (!INITIAL_TABLE && !canDeliv && !canTake) || s.enabled === false;
      if (overlay) {
        if (fullServiceSuspended) {
          const rn = document.getElementById('pausedRestoName');
          if (rn) rn.textContent = (menuData?.tenant?.name || 'Full·Tek Resto');
          const cm = document.getElementById('pausedCustomMsg');
          const customReason = (s.pauseReason || '').trim();
          if (cm) {
            if (customReason) {
              cm.textContent = customReason;
              cm.classList.remove('hidden');
            } else {
              cm.classList.add('hidden');
            }
          }
          overlay.classList.remove('hidden');
          overlay.style.display = 'flex';
          document.body.style.overflow = 'hidden';
        } else {
          overlay.classList.add('hidden');
          overlay.style.display = 'none';
          document.body.style.overflow = '';
        }
      }
      const banner = document.getElementById('pauseBanner');
      if (banner) {
        const pausedParts = [];
        if (!canDeliv) pausedParts.push('🛵 Livraison');
        if (!canTake) pausedParts.push('🛍 Emporter');
        if (pausedParts.length > 0) {
          const customReason = (s.pauseReason || '').trim();
          const defaultReason = s.posOfflineAutoPaused
            ? 'Restaurant momentanément hors-ligne (connexion interrompue). Merci de réessayer dans quelques instants.'
            : (pausedParts.join(' & ') + ' momentanément suspendu(s).');
          banner.textContent = '⏸️ ' + (customReason || defaultReason);
          banner.classList.remove('hidden');
        } else {
          banner.classList.add('hidden');
        }
      }
    }

    function setMode(m) {
      const s = menuData?.settings || {};
      if (m === 'delivery' && s.effectiveAllowDelivery === false) return;
      if (m === 'takeaway' && s.effectiveAllowTakeaway === false) return;
      serviceMode = m;
      document.querySelectorAll('.mode-btn, .qmode').forEach(b => b.classList.toggle('active', b.dataset.mode === m));
      document.getElementById('tableInputWrap').classList.toggle('hidden', m !== 'dine_in');
      document.getElementById('customerFields').classList.toggle('hidden', m === 'dine_in');
      document.getElementById('deliveryFields').classList.toggle('hidden', m !== 'delivery');
      if (!document.getElementById('cartModal').classList.contains('hidden')) renderCartSheet();
    }

    function openCart() {
      document.getElementById('cartModal').classList.remove('hidden');
      renderCartSheet();
    }
    function closeCart() {
      document.getElementById('cartModal').classList.add('hidden');
    }

    function currentDeliveryFee() {
      if (serviceMode !== 'delivery') return 0;
      const sel = document.getElementById('zoneSelect');
      const opt = sel.options[sel.selectedIndex];
      const fee = opt ? Number(opt.dataset.fee || 0) : 0;
      const freeAbove = Number(menuData?.tenant?.freeDeliveryAboveMru || 0);
      if (freeAbove > 0 && cartSubtotal() >= freeAbove) return 0;
      return fee;
    }

    function renderCartSheet() {
      if (!menuData) return;
      const list = document.getElementById('cartItemsList');
      const entries = Object.entries(cart);
      if (entries.length === 0) { closeCart(); return; }

      const freeBox = document.getElementById('freeDeliveryHint');
      const freeAbove = Number(menuData?.tenant?.freeDeliveryAboveMru || 0);
      if (serviceMode === 'delivery' && freeAbove > 0) {
        const sub = cartSubtotal();
        const diff = freeAbove - sub;
        const pct = Math.max(0, Math.min(100, (sub / freeAbove) * 100));
        freeBox.classList.remove('hidden');
        const msg = diff <= 0
          ? (lang === 'fr' ? '🎉 Livraison GRATUITE débloquée !' : '🎉 توصيل مجاني!')
          : (lang === 'fr' ? '🛵 Plus que ' + diff.toFixed(0) + ' MRU pour la livraison gratuite !' : '🛵 أضف ' + diff.toFixed(0) + ' أوقية للتوصيل المجاني!');
        freeBox.innerHTML = '<div>' + msg + '</div><div class="free-progress-track"><div class="free-progress-fill" style="width:' + pct.toFixed(0) + '%"></div></div>';
      } else {
        freeBox.classList.add('hidden');
      }

      list.innerHTML = entries.map(([id, entry]) => {
        const pr = menuData.products.find(p => String(p.id) === String(id));
        if (!pr) return '';
        return '<div class="cart-line">' +
          '<div><b>' + entry.qty + 'x ' + escapeAttr(labelOf(pr)) + '</b>' +
          (entry.note ? '<div style="font-size:11.5px;color:var(--gold);">📝 ' + escapeAttr(entry.note) + '</div>' : '') +
          '<div style="font-size:12px;color:var(--muted);">' + (pr.priceMru * entry.qty).toFixed(0) + ' MRU</div></div>' +
          '<div style="display:flex;gap:6px;"><button class="qty-b" onclick="changeQty(' + pr.id + ',-1)">−</button><button class="qty-b" onclick="changeQty(' + pr.id + ',1)">+</button></div>' +
        '</div>';
      }).join('');
      const fee = currentDeliveryFee();
      const total = cartSubtotal() + fee;
      document.getElementById('cartSummary').innerHTML =
        '<span>' + (lang === 'fr' ? 'Total à payer' : 'الإجمالي') + (fee > 0 ? ' (incl. +' + fee + ' MRU)' : '') + '</span><span style="color:var(--primary);">' + total.toFixed(0) + ' MRU</span>';
    }

    async function submitOrder() {
      const btn = document.getElementById('submitOrderBtn');
      const items = Object.entries(cart).map(([productId, entry]) => ({
        productId: Number(productId),
        qty: entry.qty,
        note: entry.note || '',
      }));
      if (items.length === 0) return;
      const tableName = (document.getElementById('tableInput').value || '').trim();
      const customerName = (document.getElementById('custName').value || '').trim();
      const customerPhone = (document.getElementById('custPhone').value || '').trim();
      const deliveryZone = document.getElementById('zoneSelect').value || '';
      const rawAddr = (document.getElementById('custAddr').value || '').trim();
      const deliveryGpsUrl = (serviceMode === 'delivery' && deliveryGps && deliveryGps.url) ? deliveryGps.url : '';
      const deliveryAddress = (serviceMode === 'delivery' && deliveryGpsUrl)
        ? (rawAddr ? (rawAddr.includes(deliveryGpsUrl) ? rawAddr : rawAddr + ' · 📍 GPS: ' + deliveryGpsUrl) : '📍 GPS: ' + deliveryGpsUrl)
        : rawAddr;
      const notes = (document.getElementById('orderNote').value || '').trim();
      const payMethod = paymentType === 'online'
        ? (document.getElementById('payWalletSelect')?.value || 'Bankily')
        : 'PENDING';
      const paymentRef = paymentType === 'online'
        ? (document.getElementById('payRefInput')?.value || '').trim()
        : '';

      if (serviceMode === 'dine_in' && !tableName) {
        showToast(lang === 'fr'
          ? '🪑 Veuillez sélectionner ou saisir votre numéro de table.'
          : '🪑 يرجى اختيار أو إدخال رقم الطاولة.');
        return;
      }
      if (serviceMode !== 'dine_in' && (!customerName || !customerPhone)) {
        showToast(lang === 'fr' ? 'Nom et téléphone requis.' : 'الاسم ورقم الهاتف مطلوبان');
        return;
      }
      if (paymentType === 'online' && !paymentRef && !paymentReceiptDataUrl) {
        showToast(lang === 'fr'
          ? 'Veuillez joindre la capture du reçu ou saisir le N° de transaction.'
          : 'يرجى إرفاق صورة إيصال الدفع أو إدخال رقم العملية.');
        return;
      }
      btn.disabled = true;
      btn.textContent = lang === 'fr' ? 'Envoi en cours...' : 'جاري الإرسال...';
      try {
        const res = await fetch('/public/orders/' + encodeURIComponent(TENANT_CODE), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            serviceMode,
            tableName,
            customerName,
            customerPhone,
            deliveryZone,
            deliveryAddress,
            deliveryLat: deliveryGps ? deliveryGps.lat : undefined,
            deliveryLng: deliveryGps ? deliveryGps.lng : undefined,
            deliveryGpsUrl: deliveryGpsUrl || undefined,
            payMethod,
            paymentRef,
            paymentReceiptDataUrl: paymentType === 'online' ? paymentReceiptDataUrl : '',
            notes,
            items,
          }),
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Erreur envoi');
        cart = {};
        clearReceiptFile();
        setPaymentType('later');
        if (document.getElementById('payRefInput')) document.getElementById('payRefInput').value = '';
        activeOrderCode = data.orderCode;
        localStorage.setItem('ft_qr_order_' + TENANT_CODE, activeOrderCode);
        closeCart();
        renderGrid();
        renderCartBar();
        showToast(lang === 'fr' ? '✅ Commande envoyée ! N° ' + activeOrderCode : '✅ تم إرسال طلبك! ' + activeOrderCode);
        pollOrderStatus();
      } catch (e) {
        showToast(e.message);
      } finally {
        btn.disabled = false;
        btn.textContent = lang === 'fr' ? 'Confirmer la commande' : 'تأكيد الطلب';
      }
    }

    async function pollOrderStatus() {
      if (!activeOrderCode) return;
      try {
        const res = await fetch('/public/orders/' + encodeURIComponent(TENANT_CODE) + '/' + encodeURIComponent(activeOrderCode));
        if (!res.ok) return;
        const d = await res.json();
        lastTrackedOrder = d;
        const box = document.getElementById('trackerBox');
        box.classList.remove('hidden');
        const stepIdx = { QR_PENDING: 1, OPEN: 2, KDS_PREP: 3, READY: 4, PAID: 4 }[d.status] || 1;
        const step4Label = (d.status === 'READY' && (d.driverPhone || d.driverName))
          ? (lang === 'fr' ? 'Prête · 📞 ' + escapeAttr(d.driverPhone || d.driverName) : 'جاهزة · 📞 ' + escapeAttr(d.driverPhone || d.driverName))
          : (lang === 'fr' ? 'Prête !' : 'جاهزة!');
        const labels = lang === 'fr'
          ? ['Reçue', 'Validée', 'Cuisine', step4Label]
          : ['استُلمت', 'مؤكدة', 'بالمطبخ', step4Label];
        const stepsHtml = labels.map((lb, i) =>
          '<div class="step ' + (i + 1 <= stepIdx ? 'done' : '') + '"><div class="step-bar"></div>' + lb + '</div>'
        ).join('');
        const payTag = (d.payMethod && d.payMethod !== 'PENDING')
          ? '<span style="font-size:11px;padding:3px 8px;border-radius:999px;background:rgba(16,185,129,0.16);color:var(--primary);font-weight:800;">💳 ' + escapeAttr(d.payMethod) + (d.hasReceipt ? ' · Reçu joint' : '') + '</span>'
          : '';
        const isReadyState = d.status === 'READY';
        const driverHtml = (d.driverName || d.driverPhone || (isReadyState && d.serviceMode === 'delivery'))
          ? '<div style="margin-top:10px;padding:10px 12px;border-radius:12px;background:' + (isReadyState ? 'rgba(16,185,129,0.18)' : 'rgba(245,158,11,0.14)') + ';border:1.5px solid ' + (isReadyState ? 'rgba(16,185,129,0.55)' : 'rgba(245,158,11,0.38)') + ';display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;font-size:12.5px;">' +
              '<div>' +
                (isReadyState
                  ? '<div style="font-weight:900;color:var(--primary);font-size:13px;margin-bottom:2px;">✅ ' + (lang === 'fr' ? 'COMMANDE PRÊTE — LIVRAISON EN ROUTE !' : 'الطلب جاهز — التوصيل في الطريق!') + '</div>'
                  : '') +
                '<span>🛵 <b>' + (lang === 'fr' ? 'Livreur : ' : 'الموصل : ') + escapeAttr(d.driverName || 'Livreur en route') + '</b>' + (d.driverPhone ? ' · 📞 <b style="color:var(--gold);">' + escapeAttr(d.driverPhone) + '</b>' : '') + '</span>' +
              '</div>' +
              (d.driverPhone ? '<a href="tel:' + escapeAttr(d.driverPhone) + '" class="action-chip gold" style="text-decoration:none;padding:6px 12px;font-weight:900;background:var(--primary);color:#04130d;border-color:var(--primary);">📞 ' + (lang === 'fr' ? 'Appeler ' + escapeAttr(d.driverPhone) : 'اتصال ' + escapeAttr(d.driverPhone)) + '</a>' : '') +
            '</div>'
          : '';
        box.innerHTML =
          '<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;">' +
            '<span style="font-size:12px;color:var(--muted);font-weight:800;">SUIVI · ' + escapeAttr(d.orderCode) + '</span>' +
            payTag +
            '<b style="color:var(--primary);">' + Number(d.totalMru || 0).toFixed(0) + ' MRU</b>' +
          '</div>' +
          (d.status === 'CANCELLED'
            ? '<div style="color:var(--danger);font-weight:900;margin:10px 0;">❌ Commande annulée</div>'
            : '<div class="steps">' + stepsHtml + '</div>') +
          driverHtml +
          '<div style="display:flex;gap:8px;justify-content:flex-end;margin-top:8px;">' +
            '<button class="action-chip gold" onclick="openReceiptModal()">🧾 ' + (lang === 'fr' ? 'Voir Reçu' : 'عرض الإيصال') + '</button>' +
            ((d.status === 'PAID' || d.status === 'CANCELLED')
              ? '<button class="action-chip" onclick="clearTracker()">Fermer</button>'
              : '') +
          '</div>';
        if (d.status !== 'PAID' && d.status !== 'CANCELLED') {
          clearTimeout(pollTimer);
          pollTimer = setTimeout(pollOrderStatus, 8000);
        }
      } catch {}
    }

    function openReceiptModal() {
      const d = lastTrackedOrder;
      if (!d) return;
      const dtStr = d.createdAt ? new Date(d.createdAt).toLocaleString('fr-FR') : '';
      const linesHtml = (d.items || []).map(it =>
        '<div style="display:flex;justify-content:space-between;padding:5px 0;border-bottom:1px dashed var(--border);font-size:13px;">' +
          '<span><b>' + it.qty + 'x</b> ' + escapeAttr(it.nameFr) + '</span>' +
          '<b>' + (Number(it.unitPrice || 0) * Number(it.qty || 1)).toFixed(0) + ' MRU</b>' +
        '</div>'
      ).join('');
      const payLabel = (d.payMethod && d.payMethod !== 'PENDING')
        ? escapeAttr(d.payMethod) + (d.paymentRef ? ' · Réf: ' + escapeAttr(d.paymentRef) : '')
        : 'À régler à la livraison / caisse';
      const proofHtml = d.receiptImageData
        ? '<div style="margin-top:10px;"><div style="font-size:11.5px;font-weight:800;color:var(--muted);margin-bottom:4px;">Preuve de paiement jointe :</div><img src="' + d.receiptImageData + '" style="max-width:100%;max-height:220px;border-radius:10px;border:1px solid var(--border);object-fit:contain;" /></div>'
        : '';
      document.getElementById('receiptSheetContent').innerHTML =
        '<div class="sheet-handle"></div>' +
        '<div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">' +
          '<h3 style="margin:0;font-size:17px;font-weight:900;">🧾 Reçu · ' + escapeAttr(d.orderCode) + '</h3>' +
          '<button class="action-chip" onclick="closeReceiptModal()">✕</button>' +
        '</div>' +
        '<div style="padding:12px;border-radius:12px;border:1px solid var(--border);background:var(--surface2);margin-bottom:10px;">' +
          '<div style="font-weight:900;font-size:14px;">' + escapeAttr(d.tenantName || menuData?.tenant?.name || '') + '</div>' +
          '<div style="font-size:11.5px;color:var(--muted);">' + escapeAttr(dtStr) + ' · Mode: ' + escapeAttr(d.serviceMode) + '</div>' +
          (d.customerName ? '<div style="font-size:12px;margin-top:4px;">👤 ' + escapeAttr(d.customerName) + (d.customerPhone ? ' · 📞 ' + escapeAttr(d.customerPhone) : '') + '</div>' : '') +
          (d.deliveryAddress ? '<div style="font-size:11.5px;color:var(--muted);margin-top:2px;">📍 ' + escapeAttr(d.deliveryAddress) + '</div>' : '') +
        '</div>' +
        linesHtml +
        (Number(d.deliveryFeeMru || 0) > 0
          ? '<div style="display:flex;justify-content:space-between;padding:6px 0;font-size:12.5px;color:var(--muted);"><span>Livraison (' + escapeAttr(d.deliveryZone || '') + ')</span><b>+' + Number(d.deliveryFeeMru).toFixed(0) + ' MRU</b></div>'
          : '') +
        '<div style="display:flex;justify-content:space-between;padding:10px 0 6px;font-size:17px;font-weight:900;">' +
          '<span>TOTAL</span><span style="color:var(--primary);">' + Number(d.totalMru || 0).toFixed(0) + ' MRU</span>' +
        '</div>' +
        '<div style="padding:8px 10px;border-radius:10px;background:rgba(16,185,129,0.12);border:1px solid rgba(16,185,129,0.35);font-size:12px;font-weight:800;color:var(--primary);">💳 Paiement : ' + payLabel + '</div>' +
        proofHtml +
        '<button class="submit-btn" style="margin-top:12px;" onclick="window.print()">🖨️ Imprimer / Enregistrer PDF</button>';
      document.getElementById('receiptModal').classList.remove('hidden');
    }
    function closeReceiptModal() {
      document.getElementById('receiptModal').classList.add('hidden');
    }

    function clearTracker() {
      activeOrderCode = '';
      localStorage.removeItem('ft_qr_order_' + TENANT_CODE);
      document.getElementById('trackerBox').classList.add('hidden');
    }

    async function callWaiter(kind) {
      const tableName = INITIAL_TABLE || (document.getElementById('tableInput').value || '').trim() || 'Table';
      try {
        const res = await fetch('/public/call-waiter/' + encodeURIComponent(TENANT_CODE), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ tableName, kind }),
        });
        if (res.ok) {
          showToast(kind === 'bill'
            ? (lang === 'fr' ? '🧾 Demande d’addition envoyée !' : '🧾 تم طلب الحساب!')
            : (lang === 'fr' ? '🔔 Le serveur a été prévenu !' : '🔔 تم إشعار النادل!'));
        }
      } catch {}
    }

    // ==================== AI ORDERING AGENT (CHAT + VOICE) ====================
    const aiHistory = [];
    let aiRecognition = null;
    let aiListening = false;

    function openAiModal() {
      const modal = document.getElementById('aiModal');
      if (!modal) return;
      modal.classList.remove('hidden');
      document.getElementById('aiModalTitle').textContent =
        lang === 'ar' ? 'مساعد الطلب الذكي (AI)' : 'Assistant Commande IA';
      document.getElementById('aiModalSub').textContent =
        lang === 'ar'
          ? 'تحدث أو اكتب طلبك وسأرسله مباشرة إلى صندوق المطعم'
          : 'Parlez ou écrivez votre commande — envoi direct en caisse';
      if (aiHistory.length === 0) {
        const greet = lang === 'ar'
          ? 'مرحباً بك! أخبرني بما تود طلبه بالصوت أو الكتابة (مثال: "أريد 2 شاورما و 1 عصير للطاولة 4").'
          : 'Bonjour ! Dites-moi ce que vous souhaitez commander par écrit ou au micro (ex : « 2 chawarma et 1 jus pour la table 4 »).';
        aiHistory.push({ role: 'assistant', text: greet });
        renderAiChat();
      }
      setTimeout(() => document.getElementById('aiMsgInput')?.focus(), 120);
    }

    function closeAiModal() {
      if (aiRecognition && aiListening) {
        try { aiRecognition.stop(); } catch {}
      }
      document.getElementById('aiModal')?.classList.add('hidden');
    }

    function renderAiChat() {
      const box = document.getElementById('aiChatList');
      if (!box) return;
      box.innerHTML = aiHistory.map((m) => {
        const isUser = m.role === 'user';
        return '<div style="align-self:' + (isUser ? 'flex-end' : 'flex-start') + ';max-width:86%;padding:9px 12px;border-radius:12px;font-size:13px;line-height:1.4;' +
          (isUser
            ? 'background:var(--primary);color:#fff;font-weight:700;'
            : 'background:var(--card);color:var(--text);border:1px solid rgba(212,175,55,.35);') +
          '">' + escapeAttr(m.text) + '</div>';
      }).join('');
      box.scrollTop = box.scrollHeight;
    }

    function sendAiQuick(text) {
      const inp = document.getElementById('aiMsgInput');
      if (inp) inp.value = text;
      sendAiMessage();
    }

    let aiMediaRecorder = null;
    let aiAudioChunks = [];
    let aiRecTimer = null;

    function resetAiMicBtn() {
      aiListening = false;
      if (aiRecTimer) { clearTimeout(aiRecTimer); aiRecTimer = null; }
      const micBtn = document.getElementById('aiMicBtn');
      if (micBtn) {
        micBtn.textContent = '🎙';
        micBtn.style.background = 'rgba(212,175,55,.16)';
        micBtn.style.color = '#d4af37';
      }
    }

    async function toggleAiVoice() {
      const micBtn = document.getElementById('aiMicBtn');
      // If currently recording via MediaRecorder -> stop & transcribe via Groq Whisper v3 (Hassaniya/AR/FR)
      if (aiListening && aiMediaRecorder && aiMediaRecorder.state === 'recording') {
        aiMediaRecorder.stop();
        return;
      }
      if (aiListening && aiRecognition) {
        aiRecognition.stop();
        return;
      }

      // Preferred path: MediaRecorder -> Groq Whisper Large v3 (works on iPhone, Android, Desktop + Hassaniya!)
      if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia && typeof MediaRecorder !== 'undefined') {
        try {
          const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
          const mimeCandidates = ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4', 'audio/ogg;codecs=opus'];
          let chosenMime = '';
          for (const c of mimeCandidates) {
            if (MediaRecorder.isTypeSupported && MediaRecorder.isTypeSupported(c)) {
              chosenMime = c;
              break;
            }
          }
          aiAudioChunks = [];
          aiMediaRecorder = chosenMime ? new MediaRecorder(stream, { mimeType: chosenMime }) : new MediaRecorder(stream);
          aiListening = true;
          if (micBtn) {
            micBtn.textContent = '⏹';
            micBtn.style.background = '#dc2626';
            micBtn.style.color = '#fff';
          }
          showToast(lang === 'ar'
            ? '🎙 تكلم بالحسانية أو العربية… اضغط ⏹ للإرسال'
            : '🎙 Parlez (Hassaniya / Français / Arabe)… appuyez sur ⏹ pour envoyer');

          aiMediaRecorder.ondataavailable = (ev) => {
            if (ev.data && ev.data.size > 0) aiAudioChunks.push(ev.data);
          };

          aiMediaRecorder.onstop = async () => {
            stream.getTracks().forEach((t) => t.stop());
            const recMime = aiMediaRecorder?.mimeType || chosenMime || 'audio/webm';
            const blob = new Blob(aiAudioChunks, { type: recMime });
            aiAudioChunks = [];
            resetAiMicBtn();
            if (blob.size < 400) return;

            if (micBtn) { micBtn.textContent = '⏳'; micBtn.disabled = true; }
            try {
              const b64 = await new Promise((resolve, reject) => {
                const reader = new FileReader();
                reader.onloadend = () => resolve(String(reader.result || ''));
                reader.onerror = reject;
                reader.readAsDataURL(blob);
              });
              const r = await fetch('/public/ai-order/' + encodeURIComponent(TENANT_CODE) + '/transcribe', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ audioBase64: b64, mimeType: recMime, lang }),
              });
              const d = await r.json().catch(() => ({}));
              if (!r.ok || !d.text) {
                throw new Error(d.error || 'Transcription vide');
              }
              const inp = document.getElementById('aiMsgInput');
              if (inp) inp.value = d.text;
              sendAiMessage();
            } catch (err) {
              showToast(lang === 'ar'
                ? 'تعذر فهم الصوت، حاول مرة أخرى'
                : 'Impossible de transcrire la voix : ' + (err?.message || 'réessayez'));
            } finally {
              if (micBtn) { micBtn.textContent = '🎙'; micBtn.disabled = false; }
            }
          };

          aiMediaRecorder.start();
          aiRecTimer = setTimeout(() => {
            if (aiMediaRecorder && aiMediaRecorder.state === 'recording') {
              aiMediaRecorder.stop();
            }
          }, 20000);
          return;
        } catch (err) {
          resetAiMicBtn();
          // Fall through to Web Speech API only if getUserMedia wasn't explicitly denied
          if (err && (err.name === 'NotAllowedError' || err.name === 'PermissionDeniedError')) {
            showToast(lang === 'ar' ? 'يرجى السماح باستخدام الميكروفون' : 'Autorisez le micro dans votre navigateur.');
            return;
          }
        }
      }

      // Fallback: Browser Web Speech API
      const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
      if (!SR) {
        showToast(lang === 'ar'
          ? 'الميكروفون غير مدعوم في هذا المتصفح'
          : 'Reconnaissance vocale non supportée sur ce navigateur.');
        return;
      }
      aiRecognition = new SR();
      aiRecognition.lang = lang === 'ar' ? 'ar-SA' : 'fr-FR';
      aiRecognition.interimResults = false;
      aiRecognition.maxAlternatives = 1;
      aiListening = true;
      if (micBtn) { micBtn.textContent = '⏹'; micBtn.style.background = '#dc2626'; micBtn.style.color = '#fff'; }
      aiRecognition.onresult = (ev) => {
        const transcript = ev.results?.[0]?.[0]?.transcript || '';
        if (transcript) {
          document.getElementById('aiMsgInput').value = transcript;
          sendAiMessage();
        }
      };
      aiRecognition.onerror = () => {
        showToast(lang === 'ar' ? 'تعذر التقاط الصوت' : 'Micro indisponible ou autorisation refusée.');
      };
      aiRecognition.onend = () => resetAiMicBtn();
      aiRecognition.start();
    }

    async function sendAiMessage() {
      const inp = document.getElementById('aiMsgInput');
      const sendBtn = document.getElementById('aiSendBtn');
      const msg = (inp?.value || '').trim();
      if (!msg) return;
      inp.value = '';
      aiHistory.push({ role: 'user', text: msg });
      renderAiChat();
      if (sendBtn) sendBtn.disabled = true;

      try {
        const currentCartArr = Object.entries(cart).map(([pid, entry]) => {
          const pr = menuData?.products?.find(p => String(p.id) === String(pid));
          return {
            productId: Number(pid),
            name: pr ? labelOf(pr) : ('#' + pid),
            qty: entry.qty,
            priceMru: pr ? pr.priceMru : 0,
            note: entry.note || '',
          };
        });
        const res = await fetch('/public/ai-order/' + encodeURIComponent(TENANT_CODE), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            message: msg,
            lang,
            history: aiHistory.slice(-10),
            cart: currentCartArr,
            context: {
              serviceMode,
              tableName: (document.getElementById('tableInput')?.value || '').trim(),
              customerName: (document.getElementById('custName')?.value || '').trim(),
              customerPhone: (document.getElementById('custPhone')?.value || '').trim(),
              deliveryZone: document.getElementById('zoneSelect')?.value || '',
              deliveryAddress: (document.getElementById('custAddr')?.value || '').trim(),
            },
          }),
        });
        const data = await res.json();
        if (!res.ok) throw new Error(data.error || 'Erreur assistant IA');

        // Apply cart updates from AI agent
        if (Array.isArray(data.cartUpdates) && data.cartUpdates.length > 0) {
          for (const u of data.cartUpdates) {
            const pid = Number(u.productId);
            const qty = Number(u.qty || 0);
            if (!pid) continue;
            if (qty <= 0) {
              delete cart[pid];
            } else {
              cart[pid] = { qty, note: u.note || (cart[pid]?.note || '') };
            }
          }
          renderGrid();
          renderCartBar();
        }
        if (data.serviceMode && ['dine_in', 'takeaway', 'delivery'].includes(data.serviceMode)) {
          setMode(data.serviceMode);
        }
        if (data.tableName && document.getElementById('tableInput')) {
          document.getElementById('tableInput').value = data.tableName;
        }
        if (data.customerName && document.getElementById('custName')) {
          document.getElementById('custName').value = data.customerName;
        }
        if (data.customerPhone && document.getElementById('custPhone')) {
          document.getElementById('custPhone').value = data.customerPhone;
        }
        if (data.deliveryZone && document.getElementById('zoneSelect')) {
          document.getElementById('zoneSelect').value = data.deliveryZone;
        }
        if (data.deliveryAddress && document.getElementById('custAddr')) {
          document.getElementById('custAddr').value = data.deliveryAddress;
        }

        aiHistory.push({ role: 'assistant', text: data.reply || 'OK' });
        renderAiChat();

        // If AI confirms order & cart is ready, submit directly to POS Register!
        if (data.confirmOrder && Object.keys(cart).length > 0) {
          setTimeout(async () => {
            closeAiModal();
            await submitOrder();
          }, 600);
        }
      } catch (e) {
        aiHistory.push({
          role: 'assistant',
          text: lang === 'ar' ? 'حدث خطأ مؤقت، حاول مجدداً.' : ('Erreur temporaire : ' + (e.message || e)),
        });
        renderAiChat();
      } finally {
        if (sendBtn) sendBtn.disabled = false;
      }
    }

    loadMenu();

    // Option 1 PWA Installable (Android + iPhone) + Direct APK Link
    (function initPwaInstallBanner() {
      const qs = new URLSearchParams(window.location.search);
      const isStandalone =
        qs.get('app') === '1' ||
        qs.get('pwa') === '1' ||
        window.matchMedia('(display-mode: standalone)').matches ||
        window.navigator.standalone === true;

      if ('serviceWorker' in navigator) {
        navigator.serviceWorker.register('/m/${slug}/sw.js', { scope: '/m/${slug}' }).catch(() => {});
      }
      if (isStandalone) return;
      if (sessionStorage.getItem('ft_pwa_banner_hidden') === '1') return;

      let deferredPrompt = null;
      const bar = document.createElement('div');
      bar.id = 'ftPwaInstallBar';
      bar.style.cssText = 'position:sticky;top:0;z-index:9999;background:linear-gradient(90deg,#064e3b,#047857);color:#fff;padding:9px 12px;display:flex;align-items:center;justify-content:space-between;gap:8px;font-size:12.5px;font-weight:800;box-shadow:0 6px 18px rgba(0,0,0,0.35);border-bottom:1px solid rgba(110,231,183,0.4);';
      bar.innerHTML =
        '<div style="display:flex;align-items:center;gap:8px;min-width:0;">' +
          '<span style="font-size:18px;">📲</span>' +
          '<div style="line-height:1.25;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">' +
            '<div>Installer l’App <b>${safeName}</b></div>' +
            '<div style="font-size:10.5px;color:#a7f3d0;font-weight:600;">Android &amp; iPhone · Commande rapide 1-clic</div>' +
          '</div>' +
        '</div>' +
        '<div style="display:flex;align-items:center;gap:6px;flex-shrink:0;">' +
          '<button id="ftBtnPwaInstall" style="background:#fff;color:#065f46;border:none;border-radius:999px;padding:6px 11px;font-size:11.5px;font-weight:900;cursor:pointer;">Installer</button>' +
          '<a href="https://github.com/yousseflemjid2001-ops/fulltek-pos/releases/download/delivery-latest/FullTekDelivery.apk" style="background:rgba(255,255,255,0.16);color:#fff;text-decoration:none;border:1px solid rgba(255,255,255,0.35);border-radius:999px;padding:5px 10px;font-size:11px;font-weight:800;">APK</a>' +
          '<button id="ftBtnPwaClose" style="background:transparent;color:#d1fae5;border:none;font-size:16px;font-weight:900;cursor:pointer;padding:2px 4px;">✕</button>' +
        '</div>';
      document.body.insertBefore(bar, document.body.firstChild);

      window.addEventListener('beforeinstallprompt', (e) => {
        e.preventDefault();
        deferredPrompt = e;
      });

      document.getElementById('ftBtnPwaClose').onclick = () => {
        sessionStorage.setItem('ft_pwa_banner_hidden', '1');
        bar.remove();
      };

      document.getElementById('ftBtnPwaInstall').onclick = async () => {
        if (deferredPrompt) {
          deferredPrompt.prompt();
          try { await deferredPrompt.userChoice; } catch (_) {}
          deferredPrompt = null;
          bar.remove();
          return;
        }
        const isIos = /iphone|ipad|ipod/i.test(navigator.userAgent);
        alert(
          isIos
            ? 'Sur iPhone / Safari :\\n1. Appuyez sur le bouton Partager (carré avec flèche vers le haut en bas de Safari)\\n2. Choisissez « Sur l’écran d’accueil » (Add to Home Screen)\\n\\nللتثبيت على آيفون: اضغط مشاركة ثم «إضافة إلى الشاشة الرئيسية»'
            : 'Sur Android / Chrome :\\nOuvrez le menu ⋮ en haut à droite puis appuyez sur « Ajouter à l’écran d’accueil / Installer l’application » — ou cliquez sur le bouton APK à côté !'
        );
      };
    })();
  </script>
</body>
</html>`;
}

async function handlePublicQrRoute({
  req,
  res,
  url,
  pathname,
  database,
  sendJson,
  readJsonBody,
  DEFAULT_DELIVERY_ZONES,
  standardLimit = 512 * 1024,
}) {
  let m;

  // 0. GET /public/delivery/stores — Public list of active restaurants for Full·Tek Delivery App
  if (req.method === 'GET' && pathname === '/public/delivery/stores') {
    ensureQrMenuSchema(database);
    const rows = database
      .prepare(
        `SELECT t.id, t.tenant_code, t.username, t.name, t.city, t.district, t.phone
         FROM tenants t
         WHERE COALESCE(t.status, 'ACTIVE') = 'ACTIVE'
         ORDER BY t.id ASC LIMIT 100`
      )
      .all();
    const stores = rows
      .filter((r) => {
        const n = String(r.name || '').toLowerCase();
        const u = String(r.username || '').toLowerCase();
        // Keep real/active restaurant & store portals
        return !u.includes('superadmin');
      })
      .map((r) => {
        const slug = String(r.username || r.tenant_code || '').trim();
        return {
          code: r.tenant_code,
          slug,
          name: r.name,
          city: r.city || 'Nouakchott',
          district: r.district || '',
          phone: r.phone || '',
          menuUrl: `/m/${encodeURIComponent(slug)}`,
        };
      });
    sendJson(res, 200, { ok: true, stores });
    return true;
  }

  // 0b. PWA Manifest, Icon & Service Worker per Restaurant (/m/:tenantCode/manifest.webmanifest | icon.svg | sw.js)
  if (req.method === 'GET' && (m = pathname.match(/^\/m\/([^/]+)\/(manifest\.webmanifest|icon\.svg|sw\.js)$/))) {
    const code = decodeURIComponent(m[1]);
    const asset = m[2];
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      res.writeHead(404);
      res.end('Not found');
      return true;
    }
    const slug = encodeURIComponent(String(tenant.username || tenant.tenant_code || code).trim());
    if (asset === 'icon.svg') {
      const initials = String(tenant.name || 'FT')
        .trim()
        .split(/\s+/)
        .slice(0, 2)
        .map((w) => (w[0] || '').toUpperCase())
        .join('') || 'FT';
      const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
        <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0%" stop-color="#10b981"/><stop offset="100%" stop-color="#047857"/></linearGradient></defs>
        <rect width="512" height="512" rx="112" fill="#070b14"/>
        <rect x="36" y="36" width="440" height="440" rx="92" fill="url(#g)"/>
        <text x="256" y="305" text-anchor="middle" font-family="Segoe UI, Arial, sans-serif" font-size="168" font-weight="900" fill="#ffffff">${escapeHtml(initials)}</text>
      </svg>`;
      res.writeHead(200, { 'Content-Type': 'image/svg+xml; charset=utf-8', 'Cache-Control': 'public, max-age=3600' });
      res.end(svg);
      return true;
    }
    if (asset === 'manifest.webmanifest') {
      const manifest = {
        name: `${tenant.name} · Commande & Livraison`,
        short_name: String(tenant.name || 'Restaurant').slice(0, 20),
        description: `Commandez en direct chez ${tenant.name} (Livraison, À emporter, Sur place).`,
        start_url: `/m/${slug}?pwa=1`,
        scope: `/m/${slug}`,
        display: 'standalone',
        orientation: 'portrait',
        background_color: '#070b14',
        theme_color: '#10b981',
        icons: [
          { src: `/m/${slug}/icon.svg`, sizes: '192x192 512x512', type: 'image/svg+xml', purpose: 'any maskable' },
        ],
      };
      res.writeHead(200, { 'Content-Type': 'application/manifest+json; charset=utf-8' });
      res.end(JSON.stringify(manifest, null, 2));
      return true;
    }
    if (asset === 'sw.js') {
      const swJs = `
        const CACHE = 'ft-menu-${slug}-v1';
        self.addEventListener('install', () => self.skipWaiting());
        self.addEventListener('activate', (e) => e.waitUntil(self.clients.claim()));
        self.addEventListener('fetch', (e) => {
          if (e.request.method !== 'GET') return;
          e.respondWith(
            fetch(e.request).then((res) => {
              if (res && res.ok && new URL(e.request.url).pathname.startsWith('/m/')) {
                const copy = res.clone();
                caches.open(CACHE).then((c) => c.put(e.request, copy)).catch(() => {});
              }
              return res;
            }).catch(() => caches.match(e.request))
          );
        });
      `;
      res.writeHead(200, {
        'Content-Type': 'application/javascript; charset=utf-8',
        'Service-Worker-Allowed': `/m/${slug}`,
      });
      res.end(swJs);
      return true;
    }
  }

  // 1. GET /m/:tenantCode — Mobile Web App Menu QR
  if (req.method === 'GET' && (m = pathname.match(/^\/m\/([^/]+)\/?$/))) {
    const code = decodeURIComponent(m[1]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      res.writeHead(404, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end('<h1>Restaurant introuvable</h1>');
      return true;
    }
    const tableParam = (
      url.searchParams.get('table') ||
      url.searchParams.get('t') ||
      url.searchParams.get('tableCode') ||
      ''
    ).trim();
    const html = renderMobileMenuHtml({ tenant, initialTable: tableParam });
    res.writeHead(200, {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
    });
    res.end(html);
    return true;
  }

  // 2. GET /public/menu/:tenantCode — Live Public JSON Catalog
  if (req.method === 'GET' && (m = pathname.match(/^\/public\/menu\/([^/]+)$/))) {
    const code = decodeURIComponent(m[1]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      sendJson(res, 404, { error: 'Restaurant introuvable' });
      return true;
    }
    const payload = buildPublicMenuPayload(database, tenant, DEFAULT_DELIVERY_ZONES);
    if (!payload.settings.enabled) {
      sendJson(res, 403, { error: 'Menu QR temporairement désactivé par le restaurant.' });
      return true;
    }
    sendJson(res, 200, payload);
    return true;
  }

  // 2b. POST /public/ai-order/:tenantCode/transcribe — Hassaniya / Arabic / French Voice ASR (Groq Whisper Large v3)
  if (req.method === 'POST' && (m = pathname.match(/^\/public\/ai-order\/([^/]+)\/transcribe$/))) {
    const code = decodeURIComponent(m[1]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      sendJson(res, 404, { error: 'Restaurant introuvable' });
      return true;
    }
    const payload = buildPublicMenuPayload(database, tenant, DEFAULT_DELIVERY_ZONES);
    if (!payload.settings.enabled) {
      sendJson(res, 403, { error: 'Commande en ligne temporairement désactivée.' });
      return true;
    }
    try {
      const body = (await readJsonBody(req, 4 * 1024 * 1024)) || {};
      const out = await transcribeVoiceAudio({
        tenant,
        payload,
        audioBase64: body.audioBase64,
        mimeType: body.mimeType,
        lang: body.lang === 'ar' ? 'ar' : 'fr',
      });
      sendJson(res, 200, out);
    } catch (err) {
      sendJson(res, 400, { error: err?.message || 'Erreur transcription audio' });
    }
    return true;
  }

  // 2c. POST /public/ai-order/:tenantCode — Conversational & Voice AI Ordering Agent
  if (req.method === 'POST' && (m = pathname.match(/^\/public\/ai-order\/([^/]+)$/))) {
    const code = decodeURIComponent(m[1]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      sendJson(res, 404, { error: 'Restaurant introuvable' });
      return true;
    }
    const payload = buildPublicMenuPayload(database, tenant, DEFAULT_DELIVERY_ZONES);
    if (!payload.settings.enabled) {
      sendJson(res, 403, { error: 'Commande en ligne temporairement désactivée.' });
      return true;
    }
    const body = await readJsonBody(req, standardLimit);
    const out = await handleAiOrderTurn({ tenant, payload, body });
    sendJson(res, 200, out);
    return true;
  }

  // 3. POST /public/orders/:tenantCode — Place QR / Online Order
  if (req.method === 'POST' && (m = pathname.match(/^\/public\/orders\/([^/]+)$/))) {
    const code = decodeURIComponent(m[1]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      sendJson(res, 404, { error: 'Restaurant introuvable' });
      return true;
    }
    const settings = getOrCreateQrSettings(database, tenant);
    if (!settings.enabled || !settings.allowOrdering) {
      sendJson(res, 403, { error: 'Commande en ligne désactivée (mode consultation seule).' });
      return true;
    }
    const b = (await readJsonBody(req, 2 * 1024 * 1024)) || {};
    const rawItems = Array.isArray(b.items) ? b.items : [];
    if (rawItems.length === 0) {
      sendJson(res, 400, { error: 'Le panier est vide.' });
      return true;
    }

    const serviceMode = ['dine_in', 'takeaway', 'delivery'].includes(b.serviceMode)
      ? b.serviceMode
      : 'dine_in';
    if (!settings.effectiveAllowDelivery && !settings.effectiveAllowTakeaway) {
      sendJson(res, 403, {
        error:
          settings.pauseReason ||
          'Le service de commande en ligne est momentanément suspendu. / خدمة الطلب متوقفة مؤقتاً الآن. / Online ordering is temporarily paused.',
      });
      return true;
    }
    if (serviceMode === 'delivery' && !settings.effectiveAllowDelivery) {
      sendJson(res, 403, {
        error:
          settings.pauseReason ||
          (settings.posOfflineAutoPaused
            ? 'Le restaurant est momentanément hors-ligne : livraison suspendue par sécurité.'
            : 'La livraison en ligne est momentanément suspendue.'),
      });
      return true;
    }
    if (serviceMode === 'takeaway' && !settings.effectiveAllowTakeaway) {
      sendJson(res, 403, {
        error:
          settings.pauseReason ||
          (settings.posOfflineAutoPaused
            ? 'Le restaurant est momentanément hors-ligne : commandes À emporter suspendues par sécurité.'
            : 'Les commandes À emporter en ligne sont momentanément suspendues.'),
      });
      return true;
    }
    const rawTableName = String(b.tableName || '').trim();
    const tableName = (serviceMode === 'dine_in' && !rawTableName) ? '1' : rawTableName;
    const customerName = String(b.customerName || '').trim();
    const customerPhone = String(b.customerPhone || '').trim();
    const deliveryZone = String(b.deliveryZone || '').trim();
    let deliveryAddress = String(b.deliveryAddress || '').trim();
    const latNum = Number(b.deliveryLat);
    const lngNum = Number(b.deliveryLng);
    const explicitGpsUrl = String(b.deliveryGpsUrl || '').trim();
    const resolvedGpsUrl = explicitGpsUrl ||
      (Number.isFinite(latNum) && Number.isFinite(lngNum) && (latNum !== 0 || lngNum !== 0)
        ? `https://maps.google.com/?q=${latNum.toFixed(6)},${lngNum.toFixed(6)}`
        : '');
    if (serviceMode === 'delivery' && resolvedGpsUrl && !deliveryAddress.includes(resolvedGpsUrl)) {
      deliveryAddress = deliveryAddress
        ? `${deliveryAddress} · 📍 GPS: ${resolvedGpsUrl}`
        : `📍 GPS: ${resolvedGpsUrl}`;
    }
    const notes = String(b.notes || '').trim();
    const rawPayMethod = String(b.payMethod || 'PENDING').trim();
    const payMethod = rawPayMethod && rawPayMethod.toUpperCase() !== 'PENDING' ? rawPayMethod.slice(0, 40) : 'PENDING';
    const paymentRef = String(b.paymentRef || '').trim().slice(0, 80);
    const rawReceipt = String(b.paymentReceiptDataUrl || '').trim();
    const receiptImageData = rawReceipt.startsWith('data:image/') && rawReceipt.length <= 1500000 ? rawReceipt : '';

    // Server-side price verification
    const resolvedItems = [];
    let subtotalMru = 0;
    for (const it of rawItems) {
      const pid = Number(it.productId);
      const qty = Math.max(1, Math.min(99, Number(it.qty || 1)));
      const prod = database
        .prepare('SELECT * FROM products WHERE id = ? AND tenant_id = ? AND active = 1')
        .get(pid, tenant.id);
      if (!prod) {
        sendJson(res, 400, { error: `Article invalide (#${pid})` });
        return true;
      }
      if (Number(prod.is_out_of_stock || 0) === 1) {
        sendJson(res, 409, { error: `Article épuisé : ${prod.name_fr}` });
        return true;
      }
      const unitPrice = Number(prod.price_retail || 0);
      subtotalMru += unitPrice * qty;
      resolvedItems.push({
        productId: prod.id,
        nameFr: prod.name_fr,
        qty,
        unitPrice,
        kitchenStation: prod.kitchen_station || 'KITCHEN',
        note: String(it.note || '').trim(),
      });
    }

    let deliveryFeeMru = 0;
    if (serviceMode === 'delivery') {
      const parsedZones = parseJsonSafe(tenant.delivery_zones_json, []);
      const zones =
        Array.isArray(parsedZones) && parsedZones.length > 0
          ? parsedZones
          : DEFAULT_DELIVERY_ZONES;
      const foundZ = zones.find(
        (z) => String(z.nameFr || '').toLowerCase() === deliveryZone.toLowerCase()
      );
      deliveryFeeMru = foundZ ? Number(foundZ.feeMru || 0) : 0;
      const freeAbove = Number(tenant.free_delivery_above_mru ?? 1500);
      if (freeAbove > 0 && subtotalMru >= freeAbove) deliveryFeeMru = 0;
    }

    const totalMru = subtotalMru + deliveryFeeMru;
    const nowIso = new Date().toISOString();
    const orderCode = `QR-${Date.now().toString().slice(-5)}`;
    const channel = serviceMode === 'dine_in' ? 'QR_TABLE' : 'ONLINE_WEB';
    const initialStatus = settings.requirePosValidation ? 'QR_PENDING' : 'OPEN';

    const ins = database
      .prepare(`
        INSERT INTO orders (
          tenant_id, order_code, table_name, channel, service_mode, delivery_zone,
          delivery_fee_mru, status, pay_method, total_mru, discount_mru,
          customer_name, customer_phone, delivery_address, notes, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?)
      `)
      .run(
        tenant.id,
        orderCode,
        tableName,
        channel,
        serviceMode,
        deliveryZone,
        deliveryFeeMru,
        initialStatus,
        payMethod,
        totalMru,
        customerName,
        customerPhone,
        deliveryAddress,
        notes,
        nowIso
      );

    const orderId = Number(ins.lastInsertRowid);
    if (payMethod !== 'PENDING' || paymentRef || receiptImageData) {
      database
        .prepare(`
          INSERT OR REPLACE INTO qr_payment_receipts (
            order_id, tenant_id, pay_method, payment_ref, receipt_image_data, verified, created_at
          ) VALUES (?, ?, ?, ?, ?, 0, ?)
        `)
        .run(orderId, tenant.id, payMethod, paymentRef, receiptImageData, nowIso);
    }
    const insItem = database.prepare(`
      INSERT INTO order_items (
        order_id, product_id, qty, unit_price, modifiers_json, kitchen_note, kitchen_station, kds_status
      ) VALUES (?, ?, ?, ?, '[]', ?, ?, 'PENDING')
    `);
    for (const ri of resolvedItems) {
      insItem.run(orderId, ri.productId, ri.qty, ri.unitPrice, ri.note, ri.kitchenStation);
    }

    sendJson(res, 201, {
      ok: true,
      orderCode,
      status: initialStatus,
      subtotalMru,
      deliveryFeeMru,
      totalMru,
      estimatedMinutes: 15,
    });
    return true;
  }

  // 4. GET /public/orders/:tenantCode/:orderCode — Customer Order Tracking
  if (req.method === 'GET' && (m = pathname.match(/^\/public\/orders\/([^/]+)\/([^/]+)$/))) {
    const code = decodeURIComponent(m[1]);
    const orderCode = decodeURIComponent(m[2]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      sendJson(res, 404, { error: 'Restaurant introuvable' });
      return true;
    }
    const order = database
      .prepare('SELECT * FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1')
      .get(tenant.id, orderCode);
    if (!order) {
      sendJson(res, 404, { error: 'Commande introuvable' });
      return true;
    }
    const receiptRow = database
      .prepare('SELECT pay_method, payment_ref, receipt_image_data FROM qr_payment_receipts WHERE order_id = ? LIMIT 1')
      .get(order.id);
    const driverRow = database
      .prepare('SELECT driver_name, driver_phone FROM qr_order_driver WHERE order_id = ? LIMIT 1')
      .get(order.id);
    const items = database
      .prepare(`
        SELECT oi.qty, oi.unit_price, p.name_fr, p.name_ar
        FROM order_items oi
        LEFT JOIN products p ON p.id = oi.product_id
        WHERE oi.order_id = ?
      `)
      .all(order.id)
      .map((it) => ({
        nameFr: it.name_fr || 'Article',
        nameAr: it.name_ar || '',
        qty: Number(it.qty || 1),
        unitPrice: Number(it.unit_price || 0),
      }));
    sendJson(res, 200, {
      orderCode: order.order_code,
      status: order.status,
      serviceMode: order.service_mode,
      tableName: order.table_name,
      tenantName: tenant.name,
      deliveryZone: order.delivery_zone || '',
      deliveryFeeMru: Number(order.delivery_fee_mru || 0),
      subtotalMru: Math.max(0, Number(order.total_mru || 0) - Number(order.delivery_fee_mru || 0)),
      totalMru: Number(order.total_mru || 0),
      customerName: order.customer_name || '',
      customerPhone: order.customer_phone || '',
      deliveryAddress: order.delivery_address || '',
      payMethod: receiptRow?.pay_method || order.pay_method || 'PENDING',
      paymentRef: receiptRow?.payment_ref || '',
      hasReceipt: Boolean(receiptRow?.receipt_image_data),
      receiptImageData: receiptRow?.receipt_image_data || '',
      driverName: driverRow?.driver_name || '',
      driverPhone: driverRow?.driver_phone || '',
      items,
      createdAt: order.created_at,
    });
    return true;
  }

  // 5. POST /public/call-waiter/:tenantCode — Table Waiter / Bill Call
  if (req.method === 'POST' && (m = pathname.match(/^\/public\/call-waiter\/([^/]+)$/))) {
    const code = decodeURIComponent(m[1]);
    const tenant = findTenantByCode(database, code);
    if (!tenant) {
      sendJson(res, 404, { error: 'Restaurant introuvable' });
      return true;
    }
    ensureQrMenuSchema(database);
    const b = (await readJsonBody(req, standardLimit)) || {};
    const tableName = String(b.tableName || 'Table').trim().slice(0, 40);
    const kind = b.kind === 'bill' ? 'bill' : 'waiter';
    const note = String(b.note || '').trim().slice(0, 120);
    const nowIso = new Date().toISOString();
    const ins = database
      .prepare(
        `INSERT INTO qr_alerts (tenant_id, table_name, kind, note, status, created_at)
         VALUES (?, ?, ?, ?, 'OPEN', ?)`
      )
      .run(tenant.id, tableName, kind, note, nowIso);
    sendJson(res, 201, { ok: true, id: Number(ins.lastInsertRowid), tableName, kind });
    return true;
  }

  return false;
}

async function handlePosQrRoute({
  req,
  res,
  pathname,
  database,
  currentTenant,
  sendJson,
  readJsonBody,
  standardLimit = 512 * 1024,
}) {
  ensureQrMenuSchema(database);
  let m;

  // GET /api/pos/qr/settings
  if (req.method === 'GET' && pathname === '/api/pos/qr/settings') {
    touchPosHeartbeat(database, currentTenant.id);
    const settings = getOrCreateQrSettings(database, currentTenant);
    sendJson(res, 200, { ok: true, settings });
    return true;
  }

  // PUT /api/pos/qr/settings
  if (req.method === 'PUT' && pathname === '/api/pos/qr/settings') {
    touchPosHeartbeat(database, currentTenant.id);
    const cur = getOrCreateQrSettings(database, currentTenant);
    const b = (await readJsonBody(req, Math.max(standardLimit, 2 * 1024 * 1024))) || {};
    const enabled = typeof b.enabled === 'boolean' ? b.enabled : cur.enabled;
    const allowOrdering =
      typeof b.allowOrdering === 'boolean' ? b.allowOrdering : cur.allowOrdering;
    const requirePosValidation =
      typeof b.requirePosValidation === 'boolean'
        ? b.requirePosValidation
        : cur.requirePosValidation;
    const whatsappNumber =
      typeof b.whatsappNumber === 'string' ? b.whatsappNumber.trim() : cur.whatsappNumber;
    const welcomeFr = typeof b.welcomeFr === 'string' ? b.welcomeFr.trim() : cur.welcomeFr;
    const welcomeAr = typeof b.welcomeAr === 'string' ? b.welcomeAr.trim() : cur.welcomeAr;
    const allowDelivery =
      typeof b.allowDelivery === 'boolean' ? b.allowDelivery : cur.allowDelivery;
    const allowTakeaway =
      typeof b.allowTakeaway === 'boolean' ? b.allowTakeaway : cur.allowTakeaway;
    const pauseReason =
      typeof b.pauseReason === 'string' ? b.pauseReason.trim().slice(0, 240) : cur.pauseReason;
    const autoPauseOfflineMin =
      b.autoPauseOfflineMin != null && Number.isFinite(Number(b.autoPauseOfflineMin))
        ? Math.max(0, Math.min(120, Math.round(Number(b.autoPauseOfflineMin))))
        : cur.autoPauseOfflineMin;
    let logoDataUrl = cur.logoDataUrl || '';
    if (typeof b.logoDataUrl === 'string') {
      const candidate = b.logoDataUrl.trim();
      if (
        candidate === '' ||
        candidate.startsWith('data:image/') ||
        candidate.startsWith('https://') ||
        candidate.startsWith('http://')
      ) {
        logoDataUrl = candidate.slice(0, 1400000);
      }
    }
    const aiDesignJson =
      b.aiDesign !== undefined
        ? (b.aiDesign ? JSON.stringify(b.aiDesign) : '')
        : (cur.aiDesign ? JSON.stringify(cur.aiDesign) : '');
    const nowIso = new Date().toISOString();

    database
      .prepare(`
        INSERT INTO qr_settings (
          tenant_id, enabled, allow_ordering, require_pos_validation,
          whatsapp_number, welcome_fr, welcome_ar,
          allow_delivery, allow_takeaway, pause_reason, auto_pause_offline_min,
          last_pos_heartbeat_at, logo_data_url, ai_design_json, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(tenant_id) DO UPDATE SET
          enabled = excluded.enabled,
          allow_ordering = excluded.allow_ordering,
          require_pos_validation = excluded.require_pos_validation,
          whatsapp_number = excluded.whatsapp_number,
          welcome_fr = excluded.welcome_fr,
          welcome_ar = excluded.welcome_ar,
          allow_delivery = excluded.allow_delivery,
          allow_takeaway = excluded.allow_takeaway,
          pause_reason = excluded.pause_reason,
          auto_pause_offline_min = excluded.auto_pause_offline_min,
          last_pos_heartbeat_at = excluded.last_pos_heartbeat_at,
          logo_data_url = excluded.logo_data_url,
          ai_design_json = excluded.ai_design_json,
          updated_at = excluded.updated_at
      `)
      .run(
        currentTenant.id,
        enabled ? 1 : 0,
        allowOrdering ? 1 : 0,
        requirePosValidation ? 1 : 0,
        whatsappNumber,
        welcomeFr,
        welcomeAr,
        allowDelivery ? 1 : 0,
        allowTakeaway ? 1 : 0,
        pauseReason,
        autoPauseOfflineMin,
        nowIso,
        logoDataUrl,
        aiDesignJson,
        nowIso
      );

    sendJson(res, 200, {
      ok: true,
      settings: getOrCreateQrSettings(database, currentTenant),
    });
    return true;
  }

  // POST /api/pos/qr/ai-design — Génération IA du design Menu (Gemini si configuré)
  if (req.method === 'POST' && pathname === '/api/pos/qr/ai-design') {
    const b = (await readJsonBody(req, standardLimit)) || {};
    const prompt = String(b.prompt || '').trim().slice(0, 500);
    const restaurantName = String(b.restaurantName || currentTenant.name || 'Restaurant').trim();
    const geminiKey = String(process.env.GEMINI_API_KEY || '').trim();
    if (geminiKey && prompt) {
      try {
        const sys = `Tu es un directeur artistique spécialisé en design de menus de restaurants. Retourne UNIQUEMENT un objet JSON valide (sans markdown) avec les clés exactes : themeName, isDark (boolean), bgHex, surfaceHex, primaryHex, accentHex, textHex, mutedHex, fontStyle ("modern"|"editorial"|"arabic_gold"|"street"), layoutStyle ("grid_photos"|"classic_2col"|"compact_list"), cardRadius (10..24), taglineFr (max 80 chars), taglineAr (max 80 chars), badgeLabel (max 40 chars). Assure un excellent contraste lisible entre textHex et bgHex/surfaceHex.`;
        const r = await fetch(
          `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=${encodeURIComponent(geminiKey)}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              contents: [{ parts: [{ text: `${sys}\nRestaurant: ${restaurantName}\nDemande client: ${prompt}` }] }],
              generationConfig: { temperature: 0.7, responseMimeType: 'application/json' },
            }),
          }
        );
        if (r.ok) {
          const data = await r.json();
          const txt = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
          const parsed = parseJsonSafe(txt, null);
          if (parsed && parsed.bgHex && parsed.primaryHex) {
            sendJson(res, 200, {
              ok: true,
              source: 'gemini',
              design: { ...parsed, enabled: true, prompt },
            });
            return true;
          }
        }
      } catch (_) {}
    }
    sendJson(res, 200, { ok: true, source: 'local_fallback', design: null });
    return true;
  }

  // GET /api/pos/qr/incoming
  if (req.method === 'GET' && pathname === '/api/pos/qr/incoming') {
    const orders = database
      .prepare(`
        SELECT o.*,
               r.pay_method AS receipt_pay_method,
               r.payment_ref AS receipt_ref,
               r.receipt_image_data AS receipt_image_data,
               d.driver_name AS driver_name,
               d.driver_phone AS driver_phone
        FROM orders o
        LEFT JOIN qr_payment_receipts r ON r.order_id = o.id
        LEFT JOIN qr_order_driver d ON d.order_id = o.id
        WHERE o.tenant_id = ?
          AND (
            o.status = 'QR_PENDING'
            OR (o.order_code LIKE 'QR-%' AND o.status IN ('OPEN', 'KDS_PREP', 'READY'))
          )
        ORDER BY CASE WHEN o.status = 'QR_PENDING' THEN 0 ELSE 1 END ASC, o.created_at DESC
        LIMIT 50
      `)
      .all(currentTenant.id);

    const itemStmt = database.prepare(`
      SELECT oi.id, oi.product_id, oi.qty, oi.unit_price, oi.kitchen_note,
             p.sku, p.name_fr, p.name_ar
      FROM order_items oi
      LEFT JOIN products p ON p.id = oi.product_id
      WHERE oi.order_id = ?
    `);

    const extractGpsUrl = (addr) => {
      const s = String(addr || '');
      const mUrl = s.match(/https?:\/\/(?:www\.)?(?:maps\.google\.com|google\.com\/maps|goo\.gl\/maps|maps\.app\.goo\.gl)\S*/i);
      if (mUrl) return mUrl[0];
      const mCoords = s.match(/(-?\d{1,2}\.\d{3,8})\s*,\s*(-?\d{1,3}\.\d{3,8})/);
      if (mCoords) return `https://maps.google.com/?q=${mCoords[1]},${mCoords[2]}`;
      return '';
    };

    const formattedOrders = orders.map((o) => ({
      id: o.id,
      orderCode: o.order_code,
      status: o.status || 'QR_PENDING',
      tableName: o.table_name || '',
      channel: o.channel || 'QR_TABLE',
      serviceMode: o.service_mode || 'dine_in',
      deliveryZone: o.delivery_zone || '',
      deliveryFeeMru: Number(o.delivery_fee_mru || 0),
      subtotalMru: Math.max(0, Number(o.total_mru || 0) - Number(o.delivery_fee_mru || 0)),
      totalMru: Number(o.total_mru || 0),
      customerName: o.customer_name || '',
      customerPhone: o.customer_phone || '',
      deliveryAddress: o.delivery_address || '',
      driverName: o.driver_name || '',
      driverPhone: o.driver_phone || '',
      gpsUrl: extractGpsUrl(o.delivery_address),
      payMethod: o.receipt_pay_method || o.pay_method || 'PENDING',
      paymentRef: o.receipt_ref || '',
      hasReceipt: Boolean(o.receipt_image_data),
      paymentReceiptUrl: o.receipt_image_data || '',
      notes: o.notes || '',
      createdAt: o.created_at,
      items: itemStmt.all(o.id).map((it) => ({
        productId: it.product_id,
        sku: it.sku || '',
        nameFr: it.name_fr || 'Article',
        nameAr: it.name_ar || '',
        qty: Number(it.qty || 1),
        unitPrice: Number(it.unit_price || 0),
        kitchenNote: it.kitchen_note || '',
      })),
    }));

    const alerts = database
      .prepare(`
        SELECT id, table_name, kind, note, created_at
        FROM qr_alerts
        WHERE tenant_id = ? AND status = 'OPEN'
        ORDER BY created_at DESC
        LIMIT 30
      `)
      .all(currentTenant.id)
      .map((a) => ({
        id: a.id,
        tableName: a.table_name,
        kind: a.kind,
        note: a.note,
        createdAt: a.created_at,
      }));

    sendJson(res, 200, { ok: true, orders: formattedOrders, alerts });
    return true;
  }

  // GET /api/pos/qr/payment-receipts?days=45 — Archive des preuves de paiement (rétention 45 jours)
  if (req.method === 'GET' && pathname === '/api/pos/qr/payment-receipts') {
    const reqDays = Math.min(90, Math.max(1, Number(url.searchParams.get('days') || 45) || 45));
    const cutoffIso = new Date(Date.now() - reqDays * 86400 * 1000).toISOString();
    // Auto-purge screenshots older than 45 days (retention window)
    try {
      const purgeCutoff = new Date(Date.now() - 45 * 86400 * 1000).toISOString();
      database
        .prepare('DELETE FROM qr_payment_receipts WHERE tenant_id = ? AND created_at < ?')
        .run(currentTenant.id, purgeCutoff);
    } catch (_) {}

    const rows = database
      .prepare(`
        SELECT r.order_id, r.pay_method, r.payment_ref, r.receipt_image_data, r.verified, r.created_at,
               o.order_code, o.status, o.service_mode, o.table_name, o.total_mru,
               o.customer_name, o.customer_phone, o.delivery_zone
        FROM qr_payment_receipts r
        LEFT JOIN orders o ON o.id = r.order_id
        WHERE r.tenant_id = ? AND r.created_at >= ?
        ORDER BY r.created_at DESC
        LIMIT 250
      `)
      .all(currentTenant.id, cutoffIso);

    const receipts = rows.map((r) => ({
      orderId: r.order_id,
      orderCode: r.order_code || `ORD-${r.order_id}`,
      status: r.status || 'PAID',
      serviceMode: r.service_mode || 'delivery',
      tableName: r.table_name || '',
      totalMru: Number(r.total_mru || 0),
      customerName: r.customer_name || '',
      customerPhone: r.customer_phone || '',
      deliveryZone: r.delivery_zone || '',
      payMethod: r.pay_method || 'PENDING',
      paymentRef: r.payment_ref || '',
      hasImage: Boolean(r.receipt_image_data),
      receiptImageData: r.receipt_image_data || '',
      verified: Boolean(r.verified),
      createdAt: r.created_at,
    }));
    sendJson(res, 200, { ok: true, retentionDays: 45, receipts });
    return true;
  }

  // POST /api/pos/qr/orders/:orderCode/accept
  if (
    req.method === 'POST' &&
    (m = pathname.match(/^\/api\/pos\/qr\/orders\/([^/]+)\/accept$/))
  ) {
    const orderCode = decodeURIComponent(m[1]);
    const row = database
      .prepare('SELECT id FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1')
      .get(currentTenant.id, orderCode);
    if (!row) {
      sendJson(res, 404, { error: 'Commande QR introuvable' });
      return true;
    }
    database
      .prepare("UPDATE orders SET status = 'OPEN', kds_sent_at = ? WHERE id = ?")
      .run(new Date().toISOString(), row.id);
    sendJson(res, 200, { ok: true, orderCode, status: 'OPEN' });
    return true;
  }

  // POST /api/pos/qr/orders/:orderCode/status — Live progression (OPEN -> KDS_PREP -> READY -> PAID)
  if (
    req.method === 'POST' &&
    (m = pathname.match(/^\/api\/pos\/qr\/orders\/([^/]+)\/status$/))
  ) {
    const orderCode = decodeURIComponent(m[1]);
    const row = database
      .prepare('SELECT id FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1')
      .get(currentTenant.id, orderCode);
    if (!row) {
      sendJson(res, 404, { error: 'Commande QR introuvable' });
      return true;
    }
    const b = (await readJsonBody(req, standardLimit)) || {};
    const allowed = ['QR_PENDING', 'OPEN', 'KDS_PREP', 'READY', 'PAID', 'CANCELLED'];
    const rawStatus = String(b.status || '').trim().toUpperCase();
    const nextStatus = allowed.includes(rawStatus) ? rawStatus : null;
    if (nextStatus) {
      database
        .prepare('UPDATE orders SET status = ? WHERE id = ?')
        .run(nextStatus, row.id);
      if (nextStatus === 'READY' || nextStatus === 'PAID') {
        database
          .prepare("UPDATE order_items SET kds_status = 'READY' WHERE order_id = ?")
          .run(row.id);
      }
    }
    if (b.driverName !== undefined || b.driverPhone !== undefined) {
      database
        .prepare(`
          INSERT OR REPLACE INTO qr_order_driver (
            order_id, tenant_id, driver_name, driver_phone, updated_at
          ) VALUES (?, ?, ?, ?, ?)
        `)
        .run(
          row.id,
          currentTenant.id,
          String(b.driverName || '').trim().slice(0, 80),
          String(b.driverPhone || '').trim().slice(0, 40),
          new Date().toISOString()
        );
    }
    if (!nextStatus && b.driverName === undefined && b.driverPhone === undefined) {
      sendJson(res, 400, { error: 'Statut invalide' });
      return true;
    }
    sendJson(res, 200, { ok: true, orderCode, status: nextStatus || 'UPDATED' });
    return true;
  }

  // POST /api/pos/qr/orders/:orderCode/reject
  if (
    req.method === 'POST' &&
    (m = pathname.match(/^\/api\/pos\/qr\/orders\/([^/]+)\/reject$/))
  ) {
    const orderCode = decodeURIComponent(m[1]);
    const row = database
      .prepare('SELECT id FROM orders WHERE tenant_id = ? AND order_code = ? LIMIT 1')
      .get(currentTenant.id, orderCode);
    if (!row) {
      sendJson(res, 404, { error: 'Commande QR introuvable' });
      return true;
    }
    database.prepare("UPDATE orders SET status = 'CANCELLED' WHERE id = ?").run(row.id);
    sendJson(res, 200, { ok: true, orderCode, status: 'CANCELLED' });
    return true;
  }

  // POST /api/pos/qr/alerts/:id/ack
  if (req.method === 'POST' && (m = pathname.match(/^\/api\/pos\/qr\/alerts\/(\d+)\/ack$/))) {
    const alertId = Number(m[1]);
    database
      .prepare("UPDATE qr_alerts SET status = 'ACK' WHERE id = ? AND tenant_id = ?")
      .run(alertId, currentTenant.id);
    sendJson(res, 200, { ok: true, id: alertId });
    return true;
  }

  // POST /api/pos/kiosk/orders — Self-order Kiosk (Borne Client) creates an UNPAID order with a big number (B-001...)
  if (req.method === 'POST' && pathname === '/api/pos/kiosk/orders') {
    const b = (await readJsonBody(req, standardLimit)) || {};
    const rawItems = Array.isArray(b.items) ? b.items : [];
    if (rawItems.length === 0) {
      sendJson(res, 400, { error: 'Le panier Borne est vide.' });
      return true;
    }
    const nowIso = new Date().toISOString();
    const todayPrefix = nowIso.slice(0, 10);
    // Collect ALL currently active kiosk order codes (unpaid, in kitchen, or ready on TV)
    // so we NEVER generate a duplicate number while an order with that code is still active.
    const activeRows = database
      .prepare(
        "SELECT order_code FROM orders WHERE tenant_id = ? AND channel = 'KIOSK' AND status IN ('KIOSK_UNPAID', 'KDS_PREP', 'READY')"
      )
      .all(currentTenant.id);
    const activeCodes = new Set(
      activeRows.map((r) => String(r.order_code || '').trim().toUpperCase())
    );
    const todayRows = database
      .prepare(
        "SELECT order_code FROM orders WHERE tenant_id = ? AND channel = 'KIOSK' AND created_at LIKE ?"
      )
      .all(currentTenant.id, `${todayPrefix}%`);
    let maxTodaySeq = 0;
    for (const r of todayRows) {
      const mSeq = String(r.order_code || '').match(/(\d+)$/);
      if (mSeq) {
        const n = Number(mSeq[1]);
        if (Number.isFinite(n) && n > maxTodaySeq) maxTodaySeq = n;
      }
    }
    let nextSeq = maxTodaySeq + 1;
    if (nextSeq > 999) nextSeq = 1;
    let candidate = `B-${String(nextSeq).padStart(3, '0')}`;
    let guard = 0;
    while (activeCodes.has(candidate.toUpperCase()) && guard < 999) {
      nextSeq = (nextSeq % 999) + 1;
      candidate = `B-${String(nextSeq).padStart(3, '0')}`;
      guard++;
    }
    const requestedCode = String(b.orderCode || '').trim();
    const orderCode =
      requestedCode && !activeCodes.has(requestedCode.toUpperCase())
        ? requestedCode
        : candidate;
    const notes = String(b.notes || '').trim().slice(0, 250);
    const serviceMode = b.serviceMode === 'dine_in' ? 'dine_in' : 'takeaway';

    let totalMru = 0;
    const resolvedItems = [];
    for (const it of rawItems) {
      const qty = Math.max(1, Math.min(99, Number(it.qty || 1)));
      const unitPrice = Math.max(0, Number(it.unitPrice || 0));
      const pidNum = Number(it.productId);
      const prod = Number.isFinite(pidNum)
        ? database
            .prepare('SELECT id, name_fr, price_retail, kitchen_station FROM products WHERE id = ? AND tenant_id = ?')
            .get(pidNum, currentTenant.id)
        : null;
      const finalPrice = unitPrice > 0 ? unitPrice : Number(prod?.price_retail || 0);
      totalMru += finalPrice * qty;
      resolvedItems.push({
        productId: prod?.id || null,
        sku: String(it.sku || ''),
        nameFr: String(it.nameFr || prod?.name_fr || 'Article'),
        qty,
        unitPrice: finalPrice,
        kitchenStation: String(it.kitchenStation || prod?.kitchen_station || 'KITCHEN'),
        note: String(it.note || '').trim(),
      });
    }

    const ins = database
      .prepare(`
        INSERT INTO orders (
          tenant_id, order_code, table_name, channel, service_mode, delivery_zone,
          delivery_fee_mru, status, pay_method, total_mru, discount_mru,
          customer_name, customer_phone, delivery_address, notes, created_at
        ) VALUES (?, ?, '', 'KIOSK', ?, '', 0, 'KIOSK_UNPAID', 'PENDING', ?, 0, 'Client Borne', '', '', ?, ?)
      `)
      .run(currentTenant.id, orderCode, serviceMode, totalMru, notes, nowIso);
    const orderId = Number(ins.lastInsertRowid);

    const insItem = database.prepare(`
      INSERT INTO order_items (
        order_id, product_id, qty, unit_price, modifiers_json, kitchen_note, kitchen_station, kds_status
      ) VALUES (?, ?, ?, ?, '[]', ?, ?, 'PENDING')
    `);
    for (const ri of resolvedItems) {
      insItem.run(
        orderId,
        ri.productId,
        ri.qty,
        ri.unitPrice,
        ri.note || ri.nameFr,
        ri.kitchenStation
      );
    }

    sendJson(res, 201, {
      ok: true,
      id: orderId,
      orderCode,
      status: 'KIOSK_UNPAID',
      totalMru,
      createdAt: nowIso,
    });
    return true;
  }

  // GET /api/pos/kiosk/orders — Cashier fetches unpaid Borne orders waiting for payment
  if (req.method === 'GET' && pathname === '/api/pos/kiosk/orders') {
    const rows = database
      .prepare(`
        SELECT *
        FROM orders
        WHERE tenant_id = ?
          AND channel = 'KIOSK'
          AND status = 'KIOSK_UNPAID'
        ORDER BY created_at DESC
        LIMIT 50
      `)
      .all(currentTenant.id);

    const itemStmt = database.prepare(`
      SELECT oi.id, oi.product_id, oi.qty, oi.unit_price, oi.kitchen_note, oi.kitchen_station,
             p.sku, p.name_fr, p.name_ar
      FROM order_items oi
      LEFT JOIN products p ON p.id = oi.product_id
      WHERE oi.order_id = ?
    `);

    const formatted = rows.map((o) => ({
      id: o.id,
      orderCode: o.order_code,
      status: o.status,
      serviceMode: o.service_mode || 'takeaway',
      totalMru: Number(o.total_mru || 0),
      notes: o.notes || '',
      createdAt: o.created_at,
      items: itemStmt.all(o.id).map((it) => ({
        productId: it.product_id,
        sku: it.sku || '',
        nameFr: it.name_fr || it.kitchen_note || 'Article',
        nameAr: it.name_ar || '',
        qty: Number(it.qty || 1),
        unitPrice: Number(it.unit_price || 0),
        kitchenStation: it.kitchen_station || 'KITCHEN',
        kitchenNote: it.name_fr ? (it.kitchen_note || '') : '',
      })),
    }));

    sendJson(res, 200, { ok: true, orders: formatted });
    return true;
  }

  // POST /api/pos/kiosk/orders/:orderCode/status — Update Kiosk order status (KDS_PREP, READY, PAID, CANCELLED)
  if (
    req.method === 'POST' &&
    (m = pathname.match(/^\/api\/pos\/kiosk\/orders\/([^/]+)\/status$/))
  ) {
    const orderCode = decodeURIComponent(m[1]);
    const row = database
      .prepare("SELECT id FROM orders WHERE tenant_id = ? AND order_code = ? AND channel = 'KIOSK' LIMIT 1")
      .get(currentTenant.id, orderCode);
    if (!row) {
      sendJson(res, 404, { error: 'Commande Borne introuvable' });
      return true;
    }
    const b = (await readJsonBody(req, standardLimit)) || {};
    const allowed = ['KIOSK_UNPAID', 'KDS_PREP', 'READY', 'PAID', 'CANCELLED'];
    const nextStatus = String(b.status || '').trim().toUpperCase();
    if (!allowed.includes(nextStatus)) {
      sendJson(res, 400, { error: 'Statut Borne invalide' });
      return true;
    }
    database
      .prepare('UPDATE orders SET status = ? WHERE id = ?')
      .run(nextStatus, row.id);
    sendJson(res, 200, { ok: true, orderCode, status: nextStatus });
    return true;
  }

  return false;
}

module.exports = {
  ensureQrMenuSchema,
  touchPosHeartbeat,
  handlePublicQrRoute,
  handlePosQrRoute,
};
