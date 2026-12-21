import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/market_models.dart';
import '../services/export_helper.dart';
import '../services/market_label_scale_service.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/social_promo_studio_dialog.dart';

/// 🚀 Studio IA Market — Top 3 Prioritaire (Étude Stratégique IA 2026)
/// - LOT 1 : 🛒 Générateur IA de Flyers & Catalogues Promo WhatsApp (A4 Couleur + WhatsApp + Synchro Caisse)
/// - LOT 2 : 🔥 Promo Flash Anti-DLC Automatique (FEFO IA) & 💳 Fidélité Cashback WhatsApp
/// - LOT 3 : 🛡️ Sentinelle Anti-Vol & Anomalies Caisse IA + 📄 Assistant OCR Factures Fournisseurs
class MarketAiStudioView extends StatefulWidget {
  final PosStore store;
  const MarketAiStudioView({super.key, required this.store});

  @override
  State<MarketAiStudioView> createState() => _MarketAiStudioViewState();
}

class _MarketAiStudioViewState extends State<MarketAiStudioView> {
  int _activeLot = 0; // 0 = LOT 1 Flyers, 1 = LOT 2 Anti-DLC & Cashback, 2 = LOT 3 Sentinelle & OCR

  // ── LOT 1 State : Générateur IA de Flyers Promo ──
  String _flyerTheme = 'WEEKEND'; // WEEKEND | RAMADAN | FIN_MOIS | RENTREE | FLASH
  late final TextEditingController _flyerTitleCtrl;
  late final TextEditingController _flyerSubtitleCtrl;
  final Map<String, double> _flyerSelectedDiscounts = {}; // articleId -> discount %

  // ── LOT 2 State : Anti-DLC & Cashback ──
  int _dlcWindowDays = 14;
  double _cashbackPercent = 2.0;
  int _inactiveDaysThreshold = 14;

  // ── LOT 3 State : OCR Facture Fournisseur ──
  final TextEditingController _ocrRawCtrl = TextEditingController();
  final TextEditingController _ocrSupplierCtrl = TextEditingController();

  MarketStore get _mkt => widget.store.market;

  @override
  void initState() {
    super.initState();
    _flyerTitleCtrl = TextEditingController(
      text: 'OFFRES CHOC DU WEEK-END — PRIX IMBATTABLES !',
    );
    _flyerSubtitleCtrl = TextEditingController(
      text: 'Valable jusqu’à épuisement du stock · Livraison disponible',
    );
    // Pré-sélectionner jusqu'à 6 articles du catalogue pour un aperçu immédiat
    for (final a in _mkt.articles.take(6)) {
      _flyerSelectedDiscounts[a.id] = 15.0;
    }
  }

  @override
  void dispose() {
    _flyerTitleCtrl.dispose();
    _flyerSubtitleCtrl.dispose();
    _ocrRawCtrl.dispose();
    _ocrSupplierCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFDC2626) : null,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _applyFlyerPresetTheme(String code) {
    setState(() {
      _flyerTheme = code;
      switch (code) {
        case 'RAMADAN':
          _flyerTitleCtrl.text = '🌙 SPÉCIAL RAMADAN — PACKS & PRIX FAMILLE !';
          _flyerSubtitleCtrl.text =
              'Ramadan Moubarak · Produits essentiels à prix grossiste';
          break;
        case 'FIN_MOIS':
          _flyerTitleCtrl.text = '🛒 GRANDES COURSES FIN DE MOIS !';
          _flyerSubtitleCtrl.text =
              'Économisez jusqu’à -30 % sur le panier familial';
          break;
        case 'RENTREE':
          _flyerTitleCtrl.text = '🎒 OFFRE RENTRÉE & FRAÎCHEUR !';
          _flyerSubtitleCtrl.text =
              'Promotions spéciales familles · Qualité garantie';
          break;
        case 'FLASH':
          _flyerTitleCtrl.text = '⚡ VENTE FLASH ANTI-GASPI — STOCK LIMITÉ !';
          _flyerSubtitleCtrl.text =
              'Jusqu’à -50 % aujourd’hui uniquement en magasin';
          break;
        default:
          _flyerTitleCtrl.text = '🔥 OFFRES CHOC DU WEEK-END !';
          _flyerSubtitleCtrl.text =
              'Valable vendredi, samedi & dimanche · Bienvenue chez nous';
      }
    });
  }

