import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/social_promo_studio_dialog.dart';

/// 🚀 Studio IA Resto — Plan Prioritaire Top 3 (Étude Stratégique IA 2026)
/// - LOT 1 : ⭐ Bouclier Avis Clients & Booster Google Maps (4-5⭐ → Google Maps, 1-3⭐ → Alerte privée Patron WhatsApp)
/// - LOT 2 : 🎡 Roue de la Chance & Capture WhatsApp (Fidélité Gamifiée + Base CRM WhatsApp + Coupons)
/// - LOT 3 : 🎨 Affiches Promo IA (Status / Ramadan / Vendredi + QR Menu) & 🎙️ Assistant Commande Vocal WhatsApp IA (Hassaniya / AR / FR)
class RestoAiStudioView extends StatefulWidget {
  final PosStore store;
  const RestoAiStudioView({super.key, required this.store});

  @override
  State<RestoAiStudioView> createState() => _RestoAiStudioViewState();
}

class _RestoAiStudioViewState extends State<RestoAiStudioView> {
  int _activeLot = 0; // 0 = LOT 1 Bouclier Avis, 1 = LOT 2 Roue, 2 = LOT 3 Affiches & Vocal WA

  // ── LOT 1 : Bouclier Avis Clients & Booster Google Maps ──
  final TextEditingController _googleMapsUrlCtrl = TextEditingController();
  final TextEditingController _managerPhoneCtrl = TextEditingController();
  final TextEditingController _shieldHeadingCtrl = TextEditingController();
  final TextEditingController _simCustomerNameCtrl = TextEditingController();
  final TextEditingController _simCustomerPhoneCtrl = TextEditingController();
  final TextEditingController _simFeedbackCtrl = TextEditingController();
  int _simSelectedStars = 0;
  int _googleRedirectsCount = 14;
  List<Map<String, dynamic>> _privateFeedbacks = [];

  // ── LOT 2 : Roue de la Chance & Capture WhatsApp ──
  final TextEditingController _wheelNameCtrl = TextEditingController();
  final TextEditingController _wheelPhoneCtrl = TextEditingController();
  final TextEditingController _couponCheckCtrl = TextEditingController();
  final List<String> _wheelPrizes = [
    '🥤 Boisson offerte',
    '💸 -10% prochain passage',
    '🍰 Dessert gratuit',
    '🌺 Jus Bissap offert',
    '☕ Café / Thé offert',
    '🍽️ -15% Menu Famille',
  ];
  double _wheelTurns = 0.0;
  bool _isSpinning = false;
  String? _lastWonPrize;
  String? _lastWonCoupon;
  List<Map<String, dynamic>> _wheelLeads = [];

  // ── LOT 3 : Affiches Promo IA & Vocal WhatsApp IA ──
  String _posterTheme = 'RAMADAN'; // RAMADAN | VENDREDI | LIVRAISON | HAPPY | FAMILLE
  late final TextEditingController _posterTitleCtrl;
  late final TextEditingController _posterSubtitleCtrl;
  final Set<String> _posterDishIds = {};

  final TextEditingController _vocalInputCtrl = TextEditingController();
  final TextEditingController _vocalCustomerPhoneCtrl = TextEditingController();
  List<_ParsedVocalLine> _parsedVocalLines = [];
  String _parsedDeliveryZone = '';
  ServiceMode _parsedServiceMode = ServiceMode.delivery;

  String get _tenantSlug {
    final code = widget.store.tenantCode.trim();
    return code.isEmpty ? 'demo' : code.toLowerCase();
  }

  String get _menuQrUrl => 'https://menu.full-tek.com/$_tenantSlug';
  String get _shieldStorageKey => 'ft_resto_ai_shield_$_tenantSlug';
  String get _wheelStorageKey => 'ft_resto_ai_wheel_$_tenantSlug';

  @override
  void initState() {
    super.initState();
    _posterTitleCtrl = TextEditingController(
      text: '🌙 SPÉCIAL IFTAR RAMADAN — ${widget.store.tenantName.toUpperCase()}',
    );
    _posterSubtitleCtrl = TextEditingController(
      text: 'Scannez le QR Code pour commander ou réserver votre table !',
    );
    _googleMapsUrlCtrl.text =
        'https://search.google.com/local/writereview?placeid=FULLTEK_${widget.store.tenantCode}';
    _managerPhoneCtrl.text = '222';
    _shieldHeadingCtrl.text =
        'Notez votre repas en 5 secondes ⭐ — قيّم وجبتك في 5 ثوانٍ';

    // Pre-select up to 4 available dishes for instant poster demo
    for (final item in widget.store.menuItems.where((m) => m.available).take(4)) {
      _posterDishIds.add(item.id);
    }

    _loadPersistedState();
  }

  @override
  void dispose() {
    _googleMapsUrlCtrl.dispose();
    _managerPhoneCtrl.dispose();
    _shieldHeadingCtrl.dispose();
    _simCustomerNameCtrl.dispose();
    _simCustomerPhoneCtrl.dispose();
    _simFeedbackCtrl.dispose();
    _wheelNameCtrl.dispose();
    _wheelPhoneCtrl.dispose();
    _couponCheckCtrl.dispose();
    _posterTitleCtrl.dispose();
    _posterSubtitleCtrl.dispose();
    _vocalInputCtrl.dispose();
    _vocalCustomerPhoneCtrl.dispose();
    super.dispose();
  }

