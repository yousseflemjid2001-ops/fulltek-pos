import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../models/market_models.dart';
import '../services/export_helper.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

class _SocialPromoCandidate {
  final String id;
  final String nameFr;
  final String nameAr;
  final String unit;
  final double basePriceMru;

  const _SocialPromoCandidate({
    required this.id,
    required this.nameFr,
    required this.nameAr,
    required this.unit,
    required this.basePriceMru,
  });
}

/// Studio Visuels Réseaux Sociaux (Post Carré 1080×1080 & Story/TikTok 1080×1920)
/// Export PNG HD 1-clic + Légende Bilingue FR/AR + Hashtags + Diffusion Facebook / Instagram / TikTok / WhatsApp.
Future<void> openSocialPromoStudioDialog(
  BuildContext context, {
  required PosStore store,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _SocialPromoStudioDialog(store: store),
  );
}

class _SocialPromoStudioDialog extends StatefulWidget {
  final PosStore store;
  const _SocialPromoStudioDialog({required this.store});

  @override
  State<_SocialPromoStudioDialog> createState() =>
      _SocialPromoStudioDialogState();
}

class _SocialPromoStudioDialogState extends State<_SocialPromoStudioDialog> {
  final GlobalKey _posterKey = GlobalKey();
  String _format = 'SQUARE'; // SQUARE (1080x1080) | STORY (1080x1920)
  String _theme = 'SOLDES_RED'; // SOLDES_RED | EMERALD_GOLD | FLASH_DARK
  late final TextEditingController _titleFrCtrl;
  late final TextEditingController _titleArCtrl;
  late final TextEditingController _validityCtrl;
  final Map<String, double> _selectedDiscounts = {};
  bool _exporting = false;

  bool get _isMarketMode =>
      widget.store.tenantModule == 'market' ||
      Uri.base.host.toLowerCase().contains('market.');

  List<_SocialPromoCandidate> get _candidates {
    if (_isMarketMode && widget.store.market.articles.isNotEmpty) {
      return widget.store.market.articles
          .where((a) => a.retailPriceMru > 0)
          .map((a) => _SocialPromoCandidate(
                id: a.id,
                nameFr: a.nameFr,
                nameAr: a.nameAr,
                unit: a.baseUnit,
                basePriceMru: a.retailPriceMru,
              ))
          .toList();
    }
    return widget.store.menuItems
        .where((m) => m.available && m.priceMru > 0)
        .map((m) => _SocialPromoCandidate(
              id: m.id,
              nameFr: m.nameFr,
              nameAr: m.nameAr,
              unit: 'plat',
              basePriceMru: m.priceMru.toDouble(),
            ))
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _titleFrCtrl = TextEditingController(text: '🔥 GRANDS SOLDES & PROMOS');
    _titleArCtrl = TextEditingController(text: 'تخفيضات وعروض استثنائية');
    _validityCtrl = TextEditingController(
      text: 'Offre valable jusqu’à épuisement du stock !',
    );
    final items = _candidates;
    for (final it in items.take(4)) {
      _selectedDiscounts[it.id] = 20.0;
    }
  }

  @override
  void dispose() {
    _titleFrCtrl.dispose();
    _titleArCtrl.dispose();
    _validityCtrl.dispose();
    super.dispose();
  }

  List<_SocialPromoCandidate> get _chosenItems =>
      _candidates.where((c) => _selectedDiscounts.containsKey(c.id)).toList();

  String _buildSocialCaption() {
    final storeName = widget.store.tenantName.trim().isEmpty
        ? 'Notre Magasin'
        : widget.store.tenantName.trim();
    final phone = widget.store.storePhone.trim();
    final addr = widget.store.storeAddress.trim();
    final buf = StringBuffer();
    buf.writeln('${_titleFrCtrl.text.trim()} — $storeName 🎉');
    if (_titleArCtrl.text.trim().isNotEmpty) {
      buf.writeln('${_titleArCtrl.text.trim()} ✨');
    }
    buf.writeln('');
    for (final it in _chosenItems) {
      final disc = _selectedDiscounts[it.id] ?? 20.0;
      final newP = (it.basePriceMru * (1.0 - disc / 100.0)).round();
      final arPart = it.nameAr.trim().isNotEmpty ? ' (${it.nameAr.trim()})' : '';
      buf.writeln(
          '✅ ${it.nameFr}$arPart : ${it.basePriceMru.toStringAsFixed(0)} MRU ➡️ *$newP MRU* (-${disc.toStringAsFixed(0)}%)');
    }
    buf.writeln('');
    if (_validityCtrl.text.trim().isNotEmpty) {
      buf.writeln('⏳ ${_validityCtrl.text.trim()}');
    }
    if (addr.isNotEmpty) buf.writeln('📍 Adresse : $addr');
    if (phone.isNotEmpty) buf.writeln('📞 Contact / WhatsApp : $phone');
    buf.writeln('');
    buf.writeln(
        '#Soldes #Promo #Mauritanie #Nouakchott #BonPlan #تخفيضات #عروض_خاصة #موريتانيا');
    return buf.toString();
  }

