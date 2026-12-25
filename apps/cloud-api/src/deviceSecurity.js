/**
 * Full-Tek ERP — Zero-Trust Device Allowlist & MAC/HWID Security Module
 *
 * Allows tenant owners to lock their Cloud account to a strict list of
 * authorized devices (Windows PCs identified via Print Bridge MAC/HWID,
 * and mobile/laptop devices identified via signed persistent Device ID).
 *
 * Endpoints (under /api/pos/security/*):
 *  - GET    /api/pos/security/devices
 *  - PUT    /api/pos/security/settings
 *  - POST   /api/pos/security/devices
 *  - POST   /api/pos/security/devices/:id/approve
 *  - POST   /api/pos/security/devices/:id/revoke
 *  - DELETE /api/pos/security/devices/:id
 */

const _readyDbs = new WeakSet();

function normalizeMac(raw) {
  const hex = String(raw || '')
    .toUpperCase()
    .replace(/[^0-9A-F]/g, '');
  if (hex.length !== 12) return '';
  return hex.match(/.{2}/g).join(':');
}

function getClientIp(req) {
  const xff = String(req.headers['x-forwarded-for'] || '').trim();
  if (xff) return xff.split(',')[0].trim().slice(0, 80);
  return String(req.socket?.remoteAddress || '').replace(/^::ffff:/, '').slice(0, 80);
}

function ensureDeviceSecuritySchema(database) {
  if (_readyDbs.has(database)) return;
  try {
    const cols = database.prepare('PRAGMA table_info(tenants)').all().map((c) => c.name);
    if (!cols.includes('device_lock_enabled')) {
      database.exec('ALTER TABLE tenants ADD COLUMN device_lock_enabled INTEGER NOT NULL DEFAULT 0');
    }
    if (!cols.includes('max_authorized_devices')) {
      database.exec('ALTER TABLE tenants ADD COLUMN max_authorized_devices INTEGER NOT NULL DEFAULT 15');
    }
  } catch {}

  database.exec(`
    CREATE TABLE IF NOT EXISTS tenant_authorized_devices (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      tenant_id INTEGER NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
      device_id TEXT NOT NULL,
      hwid TEXT NOT NULL DEFAULT '',
      mac_address TEXT NOT NULL DEFAULT '',
      label TEXT NOT NULL DEFAULT 'Poste POS',
      platform TEXT NOT NULL DEFAULT '',
      role_scope TEXT NOT NULL DEFAULT 'ALL',
      status TEXT NOT NULL DEFAULT 'APPROVED',
      last_ip TEXT NOT NULL DEFAULT '',
      last_user_agent TEXT NOT NULL DEFAULT '',
      last_seen_at TEXT NOT NULL,
      created_at TEXT NOT NULL,
      UNIQUE(tenant_id, device_id)
    );
    CREATE INDEX IF NOT EXISTS idx_tenant_auth_devices_tenant
      ON tenant_authorized_devices(tenant_id, status, last_seen_at DESC);
  `);
  _readyDbs.add(database);
}

function findMatchingDevice(database, tenantId, { deviceId, hwid, macAddress }) {
  ensureDeviceSecuritySchema(database);
  const cleanId = String(deviceId || '').trim().slice(0, 120);
  const cleanHwid = String(hwid || '').trim().toUpperCase().slice(0, 80);
  const cleanMac = normalizeMac(macAddress);

  if (cleanId) {
    const byId = database
      .prepare('SELECT * FROM tenant_authorized_devices WHERE tenant_id = ? AND device_id = ? LIMIT 1')
      .get(tenantId, cleanId);
    if (byId) return byId;
  }
  if (cleanHwid && cleanHwid !== 'HWID-UNKNOWN') {
    const byHwid = database
      .prepare('SELECT * FROM tenant_authorized_devices WHERE tenant_id = ? AND UPPER(hwid) = ? LIMIT 1')
      .get(tenantId, cleanHwid);
    if (byHwid) return byHwid;
  }
  if (cleanMac) {
    const byMac = database
      .prepare('SELECT * FROM tenant_authorized_devices WHERE tenant_id = ? AND UPPER(mac_address) = ? LIMIT 1')
      .get(tenantId, cleanMac);
    if (byMac) return byMac;
  }
  return null;
}

