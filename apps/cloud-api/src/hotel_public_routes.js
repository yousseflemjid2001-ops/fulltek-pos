// Full·Tek Hotel — Public Direct Booking Engine (/book/:tenantCode)
// & Public QR Guest Portal (/guest/:tenantCode/:roomNumber)

function escHtml(s) {
  return String(s ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function sendHtml(res, status, html) {
  res.writeHead(status, {
    'Content-Type': 'text/html; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(html);
}

function loadHotelTenantAndState(database, tenantCode) {
  const tenant = database
    .prepare('SELECT * FROM tenants WHERE LOWER(tenant_code) = LOWER(?) LIMIT 1')
    .get(String(tenantCode || '').trim());
  if (!tenant) return null;
  database.exec(`
    CREATE TABLE IF NOT EXISTS hotel_pms_state (
      tenant_id INTEGER PRIMARY KEY,
      state_json TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
  `);
  const row = database
    .prepare('SELECT state_json FROM hotel_pms_state WHERE tenant_id = ?')
    .get(tenant.id);
  let state = {};
  if (row && row.state_json) {
    try {
      state = JSON.parse(row.state_json) || {};
    } catch (_) {
      state = {};
    }
  }
  return { tenant, state };
}

function saveHotelState(database, tenantId, state) {
  database
    .prepare(`
      INSERT INTO hotel_pms_state (tenant_id, state_json, updated_at)
      VALUES (?, ?, CURRENT_TIMESTAMP)
      ON CONFLICT(tenant_id) DO UPDATE SET
        state_json = excluded.state_json,
        updated_at = CURRENT_TIMESTAMP
    `)
    .run(tenantId, JSON.stringify(state));
}

async function handlePublicHotelRoute({
  req,
  res,
  pathname,
  database,
  sendJson,
  readJsonBody,
  standardLimit,
}) {
  // 1. GET /book/:tenantCode — Luxury Direct Booking Engine (0% Commission)
  let m = pathname.match(/^\/book\/([^/]+)\/?$/);
  if (req.method === 'GET' && m) {
    const code = decodeURIComponent(m[1]);
    const loaded = loadHotelTenantAndState(database, code);
    if (!loaded) {
      sendHtml(res, 404, '<h2>Hôtel introuvable</h2>');
      return true;
    }
    const { tenant, state } = loaded;
    const settings = state.directBookingSettings || {};
    const roomTypes = Array.isArray(state.roomTypes) && state.roomTypes.length > 0
      ? state.roomTypes
      : [{ id: 'RT-STD', name: 'Chambre Standard', baseRateMru: 15000, capacityAdults: 2 }];
    const ratePlans = Array.isArray(state.ratePlans) && state.ratePlans.length > 0
      ? state.ratePlans
      : [
          { code: 'RO', name: 'Chambre Seule (RO)', supplementPerNightMru: 0 },
          { code: 'BB', name: 'Petit-Déjeuner inclus (BB)', supplementPerNightMru: 1500 },
        ];
    const tagline = settings.tagline || 'Réservez en direct au meilleur tarif garanti (0 % commission)';
    const today = new Date().toISOString().slice(0, 10);
    const plus2 = new Date(Date.now() + 2 * 86400000).toISOString().slice(0, 10);

    const html = `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>${escHtml(tenant.name)} — Réservation Directe (0 % Commission)</title>
<style>
  *{box-sizing:border-box}
  body{margin:0;font-family:'Segoe UI',system-ui,sans-serif;background:#071122;color:#f8fafc;min-height:100vh}
  .hero{background:linear-gradient(135deg,#091428 0%,#122845 60%,#0b2e33 100%);padding:34px 20px 28px;border-bottom:1px solid rgba(212,175,55,.35);text-align:center}
  .pill{display:inline-block;padding:5px 14px;border-radius:999px;background:rgba(212,175,55,.15);border:1px solid rgba(212,175,55,.5);color:#d4af37;font-size:11px;font-weight:800;letter-spacing:1.2px;text-transform:uppercase}
  h1{margin:12px 0 6px;font-size:28px;font-weight:900}
  .sub{color:#cbd5e1;font-size:14px;max-width:600px;margin:0 auto}
  .wrap{max-width:760px;margin:24px auto;padding:0 16px 40px}
  .card{background:#0f1d35;border:1px solid rgba(212,175,55,.25);border-radius:16px;padding:22px;box-shadow:0 18px 40px rgba(0,0,0,.35)}
  .grid{display:grid;grid-template-columns:1fr 1fr;gap:12px}
  @media(max-width:620px){.grid{grid-template-columns:1fr}}
  label{display:block;font-size:12px;font-weight:700;color:#cbd5e1;margin-bottom:4px}
  input,select{width:100%;padding:11px 12px;border-radius:10px;border:1px solid #334155;background:#081224;color:#fff;font-size:14px}
  .btn{width:100%;margin-top:16px;padding:14px;border:none;border-radius:12px;background:linear-gradient(135deg,#d4af37,#b8891e);color:#091428;font-weight:900;font-size:15px;cursor:pointer}
  .btn:disabled{opacity:.6}
  .summary{margin-top:14px;padding:14px;border-radius:12px;background:#071122;border:1px solid rgba(13,148,136,.45);display:flex;justify-content:space-between;align-items:center}
  .price{font-size:22px;font-weight:900;color:#d4af37}
  .ok{display:none;margin-top:16px;padding:18px;border-radius:14px;background:rgba(5,150,105,.15);border:1px solid #10b981;text-align:center}
</style>
</head>
<body>
  <div class="hero">
    <div class="pill">Réservation Directe Officielle · 0 % Commission</div>
    <h1>${escHtml(tenant.name)}</h1>
    <div class="sub">${escHtml(tagline)} · ${escHtml(tenant.city || '')} ${escHtml(tenant.phone || '')}</div>
  </div>
  <div class="wrap">
    <div class="card">
      <form id="bookForm">
        <div class="grid">
          <div><label>Date d'arrivée *</label><input type="date" id="checkIn" value="${today}" required/></div>
          <div><label>Date de départ *</label><input type="date" id="checkOut" value="${plus2}" required/></div>
          <div>
            <label>Catégorie de Chambre *</label>
            <select id="roomType">
              ${roomTypes.map((rt) => `<option value="${escHtml(rt.id)}" data-rate="${Number(rt.baseRateMru || 15000)}">${escHtml(rt.name)} — ${Number(rt.baseRateMru || 15000)} MRU/nuit</option>`).join('')}
            </select>
          </div>
          <div>
            <label>Formule / Plan Tarifaire</label>
            <select id="ratePlan">
              ${ratePlans.map((rp) => `<option value="${escHtml(rp.code)}" data-sup="${Number(rp.supplementPerNightMru || 0)}">${escHtml(rp.name)} (+${Number(rp.supplementPerNightMru || 0)} MRU)</option>`).join('')}
            </select>
          </div>
          <div><label>Nom &amp; Prénom *</label><input id="guestName" placeholder="Ex: M. Ahmed Ould Salem" required/></div>
          <div><label>Téléphone / WhatsApp *</label><input id="guestPhone" placeholder="Ex: 36 12 34 56" required/></div>
          <div><label>Adultes</label><input type="number" id="adults" min="1" max="6" value="2"/></div>
          <div>
            <label>Garantie / Mode de règlement</label>
            <select id="payMethod">
              <option value="Sur Place">Règlement sur place à l'arrivée</option>
              <option value="Bankily">Acompte Bankily</option>
              <option value="Masrvi">Acompte Masrvi</option>
              <option value="Sedad">Acompte Sedad</option>
              <option value="Carte Bancaire">Carte Bancaire</option>
            </select>
          </div>
        </div>
        <div class="summary">
          <div>
            <div style="font-size:12px;color:#94a3b8" id="nightsLbl">2 nuit(s) · Meilleur tarif direct</div>
            <div style="font-size:11px;color:#34d399">Confirmation immédiate dans le planning de l'hôtel</div>
          </div>
          <div class="price" id="totalLbl">30 000 MRU</div>
        </div>
        <button class="btn" type="submit" id="submitBtn">Confirmer ma Réservation Directe</button>
      </form>
      <div class="ok" id="okBox"></div>
    </div>
  </div>
<script>
  const f=document.getElementById('bookForm');
  function calc(){
    const d1=new Date(document.getElementById('checkIn').value);
    const d2=new Date(document.getElementById('checkOut').value);
    let n=Math.round((d2-d1)/86400000); if(!n||n<1) n=1;
    const rtOpt=document.getElementById('roomType').selectedOptions[0];
    const rpOpt=document.getElementById('ratePlan').selectedOptions[0];
    const rate=Number(rtOpt.dataset.rate||15000)+Number(rpOpt.dataset.sup||0);
    document.getElementById('nightsLbl').textContent=n+' nuit(s) × '+rate.toLocaleString('fr-FR')+' MRU';
    document.getElementById('totalLbl').textContent=(n*rate).toLocaleString('fr-FR')+' MRU';
  }
  ['checkIn','checkOut','roomType','ratePlan'].forEach(id=>document.getElementById(id).addEventListener('change',calc));
  calc();
  f.addEventListener('submit',async(e)=>{
    e.preventDefault();
    const btn=document.getElementById('submitBtn'); btn.disabled=true; btn.textContent='Confirmation en cours...';
    try{
      const r=await fetch('/public/hotel/${encodeURIComponent(code)}/book',{
        method:'POST',headers:{'Content-Type':'application/json'},
        body:JSON.stringify({
          checkInDate:document.getElementById('checkIn').value,
          checkOutDate:document.getElementById('checkOut').value,
          roomTypeId:document.getElementById('roomType').value,
          ratePlanCode:document.getElementById('ratePlan').value,
          guestName:document.getElementById('guestName').value,
          guestPhone:document.getElementById('guestPhone').value,
          adults:Number(document.getElementById('adults').value||1),
          payMethod:document.getElementById('payMethod').value
        })
      });
      const j=await r.json();
      if(!r.ok){alert(j.error||'Erreur réservation'); btn.disabled=false; btn.textContent='Confirmer ma Réservation Directe'; return;}
      f.style.display='none';
      const ok=document.getElementById('okBox');
      ok.style.display='block';
      ok.innerHTML='<h2 style="margin:0 0 8px;color:#34d399">Réservation Confirmée !</h2>'
        +'<p style="margin:0 0 8px">Référence : <b>'+j.code+'</b> · Chambre attribuée : <b>'+j.roomNumber+'</b></p>'
        +'<p style="margin:0;color:#cbd5e1">Montant estimé : <b>'+Number(j.totalMru).toLocaleString('fr-FR')+' MRU</b></p>';
    }catch(err){alert('Erreur réseau'); btn.disabled=false;}
  });
</script>
</body>
</html>`;
    sendHtml(res, 200, html);
    return true;
  }

  // 2. POST /public/hotel/:tenantCode/book — Injects direct booking straight into PMS Rack
  m = pathname.match(/^\/public\/hotel\/([^/]+)\/book\/?$/);
  if (req.method === 'POST' && m) {
    const code = decodeURIComponent(m[1]);
    const loaded = loadHotelTenantAndState(database, code);
    if (!loaded) {
      sendJson(res, 404, { error: 'Hôtel introuvable.' });
      return true;
    }
    const body = await readJsonBody(req, standardLimit);
    const guestName = String(body?.guestName || '').trim();
    const guestPhone = String(body?.guestPhone || '').trim();
    const checkInDate = String(body?.checkInDate || '').trim();
    const checkOutDate = String(body?.checkOutDate || '').trim();
    const roomTypeId = String(body?.roomTypeId || '').trim();
    const ratePlanCode = String(body?.ratePlanCode || 'BB').trim();
    const adults = Math.max(1, Number(body?.adults || 1));
    if (!guestName || !checkInDate || !checkOutDate) {
      sendJson(res, 400, { error: 'Nom, date d\'arrivée et date de départ requis.' });
      return true;
    }
    const { tenant, state } = loaded;
    const rooms = Array.isArray(state.rooms) ? state.rooms : [];
    const reservations = Array.isArray(state.reservations) ? state.reservations : [];
    const roomTypes = Array.isArray(state.roomTypes) ? state.roomTypes : [];
    const ratePlans = Array.isArray(state.ratePlans) ? state.ratePlans : [];

    // Find first free room matching requested category (or any free room)
    const isFree = (rmId) => {
      for (const r of reservations) {
        if (!['OPTION', 'CONFIRMED', 'IN_HOUSE'].includes(r.status)) continue;
        if (r.roomId !== rmId) continue;
        if (checkInDate < r.checkOutDate && checkOutDate > r.checkInDate) return false;
      }
      return true;
    };
    const chosen =
      rooms.find((rm) => rm.housekeepingStatus !== 'OOO' && rm.roomTypeId === roomTypeId && isFree(rm.id)) ||
      rooms.find((rm) => rm.housekeepingStatus !== 'OOO' && isFree(rm.id));
    if (!chosen) {
      sendJson(res, 409, { error: 'Aucune chambre disponible sur ces dates. Essayez d\'autres dates.' });
      return true;
    }
    const rt = roomTypes.find((x) => x.id === chosen.roomTypeId) || { baseRateMru: 15000 };
    const rp = ratePlans.find((x) => x.code === ratePlanCode) || { supplementPerNightMru: 0 };
    const nightlyRateMru = Number(rt.baseRateMru || 15000) + Number(rp.supplementPerNightMru || 0);
    const nextNum = Number(state.resCounter || reservations.length + 1);
    const resCode = `WEB-${String(nextNum).padStart(4, '0')}`;
    const newRes = {
      id: `RES-WEB-${Date.now()}`,
      code: resCode,
      guestName,
      guestPhone,
      nationality: 'Mauritanie',
      roomId: chosen.id,
      ratePlanCode,
      checkInDate,
      checkOutDate,
      adults,
      children: 0,
      nightlyRateMru,
      status: 'CONFIRMED',
      notes: `Réservation Directe Web (0% commission) · Garantie: ${body?.payMethod || 'Sur Place'}`,
      folioLines: [],
    };
    state.reservations = [newRes, ...reservations];
    state.resCounter = nextNum + 1;
    saveHotelState(database, tenant.id, state);
    const nights = Math.max(1, Math.round((new Date(checkOutDate) - new Date(checkInDate)) / 86400000));
    sendJson(res, 201, {
      ok: true,
      code: resCode,
      roomNumber: chosen.number,
      totalMru: nights * nightlyRateMru,
    });
    return true;
  }

  // 3. GET /guest/:tenantCode/:roomNumber — Mobile QR Guest Portal (Sans App)
  m = pathname.match(/^\/guest\/([^/]+)\/([^/]+)\/?$/);
  if (req.method === 'GET' && m) {
    const code = decodeURIComponent(m[1]);
    const roomNumber = decodeURIComponent(m[2]);
    const loaded = loadHotelTenantAndState(database, code);
    if (!loaded) {
      sendHtml(res, 404, '<h2>Hôtel introuvable</h2>');
      return true;
    }
    const { tenant, state } = loaded;
    const settings = state.directBookingSettings || {};
    const rooms = Array.isArray(state.rooms) ? state.rooms : [];
    const reservations = Array.isArray(state.reservations) ? state.reservations : [];
    const rm = rooms.find((x) => String(x.number).toLowerCase() === roomNumber.toLowerCase());
    const inHouse = rm
      ? reservations.find((r) => r.status === 'IN_HOUSE' && r.roomId === rm.id)
      : null;

    let balanceDue = 0;
    if (inHouse && Array.isArray(inHouse.folioLines)) {
      for (const l of inHouse.folioLines) {
        const isCred = l.kind === 'PAYMENT' || l.kind === 'DEPOSIT' || l.kind === 'CREDIT_NOTE';
        balanceDue += isCred ? -Number(l.amountMru || 0) : Number(l.amountMru || 0);
      }
    }

    const html = `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>Chambre ${escHtml(roomNumber)} — ${escHtml(tenant.name)}</title>
<style>
  *{box-sizing:border-box}
  body{margin:0;font-family:'Segoe UI',system-ui,sans-serif;background:#071122;color:#f8fafc;padding:18px 14px 40px}
  .wrap{max-width:460px;margin:0 auto}
  .head{background:linear-gradient(135deg,#0d1b33,#132c4a);border:1px solid rgba(212,175,55,.45);border-radius:16px;padding:18px;text-align:center}
  .gold{color:#d4af37;font-weight:900}
  .wifi{margin-top:12px;display:flex;justify-content:space-around;background:rgba(255,255,255,.05);padding:10px;border-radius:10px;font-size:12px}
  .grid{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:14px}
  .qbtn{background:#0f1d35;border:1px solid rgba(212,175,55,.28);border-radius:12px;padding:14px 10px;color:#fff;font-weight:800;font-size:13px;cursor:pointer;text-align:center}
  .qbtn:active{transform:scale(.97)}
  .box{margin-top:14px;background:#0f1d35;border:1px solid #1e293b;border-radius:14px;padding:14px}
  input,textarea{width:100%;padding:10px;border-radius:10px;border:1px solid #334155;background:#071122;color:#fff;margin-top:6px;font-size:13.5px}
  .send{width:100%;margin-top:10px;padding:12px;border:none;border-radius:10px;background:#d4af37;color:#091428;font-weight:900;font-size:14px;cursor:pointer}
  .toast{display:none;margin-top:10px;padding:10px;border-radius:10px;background:rgba(16,185,129,.2);border:1px solid #10b981;color:#6ee7b7;text-align:center;font-weight:700;font-size:13px}
</style>
</head>
<body>
<div class="wrap">
  <div class="head">
    <div style="font-size:11px;letter-spacing:1.2px;color:#94a3b8;text-transform:uppercase">Portail Client Digital · Sans App</div>
    <h2 style="margin:6px 0 4px">${escHtml(tenant.name)}</h2>
    <div class="gold">Chambre ${escHtml(roomNumber)}${inHouse ? ' · Bienvenue ' + escHtml(inHouse.guestName) : ''}</div>
    <div class="wifi">
      <div>📶 Wi-Fi : <b>${escHtml(settings.wifiSsid || 'FullTek-Hotel-VIP')}</b></div>
      <div>🔑 Code : <b>${escHtml(settings.wifiPassword || 'Palace2026')}</b></div>
    </div>
    <div style="margin-top:8px;font-size:12px;color:#cbd5e1">☕ Petit-déjeuner : ${escHtml(settings.breakfastHours || '06h30 - 10h30')}${inHouse ? ' · Solde Folio : <b>' + Math.round(balanceDue) + ' MRU</b>' : ''}</div>
  </div>

  <div class="grid">
    <button class="qbtn" onclick="quickReq('HOUSEKEEPING','Serviettes supplémentaires')">🛁 Serviettes</button>
    <button class="qbtn" onclick="quickReq('HOUSEKEEPING','Faire le ménage maintenant')">🧹 Ménage</button>
    <button class="qbtn" onclick="quickReq('ROOM_SERVICE','Commande Room Service / Petit-Déj')">🍽️ Room Service</button>
    <button class="qbtn" onclick="quickReq('MAINTENANCE','Signaler panne (Clim / TV / Wi-Fi)')">🔧 Maintenance</button>
    <button class="qbtn" onclick="quickReq('CONCIERGE','Transfert Aéroport / Taxi')">🚕 Transfert / Taxi</button>
    <button class="qbtn" onclick="quickReq('CHECKOUT','Demande Check-Out Express')">🧳 Check-Out Express</button>
  </div>

  <div class="box">
    <div style="font-weight:800;font-size:13px">Demande personnalisée à la Réception :</div>
    <textarea id="customMsg" rows="3" placeholder="Ex: 2 bouteilles d'eau fraîche, oreiller supplémentaire, réveil à 07h00..."></textarea>
    <button class="send" onclick="sendCustom()">Envoyer à la Réception</button>
    <div class="toast" id="toast"></div>
  </div>
</div>
<script>
  async function postReq(category,title,details){
    const t=document.getElementById('toast');
    t.style.display='block'; t.textContent='Envoi en cours...';
    const r=await fetch('/public/hotel/${encodeURIComponent(code)}/guest-request',{
      method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify({
        roomNumber:'${escHtml(roomNumber)}',
        reservationId:'${inHouse ? escHtml(inHouse.id) : ''}',
        guestName:'${inHouse ? escHtml(inHouse.guestName) : ''}',
        category,title,details
      })
    });
    if(r.ok){t.textContent='✅ Demande transmise immédiatement à la réception !';}
    else{t.textContent='⚠️ Erreur envoi, veuillez réessayer.';}
  }
  function quickReq(cat,title){postReq(cat,title,'Demande 1-clic depuis QR Chambre ${escHtml(roomNumber)}');}
  function sendCustom(){
    const v=document.getElementById('customMsg').value.trim();
    if(!v) return;
    postReq('CONCIERGE','Message Client Chambre ${escHtml(roomNumber)}',v);
    document.getElementById('customMsg').value='';
  }
</script>
</body>
</html>`;
    sendHtml(res, 200, html);
    return true;
  }

  // 4. POST /public/hotel/:tenantCode/guest-request — Injects QR Guest Request into PMS Inbox
  m = pathname.match(/^\/public\/hotel\/([^/]+)\/guest-request\/?$/);
  if (req.method === 'POST' && m) {
    const code = decodeURIComponent(m[1]);
    const loaded = loadHotelTenantAndState(database, code);
    if (!loaded) {
      sendJson(res, 404, { error: 'Hôtel introuvable.' });
      return true;
    }
    const body = await readJsonBody(req, standardLimit);
    const { tenant, state } = loaded;
    const list = Array.isArray(state.guestPortalRequests) ? state.guestPortalRequests : [];
    const item = {
      id: `GQR-${Date.now()}`,
      createdAt: new Date().toISOString().slice(0, 16).replace('T', ' '),
      roomNumber: String(body?.roomNumber || ''),
      reservationId: String(body?.reservationId || ''),
      guestName: String(body?.guestName || ''),
      category: String(body?.category || 'CONCIERGE'),
      title: String(body?.title || 'Demande Client'),
      details: String(body?.details || ''),
      amountMru: Number(body?.amountMru || 0),
      status: 'NEW',
      handledBy: '',
    };
    state.guestPortalRequests = [item, ...list].slice(0, 200);
    saveHotelState(database, tenant.id, state);
    sendJson(res, 201, { ok: true, id: item.id });
    return true;
  }

  // 5. GET /public/hotel/:tenantCode/ical/:roomKey.ics — Live RFC 5545 iCal Export for Booking.com / Airbnb / Expedia
  m = pathname.match(/^\/public\/hotel\/([^/]+)\/ical\/([^/]+)\.ics$/i);
  if (req.method === 'GET' && m) {
    const code = decodeURIComponent(m[1]);
    const roomKey = decodeURIComponent(m[2]).trim();
    const loaded = loadHotelTenantAndState(database, code);
    if (!loaded) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end('Hotel introuvable');
      return true;
    }
    const { tenant, state } = loaded;
    const rooms = Array.isArray(state.rooms) ? state.rooms : [];
    const reservations = Array.isArray(state.reservations) ? state.reservations : [];
    const isAll = roomKey.toLowerCase() === 'all';
    const targetRoom = isAll
      ? null
      : rooms.find(
          (r) =>
            String(r.number || '').toLowerCase() === roomKey.toLowerCase() ||
            String(r.id || '').toLowerCase() === roomKey.toLowerCase()
        );
    const activeRes = reservations.filter((r) => {
      if (!['CONFIRMED', 'OPTION', 'IN_HOUSE', 'CHECKED_IN'].includes(String(r.status || ''))) return false;
      if (isAll) return true;
      if (!targetRoom) return false;
      return String(r.roomId || '') === String(targetRoom.id || '');
    });
    const toIcsDate = (ymd) => String(ymd || '').replace(/-/g, '').slice(0, 8);
    const stamp = new Date().toISOString().replace(/[-:]/g, '').slice(0, 15) + 'Z';
    const escIcs = (v) =>
      String(v || '')
        .replace(/\\/g, '\\\\')
        .replace(/,/g, '\\,')
        .replace(/;/g, '\\;')
        .replace(/\r?\n/g, '\\n');

    const lines = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Full-Tek Hotel PMS//Channel Manager iCal 1.0//FR',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      `X-WR-CALNAME:${escIcs(tenant.name)} - ${isAll ? 'Toutes Chambres' : `Chambre ${targetRoom ? targetRoom.number : roomKey}`}`,
    ];
    for (const r of activeRes) {
      const rm = rooms.find((x) => x.id === r.roomId);
      const rmNum = rm ? rm.number : r.roomId || '?';
      const dtStart = toIcsDate(r.checkInDate || r.checkIn);
      let dtEnd = toIcsDate(r.checkOutDate || r.checkOut);
      if (!dtStart) continue;
      if (!dtEnd || dtEnd <= dtStart) dtEnd = dtStart;
      lines.push('BEGIN:VEVENT');
      lines.push(`UID:${escIcs(r.id || r.code)}@hotel.full-tek.com`);
      lines.push(`DTSTAMP:${stamp}`);
      lines.push(`DTSTART;VALUE=DATE:${dtStart}`);
      lines.push(`DTEND;VALUE=DATE:${dtEnd}`);
      lines.push(`SUMMARY:${escIcs(`Reserve Ch. ${rmNum} (${r.companyName || r.source || 'DIRECT'})`)}`);
      lines.push(`DESCRIPTION:${escIcs(`Ref: ${r.code || r.id} | Statut: ${r.status || 'CONFIRMED'}`)}`);
      lines.push('STATUS:CONFIRMED');
      lines.push('END:VEVENT');
    }
    lines.push('END:VCALENDAR');
    res.writeHead(200, {
      'Content-Type': 'text/calendar; charset=utf-8',
      'Content-Disposition': `inline; filename="fulltek-${roomKey.replace(/[^a-zA-Z0-9_-]/g, '')}.ics"`,
      'Cache-Control': 'no-cache, max-age=60',
    });
    res.end(lines.join('\r\n') + '\r\n');
    return true;
  }

  // 6. POST /public/hotel/:tenantCode/ical-proxy — CORS-safe remote .ics fetcher (Airbnb / Booking.com / Expedia)
  m = pathname.match(/^\/public\/hotel\/([^/]+)\/ical-proxy\/?$/);
  if (req.method === 'POST' && m) {
    const body = await readJsonBody(req, standardLimit);
    const targetUrl = String(body?.url || '').trim();
    if (!/^https?:\/\//i.test(targetUrl)) {
      sendJson(res, 400, { error: 'URL iCal invalide (http:// ou https:// requis).' });
      return true;
    }
    try {
      const parsed = new URL(targetUrl);
      const host = parsed.hostname.toLowerCase();
      if (
        host === 'localhost' ||
        host === '::1' ||
        /^127\./.test(host) ||
        /^10\./.test(host) ||
        /^192\.168\./.test(host) ||
        /^169\.254\./.test(host) ||
        /^172\.(1[6-9]|2\d|3[0-1])\./.test(host)
      ) {
        sendJson(res, 403, { error: 'Hôte privé non autorisé.' });
        return true;
      }
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 10000);
      const resp = await fetch(targetUrl, {
        signal: controller.signal,
        headers: { 'User-Agent': 'FullTek-Hotel-ChannelManager/1.0' },
      });
      clearTimeout(timer);
      if (!resp.ok) {
        sendJson(res, 502, { error: `Flux iCal distant indisponible (HTTP ${resp.status}).` });
        return true;
      }
      const icsText = (await resp.text()).slice(0, 512 * 1024);
      if (!icsText.includes('BEGIN:VCALENDAR')) {
        sendJson(res, 422, { error: 'Le lien ne renvoie pas un fichier iCalendar (.ics) valide.' });
        return true;
      }
      sendJson(res, 200, { ok: true, ics: icsText });
    } catch (err) {
      sendJson(res, 502, { error: `Erreur récupération iCal: ${err.message || err}` });
    }
    return true;
  }

  // 7. POST /public/hotel/:tenantCode/ota-webhook — Live OTA Reservation Push (Booking.com / Expedia / Airbnb / Channex)
  m = pathname.match(/^\/public\/hotel\/([^/]+)\/ota-webhook\/?$/);
  if (req.method === 'POST' && m) {
    const code = decodeURIComponent(m[1]);
    const loaded = loadHotelTenantAndState(database, code);
    if (!loaded) {
      sendJson(res, 404, { error: 'Hôtel introuvable.' });
      return true;
    }
    const body = await readJsonBody(req, standardLimit);
    const { tenant, state } = loaded;
    const rooms = Array.isArray(state.rooms) ? state.rooms : [];
    const reservations = Array.isArray(state.reservations) ? state.reservations : [];
    const checkIn = String(body?.checkIn || new Date().toISOString().slice(0, 10));
    const checkOut = String(body?.checkOut || new Date(Date.now() + 2 * 86400000).toISOString().slice(0, 10));
    const roomTypeId = String(body?.roomTypeId || '');
    const requestedRoomNum = String(body?.roomNumber || '');
    const channel = String(body?.channel || 'BOOKING').toUpperCase();
    const externalId = String(body?.externalBookingId || `OTA-${Date.now()}`);

    // Deduplicate by externalBookingId
    if (reservations.some((r) => String(r.notes || '').includes(externalId))) {
      sendJson(res, 200, { ok: true, duplicate: true, externalBookingId: externalId });
      return true;
    }
    const isBusy = (rmId) =>
      reservations.some((r) => {
        const rIn = String(r.checkInDate || r.checkIn || '');
        const rOut = String(r.checkOutDate || r.checkOut || '');
        return (
          r.roomId === rmId &&
          ['CONFIRMED', 'OPTION', 'IN_HOUSE', 'CHECKED_IN'].includes(r.status) &&
          rIn < checkOut &&
          rOut > checkIn
        );
      });
    let chosen = rooms.find((r) => requestedRoomNum && r.number === requestedRoomNum && !isBusy(r.id));
    if (!chosen && roomTypeId) {
      chosen = rooms.find((r) => r.roomTypeId === roomTypeId && !isBusy(r.id));
    }
    if (!chosen) chosen = rooms.find((r) => !isBusy(r.id)) || rooms[0];
    if (!chosen) {
      sendJson(res, 409, { error: 'Aucune chambre configurée.' });
      return true;
    }
    const resCode = `${channel.slice(0, 3)}-${String(Date.now()).slice(-5)}`;
    const rate = Number(body?.nightlyRateMru || 18000);
    const commPct = Number(body?.commissionPct || (channel === 'AIRBNB' ? 3 : 15));
    const vccLast4 = String(body?.vccLast4 || '');
    const newRes = {
      id: `RES-OTA-${Date.now()}`,
      code: resCode,
      roomId: chosen.id,
      guestName: String(body?.guestName || `Client ${channel}`),
      guestPhone: String(body?.guestPhone || ''),
      nationality: String(body?.guestNationality || 'International'),
      companyName: channel,
      checkInDate: checkIn,
      checkOutDate: checkOut,
      status: 'CONFIRMED',
      ratePlanCode: String(body?.ratePlanCode || 'RO'),
      nightlyRateMru: rate,
      depositMru: Number(body?.vccBalanceMru || 0),
      notes: `Ref OTA: ${externalId} | Comm. ${commPct}%${vccLast4 ? ` | VCC ****${vccLast4}` : ''}`,
      folioLines: [],
    };
    state.reservations = [newRes, ...reservations];
    const logs = Array.isArray(state.channelSyncLogs) ? state.channelSyncLogs : [];
    state.channelSyncLogs = [
      {
        id: `CSL-${Date.now()}`,
        at: new Date().toISOString().slice(0, 16).replace('T', ' '),
        channelCode: channel,
        direction: 'PULL_WEBHOOK',
        status: 'OK',
        summary: `Réservation ${resCode} (${newRes.guestName}) · Ch. ${chosen.number} · ${checkIn} -> ${checkOut}`,
        affectedCount: 1,
      },
      ...logs,
    ].slice(0, 200);
    saveHotelState(database, tenant.id, state);
    sendJson(res, 201, { ok: true, code: resCode, roomNumber: chosen.number });
    return true;
  }

  return false;
}

module.exports = { handlePublicHotelRoute };
