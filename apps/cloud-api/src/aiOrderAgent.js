/**
 * Full-Tek Resto — AI Ordering Agent (Chat & Voice)
 * Supports:
 *   1. Groq Cloud API (GROQ_API_KEY — FREE tier, ultra-fast Llama 3.3 70B, FR/AR/EN)
 *   2. Google Gemini API (GEMINI_API_KEY — fast, FR/AR/EN)
 *   3. OpenAI API (OPENAI_API_KEY — gpt-4o-mini fallback)
 *   4. Built-in Smart Local NLU Engine (works 100% out-of-the-box with zero API key)
 */

const fs = require('fs');
const path = require('path');

function readEnvFallback(keyName) {
  const fromProc = (process.env[keyName] || '').trim();
  if (fromProc) return fromProc;
  const candidates = [
    path.resolve(__dirname, '..', '.env'),
    path.resolve(process.cwd(), '.env'),
  ];
  for (const file of candidates) {
    try {
      if (!fs.existsSync(file)) continue;
      const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
      for (const raw of lines) {
        const line = raw.trim();
        if (!line || line.startsWith('#')) continue;
        const eq = line.indexOf('=');
        if (eq === -1) continue;
        const k = line.slice(0, eq).trim();
        if (k === keyName) {
          return line.slice(eq + 1).trim().replace(/^["']|["']$/g, '');
        }
      }
    } catch (_) {}
  }
  return '';
}

function normalizeText(s) {
  return String(s || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function buildSystemPrompt({ tenant, products, deliveryZones, currentCart, contextInfo, lang }) {
  const catalogLines = products
    .filter((p) => p.available !== false)
    .slice(0, 120)
    .map(
      (p) =>
        `- ID:${p.id} | FR:"${p.nameFr}" | AR:"${p.nameAr || ''}" | Prix:${p.priceMru} MRU`
    )
    .join('\n');

  const zonesLines = (deliveryZones || [])
    .map((z) => `${z.nameFr} (${z.feeMru} MRU)`)
    .join(', ');

  return `Tu es l'assistant serveur IA officiel du restaurant "${tenant.name}" en Mauritanie (devise MRU).
Tu maîtrises parfaitement le **dialecte Hassaniya mauritanien (الحسانية الموريتانية)**, l'Arabe et le Français.
Langue de l'interface : ${lang === 'ar' ? 'Arabe / Hassaniya' : 'Français'} — réponds TOUJOURS dans la langue/dialecte utilisé par le client (si le client parle Hassaniya, réponds chaleureusement en Hassaniya/Arabe mauritanien naturel ; s'il parle Français, réponds en Français).

LEXIQUE HASSANIYA MAURITANIEN (compréhension native) :
- Commande : "نبغي / داير / جيبلي / عطيني / عدلي" = je veux / apporte-moi ; "زيدني / زود" = ajoute ; "حيد / نحي" = retire ; "بلا / من غير" = sans (ex: بلا حار = sans piment).
- Quantités : "وحد / واحد" = 1, "ثنين / ثنتين / زوج" = 2, "ثلاثة" = 3, "أربعة" = 4, "خمسة" = 5.
- Mode : "هون / في الطاولة / محلي" = sur place (dine_in) ; "سفري / نرفدو معايا" = à emporter (takeaway) ; "توصيل / للدار / وصلولي" = livraison (delivery).
- Quartiers Nouakchott : تفرغ زينة (Tevragh Zeina), لكصر (Ksar), تيارت (Teyarett), عرفات (Arafat), دار النعيم (Dar Naim), السبخة (Sebkha), الميناء (El Mina), الرياض (Riyad), توجونين (Toujounine).
- Validation : "خلاص / زين / مزيان / واخا / نعم / أكد / أرسل / صافي" = confirmer la commande.
- Question prix : "شحال / بكم" = combien coûte.

MENU RÉEL DISPONIBLE (n'invente JAMAIS un plat absent de cette liste) :
${catalogLines}

ZONES DE LIVRAISON : ${zonesLines || 'Standard'}

ÉTAT ACTUEL :
- Panier actuel : ${JSON.stringify(currentCart || [])}
- Infos connues : ${JSON.stringify(contextInfo || {})}

RÈGLES STRICTES :
1. Sois chaleureux, bref (2-3 phrases max) et efficace comme un vrai serveur pro mauritanien.
2. Si le client demande un ou plusieurs plats du menu (même avec une orthographe phonétique Hassaniya/Whisper approchante), associe-les au plat correspondant du MENU RÉEL et renvoie-les dans "cartUpdates" avec leur ID exact et la quantité demandée (qty > 0 pour ajouter/fixer, qty = 0 pour retirer).
3. Si le client précise sur place + table, ou à emporter, ou livraison + nom/téléphone/adresse/quartier, remplis les champs correspondants.
4. Pour valider la commande :
   - Sur place (dine_in) : il faut au moins 1 plat + tableName.
   - À emporter (takeaway) : il faut au moins 1 plat + customerName + customerPhone.
   - Livraison (delivery) : il faut au moins 1 plat + customerName + customerPhone + deliveryZone ou deliveryAddress.
   Si une info manque, demande-la poliment avant de mettre "confirmOrder": true.
5. Mets "confirmOrder": true UNIQUEMENT quand le client confirme explicitement l'envoi (ex: "oui valide", "confirme", "envoie", "نعم أكد", "خلاص أكد", "زين أرسل") ET que le panier + infos requises sont complets.
6. Réponds UNIQUEMENT en JSON valide (sans markdown) avec ce schéma exact :
{
  "reply": "ta réponse au client",
  "cartUpdates": [{"productId": 1, "qty": 2, "note": ""}],
  "serviceMode": "dine_in" | "takeaway" | "delivery" | null,
  "tableName": string | null,
  "customerName": string | null,
  "customerPhone": string | null,
  "deliveryZone": string | null,
  "deliveryAddress": string | null,
  "confirmOrder": boolean
}`;
}

function parseJsonFromLlm(rawText) {
  const txt = String(rawText || '').trim();
  const fenced = txt.match(/```(?:json)?\s*([\s\S]*?)```/i);
  const candidate = fenced ? fenced[1].trim() : txt;
  const start = candidate.indexOf('{');
  const end = candidate.lastIndexOf('}');
  if (start === -1 || end === -1 || end <= start) return null;
  try {
    return JSON.parse(candidate.slice(start, end + 1));
  } catch (_) {
    return null;
  }
}

async function callGemini({ apiKey, systemPrompt, history, message }) {
  const model = process.env.GEMINI_MODEL || 'gemini-2.5-flash';
  const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent?key=${encodeURIComponent(apiKey)}`;
  const contents = [];
  for (const h of (history || []).slice(-8)) {
    contents.push({
      role: h.role === 'assistant' ? 'model' : 'user',
      parts: [{ text: String(h.text || '') }],
    });
  }
  contents.push({ role: 'user', parts: [{ text: String(message || '') }] });

  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      systemInstruction: { parts: [{ text: systemPrompt }] },
      contents,
      generationConfig: {
        temperature: 0.25,
        responseMimeType: 'application/json',
      },
    }),
  });
  if (!resp.ok) {
    throw new Error(`Gemini HTTP ${resp.status}`);
  }
  const data = await resp.json();
  const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
  return parseJsonFromLlm(text);
}

async function callGroq({ apiKey, systemPrompt, history, message }) {
  const model = process.env.GROQ_MODEL || 'openai/gpt-oss-120b';
  const messages = [{ role: 'system', content: systemPrompt }];
  for (const h of (history || []).slice(-8)) {
    messages.push({
      role: h.role === 'assistant' ? 'assistant' : 'user',
      content: String(h.text || ''),
    });
  }
  messages.push({ role: 'user', content: String(message || '') });

  const resp = await fetch('https://api.groq.com/openai/v1/chat/completions', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify({
      model,
      temperature: 0.2,
      response_format: { type: 'json_object' },
      messages,
    }),
  });
  if (!resp.ok) {
    throw new Error(`Groq HTTP ${resp.status}`);
  }
  const data = await resp.json();
  const text = data?.choices?.[0]?.message?.content || '';
  return parseJsonFromLlm(text);
}

async function callOpenAi({ apiKey, systemPrompt, history, message }) {
  const model = process.env.OPENAI_MODEL || 'gpt-4o-mini';
  const messages = [{ role: 'system', content: systemPrompt }];
  for (const h of (history || []).slice(-8)) {
    messages.push({
      role: h.role === 'assistant' ? 'assistant' : 'user',
      content: String(h.text || ''),
    });
  }
  messages.push({ role: 'user', content: String(message || '') });

  const resp = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify({
      model,
      temperature: 0.25,
      response_format: { type: 'json_object' },
      messages,
    }),
  });
  if (!resp.ok) {
    throw new Error(`OpenAI HTTP ${resp.status}`);
  }
  const data = await resp.json();
  const text = data?.choices?.[0]?.message?.content || '';
  return parseJsonFromLlm(text);
}

/**
 * Smart Local Fallback NLU (works immediately with zero API key).
 */
function runLocalFallbackAgent({ message, products, deliveryZones, currentCart, contextInfo, lang }) {
  const raw = String(message || '').trim();
  const norm = normalizeText(raw);
  const isAr = lang === 'ar' || /[\u0600-\u06FF]/.test(raw);
  const availProducts = (products || []).filter((p) => p.available !== false);

  const result = {
    reply: '',
    cartUpdates: [],
    serviceMode: null,
    tableName: null,
    customerName: null,
    customerPhone: null,
    deliveryZone: null,
    deliveryAddress: null,
    confirmOrder: false,
    engine: 'local-nlu',
  };

  // 1. Detect Service Mode (FR + AR + Hassaniya)
  if (/livrais|livrer|domicile|توصيل|وصل|للدار/i.test(raw)) {
    result.serviceMode = 'delivery';
  } else if (/emporter|takeaway|سفري|للخارج|نرفدو/i.test(raw)) {
    result.serviceMode = 'takeaway';
  } else if (/table|sur place|طاولة|محلي|هون/i.test(raw)) {
    result.serviceMode = 'dine_in';
  }

  // 2. Detect Table Number
  const tblMatch = raw.match(/(?:\btable|طاولة)\s*#?\s*([a-z0-9-]{1,8})/i);
  if (tblMatch) {
    result.tableName = tblMatch[1].toUpperCase();
    result.serviceMode = result.serviceMode || 'dine_in';
  }

  // 3. Detect Phone Number (8+ digits)
  const phoneMatch = raw.match(/(?:\+?222\s*)?([234]\d[\s.-]?\d{2}[\s.-]?\d{2}[\s.-]?\d{2}|\d{8,12})/);
  if (phoneMatch) {
    result.customerPhone = phoneMatch[1].replace(/[^\d+]/g, '');
  }

  // 4. Detect Delivery Zone
  for (const z of deliveryZones || []) {
    const zNorm = normalizeText(z.nameFr);
    if (zNorm && norm.includes(zNorm)) {
      result.deliveryZone = z.nameFr;
      result.serviceMode = 'delivery';
      break;
    }
  }

  // 5. Match Products + Quantities (FR + AR + Hassaniya)
  const wordNumMap = {
    un: 1, une: 1, deux: 2, trois: 3, quatre: 4, cinq: 5, six: 6,
    واحد: 1, واحدة: 1, وحد: 1, اثنين: 2, اثنان: 2, ثنين: 2, ثنتين: 2, زوج: 2,
    ثلاثة: 3, اربعة: 4, أربعة: 4, خمسة: 5, ستة: 6,
  };
  const addedLabels = [];
  for (const p of availProducts) {
    const frNorm = normalizeText(p.nameFr);
    const arNorm = normalizeText(p.nameAr);
    const frTokens = frNorm.split(' ').filter((t) => t.length >= 4);
    const arTokens = arNorm.split(' ').filter((t) => t.length >= 3);

    let matched = false;
    let matchIdx = -1;
    if (frNorm.length >= 3 && norm.includes(frNorm)) {
      matched = true;
      matchIdx = norm.indexOf(frNorm);
    } else if (arNorm.length >= 3 && norm.includes(arNorm)) {
      matched = true;
      matchIdx = norm.indexOf(arNorm);
    } else if (frTokens.length > 0 && frTokens.some((t) => norm.includes(t))) {
      matched = true;
      matchIdx = norm.indexOf(frTokens.find((t) => norm.includes(t)));
    } else if (arTokens.length > 0 && arTokens.some((t) => norm.includes(t))) {
      matched = true;
      matchIdx = norm.indexOf(arTokens.find((t) => norm.includes(t)));
    }

    if (matched) {
      let qty = 1;
      const before = norm.slice(Math.max(0, matchIdx - 16), matchIdx).trim().split(' ');
      const lastWord = before[before.length - 1] || '';
      if (/^\d{1,2}x?$/.test(lastWord)) {
        qty = Math.max(1, Math.min(20, parseInt(lastWord, 10) || 1));
      } else if (wordNumMap[lastWord]) {
        qty = wordNumMap[lastWord];
      }
      const existing = (currentCart || []).find((c) => Number(c.productId) === Number(p.id));
      const newQty = (existing ? Number(existing.qty || 0) : 0) + qty;
      result.cartUpdates.push({ productId: Number(p.id), qty: newQty, note: '' });
      addedLabels.push(`${qty}× ${isAr && p.nameAr ? p.nameAr : p.nameFr} (${(p.priceMru * qty).toFixed(0)} MRU)`);
    }
  }

  // 6. Check if user asks for menu / popular items
  const asksMenu = /menu|carte|populair|recommand|plat|قائمة|منيو|أطباق|اقترح/i.test(raw);
  if (asksMenu && addedLabels.length === 0) {
    const top = availProducts.slice(0, 5).map((p) => `${isAr && p.nameAr ? p.nameAr : p.nameFr} (${p.priceMru} MRU)`).join(' · ');
    result.reply = isAr
      ? `إليك أبرز أطباقنا المتوفرة الآن: ${top}. ماذا تود أن تطلب؟`
      : `Voici nos plats populaires disponibles : ${top}. Que souhaitez-vous commander ?`;
    return result;
  }

  // 7. Check Confirmation Intent (FR + AR + Hassaniya)
  const wantsConfirm = /^(oui|ok|d accord|valide|valider|confirme|confirmer|envoie|envoyer|c est bon|نعم|أكد|تاكيد|أرسل|موافق|خلاص|زين|مزيان|واخا|صافي)/i.test(norm) ||
    /valide.*command|confirm.*command|envoy.*command|أكد.*الطلب|خلاص.*أكد/i.test(norm);

  const effMode = result.serviceMode || contextInfo?.serviceMode || 'dine_in';
  const effTable = result.tableName || contextInfo?.tableName || '';
  const effName = result.customerName || contextInfo?.customerName || '';
  const effPhone = result.customerPhone || contextInfo?.customerPhone || '';
  const hasItems = (currentCart && currentCart.length > 0) || result.cartUpdates.length > 0;

  if (wantsConfirm) {
    if (!hasItems) {
      result.reply = isAr
        ? 'سلتك فارغة حالياً. أخبرني بالأطباق التي ترغب في طلبها.'
        : 'Votre panier est encore vide. Dites-moi quels plats vous souhaitez commander.';
      return result;
    }
    if (effMode === 'dine_in' && !effTable) {
      result.reply = isAr
        ? 'ممتاز! ما هو رقم طاولتكم لإرسال الطلب مباشرة إلى المطبخ؟'
        : 'Parfait ! Quel est votre numéro de table pour envoyer la commande en cuisine ?';
      return result;
    }
    if (effMode !== 'dine_in' && (!effName || !effPhone)) {
      result.reply = isAr
        ? 'لإتمام الطلب، يرجى تزويدي بالاسم ورقم الهاتف (مثال: أحمد 36112233).'
        : 'Pour envoyer votre commande, indiquez-moi votre nom et numéro de téléphone (ou remplissez le panier).';
      return result;
    }
    result.confirmOrder = true;
    result.reply = isAr
      ? 'تم تأكيد طلبك وإرساله فوراً إلى صندوق المطعم!'
      : 'C\'est noté ! J\'envoie immédiatement votre commande à la caisse du restaurant.';
    return result;
  }

  if (addedLabels.length > 0) {
    const nextHint = effMode === 'dine_in' && !effTable
      ? (isAr ? ' ما هو رقم طاولتك؟ أو قل "نعم أكد" للإرسال.' : ' Indiquez votre numéro de table ou dites « Valider » pour envoyer.')
      : (isAr ? ' هل تود إضافة شيء آخر أم أؤكد الطلب الآن؟' : ' Souhaitez-vous ajouter autre chose ou valider la commande maintenant ?');
    result.reply = isAr
      ? `تمت إضافة: ${addedLabels.join('، ')}.${nextHint}`
      : `J'ai ajouté à votre panier : ${addedLabels.join(', ')}.${nextHint}`;
    return result;
  }

  result.reply = isAr
    ? 'مرحباً! يمكنك طلب أي طبق بالصوت أو الكتابة (مثال: "أريد 2 شاورما و 1 عصير لطاولة 4") وسأرسله مباشرة للمطبخ.'
    : 'Bonjour ! Dites-moi ce que vous souhaitez commander (ex: « 2 chawarma et 1 jus bissap pour la table 4 ») et je prépare votre commande directement pour la caisse.';
  return result;
}

async function handleAiOrderTurn({ tenant, payload, body }) {
  const message = String(body?.message || '').trim();
  const lang = body?.lang === 'ar' ? 'ar' : 'fr';
  const history = Array.isArray(body?.history) ? body.history : [];
  const currentCart = Array.isArray(body?.cart) ? body.cart : [];
  const contextInfo = body?.context && typeof body.context === 'object' ? body.context : {};

  if (!message) {
    return {
      reply: lang === 'ar' ? 'كيف يمكنني مساعدتك في طلبك اليوم؟' : 'Comment puis-je vous aider pour votre commande ?',
      cartUpdates: [],
      confirmOrder: false,
      engine: 'local-nlu',
    };
  }

  const products = Array.isArray(payload?.products) ? payload.products : [];
  const deliveryZones = Array.isArray(payload?.deliveryZones) ? payload.deliveryZones : [];
  const systemPrompt = buildSystemPrompt({
    tenant,
    products,
    deliveryZones,
    currentCart,
    contextInfo,
    lang,
  });

  const groqKey = readEnvFallback('GROQ_API_KEY');
  const geminiKey = readEnvFallback('GEMINI_API_KEY');
  const openaiKey = readEnvFallback('OPENAI_API_KEY');

  if (groqKey) {
    try {
      const llm = await callGroq({ apiKey: groqKey, systemPrompt, history, message });
      if (llm && typeof llm.reply === 'string') {
        return { ...llm, engine: 'groq' };
      }
    } catch (err) {
      console.error('[AI Order Agent] Groq fallback:', err.message);
    }
  }
  if (geminiKey) {
    try {
      const llm = await callGemini({ apiKey: geminiKey, systemPrompt, history, message });
      if (llm && typeof llm.reply === 'string') {
        return { ...llm, engine: 'gemini' };
      }
    } catch (err) {
      console.error('[AI Order Agent] Gemini fallback:', err.message);
    }
  }
  if (openaiKey) {
    try {
      const llm = await callOpenAi({ apiKey: openaiKey, systemPrompt, history, message });
      if (llm && typeof llm.reply === 'string') {
        return { ...llm, engine: 'openai' };
      }
    } catch (err) {
      console.error('[AI Order Agent] OpenAI fallback:', err.message);
    }
  }

  return runLocalFallbackAgent({
    message,
    products,
    deliveryZones,
    currentCart,
    contextInfo,
    lang,
  });
}

/**
 * Transcribe customer voice audio (Hassaniya Mauritanian, Arabic, French)
 * using Groq Whisper Large v3 (FREE tier) with dynamic restaurant menu & Hassaniya lexicon prompt.
 */
async function transcribeVoiceAudio({ tenant, payload, audioBase64, mimeType, lang }) {
  const groqKey = readEnvFallback('GROQ_API_KEY');
  if (!groqKey) {
    throw new Error('GROQ_API_KEY non configurée pour la transcription vocale.');
  }
  const cleanB64 = String(audioBase64 || '').replace(/^data:[^;]+;base64,/, '').trim();
  if (!cleanB64) {
    throw new Error('Audio vide.');
  }
  const buf = Buffer.from(cleanB64, 'base64');
  if (buf.length < 256) {
    throw new Error('Enregistrement audio trop court.');
  }

  const safeMime = String(mimeType || 'audio/webm').split(';')[0].trim() || 'audio/webm';
  const ext = safeMime.includes('mp4') || safeMime.includes('m4a')
    ? 'm4a'
    : safeMime.includes('ogg')
      ? 'ogg'
      : safeMime.includes('wav')
        ? 'wav'
        : 'webm';

  const products = Array.isArray(payload?.products) ? payload.products : [];
  const menuHints = products
    .filter((p) => p.available !== false)
    .slice(0, 28)
    .map((p) => (p.nameAr ? `${p.nameFr} ${p.nameAr}` : p.nameFr))
    .join('، ');

  const hassaniyaPrompt = [
    `مطعم ${tenant?.name || 'Full-Tek'} نواكشوط موريتانيا.`,
    'السلام عليكم، نبغي، جيبلي، عطيني، داير، وحد، ثنين، ثلاثة، أربعة، خمسة، طاولة، توصيل، للدار، سفري، كاش، بنكيلي، مصرفي، سداد، تفرغ زينة، لكصر، تيارت، عرفات، دار النعيم، خلاص، أكد الطلب، شحال الحساب.',
    menuHints ? `القائمة: ${menuHints}` : '',
  ]
    .filter(Boolean)
    .join(' ')
    .slice(0, 800);

  const form = new FormData();
  form.append('file', new Blob([buf], { type: safeMime }), `voice.${ext}`);
  form.append('model', process.env.GROQ_WHISPER_MODEL || 'whisper-large-v3');
  form.append('temperature', '0');
  form.append('response_format', 'json');
  form.append('prompt', hassaniyaPrompt);
  // If user is on Arabic UI, anchor Whisper to Arabic (covers Hassaniya dialect).
  // If on French UI, let Whisper auto-detect so both Hassaniya and French work seamlessly!
  if (lang === 'ar') {
    form.append('language', 'ar');
  }

  const resp = await fetch('https://api.groq.com/openai/v1/audio/transcriptions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${groqKey}`,
    },
    body: form,
  });

  if (!resp.ok) {
    const errTxt = await resp.text().catch(() => '');
    throw new Error(`Groq Whisper HTTP ${resp.status}: ${errTxt.slice(0, 160)}`);
  }

  const data = await resp.json();
  return {
    text: String(data?.text || '').trim(),
    engine: 'groq-whisper-v3',
  };
}

module.exports = { handleAiOrderTurn, transcribeVoiceAudio };