  Future<void> _downloadPng() async {
    setState(() => _exporting = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final boundary = _posterKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      final fmtTag = _format == 'STORY' ? 'story_1080x1920' : 'post_1080x1080';
      downloadBinaryFile('promo_social_$fmtTag.png', bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '📸 Image HD ($fmtTag.png) téléchargée ! Prête à publier sur Facebook, Instagram, TikTok & WhatsApp.'),
        ),
      );
    } catch (_) {
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _copyAndOpenSocial(String platform, String url) {
    final caption = _buildSocialCaption();
    Clipboard.setData(ClipboardData(text: caption));
    if (url.isNotEmpty) {
      openExternalUrl(url);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '📋 Texte pub + hashtags copiés ! Téléchargez le PNG puis collez sur $platform.'),
      ),
    );
  }

  void _activateInPos() {
    final chosen = _chosenItems;
    if (chosen.isEmpty) return;
    if (_isMarketMode) {
      final now = DateTime.now();
      for (final c in chosen) {
        final disc = _selectedDiscounts[c.id] ?? 20.0;
        widget.store.market.upsertPromotion(
          MarketPromotion(
            id: 'promo-social-${c.id}',
            name: '📲 Social -${disc.toStringAsFixed(0)}% · ${c.nameFr}',
            type: 'PERCENT_OFF',
            targetScope: 'ARTICLE',
            targetId: c.id,
            discountPercent: disc,
            startDate: now.subtract(const Duration(hours: 1)),
            endDate: now.add(const Duration(days: 7)),
            active: true,
          ),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '⚡ ${chosen.length} promotion(s) activée(s) automatiquement en Caisse Market !'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '✅ Campagne prête ! Téléchargez le visuel PNG et partagez-le sur vos réseaux.'),
        ),
      );
    }
  }

  List<Color> _themeGradient() => switch (_theme) {
        'EMERALD_GOLD' => const [
            Color(0xFF064E3B),
            Color(0xFF059669),
            Color(0xFF0F172A),
          ],
        'FLASH_DARK' => const [
            Color(0xFF090D16),
            Color(0xFF1E1B4B),
            Color(0xFF312E81),
          ],
        _ => const [
            Color(0xFF7F1D1D),
            Color(0xFFDC2626),
            Color(0xFF450A0A),
          ],
      };

  Color _themeAccent() => switch (_theme) {
        'EMERALD_GOLD' => const Color(0xFFFBBF24),
        'FLASH_DARK' => const Color(0xFF38BDF8),
        _ => const Color(0xFFFACC15),
      };

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final all = _candidates;
    final chosen = _chosenItems;
    final storeName = widget.store.tenantName.trim().isEmpty
        ? 'FULL·TEK STORE'
        : widget.store.tenantName.trim().toUpperCase();
    final phone = widget.store.storePhone.trim();
    final addr = widget.store.storeAddress.trim();

    final previewW = _format == 'STORY' ? 300.0 : 380.0;
    final previewH = _format == 'STORY' ? 533.0 : 380.0;

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040, maxHeight: 700),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEC4899).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.campaign_rounded,
                        color: Color(0xFFEC4899), size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '📲 Studio Promotions & Soldes Réseaux Sociaux (Facebook · Instagram · TikTok · WhatsApp)',
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                              color: p.textPrimary),
                        ),
                        Text(
                          'Générez l’image HD 1080p (.PNG) + le texte publicitaire FR/AR + activation directe des soldes en caisse',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: p.textMuted),
                  ),
                ],
              ),
              const Divider(height: 18),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // LEFT CONTROLS
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ChoiceChip(
                                selected: _format == 'SQUARE',
                                onSelected: (_) =>
                                    setState(() => _format = 'SQUARE'),
                                label: const Text(
                                    '🟦 Post 1080×1080 (FB / Insta)'),
                              ),
                              ChoiceChip(
                                selected: _format == 'STORY',
                                onSelected: (_) =>
                                    setState(() => _format = 'STORY'),
                                label: const Text(
                                    '📱 Story 1080×1920 (TikTok / Statut WA)'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ChoiceChip(
                                selected: _theme == 'SOLDES_RED',
                                onSelected: (_) =>
                                    setState(() => _theme = 'SOLDES_RED'),
                                label: const Text('🔥 Soldes Rouge & Or'),
                              ),
                              ChoiceChip(
                                selected: _theme == 'EMERALD_GOLD',
                                onSelected: (_) =>
                                    setState(() => _theme = 'EMERALD_GOLD'),
                                label: const Text('🌿 Émeraude & Or'),
                              ),
                              ChoiceChip(
                                selected: _theme == 'FLASH_DARK',
                                onSelected: (_) =>
                                    setState(() => _theme = 'FLASH_DARK'),
                                label: const Text('⚡ Flash Nuit Néon'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _titleFrCtrl,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Titre Promo (FR)',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _titleArCtrl,
                                  textDirection: TextDirection.rtl,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'العنوان بالعربية',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _validityCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: 'Mention validité / livraison',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Articles soldés (${chosen.length}/6 max sur l’affiche) :',
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: p.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: p.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: ListView.separated(
                                itemCount: all.length,
                                separatorBuilder: (_, __) =>
                                    Divider(height: 1, color: p.border),
                                itemBuilder: (_, i) {
                                  final it = all[i];
                                  final sel =
                                      _selectedDiscounts.containsKey(it.id);
                                  final disc =
                                      _selectedDiscounts[it.id] ?? 20.0;
                                  return ListTile(
                                    dense: true,
                                    leading: Checkbox(
                                      value: sel,
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            if (_selectedDiscounts.length < 6) {
                                              _selectedDiscounts[it.id] = 20.0;
                                            }
                                          } else {
                                            _selectedDiscounts.remove(it.id);
                                          }
                                        });
                                      },
                                    ),
                                    title: Text(
                                      it.nameFr,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: sel
                                            ? FontWeight.w800
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${it.basePriceMru.toStringAsFixed(0)} MRU',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    trailing: sel
                                        ? DropdownButton<double>(
                                            value: disc,
                                            isDense: true,
                                            items: const [
                                              10.0,
                                              15.0,
                                              20.0,
                                              25.0,
                                              30.0,
                                              40.0,
                                              50.0,
                                              60.0
                                            ]
                                                .map((d) => DropdownMenuItem(
                                                      value: d,
                                                      child: Text(
                                                          '-${d.toStringAsFixed(0)}%'),
                                                    ))
                                                .toList(),
                                            onChanged: (v) {
                                              if (v != null) {
                                                setState(() =>
                                                    _selectedDiscounts[it.id] =
                                                        v);
                                              }
                                            },
                                          )
                                        : null,
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    // RIGHT LIVE POSTER PREVIEW + SHARE BUTTONS
                    Expanded(
                      flex: 6,
                      child: Column(
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFEC4899),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: _exporting ? null : _downloadPng,
                                icon: const Icon(Icons.download_rounded,
                                    size: 16),
                                label: Text(_exporting
                                    ? 'Génération HD...'
                                    : '⬇️ Image HD (.PNG)'),
                              ),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF16A34A),
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () {
                                  final msg =
                                      Uri.encodeComponent(_buildSocialCaption());
                                  openExternalUrl('https://wa.me/?text=$msg');
                                },
                                icon: const Icon(Icons.chat_rounded, size: 15),
                                label: const Text('WhatsApp'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _copyAndOpenSocial(
                                    'Facebook', 'https://www.facebook.com/'),
                                icon: const Icon(Icons.facebook_rounded,
                                    size: 16, color: Color(0xFF1877F2)),
                                label: const Text('Facebook'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _copyAndOpenSocial(
                                    'Instagram', 'https://www.instagram.com/'),
                                icon: const Icon(Icons.camera_alt_rounded,
                                    size: 15, color: Color(0xFFE1306C)),
                                label: const Text('Instagram'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _copyAndOpenSocial(
                                    'TikTok', 'https://www.tiktok.com/upload'),
                                icon: const Icon(Icons.music_note_rounded,
                                    size: 15),
                                label: const Text('TikTok'),
                              ),
                              if (_isMarketMode)
                                FilledButton.tonalIcon(
                                  onPressed: _activateInPos,
                                  icon: const Icon(Icons.bolt_rounded, size: 16),
                                  label: const Text('Activer en Caisse'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: Center(
                              child: SingleChildScrollView(
                                child: RepaintBoundary(
                                  key: _posterKey,
                                  child: Container(
                                    width: previewW,
                                    height: previewH,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: _themeGradient(),
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.35),
                                          blurRadius: 18,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        // Top Store Ribbon
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Flexible(
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.35),
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                  border: Border.all(
                                                    color: _themeAccent()
                                                        .withValues(alpha: 0.7),
                                                  ),
                                                ),
                                                child: Text(
                                                  storeName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w900,
                                                    fontSize: 10.5,
                                                    letterSpacing: 0.6,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 4),
                                              decoration: BoxDecoration(
                                                color: _themeAccent(),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: const Text(
                                                'SOLDES / تخفيضات',
                                                style: TextStyle(
                                                  color: Color(0xFF0F172A),
                                                  fontWeight: FontWeight.w900,
                                                  fontSize: 9.5,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          _titleFrCtrl.text.trim(),
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 16,
                                          ),
                                        ),
                                        if (_titleArCtrl.text
                                            .trim()
                                            .isNotEmpty)
                                          Text(
                                            _titleArCtrl.text.trim(),
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: _themeAccent(),
                                              fontWeight: FontWeight.w900,
                                              fontSize: 14,
                                            ),
                                          ),
                                        const SizedBox(height: 8),
                                        // Product Grid
                                        Expanded(
                                          child: chosen.isEmpty
                                              ? const Center(
                                                  child: Text(
                                                    'Sélectionnez 1 à 6 articles à gauche',
                                                    style: TextStyle(
                                                        color: Colors.white70),
                                                  ),
                                                )
                                              : GridView.builder(
                                                  physics:
                                                      const NeverScrollableScrollPhysics(),
                                                  itemCount: chosen.length,
                                                  gridDelegate:
                                                      SliverGridDelegateWithFixedCrossAxisCount(
                                                    crossAxisCount: 2,
                                                    mainAxisSpacing: 8,
                                                    crossAxisSpacing: 8,
                                                    childAspectRatio:
                                                        _format == 'STORY'
                                                            ? 1.15
                                                            : 1.55,
                                                  ),
                                                  itemBuilder: (_, idx) {
                                                    final c = chosen[idx];
                                                    final disc =
                                                        _selectedDiscounts[
                                                                c.id] ??
                                                            20.0;
                                                    final newPrice =
                                                        (c.basePriceMru *
                                                                (1.0 -
                                                                    disc /
                                                                        100.0))
                                                            .round();
                                                    return Container(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              8),
                                                      decoration: BoxDecoration(
                                                        color: Colors.white
                                                            .withValues(
                                                                alpha: 0.96),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(11),
                                                      ),
                                                      child: Stack(
                                                        children: [
                                                          Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            mainAxisAlignment:
                                                                MainAxisAlignment
                                                                    .spaceBetween,
                                                            children: [
                                                              Padding(
                                                                padding: const EdgeInsets
                                                                    .only(
                                                                    right: 34),
                                                                child: Text(
                                                                  c.nameFr,
                                                                  maxLines: 2,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: const TextStyle(
                                                                    color: Color(
                                                                        0xFF0F172A),
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w900,
                                                                    fontSize:
                                                                        10.5,
                                                                    height:
                                                                        1.15,
                                                                  ),
                                                                ),
                                                              ),
                                                              Column(
                                                                crossAxisAlignment:
                                                                    CrossAxisAlignment
                                                                        .start,
                                                                children: [
                                                                  Text(
                                                                    '${c.basePriceMru.toStringAsFixed(0)} MRU',
                                                                    style: const TextStyle(
                                                                      color: Color(
                                                                          0xFF94A3B8),
                                                                      fontSize:
                                                                          9.5,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w700,
                                                                      decoration:
                                                                          TextDecoration
                                                                              .lineThrough,
                                                                    ),
                                                                  ),
                                                                  Text(
                                                                    '$newPrice MRU',
                                                                    style: const TextStyle(
                                                                      color: Color(
                                                                          0xFFDC2626),
                                                                      fontSize:
                                                                          14.5,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w900,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ],
                                                          ),
                                                          Positioned(
                                                            top: 0,
                                                            right: 0,
                                                            child: Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          5,
                                                                      vertical:
                                                                          2),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: const Color(
                                                                    0xFFDC2626),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            6),
                                                              ),
                                                              child: Text(
                                                                '-${disc.toStringAsFixed(0)}%',
                                                                style: const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w900,
                                                                  fontSize: 9.5,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    );
                                                  },
                                                ),
                                        ),
                                        const SizedBox(height: 8),
                                        // Footer banner
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: Colors.black
                                                .withValues(alpha: 0.42),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                          ),
                                          child: Text(
                                            [
                                              if (_validityCtrl.text
                                                  .trim()
                                                  .isNotEmpty)
                                                _validityCtrl.text.trim(),
                                              if (phone.isNotEmpty)
                                                '📞 $phone',
                                              if (addr.isNotEmpty) '📍 $addr',
                                            ].join('  ·  '),
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