function serializeDevice(row) {
  return {
    id: row.id,
    deviceId: row.device_id,
    hwid: row.hwid || '',
    macAddress: row.mac_address || '',
    label: row.label || 'Poste POS',
    platform: row.platform || '',
    roleScope: row.role_scope || 'ALL',
    status: row.status || 'APPROVED',
    lastIp: row.last_ip || '',
    lastUserAgent: row.last_user_agent || '',
    lastSeenAt: row.last_seen_at,
    createdAt: row.created_at,
  };
}

function getTenantLockConfig(database, tenantId) {
  ensureDeviceSecuritySchema(database);
  const row = database
    .prepare('SELECT device_lock_enabled, max_authorized_devices FROM tenants WHERE id = ? LIMIT 1')
    .get(tenantId);
  return {
    deviceLockEnabled: Number(row?.device_lock_enabled || 0) === 1,
    maxAuthorizedDevices: Math.max(1, Number(row?.max_authorized_devices || 15)),
  };
}

function evaluateLoginDevice(database, {
  tenant,
  deviceId,
  hwid = '',
  macAddress = '',
  label = 'Poste POS',
  platform = '',
  req,
}) {
  ensureDeviceSecuritySchema(database);
  const nowIso = new Date().toISOString();
  const cleanId = String(deviceId || '').trim().slice(0, 120) || `DEV-LEGACY-${Date.now()}`;
  const cleanHwid = String(hwid || '').trim().toUpperCase().slice(0, 80);
  const cleanMac = normalizeMac(macAddress);
  const cleanLabel = String(label || 'Poste POS').trim().slice(0, 120) || 'Poste POS';
  const cleanPlatform = String(platform || '').trim().slice(0, 60);
  const ip = req ? getClientIp(req) : '';
  const ua = req ? String(req.headers['user-agent'] || '').slice(0, 220) : '';

  const cfg = getTenantLockConfig(database, tenant.id);
  const existing = findMatchingDevice(database, tenant.id, {
    deviceId: cleanId,
    hwid: cleanHwid,
    macAddress: cleanMac,
  });

  if (existing) {
    const nextHwid = cleanHwid && cleanHwid !== 'HWID-UNKNOWN' ? cleanHwid : (existing.hwid || '');
    const nextMac = cleanMac || (existing.mac_address || '');
    database
      .prepare(`
        UPDATE tenant_authorized_devices
        SET hwid = ?, mac_address = ?, last_ip = ?, last_user_agent = ?, last_seen_at = ?
        WHERE id = ?
      `)
      .run(nextHwid, nextMac, ip, ua, nowIso, existing.id);

    const updated = database
      .prepare('SELECT * FROM tenant_authorized_devices WHERE id = ?')
      .get(existing.id);

    if (cfg.deviceLockEnabled) {
      if (updated.status === 'REVOKED') {
        return {
          allowed: false,
          code: 'DEVICE_REVOKED',
          error: 'Accès bloqué : cet appareil a été révoqué par le propriétaire.',
          device: serializeDevice(updated),
        };
      }
      if (updated.status !== 'APPROVED') {
        return {
          allowed: false,
          code: 'DEVICE_NOT_AUTHORIZED',
          error: 'Appareil en attente d\'approbation. Demandez au propriétaire de l\'autoriser dans Paramétrage → Sécurité.',
          device: serializeDevice(updated),
        };
      }
    }
    return { allowed: true, device: serializeDevice(updated) };
  }

  // New unseen device
  const initialStatus = cfg.deviceLockEnabled ? 'PENDING' : 'APPROVED';
  database
    .prepare(`
      INSERT INTO tenant_authorized_devices (
        tenant_id, device_id, hwid, mac_address, label, platform,
        role_scope, status, last_ip, last_user_agent, last_seen_at, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, 'ALL', ?, ?, ?, ?, ?)
    `)
    .run(
      tenant.id,
      cleanId,
      cleanHwid && cleanHwid !== 'HWID-UNKNOWN' ? cleanHwid : '',
      cleanMac,
      cleanLabel,
      cleanPlatform,
      initialStatus,
      ip,
      ua,
      nowIso,
      nowIso,
    );

  const created = database
    .prepare('SELECT * FROM tenant_authorized_devices WHERE tenant_id = ? AND device_id = ? LIMIT 1')
    .get(tenant.id, cleanId);

  if (cfg.deviceLockEnabled) {
    return {
      allowed: false,
      code: 'DEVICE_NOT_AUTHORIZED',
      error: 'Accès bloqué (Parc Verrouillé) : appareil non autorisé. Le propriétaire vient de recevoir votre demande dans Paramétrage → Sécurité.',
      device: serializeDevice(created),
    };
  }
  return { allowed: true, device: serializeDevice(created) };
}