  ({String grad, String accent, String badge}) _themeColors() {
    return switch (_flyerTheme) {
      'RAMADAN' => (
          grad: 'linear-gradient(135deg, #064e3b 0%, #0f172a 60%, #b45309 100%)',
          accent: '#f59e0b',
          badge: 'SPÉCIAL RAMADAN',
        ),
      'FIN_MOIS' => (
          grad: 'linear-gradient(135deg, #1e3a8a 0%, #0f172a 60%, #059669 100%)',
          accent: '#10b981',
          badge: 'SPÉCIAL FIN DE MOIS',
        ),
      'RENTREE' => (
          grad: 'linear-gradient(135deg, #4c1d95 0%, #0f172a 60%, #0284c7 100%)',
          accent: '#38bdf8',
          badge: 'OFFRES RENTRÉE',
        ),
      'FLASH' => (
          grad: 'linear-gradient(135deg, #991b1b 0%, #7f1d1d 55%, #ea580c 100%)',
          accent: '#f97316',
          badge: 'VENTE FLASH',
        ),
      _ => (
          grad: 'linear-gradient(135deg, #0b1628 0%, #0f2942 55%, #059669 100%)',
          accent: '#10b981',
          badge: 'WEEK-END CHOC',
        ),
    };
  }

  void _printFlyerA4() {
    final chosen = _mkt.articles
        .where((a) => _flyerSelectedDiscounts.containsKey(a.id))
        .toList();
    if (chosen.isEmpty) {
      _toast('Cochez au moins 1 article pour générer le flyer.', isError: true);
      return;
    }
    const esc = HtmlEscape();
    final tc = _themeColors();
    final store = widget.store;
    final storeName =
        store.tenantName.trim().isNotEmpty ? store.tenantName : 'Full·Tek Market';
    final cardsHtml = chosen.map((a) {
      final disc = (_flyerSelectedDiscounts[a.id] ?? 15.0).clamp(1.0, 90.0);
      final oldPrice = a.retailPriceMru;
      final newPrice = (oldPrice * (1 - disc / 100.0)).roundToDouble();
      return '''
      <div class="card">
        <div class="disc">-${disc.toStringAsFixed(0)}%</div>
        <div class="name">${esc.convert(a.nameFr)}</div>
        <div class="unit">${esc.convert(a.baseUnit)}</div>
        <div class="old">${oldPrice.toStringAsFixed(0)} MRU</div>
        <div class="new">${newPrice.toStringAsFixed(0)} <span>MRU</span></div>
      </div>''';
    }).join('');

    final html = '''
<style>
  @page { size: A4 portrait; margin: 10mm; }
  body { font-family: 'Segoe UI', Arial, sans-serif; margin: 0; color: #0f172a; background: #fff; }
  .hero { background: ${tc.grad}; color: #fff; border-radius: 16px; padding: 22px 26px; text-align: center; margin-bottom: 16px; }
  .pill { display: inline-block; background: ${tc.accent}; color: #0f172a; font-weight: 900; font-size: 11px; padding: 4px 12px; border-radius: 999px; letter-spacing: 1px; margin-bottom: 8px; }
  .store { font-size: 14px; font-weight: 800; letter-spacing: 1.5px; text-transform: uppercase; opacity: 0.9; }
  .hero h1 { margin: 6px 0; font-size: 26px; font-weight: 900; line-height: 1.15; }
  .hero p { margin: 0; font-size: 13px; color: #e2e8f0; }
  .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 12px; }
  .card { position: relative; border: 2px solid #e2e8f0; border-radius: 14px; padding: 14px 12px; text-align: center; background: #f8fafc; }
  .disc { position: absolute; top: -8px; right: 10px; background: #dc2626; color: #fff; font-weight: 900; font-size: 13px; padding: 3px 9px; border-radius: 999px; }
  .name { font-size: 14px; font-weight: 900; color: #0f172a; margin-top: 8px; min-height: 36px; }
  .unit { font-size: 10.5px; color: #64748b; margin-bottom: 6px; }
  .old { font-size: 13px; color: #94a3b8; text-decoration: line-through; font-weight: 700; }
  .new { font-size: 24px; font-weight: 900; color: #dc2626; line-height: 1.1; margin-top: 2px; }
  .new span { font-size: 12px; color: #0f172a; }
  .foot { margin-top: 16px; background: #0f172a; color: #fff; border-radius: 12px; padding: 12px 18px; display: flex; justify-content: space-between; font-size: 12px; font-weight: 700; }
</style>
<div class="hero">
  <div class="pill">${tc.badge}</div>
  <div class="store">${esc.convert(storeName)}</div>
  <h1>${esc.convert(_flyerTitleCtrl.text.trim())}</h1>
  <p>${esc.convert(_flyerSubtitleCtrl.text.trim())}</p>
</div>
<div class="grid">$cardsHtml</div>
<div class="foot">
  <span>📍 ${esc.convert(store.storeAddress.isNotEmpty ? store.storeAddress : storeName)}</span>
  <span>📞 ${esc.convert(store.storePhone.isNotEmpty ? store.storePhone : 'WhatsApp Magasin')}</span>
</div>''';
    printReportA4Html('Flyer Promo — $storeName', html);
  }

