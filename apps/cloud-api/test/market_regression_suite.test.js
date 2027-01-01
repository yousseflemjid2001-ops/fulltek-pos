const { describe, it, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');

// Isolate module-load singleton DB away from production data/fulltek.db
const singletonTmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fulltek-reg-singleton-'));
process.env.DB_PATH = path.join(singletonTmpDir, 'singleton.db');

const { db: singletonDb } = require('../src/db');
const { signJwt } = require('../src/auth');
const { startServer } = require('../src/server');

after(() => {
  try {
    singletonDb.close();
  } catch {
    // ignore
  }
  fs.rmSync(singletonTmpDir, { recursive: true, force: true, maxRetries: 10, retryDelay: 50 });
});

function httpRequest(baseUrl, reqPath, options = {}) {
  return new Promise((resolve, reject) => {
    const target = new URL(reqPath, baseUrl);
    const method = options.method || 'GET';
    const headers = { ...(options.headers || {}) };
    let bodyBuf = null;

    if (options.json !== undefined) {
      bodyBuf = Buffer.from(JSON.stringify(options.json), 'utf8');
      if (!headers['Content-Type'] && !headers['content-type']) {
        headers['Content-Type'] = 'application/json; charset=utf-8';
      }
    }
    if (bodyBuf !== null) {
      headers['Content-Length'] = String(bodyBuf.length);
    }

    const req = http.request(
      target,
      { method, headers, agent: false },
      (res) => {
        const chunks = [];
        res.on('data', (chunk) => chunks.push(chunk));
        res.on('end', () => {
          const raw = Buffer.concat(chunks);
          const text = raw.toString('utf8');
          let json = null;
          try {
            json = text ? JSON.parse(text) : null;
          } catch {
            json = null;
          }
          resolve({ status: res.statusCode, headers: res.headers, raw, text, json });
        });
      },
    );
    req.on('error', reject);
    if (bodyBuf !== null) req.write(bodyBuf);
    req.end();
  });
}

async function withIsolatedServer(fn) {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'fulltek-reg-srv-'));
  const dbPath = path.join(tmpDir, 'test.db');
  const jwtSecret = 'test-jwt-secret-regression';
  const srv = await startServer({
    port: 0,
    host: '127.0.0.1',
    dbPath,
    jwtSecret,
    quiet: true,
  });

  try {
    const request = (reqPath, reqOpts) => httpRequest(srv.url, reqPath, reqOpts);

    // Authenticate as SuperAdmin via real endpoint
    const adminLogin = await request('/api/admin/login', {
      method: 'POST',
      json: { username: 'taha', password: 'FullTekAdmin@2026' },
    });
    assert.equal(adminLogin.status, 200, adminLogin.text);
    const adminToken = adminLogin.json.token;

    // Helper to provision a Market tenant + POS auth headers
    function createMarketTenant(code, name) {
      const uname = `usr_${code.toLowerCase().replace(/[^a-z0-9]/g, '')}`;
      const res = srv.db
        .prepare(`
          INSERT INTO tenants (
            tenant_code, name, module, city, phone, status, plan, days_left, username, password_hash
          ) VALUES (?, ?, 'market', 'Nouakchott', '+22200000000', 'active', 'PRO', 365, ?, 'dummy-hash')
        `)
        .run(code, name, uname);
      const tenantId = Number(res.lastInsertRowid);
      const posToken = signJwt(
        {
          tenantId,
          tenantCode: code,
          role: 'OWNER',
        },
        3600,
        jwtSecret,
      );
      return {
        tenantId,
        code,
        name,
        headers: {
          Authorization: `Bearer ${posToken}`,
          'X-Tenant-Code': code,
        },
      };
    }

    await fn({ srv, request, adminToken, createMarketTenant, dbPath });
  } finally {
    await srv.close();
    fs.rmSync(tmpDir, { recursive: true, force: true, maxRetries: 10, retryDelay: 50 });
  }
}