function enforceRequestDeviceAuth(database, { tenant, req, res, sendJson }) {
  ensureDeviceSecuritySchema(database);
  const cfg = getTenantLockConfig(database, tenant.id);
  if (!cfg.deviceLockEnabled) return true;

  const headerDev = String(req.headers['x-fulltek-device-id'] || '').trim().slice(0, 120);
  const headerHwid = String(req.headers['x-fulltek-hwid'] || '').trim().toUpperCase().slice(0, 80);
  const headerMac = normalizeMac(req.headers['x-fulltek-mac'] || '');
  if (!headerDev && !headerHwid && !headerMac) {
    // Allow legacy clients without header only if no device header was sent
    return true;
  }

  const match = findMatchingDevice(database, tenant.id, {
    deviceId: headerDev,
    hwid: headerHwid,
    macAddress: headerMac,
  });

  if (!match || match.status !== 'APPROVED') {
    sendJson(res, 403, {
      error: match?.status === 'REVOKED'
        ? 'Cet appareil a été révoqué par le propriétaire. Session fermée.'
        : 'Appareil non autorisé par le propriétaire (Parc Verrouillé).',
      code: match?.status === 'REVOKED' ? 'DEVICE_REVOKED' : 'DEVICE_NOT_AUTHORIZED',
      deviceId: headerDev,
    });
    return false;
  }
  return true;
}