  void _shareFlyerWhatsApp() {
    final chosen = _mkt.articles
        .where((a) => _flyerSelectedDiscounts.containsKey(a.id))
        .toList();
    if (chosen.isEmpty) {
      _toast('Cochez au moins 1 article.', isError: true);
      return;
    }
    final store = widget.store;
    final sb = StringBuffer()
      ..writeln('🔥 *${store.tenantName.toUpperCase()}*')
      ..writeln('*${_flyerTitleCtrl.text.trim()}*')
      ..writeln(_flyerSubtitleCtrl.text.trim())
      ..writeln('────────────────────');
    for (final a in chosen) {
      final disc = (_flyerSelectedDiscounts[a.id] ?? 15.0).clamp(1.0, 90.0);
      final newP = (a.retailPriceMru * (1 - disc / 100.0)).round();
      sb.writeln(
          '✅ *${a.nameFr}* : ~${a.retailPriceMru.toStringAsFixed(0)} MRU~ ➜ *$newP MRU* (-${disc.toStringAsFixed(0)}%)');
    }
    sb
      ..writeln('────────────────────')
      ..writeln(
          '📍 ${store.storeAddress.isNotEmpty ? store.storeAddress : store.tenantName}${store.storePhone.isNotEmpty ? ' · 📞 ${store.storePhone}' : ''}');
    final msg = sb.toString();
    Clipboard.setData(ClipboardData(text: msg));
    openExternalUrl('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    _toast('📲 Catalogue Promo prêt sur WhatsApp (et copié) !');
  }

  void _activateFlyerPromosInPos() {
    final chosen = _mkt.articles
        .where((a) => _flyerSelectedDiscounts.containsKey(a.id))
        .toList();
    if (chosen.isEmpty) return;
    final now = DateTime.now();
    for (final a in chosen) {
      final disc = (_flyerSelectedDiscounts[a.id] ?? 15.0).clamp(1.0, 90.0);
      _mkt.upsertPromotion(
        MarketPromotion(
          id: 'promo-flyer-${a.id}',
          name: '${a.nameFr} (-${disc.toStringAsFixed(0)}%)',
          type: 'PERCENT_OFF',
          targetScope: 'ARTICLE',
          targetId: a.id,
          discountPercent: disc,
          startDate: now.subtract(const Duration(hours: 1)),
          endDate: now.add(const Duration(days: 7)),
          active: true,
        ),
      );
    }
    _toast(
      '⚡ ${chosen.length} promo(s) activée(s) en Caisse + Vitrine Écran Client !',
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Studio IA
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0B1628), Color(0xFF065F46)],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        color: Color(0xFF34D399), size: 22),
                    SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '🚀 Studio IA Market — Top 3 Innovations Prioritaires',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 14.5,
                          ),
                        ),
                        Text(
                          'Flyers Promo WhatsApp · Promo Flash Anti-DLC & Cashback · Sentinelle Anti-Vol & OCR Factures',
                          style: TextStyle(
                            color: Color(0xFFCBD5E1),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _lotTab(0, 'LOT 1 · Flyers Promo', Icons.campaign_rounded),
                    _lotTab(1, 'LOT 2 · Anti-DLC & Cashback',
                        Icons.local_fire_department_rounded),
                    _lotTab(2, 'LOT 3 · Sentinelle & OCR',
                        Icons.shield_rounded),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (_activeLot) {
              0 => _buildLot1FlyerGenerator(p),
              1 => _buildLot2AntiDlcAndCashback(p),
              _ => _buildLot3SentinelAndOcr(p),
            },
          ),
        ],
      ),
    );
  }

  Widget _lotTab(int idx, String label, IconData icon) {
    final active = _activeLot == idx;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: active
            ? const Color(0xFF10B981)
            : Colors.white.withValues(alpha: 0.14),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () => setState(() => _activeLot = idx),
      icon: Icon(icon, size: 15),
      label: Text(label,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LOT 1 : GÉNÉRATEUR IA DE FLYERS & CATALOGUES PROMO WHATSAPP
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildLot1FlyerGenerator(PosPalette p) {
    final articles = _mkt.articles;
    final selectedCount = _flyerSelectedDiscounts.length;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Gauche : sélection articles & remises
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '1. Choisissez le thème & les articles du Catalogue ($selectedCount sélectionné(s))',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: p.textPrimary),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in const [
                      ('WEEKEND', '🔥 Week-end Choc'),
                      ('RAMADAN', '🌙 Ramadan'),
                      ('FIN_MOIS', '🛒 Fin de Mois'),
                      ('RENTREE', '🎒 Rentrée'),
                      ('FLASH', '⚡ Vente Flash'),
                    ])
                      ChoiceChip(
                        label: Text(entry.$2,
                            style: const TextStyle(fontSize: 11.5)),
                        selected: _flyerTheme == entry.$1,
                        onSelected: (_) => _applyFlyerPresetTheme(entry.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _flyerTitleCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Titre accrocheur du Flyer',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _flyerSubtitleCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Sous-titre / Dates de validité',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1),
                Expanded(
                  child: articles.isEmpty
                      ? Center(
                          child: Text('Aucun article dans le catalogue Market.',
                              style: TextStyle(color: p.textMuted)),
                        )
                      : ListView.separated(
                          itemCount: articles.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final a = articles[i];
                            final sel =
                                _flyerSelectedDiscounts.containsKey(a.id);
                            final disc = _flyerSelectedDiscounts[a.id] ?? 15.0;
                            final newP =
                                (a.retailPriceMru * (1 - disc / 100.0)).round();
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Checkbox(
                                value: sel,
                                onChanged: (v) => setState(() {
                                  if (v == true) {
                                    _flyerSelectedDiscounts[a.id] = 15.0;
                                  } else {
                                    _flyerSelectedDiscounts.remove(a.id);
                                  }
                                }),
                              ),
                              title: Text(
                                a.nameFr,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12.5),
                              ),
                              subtitle: Text(
                                sel
                                    ? '${a.retailPriceMru.toStringAsFixed(0)} MRU ➜ $newP MRU (-${disc.toStringAsFixed(0)}%)'
                                    : '${a.retailPriceMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: sel
                                      ? const Color(0xFF059669)
                                      : p.textMuted,
                                  fontWeight:
                                      sel ? FontWeight.w800 : FontWeight.w500,
                                ),
                              ),
                              trailing: sel
                                  ? DropdownButton<double>(
                                      value: disc,
                                      isDense: true,
                                      items: const [10.0, 15.0, 20.0, 25.0, 30.0, 40.0, 50.0]
                                          .map((v) => DropdownMenuItem(
                                                value: v,
                                                child: Text(
                                                    '-${v.toStringAsFixed(0)}%'),
                                              ))
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) {
                                          setState(() =>
                                              _flyerSelectedDiscounts[a.id] = v);
                                        }
                                      },
                                    )
                                  : null,
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Droite : aperçu live + boutons d'action
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '2. Aperçu & Diffusion 1-Clic',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: p.textPrimary),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFEC4899),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => openSocialPromoStudioDialog(
                            context,
                            store: widget.store,
                          ),
                          icon: const Icon(Icons.photo_camera_rounded, size: 16),
                          label: const Text('📲 FB / Insta / TikTok (.PNG)'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _printFlyerA4,
                          icon: const Icon(Icons.picture_as_pdf_rounded,
                              size: 16),
                          label: const Text('Flyer PDF A4'),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _shareFlyerWhatsApp,
                          icon: const Icon(Icons.chat_rounded, size: 16),
                          label: const Text('WhatsApp'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _activateFlyerPromosInPos,
                          icon: const Icon(Icons.bolt_rounded, size: 16),
                          label: const Text('Activer en Caisse'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF0B1628), Color(0xFF059669)],
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  widget.store.tenantName.toUpperCase(),
                                  style: const TextStyle(
                                    color: Color(0xFF6EE7B7),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _flyerTitleCtrl.text.trim(),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _flyerSubtitleCtrl.text.trim(),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Color(0xFFE2E8F0),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _mkt.articles
                                .where((a) =>
                                    _flyerSelectedDiscounts.containsKey(a.id))
                                .map((a) {
                              final disc =
                                  _flyerSelectedDiscounts[a.id] ?? 15.0;
                              final newP =
                                  (a.retailPriceMru * (1 - disc / 100.0))
                                      .round();
                              return Container(
                                width: 155,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: const Color(0xFFCBD5E1)),
                                ),
                                child: Column(
                                  children: [
                                    Align(
                                      alignment: Alignment.topRight,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFDC2626),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '-${disc.toStringAsFixed(0)}%',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      a.nameFr,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${a.retailPriceMru.toStringAsFixed(0)} MRU',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF94A3B8),
                                        decoration: TextDecoration.lineThrough,
                                      ),
                                    ),
                                    Text(
                                      '$newP MRU',
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFFDC2626),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LOT 2 : PROMO FLASH ANTI-DLC (FEFO IA) & FIDÉLITÉ CASHBACK WHATSAPP
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildLot2AntiDlcAndCashback(PosPalette p) {
    final now = DateTime.now();
    final expiringLots = _mkt.lots.where((l) {
      if (l.remainingQtyBase <= 0 || l.expiryDate == null) return false;
      final days = l.expiryDate!.difference(now).inDays;
      return days >= 0 && days <= _dlcWindowDays;
    }).toList()
      ..sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));

    double totalDlcValueAtRisk = 0;
    for (final l in expiringLots) {
      final art = _mkt.articles.where((a) => a.id == l.articleId).firstOrNull;
      if (art != null) {
        totalDlcValueAtRisk += l.remainingQtyBase * art.retailPriceMru;
      }
    }

    // Calcul Fidélité & Clients Inactifs (Cashback WhatsApp)
    final clients = widget.store.karniCustomers;
    final inactiveClients = clients.where((c) {
      final days = now.difference(c.lastActivity).inDays;
      return days >= _inactiveDaysThreshold;
    }).toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Gauche : Promo Flash Anti-DLC
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '🔥 Promo Flash Anti-DLC (${expiringLots.length} lot(s) · ${totalDlcValueAtRisk.toStringAsFixed(0)} MRU)',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: p.textPrimary,
                      ),
                    ),
                    DropdownButton<int>(
                      value: _dlcWindowDays,
                      isDense: true,
                      items: const [3, 7, 14, 30]
                          .map((d) => DropdownMenuItem(
                              value: d, child: Text('DLC ≤ $d jours')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _dlcWindowDays = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: expiringLots.isEmpty
                      ? Center(
                          child: Text(
                            '🟢 Aucun lot proche de péremption dans les $_dlcWindowDays prochains jours !\n(Saisissez vos dates DLC lors des réceptions pour activer l’IA FEFO.)',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          itemCount: expiringLots.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final lot = expiringLots[i];
                            final art = _mkt.articles
                                .where((a) => a.id == lot.articleId)
                                .firstOrNull;
                            if (art == null) return const SizedBox.shrink();
                            final days = lot.expiryDate!.difference(now).inDays;
                            final suggestedDisc =
                                days <= 3 ? 50.0 : (days <= 7 ? 30.0 : 20.0);
                            final flashPrice =
                                (art.retailPriceMru * (1 - suggestedDisc / 100))
                                    .roundToDouble();
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${art.nameFr} · Lot ${lot.lotNumber}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12.5),
                              ),
                              subtitle: Text(
                                '⏳ Expire dans $days j · Stock ${lot.remainingQtyBase.toStringAsFixed(0)} ${art.baseUnit} · IA suggère -${suggestedDisc.toStringAsFixed(0)}% (${flashPrice.toStringAsFixed(0)} MRU)',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFB45309),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              trailing: Wrap(
                                spacing: 4,
                                children: [
                                  FilledButton.tonal(
                                    style: FilledButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                    ),
                                    onPressed: () {
                                      _mkt.upsertPromotion(
                                        MarketPromotion(
                                          id: 'promo-dlc-${lot.id}',
                                          name:
                                              'FLASH ANTI-DLC ${art.nameFr} (-${suggestedDisc.toStringAsFixed(0)}%)',
                                          type: 'PERCENT_OFF',
                                          targetScope: 'ARTICLE',
                                          targetId: art.id,
                                          discountPercent: suggestedDisc,
                                          startDate: now.subtract(
                                              const Duration(hours: 1)),
                                          endDate: lot.expiryDate,
                                          active: true,
                                        ),
                                      );
                                      _toast(
                                          '🔥 Promo Flash -${suggestedDisc.toStringAsFixed(0)}% activée en Caisse pour ${art.nameFr} !');
                                    },
                                    child: Text(
                                        '-${suggestedDisc.toStringAsFixed(0)}% Caisse',
                                        style: const TextStyle(fontSize: 10.5)),
                                  ),
                                  IconButton(
                                    tooltip: 'Étiquette Prix Rouge (A4 Promo)',
                                    icon: const Icon(Icons.local_offer_rounded,
                                        size: 18, color: Color(0xFFDC2626)),
                                    onPressed: () {
                                      final html = MarketLabelScaleService
                                          .buildShelfLabelsHtml(
                                        items: [
                                          (
                                            article: art,
                                            copies: 2,
                                            promoPriceMru: flashPrice,
                                          )
                                        ],
                                        format: 'A4_PROMO',
                                        storeName: widget.store.tenantName,
                                      );
                                      printReportA4Html(
                                          'Promo Flash ${art.nameFr}', html);
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Publier sur WhatsApp',
                                    icon: const Icon(Icons.chat_rounded,
                                        size: 18, color: Color(0xFF16A34A)),
                                    onPressed: () {
                                      final msg =
                                          '⚡ *PROMO FLASH ANTI-GASPI — ${widget.store.tenantName}*\n🔥 *${art.nameFr}* : ~${art.retailPriceMru.toStringAsFixed(0)} MRU~ ➜ *${flashPrice.toStringAsFixed(0)} MRU* (-${suggestedDisc.toStringAsFixed(0)}%)\n⏳ Quantité limitée (${lot.remainingQtyBase.toStringAsFixed(0)} dispo) !';
                                      openExternalUrl(
                                          'https://wa.me/?text=${Uri.encodeComponent(msg)}');
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Droite : Fidélité Cashback & Relance WhatsApp IA
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '💳 Fidélité Cashback WhatsApp (${clients.length} client(s))',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                        color: p.textPrimary,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DropdownButton<double>(
                          value: _cashbackPercent,
                          isDense: true,
                          items: const [1.0, 2.0, 3.0, 5.0]
                              .map((v) => DropdownMenuItem(
                                  value: v,
                                  child: Text(
                                      'Cashback ${v.toStringAsFixed(0)}%')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _cashbackPercent = v);
                          },
                        ),
                        const SizedBox(width: 6),
                        DropdownButton<int>(
                          value: _inactiveDaysThreshold,
                          isDense: true,
                          items: const [7, 14, 30]
                              .map((d) => DropdownMenuItem(
                                  value: d, child: Text('Inactifs ≥ ${d}j')))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _inactiveDaysThreshold = v);
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '🎯 ${inactiveClients.length} client(s) inactif(s) depuis ≥ $_inactiveDaysThreshold jours à relancer en 1 clic sur WhatsApp.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF166534),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: clients.isEmpty
                      ? Center(
                          child: Text(
                            'Aucun client enregistré dans CRM & Karni.',
                            style: TextStyle(color: p.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: clients.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final c = clients[i];
                            final days = now.difference(c.lastActivity).inDays;
                            final isInactive = days >= _inactiveDaysThreshold;
                            final estimatedSpend = widget.store.completedOrders
                                .where((o) =>
                                    (o.customerName ?? '')
                                        .trim()
                                        .toLowerCase() ==
                                    c.name.trim().toLowerCase())
                                .fold<double>(0, (s, o) => s + o.netTotal);
                            final cashbackMru =
                                (estimatedSpend * _cashbackPercent / 100.0)
                                    .round();
                            final offerMru =
                                cashbackMru > 0 ? cashbackMru : 200;
                            final cleanPhone =
                                c.phone.replaceAll(RegExp(r'[^0-9]'), '');
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${c.name} ${isInactive ? '⏰ (${days}j)' : ''}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12.5),
                              ),
                              subtitle: Text(
                                '${c.phone.isNotEmpty ? c.phone : 'Sans tél.'} · Cashback estimé : $offerMru MRU',
                                style:
                                    TextStyle(fontSize: 11, color: p.textMuted),
                              ),
                              trailing: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF16A34A),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                ),
                                onPressed: () {
                                  final msg =
                                      'Bonjour *${c.name}* 👋\nVous avez *$offerMru MRU* de remise fidélité / cashback offerts chez *${widget.store.tenantName}* sur vos prochaines courses ! 🛒✨\nPrésentez ce message en caisse.';
                                  final url = cleanPhone.isNotEmpty
                                      ? 'https://wa.me/$cleanPhone?text=${Uri.encodeComponent(msg)}'
                                      : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
                                  openExternalUrl(url);
                                },
                                icon: const Icon(Icons.chat_rounded, size: 13),
                                label: const Text('Relancer',
                                    style: TextStyle(fontSize: 11)),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LOT 3 : SENTINELLE ANTI-VOL IA & ASSISTANT OCR FACTURES FOURNISSEURS
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildLot3SentinelAndOcr(PosPalette p) {
    final voidCount = _mkt.voidLogs.length;
    final voidTotalMru =
        _mkt.voidLogs.fold<double>(0, (s, v) => s + v.amountMru);
    final parkedCount = _mkt.parkedTickets.length;
    final drawerOpens = widget.store.auditEvents
        .where((e) => e.action.toUpperCase().contains('TIROIR'))
        .length;
    final lossSales = _mkt.saleRecords
        .where((r) => r.lineCostMru > 0 && r.lineTotalTtcMru < r.lineCostMru)
        .length;

    final alerts = <({String level, String title, String detail})>[];
    int riskScore = 0;
    if (voidCount >= 5) {
      riskScore += 30;
      alerts.add((
        level: 'RED',
        title: '🔴 Pic d’annulations / suppressions caisse ($voidCount)',
        detail:
            'Total annulé : ${voidTotalMru.toStringAsFixed(0)} MRU. Vérifiez le journal par caissier.',
      ));
    } else if (voidCount > 0) {
      riskScore += 10;
      alerts.add((
        level: 'AMBER',
        title: '🟠 $voidCount annulation(s) enregistrée(s)',
        detail: 'Montant cumulé : ${voidTotalMru.toStringAsFixed(0)} MRU.',
      ));
    }
    if (drawerOpens >= 3) {
      riskScore += 25;
      alerts.add((
        level: 'RED',
        title: '🔴 $drawerOpens ouvertures tiroir hors vente détectées',
        detail: 'Contrôlez les vidéosurveillances sur les horaires correspondants.',
      ));
    }
    if (parkedCount >= 3) {
      riskScore += 15;
      alerts.add((
        level: 'AMBER',
        title: '🟠 $parkedCount ticket(s) en attente non encaissés',
        detail: 'Vérifiez qu’aucun ticket client n’est resté bloqué en attente.',
      ));
    }
    if (lossSales > 0) {
      riskScore += 25;
      alerts.add((
        level: 'RED',
        title: '🔴 $lossSales vente(s) en dessous du coût PMP',
        detail: 'Vérifiez les remises manuelles ou les prix de vente catalogue.',
      ));
    }
    riskScore = riskScore.clamp(0, 100);
    final riskBadge = riskScore >= 40
        ? ('🔴 ALERTE PATRON ($riskScore/100)', const Color(0xFFDC2626))
        : (riskScore >= 15
            ? ('🟠 VIGILANCE ($riskScore/100)', const Color(0xFFD97706))
            : ('🟢 MAGASIN SAIN ($riskScore/100)', const Color(0xFF059669)));

    // Analyse OCR / Texte brut Facture Fournisseur
    final ocrParsed = <({
      String rawName,
      MarketArticle? match,
      double qty,
      double unitCost,
    })>[];
    for (final rawLine in _ocrRawCtrl.text.split(RegExp(r'\r?\n'))) {
      final t = rawLine.trim();
      if (t.isEmpty) continue;
      final parts = t.contains(';')
          ? t.split(';')
          : (t.contains('\t') ? t.split('\t') : t.split(RegExp(r'\s{2,}')));
      if (parts.length >= 2) {
        final name = parts[0].trim();
        final qty = double.tryParse(
                parts[1].replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '')) ??
            1.0;
        final cost = parts.length >= 3
            ? (double.tryParse(parts[2]
                    .replaceAll(',', '.')
                    .replaceAll(RegExp(r'[^0-9.]'), '')) ??
                0.0)
            : 0.0;
        final low = name.toLowerCase();
        final match = _mkt.articles
            .where((a) =>
                a.nameFr.toLowerCase().contains(low) ||
                low.contains(a.nameFr.toLowerCase()) ||
                a.primaryBarcode == name)
            .firstOrNull;
        ocrParsed.add((rawName: name, match: match, qty: qty, unitCost: cost));
      }
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Gauche : Sentinelle Anti-Vol IA
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '🛡️ Sentinelle Anti-Vol & Anomalies Caisse IA',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: p.textPrimary),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: riskBadge.$2.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: riskBadge.$2.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        riskBadge.$1,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: riskBadge.$2,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        final sb = StringBuffer()
                          ..writeln(
                              '🛡️ *RAPPORT SENTINELLE IA — ${widget.store.tenantName}*')
                          ..writeln('Score Risque : *${riskBadge.$1}*')
                          ..writeln(
                              '• Annulations : $voidCount (${voidTotalMru.toStringAsFixed(0)} MRU)')
                          ..writeln('• Ouvertures tiroir hors vente : $drawerOpens')
                          ..writeln('• Tickets en attente : $parkedCount')
                          ..writeln('• Ventes sous PMP : $lossSales');
                        for (final a in alerts) {
                          sb.writeln('\n${a.title}\n${a.detail}');
                        }
                        openExternalUrl(
                            'https://wa.me/?text=${Uri.encodeComponent(sb.toString())}');
                      },
                      icon: const Icon(Icons.chat_rounded, size: 15),
                      label: const Text('Alerte Privée Patron (WhatsApp)',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: alerts.isEmpty
                      ? Center(
                          child: Text(
                            '🟢 Aucune anomalie suspecte détectée aujourd’hui.\nToutes les caisses et opérations sont dans les normes.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: p.textMuted, fontSize: 12),
                          ),
                        )
                      : ListView.separated(
                          itemCount: alerts.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final a = alerts[i];
                            final col = a.level == 'RED'
                                ? const Color(0xFFDC2626)
                                : const Color(0xFFD97706);
                            return Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: col.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: col.withValues(alpha: 0.4)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(a.title,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                          color: col)),
                                  const SizedBox(height: 3),
                                  Text(a.detail,
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.textPrimary)),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Droite : Assistant Réception Facture Fournisseur (OCR / Texte IA)
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '📄 Assistant Réception Facture Fournisseur (OCR / Import IA)',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: p.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Chargez un fichier OCR/CSV ou collez les lignes extraites de la photo facture (Article ; Qté ; Prix Achat HT) : l’IA reconnaît les articles du stock et met à jour le PMP en 1 clic.',
                  style: TextStyle(fontSize: 11, color: p.textMuted),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ocrSupplierCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nom du Fournisseur',
                          hintText: 'Ex: BON CHOIX',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final txt = await pickTextFile(accept: '.csv,.txt');
                        if (txt != null && txt.trim().isNotEmpty) {
                          setState(() => _ocrRawCtrl.text = txt);
                        }
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 16),
                      label: const Text('Charger fichier'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _ocrRawCtrl,
                  maxLines: 5,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                  decoration: const InputDecoration(
                    hintText:
                        'LAIT CHAYLA 0.5L ; 120 ; 27\nPOMME ROUGE ; 50 ; 75',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ocrParsed.isEmpty
                      ? Center(
                          child: Text(
                            'Collez vos lignes facture ci-dessus pour lancer la reconnaissance IA.',
                            style: TextStyle(color: p.textMuted, fontSize: 11.5),
                          ),
                        )
                      : ListView.separated(
                          itemCount: ocrParsed.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final r = ocrParsed[i];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                r.match != null
                                    ? Icons.check_circle_rounded
                                    : Icons.help_outline_rounded,
                                size: 18,
                                color: r.match != null
                                    ? const Color(0xFF059669)
                                    : const Color(0xFFD97706),
                              ),
                              title: Text(
                                r.match != null
                                    ? '${r.match!.nameFr} (Reconnu)'
                                    : '${r.rawName} (Non trouvé dans le catalogue)',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                              subtitle: Text(
                                'Qté : ${r.qty.toStringAsFixed(0)} · PA HT : ${r.unitCost.toStringAsFixed(0)} MRU · Total : ${(r.qty * r.unitCost).toStringAsFixed(0)} MRU',
                                style:
                                    TextStyle(fontSize: 11, color: p.textMuted),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 6),
                FilledButton.icon(
                  onPressed: ocrParsed.where((r) => r.match != null).isEmpty
                      ? null
                      : () {
                          final matched =
                              ocrParsed.where((r) => r.match != null).toList();
                          _mkt.recordGoodsReceipt(
                            supplierId: 'ocr-sup',
                            supplierName: _ocrSupplierCtrl.text.trim().isEmpty
                                ? 'Fournisseur OCR'
                                : _ocrSupplierCtrl.text.trim(),
                            invoiceRef:
                                'OCR-${DateTime.now().millisecondsSinceEpoch % 100000}',
                            paymentMode: 'CREDIT_401',
                            staffName:
                                widget.store.currentStaff?.name ?? 'Gérant',
                            lines: matched
                                .map((r) => MarketGoodsReceiptLine(
                                      articleId: r.match!.id,
                                      articleName: r.match!.nameFr,
                                      uomLabel: r.match!.baseUnit,
                                      conversionFactor: 1.0,
                                      qtyUom: r.qty,
                                      unitCostUomHtMru: r.unitCost > 0
                                          ? r.unitCost
                                          : r.match!.pmpCostMru,
                                    ))
                                .toList(),
                          );
                          setState(() => _ocrRawCtrl.clear());
                          _toast(
                            '✅ ${matched.length} ligne(s) réceptionnée(s) en Stock + PMP recalculé automatiquement !',
                          );
                        },
                  icon: const Icon(Icons.inventory_rounded, size: 16),
                  label: Text(
                    'Valider Réception Stock + PMP (${ocrParsed.where((r) => r.match != null).length} article(s))',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