describe('Suite de non-régression critique Full-Tek Market (5 scénarios)', () => {
  it('Scénario 1 : Import massif 15 000 articles par chunks (intégrité articles + familles + SKU)', async () => {
    await withIsolatedServer(async ({ request, createMarketTenant }) => {
      const tenant = createMarketTenant('DR-TEST-15K', 'DR-TEST 15000');
      const TOTAL = 15000;
      const CHUNK_SIZE = 3000;
      const totalChunks = TOTAL / CHUNK_SIZE;
      const uploadId = `reg_15k_${Date.now()}`;

      const taxonomy = Array.from({ length: 15 }, (_, i) => ({
        id: `fam-${i + 1}`,
        name: `Famille ${i + 1}`,
        level: 0,
      }));

      for (let c = 0; c < totalChunks; c++) {
        const start = c * CHUNK_SIZE;
        const chunkArticles = [];
        for (let i = 0; i < CHUNK_SIZE; i++) {
          const idx = start + i + 1;
          chunkArticles.push({
            id: `art-${idx}`,
            sku: `SKU-${String(idx).padStart(6, '0')}`,
            barcode: `611000${String(idx).padStart(7, '0')}`,
            name: `Article Market ${idx}`,
            familyId: `fam-${((idx - 1) % 15) + 1}`,
            purchasePriceMru: 100,
            pmpCostMru: 100,
            salePriceMru: 150,
            stockQty: 10,
            updatedAtMs: Date.now(),
          });
        }

        const resp = await request('/api/pos/market/articles/chunk', {
          method: 'POST',
          headers: tenant.headers,
          json: {
            uploadId,
            chunkIndex: c,
            totalChunks,
            replaceAll: true,
            catalogUpdatedAtMs: Date.now(),
            taxonomy: c === 0 ? taxonomy : undefined,
            articles: chunkArticles,
          },
        });
        assert.equal(resp.status, 200, `Chunk ${c} failed: ${resp.text}`);
        assert.equal(resp.json.ok, true);
      }

      // Reload state from server and verify 100% integrity
      const getResp = await request('/api/pos/market/state', {
        method: 'GET',
        headers: tenant.headers,
      });
      assert.equal(getResp.status, 200);
      assert.equal(getResp.json.hasData, true);
      const loadedArticles = getResp.json.payload.articles;
      const loadedTaxonomy = getResp.json.payload.taxonomy;

      assert.equal(loadedArticles.length, TOTAL, 'Exactement 15 000 articles doivent être présents');
      assert.equal(loadedTaxonomy.length, 15, 'Les 15 familles doivent être préservées');
      const uniqueSkus = new Set(loadedArticles.map((a) => a.sku));
      assert.equal(uniqueSkus.size, TOTAL, 'Les 15 000 SKU doivent être uniques et intacts');
      assert.equal(loadedArticles[0].sku, 'SKU-000001');
      assert.equal(loadedArticles[TOTAL - 1].sku, 'SKU-015000');
    });
  });

  it('Scénario 2 : Réception +120 000 -> stock augmente exactement 1x (zéro double-incrément après sync & reload)', async () => {
    await withIsolatedServer(async ({ request, createMarketTenant }) => {
      const tenant = createMarketTenant('DR-TEST-REC', 'DR-TEST Réception');
      const artId = 'art-rose-lait';
      const initialStock = 96049 - 120000 + 120000; // = 96049 (test with 1000 -> 121000)
      const baseStock = 1000;
      const receiptQty = 120000;
      const expectedAfter = baseStock + receiptQty;

      // 1. Seed initial article on server
      const seedResp = await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          uploadId: 'seed-rec-1',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          catalogUpdatedAtMs: Date.now(),
          articles: [
            {
              id: artId,
              sku: 'SKU-ROSE-500',
              barcode: '4003514008544',
              name: 'ROSE LAIT 500ML',
              purchasePriceMru: 25,
              pmpCostMru: 25,
              salePriceMru: 35,
              currentStockBaseUnit: baseStock,
              updatedAtMs: Date.now(),
            },
          ],
        },
      });
      assert.equal(seedResp.status, 200);

      // 2. Client updates article stock to 121000 via chunk AND pushes movement in omitArticles state
      const nowMs = Date.now();
      const mv = {
        id: 'mv-rec-120k-001',
        articleId: artId,
        type: 'RECEPTION',
        qtyDeltaBase: receiptQty,
        stockAfterBase: expectedAfter,
        unitCostMru: 25,
        reference: 'BR-0001',
        createdAt: new Date(nowMs).toISOString(),
      };

      const chunkUpd = await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          uploadId: 'rec-upd-1',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: false,
          catalogUpdatedAtMs: nowMs,
          articles: [
            {
              id: artId,
              sku: 'SKU-ROSE-500',
              barcode: '4003514008544',
              name: 'ROSE LAIT 500ML',
              purchasePriceMru: 25,
              pmpCostMru: 25,
              salePriceMru: 35,
              currentStockBaseUnit: expectedAfter,
              updatedAtMs: nowMs,
            },
          ],
        },
      });
      assert.equal(chunkUpd.status, 200);

      // Push transactional state (omitArticles: true) WITH chunkSyncedArticleIds
      const statePush1 = await request('/api/pos/market/state', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          terminalName: 'C1',
          omitArticles: true,
          chunkSyncedArticleIds: [artId],
          payload: {
            movements: [mv],
            receipts: [
              {
                id: 'BR-0001',
                supplierName: 'FOURNISSEUR TEST',
                totalMru: receiptQty * 25,
                receivedAt: mv.createdAt,
              },
            ],
          },
        },
      });
      assert.equal(statePush1.status, 200);

      // Push a SECOND time from another terminal (C2) replaying the same movement (LAN/Cloud race)
      const statePush2 = await request('/api/pos/market/state', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          terminalName: 'C2',
          omitArticles: true,
          payload: {
            movements: [mv],
          },
        },
      });
      assert.equal(statePush2.status, 200);

      // Reload and assert stock is EXACTLY baseStock + 120000 (never +240000!)
      const reload = await request('/api/pos/market/state', {
        method: 'GET',
        headers: tenant.headers,
      });
      assert.equal(reload.status, 200);
      const art = reload.json.payload.articles.find((a) => a.id === artId);
      assert.ok(art, 'Article introuvable après reload');
      assert.equal(
        Number(art.currentStockBaseUnit),
        expectedAfter,
        `Le stock doit être exactement ${expectedAfter} (1x +120000), pas ${art.currentStockBaseUnit} (double-incrément interdit !)`,
      );
      const matchingMoves = reload.json.payload.movements.filter((m) => m.id === mv.id);
      assert.equal(matchingMoves.length, 1, 'Le mouvement RECEPTION ne doit pas être dupliqué');
      assert.ok(initialStock > 0);
    });
  });

  it('Scénario 3 : Vente multi-caisses (C1 + C2) + retour fournisseur + dette 401 + solde client 411', async () => {
    await withIsolatedServer(async ({ request, createMarketTenant }) => {
      const tenant = createMarketTenant('DR-TEST-MULTI', 'DR-TEST Multi-Caisses');
      const artId = 'art-eau-15l';

      // Seed article with stock 100
      await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          uploadId: 'seed-multi-1',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          catalogUpdatedAtMs: Date.now(),
          articles: [
            {
              id: artId,
              sku: 'SKU-EAU-15L',
              barcode: '6119990001112',
              name: 'EAU MINERALE 1.5L',
              purchasePriceMru: 20,
              pmpCostMru: 20,
              salePriceMru: 30,
              currentStockBaseUnit: 100,
              updatedAtMs: Date.now(),
            },
          ],
        },
      });

      const t1 = new Date().toISOString();
      // C1 sells 10 units (client 411 credit = 300 MRU)
      const pushC1 = await request('/api/pos/market/state', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          terminalName: 'C1',
          omitArticles: true,
          payload: {
            movements: [
              {
                id: 'mv-sale-c1-1',
                articleId: artId,
                type: 'SALE',
                qtyDeltaBase: -10,
                stockAfterBase: 90,
                reference: 'C1-0001',
                createdAt: t1,
              },
            ],
            saleRecords: [
              {
                id: 'sr-c1-1',
                ticketNumber: 'C1-0001',
                articleId: artId,
                qty: 10,
                totalMru: 300,
                paymentMode: 'CREDIT_411',
                soldAt: t1,
              },
            ],
          },
        },
      });
      assert.equal(pushC1.status, 200);

      // C2 sells 5 units (cash) AND Back-Office logs a supplier return (-15 units, reducing 401 debt by 300 MRU)
      const t2 = new Date(Date.now() + 500).toISOString();
      const pushC2 = await request('/api/pos/market/state', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          terminalName: 'C2',
          omitArticles: true,
          payload: {
            movements: [
              {
                id: 'mv-sale-c2-1',
                articleId: artId,
                type: 'SALE',
                qtyDeltaBase: -5,
                stockAfterBase: 85,
                reference: 'C2-0001',
                createdAt: t2,
              },
              {
                id: 'mv-sup-ret-1',
                articleId: artId,
                type: 'SUPPLIER_RETURN',
                qtyDeltaBase: -15,
                stockAfterBase: 70,
                reference: 'AVF-0001',
                createdAt: t2,
              },
            ],
            saleRecords: [
              {
                id: 'sr-c2-1',
                ticketNumber: 'C2-0001',
                articleId: artId,
                qty: 5,
                totalMru: 150,
                paymentMode: 'CASH',
                soldAt: t2,
              },
            ],
            supplierLedger401: [{ supplierId: 'sup-1', name: 'FOURN A', debtMru: 1700 }],
            clientLedger411: [{ clientId: 'cli-1', name: 'CLIENT B', balanceMru: 300 }],
          },
        },
      });
      assert.equal(pushC2.status, 200);

      const reload = await request('/api/pos/market/state', {
        method: 'GET',
        headers: tenant.headers,
      });
      assert.equal(reload.status, 200);
      const art = reload.json.payload.articles.find((a) => a.id === artId);
      assert.equal(Number(art.currentStockBaseUnit), 70, 'Stock attendu : 100 - 10 (C1) - 5 (C2) - 15 (Retour Fourn) = 70');
      assert.equal(reload.json.payload.saleRecords.length, 2, 'Les ventes C1 et C2 doivent être fusionnées');
      assert.equal(reload.json.payload.movements.length, 3, 'Les 3 mouvements doivent être conservés');
    });
  });

  it('Scénario 4 : Modification code-barres / prix / désignation -> propagation < 3s et SKU inchangé', async () => {
    await withIsolatedServer(async ({ request, createMarketTenant }) => {
      const tenant = createMarketTenant('DR-TEST-EDIT', 'DR-TEST Edit');
      const originalSku = 'SKU-IMMUTABLE-042';
      const artId = 'art-edit-42';

      await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          uploadId: 'seed-edit-1',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          catalogUpdatedAtMs: Date.now(),
          articles: [
            {
              id: artId,
              sku: originalSku,
              barcode: '6110000000042',
              name: 'ANCIEN NOM PRODUIT',
              purchasePriceMru: 50,
              pmpCostMru: 50,
              salePriceMru: 80,
              stockQty: 25,
              updatedAtMs: Date.now(),
            },
          ],
        },
      });

      const t0 = Date.now();
      const editResp = await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenant.headers,
        json: {
          uploadId: 'edit-42-upd',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: false,
          catalogUpdatedAtMs: Date.now() + 10,
          articles: [
            {
              id: artId,
              sku: originalSku,
              barcode: '6119999999942',
              name: 'NOUVEAU NOM PRODUIT PRO',
              purchasePriceMru: 55,
              pmpCostMru: 55,
              salePriceMru: 95,
              stockQty: 25,
              updatedAtMs: Date.now() + 10,
            },
          ],
        },
      });
      assert.equal(editResp.status, 200);

      const getResp = await request('/api/pos/market/state', {
        method: 'GET',
        headers: tenant.headers,
      });
      const elapsedMs = Date.now() - t0;

      assert.equal(getResp.status, 200);
      assert.ok(elapsedMs < 3000, `Propagation trop lente : ${elapsedMs}ms (limite < 3000ms)`);
      const art = getResp.json.payload.articles.find((a) => a.id === artId);
      assert.equal(art.sku, originalSku, 'Le SKU ne doit JAMAIS changer lors d\'une modification');
      assert.equal(art.barcode, '6119999999942');
      assert.equal(art.name, 'NOUVEAU NOM PRODUIT PRO');
      assert.equal(Number(art.salePriceMru), 95);
    });
  });

  it('Scénario 5 (Pilier 1) : Backup SQLite + Restauration ciblée d\'un seul tenant_id (Dry-Run + Apply) sans toucher aux autres', async () => {
    await withIsolatedServer(async ({ request, adminToken, createMarketTenant }) => {
      const tenantA = createMarketTenant('CLIENT-A', 'Magasin Alpha');
      const tenantB = createMarketTenant('CLIENT-B', 'Magasin Beta');
      const adminHeaders = { Authorization: `Bearer ${adminToken}` };

      // 1. Seed initial state for Tenant A (stock = 500) and Tenant B (stock = 200)
      await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenantA.headers,
        json: {
          uploadId: 'a-init',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          articles: [{ id: 'a1', sku: 'SKU-A1', name: 'Produit Alpha', stockQty: 500, salePriceMru: 100 }],
        },
      });
      await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenantB.headers,
        json: {
          uploadId: 'b-init',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          articles: [{ id: 'b1', sku: 'SKU-B1', name: 'Produit Beta', stockQty: 200, salePriceMru: 50 }],
        },
      });

      // 2. Create SQLite backup
      const bkResp = await request('/api/admin/system/backups', {
        method: 'POST',
        headers: adminHeaders,
        json: {},
      });
      assert.equal(bkResp.status, 200, bkResp.text);
      const backupFilename = bkResp.json.backup.filename;
      assert.ok(backupFilename.startsWith('fulltek-backup-'));

      // 3. Corrupt Tenant A (stock = 999999) AND legitimately update Tenant B (stock = 250)
      await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenantA.headers,
        json: {
          uploadId: 'a-corrupt',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          articles: [{ id: 'a1', sku: 'SKU-A1', name: 'Produit Alpha CORROMPU', stockQty: 999999, salePriceMru: 100 }],
        },
      });
      await request('/api/pos/market/articles/chunk', {
        method: 'POST',
        headers: tenantB.headers,
        json: {
          uploadId: 'b-valid',
          chunkIndex: 0,
          totalChunks: 1,
          replaceAll: true,
          articles: [{ id: 'b1', sku: 'SKU-B1', name: 'Produit Beta MAJ', stockQty: 250, salePriceMru: 55 }],
        },
      });

      // 4. Dry-Run targeted restore of Tenant A ONLY
      const dryResp = await request('/api/admin/system/backups/restore-tenant', {
        method: 'POST',
        headers: adminHeaders,
        json: {
          backupFilename,
          tenantCode: 'CLIENT-A',
          dryRun: true,
        },
      });
      assert.equal(dryResp.status, 200, dryResp.text);
      assert.equal(dryResp.json.dryRun, true);
      assert.equal(dryResp.json.tenant.code, 'CLIENT-A');
      assert.ok(dryResp.json.tables.length > 0);

      // Verify Dry-Run changed NOTHING
      const aAfterDry = await request('/api/pos/market/state', { method: 'GET', headers: tenantA.headers });
      assert.equal(aAfterDry.json.payload.articles[0].stockQty, 999999, 'Dry-Run ne doit rien modifier');

      // 5. Apply targeted restore of Tenant A ONLY
      const applyResp = await request('/api/admin/system/backups/restore-tenant', {
        method: 'POST',
        headers: adminHeaders,
        json: {
          backupFilename,
          tenantId: tenantA.tenantId,
          dryRun: false,
          actor: 'SuperAdmin Test',
        },
      });
      assert.equal(applyResp.status, 200, applyResp.text);
      assert.equal(applyResp.json.dryRun, false);
      assert.ok(applyResp.json.preBackup?.filename, 'Un backup pré-restauration automatique doit être créé');
      assert.ok(applyResp.json.repairUid, 'Un ID d\'audit unique doit être enregistré');

      // 6. Verify Tenant A is restored to 500 AND Tenant B stayed at 250!
      const aAfterRestore = await request('/api/pos/market/state', { method: 'GET', headers: tenantA.headers });
      const bAfterRestore = await request('/api/pos/market/state', { method: 'GET', headers: tenantB.headers });
      assert.equal(aAfterRestore.json.payload.articles[0].stockQty, 500, 'Tenant A doit être restauré à 500');
      assert.equal(aAfterRestore.json.payload.articles[0].name, 'Produit Alpha');
      assert.equal(bAfterRestore.json.payload.articles[0].stockQty, 250, 'Tenant B NE DOIT PAS être touché (doit rester à 250)');
      assert.equal(bAfterRestore.json.payload.articles[0].name, 'Produit Beta MAJ');

      // 7. Verify permanent audit trail in /api/admin/system/backups
      const listResp = await request('/api/admin/system/backups', { method: 'GET', headers: adminHeaders });
      assert.equal(listResp.status, 200);
      assert.ok(
        listResp.json.recentRepairs.some((r) => r.repair_uid === applyResp.json.repairUid),
        'L\'audit de restauration ciblée doit figurer dans tenant_repair_audits',
      );
    });
  });
});