  void _loadPersistedState() {
    try {
      final rawShield = localStorageRead(_shieldStorageKey);
      if (rawShield != null && rawShield.isNotEmpty) {
        final data = jsonDecode(rawShield) as Map<String, dynamic>;
        if ((data['googleMapsUrl'] ?? '').toString().isNotEmpty) {
          _googleMapsUrlCtrl.text = data['googleMapsUrl'].toString();
        }
        if ((data['managerPhone'] ?? '').toString().isNotEmpty) {
          _managerPhoneCtrl.text = data['managerPhone'].toString();
        }
        if ((data['heading'] ?? '').toString().isNotEmpty) {
          _shieldHeadingCtrl.text = data['heading'].toString();
        }
        _googleRedirectsCount =
            (data['googleRedirectsCount'] as num?)?.toInt() ?? _googleRedirectsCount;
        final fbList = data['feedbacks'];
        if (fbList is List) {
          _privateFeedbacks = fbList
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}

    try {
      final rawWheel = localStorageRead(_wheelStorageKey);
      if (rawWheel != null && rawWheel.isNotEmpty) {
        final data = jsonDecode(rawWheel) as Map<String, dynamic>;
        final prizes = data['prizes'];
        if (prizes is List && prizes.length >= 4) {
          _wheelPrizes
            ..clear()
            ..addAll(prizes.map((e) => e.toString()));
        }
        final leads = data['leads'];
        if (leads is List) {
          _wheelLeads = leads
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}
  }

  void _saveShieldState() {
    try {
      localStorageWrite(
        _shieldStorageKey,
        jsonEncode({
          'googleMapsUrl': _googleMapsUrlCtrl.text.trim(),
          'managerPhone': _managerPhoneCtrl.text.trim(),
          'heading': _shieldHeadingCtrl.text.trim(),
          'googleRedirectsCount': _googleRedirectsCount,
          'feedbacks': _privateFeedbacks,
        }),
      );
    } catch (_) {}
  }

  void _saveWheelState() {
    try {
      localStorageWrite(
        _wheelStorageKey,
        jsonEncode({
          'prizes': _wheelPrizes,
          'leads': _wheelLeads,
        }),
      );
    } catch (_) {}
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  String _cleanPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    if (digits.length == 8) return '222$digits';
    return digits;
  }

  void _openWhatsApp({String? phone, required String message}) {
    final clean = phone != null ? _cleanPhone(phone) : '';
    final encoded = Uri.encodeComponent(message);
    final url = clean.isNotEmpty
        ? 'https://wa.me/$clean?text=$encoded'
        : 'https://wa.me/?text=$encoded';
    openExternalUrl(url);
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── En-tête Studio IA Resto ──
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF134E4A), Color(0xFF0D9488)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.amber.withValues(alpha: 0.5),
                      ),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      color: Colors.amber,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '🚀 Studio IA Resto — Top 3 Attraction & Fidélisation Clients',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Bouclier Avis Google Maps · Roue de la Chance WhatsApp · Affiches Promo IA & Commandes Vocales (Hassaniya / AR / FR)',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEC4899),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => openSocialPromoStudioDialog(
                      context,
                      store: widget.store,
                    ),
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: const Text('📲 Soldes Réseaux Sociaux (.PNG)'),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'QR: menu.full-tek.com/$_tenantSlug',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // ── Sélecteur des 3 LOTS ──
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _lotTab(
                    index: 0,
                    badge: 'LOT 1',
                    title: '⭐ Bouclier Avis & Google Maps',
                    subtitle: '4–5⭐ Google · 1–3⭐ Alerte Patron',
                  ),
                  _lotTab(
                    index: 1,
                    badge: 'LOT 2',
                    title: '🎡 Roue de la Chance & CRM WhatsApp',
                    subtitle: 'Capture numéros + Coupons retour',
                  ),
                  _lotTab(
                    index: 2,
                    badge: 'LOT 3',
                    title: '🎨 Affiches Promo IA & 🎙️ Vocal WhatsApp',
                    subtitle: 'Status Ramadan/Vendredi + Commande IA',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 24),
            child: _activeLot == 0
                ? _buildLot1ReviewShield(p)
                : _activeLot == 1
                    ? _buildLot2LuckyWheel(p)
                    : _buildLot3PostersAndVocal(p),
          ),
        ),
      ],
    );
  }

  Widget _lotTab({
    required int index,
    required String badge,
    required String title,
    required String subtitle,
  }) {
    final active = _activeLot == index;
    return InkWell(
      onTap: () => setState(() => _activeLot = index),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: active
              ? Colors.white
              : Colors.white.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active
                ? Colors.amber
                : Colors.white.withValues(alpha: 0.22),
            width: active ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: active
                    ? const Color(0xFF0F766E)
                    : Colors.amber.withValues(alpha: 0.25),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  color: active ? Colors.white : Colors.amber.shade200,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: active ? const Color(0xFF0F172A) : Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: active
                        ? const Color(0xFF475569)
                        : Colors.white.withValues(alpha: 0.78),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // LOT 1 : ⭐ BOUCLIER AVIS CLIENTS & BOOSTER GOOGLE MAPS
  // ===========================================================================
  Widget _buildLot1ReviewShield(PosPalette p) {
    final intercepted = _privateFeedbacks.length;
    final totalReviews = _googleRedirectsCount + intercepted;
    final avgRating = totalReviews == 0
        ? 4.8
        : ((_googleRedirectsCount * 4.9) +
                _privateFeedbacks.fold<double>(
                  0,
                  (sum, e) => sum + ((e['stars'] as num?)?.toDouble() ?? 2.0),
                )) /
            totalReviews;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KPIs
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _kpiBox(
              p,
              icon: Icons.star_rounded,
              color: Colors.amber.shade700,
              label: 'Note Google Estimée',
              value: '${avgRating.toStringAsFixed(1)} ⭐',
              sub: 'Objectif #1 sur Google Maps',
            ),
            _kpiBox(
              p,
              icon: Icons.public_rounded,
              color: const Color(0xFF0D9488),
              label: 'Redirections Google (4–5⭐)',
              value: '$_googleRedirectsCount',
              sub: 'Avis positifs publiés',
            ),
            _kpiBox(
              p,
              icon: Icons.shield_rounded,
              color: Colors.deepOrange,
              label: 'Avis négatifs interceptés (1–3⭐)',
              value: '$intercepted',
              sub: 'Résolus en privé via WhatsApp Patron',
            ),
          ],
        ),
        const SizedBox(height: 16),

        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final left = _buildShieldConfigCard(p);
            final right = _buildShieldLiveKioskCard(p);
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: left),
                  const SizedBox(width: 16),
                  Expanded(flex: 6, child: right),
                ],
              );
            }
            return Column(
              children: [left, const SizedBox(height: 16), right],
            );
          },
        ),
        const SizedBox(height: 16),

        // Boîte des alertes privées (1 à 3 étoiles)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_rounded,
                      color: Colors.deepOrange, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Boîte Privée Gérant — Avis 1–3⭐ interceptés (${_privateFeedbacks.length})',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_privateFeedbacks.isEmpty)
                Text(
                  'Aucun avis négatif intercepté pour le moment. Testez le simulateur à droite avec 1, 2 ou 3 étoiles pour voir le bouclier en action !',
                  style: TextStyle(color: p.textMuted, fontSize: 13),
                )
              else
                ..._privateFeedbacks.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final fb = entry.value;
                  final stars = (fb['stars'] as num?)?.toInt() ?? 2;
                  final resolved = fb['resolved'] == true;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: resolved
                          ? Colors.green.withValues(alpha: 0.08)
                          : Colors.orange.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: resolved
                            ? Colors.green.withValues(alpha: 0.35)
                            : Colors.orange.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '${'⭐' * stars}',
                          style: const TextStyle(fontSize: 14),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${fb['customerName'] ?? 'Client'} · ${fb['phone'] ?? 'Sans tél.'} · ${fb['date'] ?? ''}',
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${fb['comment'] ?? ''}',
                                style: TextStyle(
                                  color: p.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if ((fb['phone'] ?? '').toString().trim().isNotEmpty)
                          IconButton(
                            tooltip: 'Contacter le client sur WhatsApp',
                            icon: const Icon(Icons.chat_rounded,
                                color: Color(0xFF16A34A)),
                            onPressed: () {
                              _openWhatsApp(
                                phone: fb['phone'].toString(),
                                message:
                                    'Bonjour ${fb['customerName'] ?? ''}, ici la direction de ${widget.store.tenantName}. Merci pour votre retour sincère, nous tenons à nous rattraper lors de votre prochaine visite avec une boisson ou un dessert offert !',
                              );
                            },
                          ),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _privateFeedbacks[idx]['resolved'] = !resolved;
                            });
                            _saveShieldState();
                          },
                          icon: Icon(
                            resolved
                                ? Icons.check_circle_rounded
                                : Icons.done_rounded,
                            size: 16,
                          ),
                          label: Text(resolved ? 'Résolu' : 'Marquer résolu'),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildShieldConfigCard(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '⚙️ Configuration du Bouclier Avis & Chevalet QR',
            style: TextStyle(
              color: p.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _googleMapsUrlCtrl,
            decoration: const InputDecoration(
              labelText: 'Lien direct Avis Google Maps (pour 4⭐ et 5⭐)',
              prefixIcon: Icon(Icons.map_rounded),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _managerPhoneCtrl,
            decoration: const InputDecoration(
              labelText: 'WhatsApp Privé du Gérant (alerte immédiate 1–3⭐)',
              hintText: 'Ex: 22245123456',
              prefixIcon: Icon(Icons.phone_android_rounded),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _shieldHeadingCtrl,
            decoration: const InputDecoration(
              labelText: 'Accroche bilingue sur le Chevalet / Ticket',
              prefixIcon: Icon(Icons.campaign_rounded),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  _saveShieldState();
                  _toast('✅ Configuration du Bouclier Avis enregistrée !');
                },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Enregistrer'),
              ),
              OutlinedButton.icon(
                onPressed: _printReviewTableTent,
                icon: const Icon(Icons.print_rounded, size: 18),
                label: const Text('Imprimer Chevalet QR Avis (A5/A6)'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final txt =
                      '⭐ *${widget.store.tenantName}* — Votre avis compte !\n'
                      'Notez votre repas en 5 secondes sur Google Maps :\n'
                      '${_googleMapsUrlCtrl.text.trim()}';
                  _openWhatsApp(message: txt);
                },
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('Envoyer Lien Avis WhatsApp'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildShieldLiveKioskCard(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFFFFFBEB),
            Colors.amber.shade50,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.amber.shade400, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.amber.shade700,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              '📱 MODE BORNE / DÉMO EN DIRECT (EFFET WAHOU)',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            widget.store.tenantName,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _shieldHeadingCtrl.text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final starNum = i + 1;
              final filled = starNum <= _simSelectedStars;
              return IconButton(
                iconSize: 42,
                onPressed: () {
                  setState(() => _simSelectedStars = starNum);
                  if (starNum >= 4) {
                    setState(() => _googleRedirectsCount++);
                    _saveShieldState();
                    _toast(
                      '🎉 $starNum⭐ détecté ! Redirection directe vers Google Maps…',
                    );
                  }
                },
                icon: Icon(
                  filled ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: filled ? Colors.amber.shade600 : Colors.grey.shade400,
                ),
              );
            }),
          ),
          if (_simSelectedStars >= 4) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.green.shade400),
              ),
              child: Column(
                children: [
                  const Text(
                    '🎉 Merci infiniment ! Partagez votre avis 5⭐ sur Google Maps :',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF14532D),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      final url = _googleMapsUrlCtrl.text.trim();
                      if (url.isNotEmpty) openExternalUrl(url);
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Ouvrir Google Maps maintenant'),
                  ),
                ],
              ),
            ),
          ] else if (_simSelectedStars >= 1 && _simSelectedStars <= 3) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.deepOrange.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '🛡️ Bouclier activé : dites-nous en privé ce qui n\'a pas été parfait (alerte directe au Gérant, non publié sur Google) :',
                    style: TextStyle(
                      color: Color(0xFF9A3412),
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _simCustomerNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Votre prénom',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _simCustomerPhoneCtrl,
                          decoration: const InputDecoration(
                            labelText: 'WhatsApp (optionnel)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _simFeedbackCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Que pouvons-nous améliorer ?',
                      hintText: 'Ex: Attente un peu longue, plat tiède…',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.deepOrange,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _submitPrivateFeedback,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text(
                      'Envoyer Alerte Privée au Gérant (WhatsApp)',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _submitPrivateFeedback() {
    final comment = _simFeedbackCtrl.text.trim();
    if (comment.isEmpty) {
      _toast('Veuillez saisir un court message.', isError: true);
      return;
    }
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final name = _simCustomerNameCtrl.text.trim().isEmpty
        ? 'Client en salle'
        : _simCustomerNameCtrl.text.trim();
    final phone = _simCustomerPhoneCtrl.text.trim();

    setState(() {
      _privateFeedbacks.insert(0, {
        'stars': _simSelectedStars,
        'customerName': name,
        'phone': phone,
        'comment': comment,
        'date': dateStr,
        'resolved': false,
      });
      _simSelectedStars = 0;
      _simCustomerNameCtrl.clear();
      _simCustomerPhoneCtrl.clear();
      _simFeedbackCtrl.clear();
    });
    _saveShieldState();

    final mgr = _managerPhoneCtrl.text.trim();
    final alertMsg =
        '🛡️ *ALERTE BOUCLIER AVIS — ${widget.store.tenantName}*\n'
        'Note interceptée : ${'⭐' * (_privateFeedbacks.first['stars'] as int)}\n'
        'Client : $name ${phone.isNotEmpty ? '($phone)' : ''}\n'
        'Message : "$comment"\n'
        '👉 Contactez le client maintenant avant tout avis public !';
    if (mgr.length >= 8) {
      _openWhatsApp(phone: mgr, message: alertMsg);
    }
    _toast('🛡️ Avis intercepté et enregistré dans la Boîte Privée Gérant !');
  }

  void _printReviewTableTent() {
    final qrUrl = Uri.encodeComponent(_googleMapsUrlCtrl.text.trim().isEmpty
        ? _menuQrUrl
        : _googleMapsUrlCtrl.text.trim());
    final bodyHtml = '''
<div style="max-width:460px;margin:20px auto;border:4px solid #f59e0b;border-radius:22px;padding:28px 20px;background:linear-gradient(180deg,#fffbeb 0%,#ffffff 55%);text-align:center;">
  <div style="font-size:26px;font-weight:900;color:#0f172a;">${widget.store.tenantName}</div>
  <div style="font-size:38px;margin:10px 0;">⭐⭐⭐⭐⭐</div>
  <div style="font-size:20px;font-weight:800;color:#0f766e;margin:6px 0;">Vous avez aimé votre repas ?</div>
  <div style="font-size:19px;font-weight:700;color:#334155;direction:rtl;margin-bottom:18px;">هل أعجبتك وجبتك؟ قيّمنا في 5 ثوانٍ</div>
  <div style="display:inline-block;padding:14px;background:#fff;border:2px dashed #0f766e;border-radius:16px;margin:8px 0 16px;">
    <img src="https://api.qrserver.com/v1/create-qr-code/?size=240x240&data=$qrUrl" alt="QR Avis" style="width:210px;height:210px;display:block;"/>
  </div>
  <div style="font-size:13px;color:#475569;margin-top:10px;">Scannez ce QR Code avec votre téléphone pour laisser votre avis sur Google Maps.</div>
  <div style="display:inline-block;background:#0f766e;color:#fff;padding:6px 14px;border-radius:20px;font-size:12px;font-weight:700;margin-top:10px;">Propulsé par Full·Tek Resto IA</div>
</div>
''';
    printReportA4Html('Chevalet QR Avis Google — ${widget.store.tenantName}', bodyHtml);
  }

  // ===========================================================================
  // LOT 2 : 🎡 ROUE DE LA CHANCE & CAPTURE WHATSAPP (FIDÉLITÉ GAMIFIÉE)
  // ===========================================================================
  Widget _buildLot2LuckyWheel(PosPalette p) {
    final usedCount = _wheelLeads.where((e) => e['used'] == true).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _kpiBox(
              p,
              icon: Icons.people_alt_rounded,
              color: const Color(0xFF0F766E),
              label: 'Base WhatsApp Capturée',
              value: '${_wheelLeads.length} clients',
              sub: 'Numéros vérifiés via la Roue',
            ),
            _kpiBox(
              p,
              icon: Icons.confirmation_number_rounded,
              color: Colors.purple,
              label: 'Coupons Générés',
              value: '${_wheelLeads.length}',
              sub: 'Code unique ROUE-XXXX',
            ),
            _kpiBox(
              p,
              icon: Icons.replay_rounded,
              color: Colors.amber.shade800,
              label: 'Retours en Salle Validés',
              value: '$usedCount',
              sub: 'Coupons encaissés en caisse',
            ),
          ],
        ),
        const SizedBox(height: 16),

        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final wheelCard = _buildInteractiveWheelCard(p);
            final crmCard = _buildWheelCrmCard(p);
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: wheelCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 6, child: crmCard),
                ],
              );
            }
            return Column(
              children: [wheelCard, const SizedBox(height: 16), crmCard],
            );
          },
        ),
      ],
    );
  }

  Widget _buildInteractiveWheelCard(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Text(
            '🎡 Tourner la Roue de la Chance (Mode Tablette / Démo)',
            style: TextStyle(
              color: p.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          // Pointer + Animated Wheel
          Stack(
            alignment: Alignment.topCenter,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: AnimatedRotation(
                  turns: _wheelTurns,
                  duration: const Duration(milliseconds: 2800),
                  curve: Curves.easeOutCubic,
                  child: SizedBox(
                    width: 240,
                    height: 240,
                    child: CustomPaint(
                      painter: _LuckyWheelPainter(_wheelPrizes),
                    ),
                  ),
                ),
              ),
              const Icon(
                Icons.arrow_drop_down_rounded,
                color: Colors.redAccent,
                size: 42,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _wheelNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Prénom client',
                    prefixIcon: Icon(Icons.person_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _wheelPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'N° WhatsApp *',
                    hintText: 'Ex: 46123456',
                    prefixIcon: Icon(Icons.phone_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7C3AED),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              onPressed: _isSpinning ? null : _spinLuckyWheel,
              icon: const Icon(Icons.casino_rounded),
              label: Text(
                _isSpinning
                    ? 'La roue tourne…'
                    : '🎡 Faire tourner la roue & Gagner mon coupon !',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (_lastWonPrize != null && _lastWonCoupon != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.purple.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.purple.shade300),
              ),
              child: Column(
                children: [
                  Text(
                    '🎉 BRAVO ! Lot gagné : $_lastWonPrize',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF581C87),
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Code Coupon : $_lastWonCoupon (valable 15 jours)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      _openWhatsApp(
                        phone: _wheelLeads.isNotEmpty
                            ? _wheelLeads.first['phone'].toString()
                            : '',
                        message:
                            '🎉 *Félicitations !* Vous avez gagné *$_lastWonPrize* chez *${widget.store.tenantName}* !\n'
                            '🎟️ Code Coupon : *$_lastWonCoupon*\n'
                            'Présentez ce message WhatsApp lors de votre prochain passage (valable 15 jours).',
                      );
                    },
                    icon: const Icon(Icons.send_rounded, size: 16),
                    label: const Text('Envoyer le coupon sur WhatsApp'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _spinLuckyWheel() async {
    final phone = _wheelPhoneCtrl.text.trim();
    if (phone.length < 8) {
      _toast('Veuillez saisir un numéro WhatsApp valide (8 chiffres min).',
          isError: true);
      return;
    }
    final name = _wheelNameCtrl.text.trim().isEmpty
        ? 'Client Roue'
        : _wheelNameCtrl.text.trim();

    final rng = math.Random();
    final wonIdx = rng.nextInt(_wheelPrizes.length);
    final extraSpins = 4 + rng.nextInt(3);
    final sliceFraction = (wonIdx + 0.5) / _wheelPrizes.length;
    final targetTurns = _wheelTurns.floor() + extraSpins + (1.0 - sliceFraction);

    setState(() {
      _isSpinning = true;
      _wheelTurns = targetTurns;
    });

    await Future.delayed(const Duration(milliseconds: 2900));
    if (!mounted) return;

    final prize = _wheelPrizes[wonIdx];
    final code = 'ROUE-${1000 + rng.nextInt(8999)}';
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';

    // Also register in store.karniCustomers if not already present
    final already = widget.store.karniCustomers.any(
      (c) => _cleanPhone(c.phone) == _cleanPhone(phone),
    );
    if (!already) {
      widget.store.addQuickKarniCustomer(name: name, phone: phone);
    }

    setState(() {
      _isSpinning = false;
      _lastWonPrize = prize;
      _lastWonCoupon = code;
      _wheelLeads.insert(0, {
        'name': name,
        'phone': phone,
        'prize': prize,
        'coupon': code,
        'date': dateStr,
        'used': false,
      });
      _wheelNameCtrl.clear();
      _wheelPhoneCtrl.clear();
    });
    _saveWheelState();
    _toast('🎉 $name a gagné "$prize" ($code) — Numéro ajouté au CRM !');
  }

  Widget _buildWheelCrmCard(PosPalette p) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '📋 Base CRM WhatsApp & Vérification Coupons',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _exportWheelLeadsCsv,
                icon: const Icon(Icons.download_rounded, size: 16),
                label: const Text('Export CSV'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _couponCheckCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Vérifier / Encaisser un code coupon (ex: ROUE-4821)',
                    prefixIcon: Icon(Icons.qr_code_scanner_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                ),
                onPressed: _redeemCoupon,
                child: const Text('Valider Coupon'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_wheelLeads.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'Aucun participant encore. Saisissez un numéro WhatsApp à gauche et faites tourner la roue pour démontrer la capture CRM en direct !',
                style: TextStyle(color: p.textMuted, fontSize: 13),
              ),
            )
          else
            ..._wheelLeads.take(12).toList().asMap().entries.map((entry) {
              final idx = entry.key;
              final lead = entry.value;
              final used = lead['used'] == true;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: p.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: used
                          ? Colors.green.withValues(alpha: 0.15)
                          : Colors.purple.withValues(alpha: 0.15),
                      child: Icon(
                        used ? Icons.check_rounded : Icons.card_giftcard_rounded,
                        size: 16,
                        color: used ? Colors.green : Colors.purple,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${lead['name']} · ${lead['phone']} (${lead['date']})',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            '${lead['prize']} · Code: ${lead['coupon']}',
                            style: TextStyle(
                              color: p.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Relancer sur WhatsApp',
                      icon: const Icon(Icons.chat_rounded,
                          color: Color(0xFF16A34A), size: 20),
                      onPressed: () {
                        _openWhatsApp(
                          phone: lead['phone'].toString(),
                          message:
                              'Bonjour ${lead['name']} 👋 ! N\'oubliez pas votre cadeau *${lead['prize']}* chez *${widget.store.tenantName}* (Code : *${lead['coupon']}*). À très vite !',
                        );
                      },
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() => _wheelLeads[idx]['used'] = !used);
                        _saveWheelState();
                      },
                      child: Text(used ? 'Utilisé ✓' : 'Encaisser'),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  void _redeemCoupon() {
    final code = _couponCheckCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    final idx = _wheelLeads.indexWhere(
      (e) => e['coupon'].toString().toUpperCase() == code,
    );
    if (idx == -1) {
      _toast('❌ Code coupon "$code" introuvable.', isError: true);
      return;
    }
    if (_wheelLeads[idx]['used'] == true) {
      _toast('⚠️ Ce coupon a déjà été utilisé.', isError: true);
      return;
    }
    setState(() {
      _wheelLeads[idx]['used'] = true;
      _couponCheckCtrl.clear();
    });
    _saveWheelState();
    _toast(
      '✅ Coupon $code validé pour ${_wheelLeads[idx]['name']} (${_wheelLeads[idx]['prize']}) !',
    );
  }

  void _exportWheelLeadsCsv() {
    if (_wheelLeads.isEmpty) {
      _toast('Aucun contact à exporter.', isError: true);
      return;
    }
    final buf = StringBuffer('Nom;Telephone;Lot;Coupon;Date;Utilise\n');
    for (final l in _wheelLeads) {
      buf.writeln(
        '${l['name']};${l['phone']};${l['prize']};${l['coupon']};${l['date']};${l['used'] == true ? 'OUI' : 'NON'}',
      );
    }
    downloadTextFile('crm_roue_whatsapp_$_tenantSlug.csv', buf.toString());
    _toast('📥 Export CSV CRM WhatsApp téléchargé !');
  }

  // ===========================================================================
  // LOT 3 : 🎨 AFFICHES PROMO IA (STATUS / RAMADAN) & 🎙️ VOCAL WHATSAPP IA
  // ===========================================================================
  Widget _buildLot3PostersAndVocal(PosPalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 960;
        final posterSection = _buildPosterStudioCard(p);
        final vocalSection = _buildVocalWhatsAppCard(p);
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: posterSection),
              const SizedBox(width: 16),
              Expanded(flex: 5, child: vocalSection),
            ],
          );
        }
        return Column(
          children: [posterSection, const SizedBox(height: 16), vocalSection],
        );
      },
    );
  }

  ({String label, Color bg1, Color bg2, Color accent, String defaultTitle})
      _posterThemeMeta(String key) {
    switch (key) {
      case 'VENDREDI':
        return (
          label: '🔥 Promo Vendredi / Grill',
          bg1: const Color(0xFF7F1D1D),
          bg2: const Color(0xFFDC2626),
          accent: const Color(0xFFFDE047),
          defaultTitle: '🔥 SPÉCIAL VENDREDI — ${widget.store.tenantName.toUpperCase()}',
        );
      case 'LIVRAISON':
        return (
          label: '🛵 Livraison Gratuite',
          bg1: const Color(0xFF064E3B),
          bg2: const Color(0xFF059669),
          accent: const Color(0xFFA7F3D0),
          defaultTitle: '🛵 LIVRAISON RAPIDE & GRATUITE — ${widget.store.tenantName.toUpperCase()}',
        );
      case 'HAPPY':
        return (
          label: '☕ Happy Hour Café & Jus',
          bg1: const Color(0xFF3B0764),
          bg2: const Color(0xFF7E22CE),
          accent: const Color(0xFFFBCFE8),
          defaultTitle: '☕ HAPPY HOUR FRAÎCHEUR — ${widget.store.tenantName.toUpperCase()}',
        );
      case 'FAMILLE':
        return (
          label: '🍽️ Menu Famille',
          bg1: const Color(0xFF1E3A8A),
          bg2: const Color(0xFF2563EB),
          accent: const Color(0xFFFDE68A),
          defaultTitle: '🍽️ OFFRE MENU FAMILLE — ${widget.store.tenantName.toUpperCase()}',
        );
      default:
        return (
          label: '🌙 Iftar Ramadan',
          bg1: const Color(0xFF0F172A),
          bg2: const Color(0xFF134E4A),
          accent: const Color(0xFFFBBF24),
          defaultTitle: '🌙 SPÉCIAL IFTAR RAMADAN — ${widget.store.tenantName.toUpperCase()}',
        );
    }
  }

  Widget _buildPosterStudioCard(PosPalette p) {
    final theme = _posterThemeMeta(_posterTheme);
    final selectedDishes = widget.store.menuItems
        .where((m) => _posterDishIds.contains(m.id))
        .toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🎨 Studio Affiches Promo IA (WhatsApp Status · TikTok · Instagram)',
            style: TextStyle(
              color: p.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ['RAMADAN', 'VENDREDI', 'LIVRAISON', 'HAPPY', 'FAMILLE']
                .map((k) {
              final meta = _posterThemeMeta(k);
              final active = _posterTheme == k;
              return ChoiceChip(
                label: Text(meta.label, style: const TextStyle(fontSize: 12)),
                selected: active,
                onSelected: (_) {
                  setState(() {
                    _posterTheme = k;
                    _posterTitleCtrl.text = meta.defaultTitle;
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _posterTitleCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Titre de l\'affiche',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _posterSubtitleCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Sous-titre / Appel à l\'action',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Sélectionnez jusqu\'à 6 plats vedettes (${_posterDishIds.length} sélectionnés) :',
            style: TextStyle(
              color: p.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 92,
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: widget.store.menuItems
                    .where((m) => m.available)
                    .take(24)
                    .map((item) {
                  final sel = _posterDishIds.contains(item.id);
                  return FilterChip(
                    label: Text(
                      '${item.nameFr} (${item.priceMru.toStringAsFixed(0)} MRU)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: sel,
                    onSelected: (v) {
                      setState(() {
                        if (v) {
                          if (_posterDishIds.length < 6) {
                            _posterDishIds.add(item.id);
                          }
                        } else {
                          _posterDishIds.remove(item.id);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Live Poster Preview
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [theme.bg1, theme.bg2],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Text(
                  _posterTitleCtrl.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: theme.accent,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _posterSubtitleCtrl.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: selectedDishes.map((d) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: theme.accent.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            d.nameFr,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '${d.priceMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                              color: theme.accent,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Text(
                  '📱 Menu QR : $_menuQrUrl',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _printPromoPoster(theme, selectedDishes),
                icon: const Icon(Icons.print_rounded, size: 18),
                label: const Text('Imprimer Affiche A4 / Status PDF'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final lines = selectedDishes
                      .map((d) =>
                          '🍽️ *${d.nameFr}* — *${d.priceMru.toStringAsFixed(0)} MRU*')
                      .join('\n');
                  final msg =
                      '${_posterTitleCtrl.text}\n'
                      '${_posterSubtitleCtrl.text}\n\n'
                      '$lines\n\n'
                      '📱 Commandez en ligne sur notre Menu QR :\n$_menuQrUrl';
                  _openWhatsApp(message: msg);
                },
                icon: const Icon(Icons.chat_rounded, size: 18),
                label: const Text('Publier sur WhatsApp Status'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _printPromoPoster(
    ({String label, Color bg1, Color bg2, Color accent, String defaultTitle})
        theme,
    List<MenuItem> dishes,
  ) {
    String toHex(Color c) =>
        '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    final qrEncoded = Uri.encodeComponent(_menuQrUrl);
    final cardsHtml = dishes
        .map((d) => '''
          <div style="background:rgba(255,255,255,0.12);border:2px solid ${toHex(theme.accent)};border-radius:16px;padding:18px;text-align:center;">
            <div style="font-size:20px;font-weight:800;color:#fff;">${d.nameFr}</div>
            ${d.nameAr.isNotEmpty ? '<div style="font-size:16px;opacity:0.9;margin-top:3px;direction:rtl;color:#fff;">${d.nameAr}</div>' : ''}
            <div style="font-size:26px;font-weight:900;color:${toHex(theme.accent)};margin-top:8px;">${d.priceMru.toStringAsFixed(0)} MRU</div>
          </div>
        ''')
        .join('');

    final bodyHtml = '''
<div style="background:linear-gradient(155deg,${toHex(theme.bg1)},${toHex(theme.bg2)});color:#fff;padding:28px;border-radius:18px;min-height:860px;display:flex;flex-direction:column;justify-content:space-between;">
  <div style="text-align:center;">
    <div style="font-size:30px;font-weight:900;color:${toHex(theme.accent)};margin-bottom:8px;">${_posterTitleCtrl.text}</div>
    <div style="font-size:16px;opacity:0.92;">${_posterSubtitleCtrl.text}</div>
  </div>
  <div style="display:grid;grid-template-columns:repeat(2,1fr);gap:16px;margin:24px 0;">$cardsHtml</div>
  <div style="display:flex;align-items:center;justify-content:space-between;background:rgba(0,0,0,0.28);padding:16px 22px;border-radius:16px;">
    <div style="text-align:left;">
      <div style="font-size:22px;font-weight:900;">${widget.store.tenantName}</div>
      <div style="font-size:14px;">Scannez pour voir le Menu QR complet &amp; commander en direct</div>
      <div style="font-size:14px;color:${toHex(theme.accent)};margin-top:4px;">$_menuQrUrl</div>
    </div>
    <div style="background:#fff;padding:8px;border-radius:12px;">
      <img src="https://api.qrserver.com/v1/create-qr-code/?size=160x160&data=$qrEncoded" alt="QR Menu" style="width:110px;height:110px;display:block;"/>
    </div>
  </div>
</div>
''';
    printReportA4Html('Affiche Promo IA — ${widget.store.tenantName}', bodyHtml);
  }

  Widget _buildVocalWhatsAppCard(PosPalette p) {
    final total = _parsedVocalLines.fold<double>(
      0,
      (sum, l) => sum + (l.item.priceMru * l.qty),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🎙️ Assistant Commande Vocal / WhatsApp IA (Hassaniya · AR · FR)',
            style: TextStyle(
              color: p.textPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Collez une transcription vocale ou un message WhatsApp client : l\'IA détecte les plats, quantités, notes et zone de livraison, puis injecte en 1 clic dans la Caisse & Cuisine.',
            style: TextStyle(color: p.textMuted, fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ActionChip(
                label: const Text('⚡ Démo FR/Hassaniya'),
                onPressed: () {
                  final sampleItems =
                      widget.store.menuItems.where((m) => m.available).take(2).toList();
                  final n1 = sampleItems.isNotEmpty ? sampleItems[0].nameFr : 'Chawarma';
                  final n2 = sampleItems.length > 1 ? sampleItems[1].nameFr : 'Jus Bissap';
                  _vocalInputCtrl.text =
                      'Salam, bghit 2 $n1 sans oignon et 1 $n2, livraison Tevragh Zeina';
                  _parseVocalOrder();
                },
              ),
              ActionChip(
                label: const Text('⚡ Démo Emporter'),
                onPressed: () {
                  final first = widget.store.menuItems.isNotEmpty
                      ? widget.store.menuItems.first.nameFr
                      : 'Pizza';
                  _vocalInputCtrl.text = '3 $first bien chaud à emporter';
                  _parseVocalOrder();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _vocalCustomerPhoneCtrl,
            decoration: const InputDecoration(
              labelText: 'N° WhatsApp du client (pour confirmation auto)',
              hintText: 'Ex: 46123456',
              prefixIcon: Icon(Icons.phone_rounded),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _vocalInputCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Message ou transcription vocale WhatsApp',
              hintText:
                  'Ex: 2 chawarma sans oignon, 1 jus bissap, livraison Tevragh Zeina…',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
              ),
              onPressed: _parseVocalOrder,
              icon: const Icon(Icons.psychology_rounded, size: 18),
              label: const Text('Analyser la commande avec l\'IA'),
            ),
          ),
          if (_parsedVocalLines.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDFA),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF14B8A6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.check_circle_rounded,
                          color: Color(0xFF0F766E), size: 18),
                      const SizedBox(width: 6),
                      Text(
                        'Commande détectée (${_parsedServiceMode == ServiceMode.delivery ? '🛵 Livraison' : _parsedServiceMode == ServiceMode.takeaway ? '🛍️ Emporter' : '🍽️ Sur place'}${_parsedDeliveryZone.isNotEmpty ? ' · $_parsedDeliveryZone' : ''})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F766E),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._parsedVocalLines.map((l) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${l.qty}× ${l.item.nameFr}${l.note.isNotEmpty ? ' (${l.note})' : ''}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            Text(
                              '${(l.item.priceMru * l.qty).toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                          ],
                        ),
                      )),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TOTAL ESTIMÉ',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '${total.toStringAsFixed(0)} MRU',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: _injectVocalOrderToPos,
                        icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                        label: const Text('Injecter en Caisse (1 clic)'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final summary = _parsedVocalLines
                              .map((l) =>
                                  '• ${l.qty}× ${l.item.nameFr} (${(l.item.priceMru * l.qty).toStringAsFixed(0)} MRU)')
                              .join('\n');
                          _openWhatsApp(
                            phone: _vocalCustomerPhoneCtrl.text.trim(),
                            message:
                                '✅ *Commande confirmée — ${widget.store.tenantName}*\n'
                                '$summary\n'
                                '💰 *Total : ${total.toStringAsFixed(0)} MRU*\n'
                                '${_parsedDeliveryZone.isNotEmpty ? '📍 Zone : $_parsedDeliveryZone\n' : ''}'
                                'Votre commande passe en cuisine immédiatement ! 🍽️',
                          );
                        },
                        icon: const Icon(Icons.chat_rounded, size: 16),
                        label: const Text('Confirmer sur WhatsApp'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _parseVocalOrder() {
    final raw = _vocalInputCtrl.text.trim();
    if (raw.isEmpty) {
      _toast('Collez d\'abord un message ou une transcription vocale.',
          isError: true);
      return;
    }
    final lower = raw.toLowerCase();

    // Detect service mode
    ServiceMode mode = ServiceMode.dineIn;
    if (lower.contains('livraison') ||
        lower.contains('livrer') ||
        lower.contains('توصيل') ||
        lower.contains('tevragh') ||
        lower.contains('ksar') ||
        lower.contains('arafat') ||
        lower.contains('toujounine') ||
        lower.contains('dar naim') ||
        lower.contains('sebkha')) {
      mode = ServiceMode.delivery;
    } else if (lower.contains('emporter') ||
        lower.contains('takeaway') ||
        lower.contains('سفري')) {
      mode = ServiceMode.takeaway;
    }

    // Detect Nouakchott zone if mentioned
    String zone = '';
    for (final z in [
      'Tevragh Zeina',
      'Ksar',
      'Arafat',
      'Toujounine',
      'Dar Naim',
      'Sebkha',
      'El Mina',
      'Teyarett',
      'Riyad',
    ]) {
      if (lower.contains(z.toLowerCase())) {
        zone = z;
        break;
      }
    }

    // Detect global cooking note
    final notes = <String>[];
    for (final n in [
      'sans oignon',
      'sans piment',
      'pimenté',
      'bien cuit',
      'bien chaud',
      'sans sauce',
      'extra fromage',
      'بدون بصل',
      'حار',
    ]) {
      if (lower.contains(n)) notes.add(n);
    }

    // Split clauses and match against widget.store.menuItems
    final clauses = lower.split(RegExp(r',|\bet\b|\bavec\b|\n|\+|و'));
    final found = <_ParsedVocalLine>[];
    final available = widget.store.menuItems.where((m) => m.available).toList();

    for (final clause in clauses) {
      final c = clause.trim();
      if (c.isEmpty) continue;
      final qtyMatch = RegExp(r'\b(\d+)\b').firstMatch(c);
      final qty = qtyMatch != null
          ? (int.tryParse(qtyMatch.group(1)!) ?? 1).clamp(1, 50)
          : 1;

      MenuItem? bestItem;
      int bestScore = 0;
      for (final item in available) {
        final nameFr = item.nameFr.toLowerCase();
        final nameAr = item.nameAr.toLowerCase();
        int score = 0;
        if (c.contains(nameFr) && nameFr.length >= 3) {
          score += 100 + nameFr.length;
        } else if (nameAr.isNotEmpty && c.contains(nameAr)) {
          score += 100 + nameAr.length;
        } else {
          final tokens = nameFr
              .split(RegExp(r'\s+'))
              .where((t) => t.length >= 3)
              .toList();
          for (final t in tokens) {
            if (c.contains(t)) score += 25 + t.length;
          }
        }
        if (score > bestScore) {
          bestScore = score;
          bestItem = item;
        }
      }
      if (bestItem != null && bestScore >= 25) {
        final existingIdx = found.indexWhere((f) => f.item.id == bestItem!.id);
        final clauseNote = notes.where((n) => c.contains(n)).join(', ');
        if (existingIdx != -1) {
          found[existingIdx] = _ParsedVocalLine(
            item: bestItem,
            qty: found[existingIdx].qty + qty,
            note: found[existingIdx].note.isNotEmpty
                ? found[existingIdx].note
                : clauseNote,
          );
        } else {
          found.add(
            _ParsedVocalLine(item: bestItem, qty: qty, note: clauseNote),
          );
        }
      }
    }

    setState(() {
      _parsedVocalLines = found;
      _parsedServiceMode = mode;
      _parsedDeliveryZone = zone;
    });

    if (found.isEmpty) {
      _toast(
        'Aucun plat du menu n\'a été reconnu dans ce message. Vérifiez l\'orthographe des plats.',
        isError: true,
      );
    } else {
      _toast('✅ ${found.length} plat(s) reconnu(s) par l\'IA !');
    }
  }

  void _injectVocalOrderToPos() {
    if (_parsedVocalLines.isEmpty) return;
    widget.store.setServiceMode(_parsedServiceMode);
    int added = 0;
    for (final line in _parsedVocalLines) {
      for (int i = 0; i < line.qty; i++) {
        final ok = widget.store.addItemToActiveOrder(
          line.item,
          note: line.note.isNotEmpty ? line.note : null,
          isTakeaway: _parsedServiceMode == ServiceMode.takeaway,
        );
        if (ok) added++;
      }
    }
    _toast(
      '🚀 $added article(s) injecté(s) dans le panier Caisse ! Ouvrez la Caisse pour encaisser ou envoyer en Cuisine.',
    );
  }

  Widget _kpiBox(
    PosPalette p, {
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String sub,
  }) {
    return Container(
      width: 260,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  sub,
                  style: TextStyle(color: p.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ParsedVocalLine {
  final MenuItem item;
  final int qty;
  final String note;
  const _ParsedVocalLine({
    required this.item,
    required this.qty,
    this.note = '',
  });
}

class _LuckyWheelPainter extends CustomPainter {
  final List<String> prizes;
  _LuckyWheelPainter(this.prizes);

  static const _colors = [
    Color(0xFF0F766E),
    Color(0xFF7C3AED),
    Color(0xFFD97706),
    Color(0xFFDC2626),
    Color(0xFF2563EB),
    Color(0xFF059669),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final sweep = (2 * math.pi) / prizes.length;

    for (int i = 0; i < prizes.length; i++) {
      final startAngle = -math.pi / 2 + i * sweep;
      final paint = Paint()
        ..color = _colors[i % _colors.length]
        ..style = PaintingStyle.fill;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweep,
        true,
        paint,
      );

      final borderPaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweep,
        true,
        borderPaint,
      );

      // Slice label
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(startAngle + sweep / 2);
      final tp = TextPainter(
        text: TextSpan(
          text: prizes[i].length > 16
              ? '${prizes[i].substring(0, 15)}…'
              : prizes[i],
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: radius * 0.72);
      tp.paint(canvas, Offset(radius * 0.24, -tp.height / 2));
      canvas.restore();
    }

    // Center hub
    canvas.drawCircle(center, 20, Paint()..color = Colors.white);
    canvas.drawCircle(center, 15, Paint()..color = const Color(0xFF0F172A));
  }

  @override
  bool shouldRepaint(covariant _LuckyWheelPainter oldDelegate) =>
      oldDelegate.prizes != prizes;
}