async function handlePosSecurityRoute({
  req,
  res,
  pathname,
  database,
  currentTenant,
  sendJson,
  readJsonBody,
}) {
  ensureDeviceSecuritySchema(database);
  const currentDeviceId = String(req.headers['x-fulltek-device-id'] || '').trim().slice(0, 120);
  const currentHwid = String(req.headers['x-fulltek-hwid'] || '').trim().toUpperCase().slice(0, 80);
  const currentMac = normalizeMac(req.headers['x-fulltek-mac'] || '');

  // GET /api/pos/security/devices
  if (req.method === 'GET' && pathname === '/api/pos/security/devices') {
    const cfg = getTenantLockConfig(database, currentTenant.id);
    // Ensure current device is visible in the list
    if (currentDeviceId) {
      const existing = findMatchingDevice(database, currentTenant.id, {
        deviceId: currentDeviceId,
        hwid: currentHwid,
        macAddress: currentMac,
      });
      if (!existing && !cfg.deviceLockEnabled) {
        evaluateLoginDevice(database, {
          tenant: currentTenant,
          deviceId: currentDeviceId,
          hwid: currentHwid,
          macAddress: currentMac,
          label: String(req.headers['x-fulltek-device-name'] || 'Poste Actuel').trim().slice(0, 100),
          req,
        });
      }
    }
    const rows = database
      .prepare(`
        SELECT * FROM tenant_authorized_devices
        WHERE tenant_id = ?
        ORDER BY
          CASE status WHEN 'PENDING' THEN 0 WHEN 'APPROVED' THEN 1 ELSE 2 END ASC,
          last_seen_at DESC
      `)
      .all(currentTenant.id);
    sendJson(res, 200, {
      ok: true,
      deviceLockEnabled: cfg.deviceLockEnabled,
      maxAuthorizedDevices: cfg.maxAuthorizedDevices,
      currentDeviceId,
      devices: rows.map(serializeDevice),
    });
    return true;
  }

  // PUT /api/pos/security/settings
  if (req.method === 'PUT' && pathname === '/api/pos/security/settings') {
    const b = (await readJsonBody(req, 16 * 1024)) || {};
    const cfg = getTenantLockConfig(database, currentTenant.id);
    const nextLock = typeof b.deviceLockEnabled === 'boolean' ? b.deviceLockEnabled : cfg.deviceLockEnabled;
    const nextMax = Number.isFinite(Number(b.maxAuthorizedDevices))
      ? Math.max(1, Math.min(100, Math.round(Number(b.maxAuthorizedDevices))))
      : cfg.maxAuthorizedDevices;

    // Anti-lockout safety: always ensure the Owner's current device is APPROVED before turning lock ON
    if (nextLock && currentDeviceId) {
      const nowIso = new Date().toISOString();
      const existing = findMatchingDevice(database, currentTenant.id, {
        deviceId: currentDeviceId,
        hwid: currentHwid,
        macAddress: currentMac,
      });
      if (existing) {
        database
          .prepare(`UPDATE tenant_authorized_devices SET status = 'APPROVED', hwid = CASE WHEN ? != '' THEN ? ELSE hwid END, mac_address = CASE WHEN ? != '' THEN ? ELSE mac_address END, last_seen_at = ? WHERE id = ?`)
          .run(currentHwid, currentHwid, currentMac, currentMac, nowIso, existing.id);
      } else {
        database
          .prepare(`
            INSERT INTO tenant_authorized_devices (
              tenant_id, device_id, hwid, mac_address, label, platform,
              role_scope, status, last_ip, last_user_agent, last_seen_at, created_at
            ) VALUES (?, ?, ?, ?, ?, 'Propriétaire', 'ALL', 'APPROVED', ?, ?, ?, ?)
          `)
          .run(
            currentTenant.id,
            currentDeviceId,
            currentHwid && currentHwid !== 'HWID-UNKNOWN' ? currentHwid : '',
            currentMac,
            String(b.currentDeviceLabel || req.headers['x-fulltek-device-name'] || 'Poste Propriétaire').trim().slice(0, 100),
            getClientIp(req),
            String(req.headers['user-agent'] || '').slice(0, 220),
            nowIso,
            nowIso,
          );
      }
    }

    database
      .prepare('UPDATE tenants SET device_lock_enabled = ?, max_authorized_devices = ? WHERE id = ?')
      .run(nextLock ? 1 : 0, nextMax, currentTenant.id);

    sendJson(res, 200, {
      ok: true,
      deviceLockEnabled: nextLock,
      maxAuthorizedDevices: nextMax,
    });
    return true;
  }

  // POST /api/pos/security/devices — pre-register a PC MAC / HWID / Device
  if (req.method === 'POST' && pathname === '/api/pos/security/devices') {
    const b = (await readJsonBody(req, 16 * 1024)) || {};
    const label = String(b.label || '').trim().slice(0, 120);
    const mac = normalizeMac(b.macAddress || '');
    const hwid = String(b.hwid || '').trim().toUpperCase().slice(0, 80);
    const devId = String(b.deviceId || '').trim().slice(0, 120) || (mac ? `MAC-${mac.replace(/:/g, '')}` : (hwid || `DEV-MANUAL-${Date.now()}`));
    const roleScope = ['ALL', 'OWNER_ONLY', 'POS_ONLY'].includes(String(b.roleScope || '').toUpperCase())
      ? String(b.roleScope).toUpperCase()
      : 'ALL';
    if (!label) {
      sendJson(res, 400, { error: 'Nom de l\'appareil requis (ex: PC Caisse 1 ou iPhone Patron).' });
      return true;
    }
    const nowIso = new Date().toISOString();
    database
      .prepare(`
        INSERT INTO tenant_authorized_devices (
          tenant_id, device_id, hwid, mac_address, label, platform,
          role_scope, status, last_ip, last_user_agent, last_seen_at, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, 'APPROVED', '', '', ?, ?)
        ON CONFLICT(tenant_id, device_id) DO UPDATE SET
          label = excluded.label,
          hwid = CASE WHEN excluded.hwid != '' THEN excluded.hwid ELSE hwid END,
          mac_address = CASE WHEN excluded.mac_address != '' THEN excluded.mac_address ELSE mac_address END,
          role_scope = excluded.role_scope,
          status = 'APPROVED',
          last_seen_at = excluded.last_seen_at
      `)
      .run(currentTenant.id, devId, hwid, mac, label, String(b.platform || 'Manuel').slice(0, 60), roleScope, nowIso, nowIso);
    sendJson(res, 200, { ok: true });
    return true;
  }

  // POST /api/pos/security/devices/:id/approve
  let m = pathname.match(/^\/api\/pos\/security\/devices\/(\d+)\/approve$/);
  if (req.method === 'POST' && m) {
    const id = Number(m[1]);
    database
      .prepare("UPDATE tenant_authorized_devices SET status = 'APPROVED' WHERE id = ? AND tenant_id = ?")
      .run(id, currentTenant.id);
    sendJson(res, 200, { ok: true });
    return true;
  }

  // POST /api/pos/security/devices/:id/revoke
  m = pathname.match(/^\/api\/pos\/security\/devices\/(\d+)\/revoke$/);
  if (req.method === 'POST' && m) {
    const id = Number(m[1]);
    const target = database
      .prepare('SELECT * FROM tenant_authorized_devices WHERE id = ? AND tenant_id = ? LIMIT 1')
      .get(id, currentTenant.id);
    if (!target) {
      sendJson(res, 404, { error: 'Appareil introuvable.' });
      return true;
    }
    const cfg = getTenantLockConfig(database, currentTenant.id);
    if (cfg.deviceLockEnabled && currentDeviceId && target.device_id === currentDeviceId) {
      sendJson(res, 400, { error: 'Impossible de révoquer votre propre poste actif pendant que le Parc Verrouillé est activé.' });
      return true;
    }
    database
      .prepare("UPDATE tenant_authorized_devices SET status = 'REVOKED' WHERE id = ? AND tenant_id = ?")
      .run(id, currentTenant.id);
    sendJson(res, 200, { ok: true });
    return true;
  }

  // DELETE /api/pos/security/devices/:id
  m = pathname.match(/^\/api\/pos\/security\/devices\/(\d+)$/);
  if (req.method === 'DELETE' && m) {
    const id = Number(m[1]);
    const target = database
      .prepare('SELECT * FROM tenant_authorized_devices WHERE id = ? AND tenant_id = ? LIMIT 1')
      .get(id, currentTenant.id);
    const cfg = getTenantLockConfig(database, currentTenant.id);
    if (target && cfg.deviceLockEnabled && currentDeviceId && target.device_id === currentDeviceId) {
      sendJson(res, 400, { error: 'Impossible de supprimer votre propre poste actif pendant que le Parc Verrouillé est activé.' });
      return true;
    }
    database
      .prepare('DELETE FROM tenant_authorized_devices WHERE id = ? AND tenant_id = ?')
      .run(id, currentTenant.id);
    sendJson(res, 200, { ok: true });
    return true;
  }

  return false;
}

module.exports = {
  ensureDeviceSecuritySchema,
  evaluateLoginDevice,
  enforceRequestDeviceAuth,
  handlePosSecurityRoute,
};
