import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/market_models.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/qr_code_widget.dart';

/// Full·Tek Market — Afficheur Identificateur des Prix (Borne Poteau Rayon)
/// Full-screen customer-facing price verifier for aisle tablets / mini-PC pole displays:
/// Scan any EAN-13 / Pack / Carton / Scale barcode -> displays product photo (if available),
/// giant FR + AR price, Pack/Carton tiers, active promotions (2+1 / -X%), and aisle location,
/// then auto-resets after 10s.
class MarketPriceCheckerView extends StatefulWidget {
  final PosStore store;
  final VoidCallback onExit;
  final bool isStandaloneKiosk;

  const MarketPriceCheckerView({
    super.key,
    required this.store,
    required this.onExit,
    this.isStandaloneKiosk = false,
  });

  @override
  State<MarketPriceCheckerView> createState() => _MarketPriceCheckerViewState();
}

class _MarketPriceCheckerViewState extends State<MarketPriceCheckerView> {
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();
  MarketArticle? _article;
  MarketPackagingUnit? _packaging;
  double? _weighedPriceMru;
  double? _weighedQtyKg;
  String? _notFoundCode;
  bool _mode3D = true;
  Timer? _resetTimer;

  MarketStore get _mkt => widget.store.market;

  @override
  void dispose() {
    _resetTimer?.cancel();
    _scanCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  void _scheduleAutoReset() {
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted) return;
      setState(() {
        _article = null;
        _packaging = null;
        _weighedPriceMru = null;
        _weighedQtyKg = null;
        _notFoundCode = null;
      });
      _scanFocus.requestFocus();
    });
  }

  void _onScan(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final res = _mkt.decodeAndResolveScan(code);
    _scanCtrl.clear();
    _scanFocus.requestFocus();
    if (res == null) {
      setState(() {
        _article = null;
        _packaging = null;
        _notFoundCode = code;
      });
      _scheduleAutoReset();
      return;
    }
    setState(() {
      _notFoundCode = null;
      _article = res.article;
      _packaging = res.packaging;
      if (res.fromScaleBarcode) {
        _weighedQtyKg = res.qty;
        _weighedPriceMru = res.qty * res.article.retailPriceMru;
      } else {
        _weighedQtyKg = null;
        _weighedPriceMru = null;
      }
    });
    _scheduleAutoReset();
  }

  Widget _buildBrandLogoImage({double maxHeight = 140}) {
    final logoUrl = widget.store.receiptLogoDataUrl.trim();
    if (logoUrl.startsWith('data:image/')) {
      final comma = logoUrl.indexOf(',');
      if (comma != -1) {
        try {
          final bytes = base64Decode(logoUrl.substring(comma + 1));
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 420),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          );
        } catch (_) {}
      }
    } else if (logoUrl.startsWith('http://') ||
        logoUrl.startsWith('https://')) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 420),
        child: Image.network(
          logoUrl,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final art = _article;
    final activePromos = art == null
        ? const <MarketPromotion>[]
        : _mkt.promotions
            .where((pr) => pr.isActiveNow() && pr.matchesArticle(art))
            .toList();

    return Container(
      color: p.bg,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // En-tête présentable avec Logo Magasin (configurable dans Back-Office ERP)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  height: 54,
                  constraints:
                      const BoxConstraints(minWidth: 64, maxWidth: 160),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: widget.store.receiptLogoDataUrl.trim().isNotEmpty
                        ? Colors.white
                        : p.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: widget.store.receiptLogoDataUrl.trim().isNotEmpty
                          ? p.border
                          : p.primary.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Center(
                    child: widget.store.receiptLogoDataUrl.trim().isNotEmpty
                        ? _buildBrandLogoImage(maxHeight: 42)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.storefront_rounded,
                                  color: p.primary, size: 24),
                              const SizedBox(width: 6),
                              Text(
                                widget.store.tenantName.trim().isNotEmpty
                                    ? widget.store.tenantName.trim()
                                    : 'MARKET',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: p.primary,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.store.tenantName.isNotEmpty
                            ? 'عارض الأسعار · ${widget.store.tenantName} · Identificateur des Prix'
                            : 'عارض الأسعار · Afficheur Identificateur des Prix',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'امسح المنتج لمعرفة السعر والعروض · Scannez un produit pour vérifier son prix et ses promotions',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => setState(() => _mode3D = !_mode3D),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      gradient: _mode3D
                          ? LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color.lerp(p.primary, Colors.white, 0.16)!,
                                p.primary,
                              ],
                            )
                          : null,
                      color: _mode3D ? null : p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: _mode3D
                          ? Border(
                              top: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.35)),
                              bottom: BorderSide(
                                color:
                                    Color.lerp(p.primary, Colors.black, 0.42)!,
                                width: 3,
                              ),
                            )
                          : Border.all(color: p.border),
                    ),
                    child: Text(
                      _mode3D ? '🧊 3D' : '2D',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: _mode3D ? p.onPrimary : p.textMuted,
                      ),
                    ),
                  ),
                ),
                if (!widget.isStandaloneKiosk) ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () {
                      const poleUrl =
                          'https://market.full-tek.com/?mode=pricechecker';
                      Clipboard.setData(const ClipboardData(text: poleUrl));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'URL Borne Poteau copiée : $poleUrl (à ouvrir en plein écran F11 sur vos mini-écrans rayon)',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.link_rounded, size: 17),
                    label: const Text('Copier URL Borne Poteau'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: widget.onExit,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Retour Caisse'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          // Big Always-Focused Scanner Input
          TextField(
            controller: _scanCtrl,
            focusNode: _scanFocus,
            autofocus: true,
            onSubmitted: _onScan,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              prefixIcon:
                  Icon(Icons.qr_code_scanner_rounded, color: p.primary, size: 28),
              hintText:
                  'Passez le code-barres devant le lecteur (EAN-13, Pack, Balance, PLU)...',
              filled: true,
              fillColor: p.surface,
              suffixIcon: FilledButton(
                onPressed: () => _onScan(_scanCtrl.text),
                child: const Text('Vérifier'),
              ),
            ),
          ),
          const SizedBox(height: 18),
          // Main Giant Price Display Area
          Expanded(
            child: Center(
              child: _notFoundCode != null
                  ? Container(
                      constraints: const BoxConstraints(maxWidth: 620),
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: p.danger.withValues(alpha: 0.6), width: 2),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.help_outline_rounded,
                              color: p.danger, size: 64),
                          const SizedBox(height: 12),
                          Text(
                            'Article non trouvé : $_notFoundCode',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: p.danger,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Veuillez vous adresser à un vendeur ou à la caisse.',
                            style: TextStyle(fontSize: 14, color: p.textMuted),
                          ),
                        ],
                      ),
                    )
                  : art == null
                      ? SingleChildScrollView(
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 760),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 34, vertical: 28),
                            decoration: BoxDecoration(
                              gradient: _mode3D
                                  ? LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color.lerp(p.surface, Colors.white, 0.06)!,
                                        p.surface,
                                      ],
                                    )
                                  : null,
                              color: _mode3D ? null : p.surface,
                              borderRadius: BorderRadius.circular(26),
                              border: _mode3D
                                  ? Border(
                                      top: BorderSide(
                                        color: Color.lerp(
                                            p.primary, Colors.white, 0.35)!,
                                        width: 2,
                                      ),
                                      left: BorderSide(
                                        color: p.primary.withValues(alpha: 0.4),
                                        width: 1.8,
                                      ),
                                      right: BorderSide(
                                        color: p.primary.withValues(alpha: 0.4),
                                        width: 1.8,
                                      ),
                                      bottom: BorderSide(
                                        color: Color.lerp(
                                            p.primary, Colors.black, 0.45)!,
                                        width: 7,
                                      ),
                                    )
                                  : Border.all(
                                      color: p.primary.withValues(alpha: 0.35),
                                      width: 2,
                                    ),
                              boxShadow: [
                                BoxShadow(
                                  color: _mode3D
                                      ? p.primary.withValues(alpha: 0.22)
                                      : Colors.black.withValues(alpha: 0.08),
                                  blurRadius: _mode3D ? 30 : 24,
                                  offset: Offset(0, _mode3D ? 14 : 10),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // GRAND EMPLACEMENT LOGO DE L'ÉTABLISSEMENT
                                Container(
                                  width: double.infinity,
                                  constraints:
                                      const BoxConstraints(minHeight: 150),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 18),
                                  decoration: BoxDecoration(
                                    color: p.surfaceAlt,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: p.primary.withValues(alpha: 0.22),
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (widget.store.receiptLogoDataUrl
                                          .trim()
                                          .isNotEmpty) ...[
                                        _buildBrandLogoImage(maxHeight: 145),
                                        const SizedBox(height: 12),
                                      ] else ...[
                                        Container(
                                          width: 88,
                                          height: 88,
                                          decoration: BoxDecoration(
                                            color: p.primary
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(22),
                                          ),
                                          child: Icon(
                                            Icons.storefront_rounded,
                                            size: 52,
                                            color: p.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                      ],
                                      Text(
                                        widget.store.tenantName
                                                .trim()
                                                .isNotEmpty
                                            ? widget.store.tenantName.trim()
                                            : 'Bienvenue · Full·Tek Market',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 30,
                                          fontWeight: FontWeight.w900,
                                          color: p.textPrimary,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      if (widget.store.storeNameAr
                                          .trim()
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          widget.store.storeNameAr.trim(),
                                          textAlign: TextAlign.center,
                                          textDirection: TextDirection.rtl,
                                          style: TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w800,
                                            color: p.primary,
                                          ),
                                        ),
                                      ],
                                      if (widget.store.storeAddress
                                              .trim()
                                              .isNotEmpty ||
                                          widget.store.storePhone
                                              .trim()
                                              .isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          [
                                            widget.store.storeAddress.trim(),
                                            widget.store.storePhone.trim(),
                                          ]
                                              .where((s) => s.isNotEmpty)
                                              .join(' · '),
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: p.textMuted,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 22),
                                // INVITATION AU SCAN (FR + AR)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 16),
                                  decoration: BoxDecoration(
                                    color: p.primary.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: p.primary.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: p.primary,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                        ),
                                        child: const Icon(
                                          Icons.qr_code_scanner_rounded,
                                          size: 40,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(width: 18),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Scannez un article pour afficher son prix',
                                              style: TextStyle(
                                                fontSize: 21,
                                                fontWeight: FontWeight.w900,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'امسح الرمز الشريطي للمنتج لمعرفة السعر والعروض',
                                              textDirection: TextDirection.rtl,
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w700,
                                                color: p.primary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  // BLOC QR CODE PROMOTIONS & OFFRES DU JOUR (FR + AR)
                                  Builder(builder: (_) {
                                    final promoQrUrl =
                                        'https://api.full-tek.com/m/${widget.store.tenantCode}';
                                    final activePromos = _mkt.promotions
                                        .where((pr) => pr.isActiveNow())
                                        .take(3)
                                        .toList();
                                    return Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 18, vertical: 14),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0EA5E9)
                                            .withValues(alpha: 0.10),
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: const Color(0xFF0EA5E9)
                                              .withValues(alpha: 0.40),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(6),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: QrCodeWidget(
                                              data: promoQrUrl,
                                              size: 96,
                                            ),
                                          ),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '🎁 Scannez le QR Code pour les Promotions & Offres',
                                                  style: TextStyle(
                                                    fontSize: 17.5,
                                                    fontWeight: FontWeight.w900,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                const Text(
                                                  'امسح رمز QR للاطلاع على العروض والتخفيضات اليومية',
                                                  textDirection:
                                                      TextDirection.rtl,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF0284C7),
                                                  ),
                                                ),
                                                if (activePromos
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 8),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 6,
                                                    children: activePromos
                                                        .map((pr) => Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          8,
                                                                      vertical:
                                                                          3),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: const Color(
                                                                        0xFFF59E0B)
                                                                    .withValues(
                                                                        alpha:
                                                                            0.18),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            999),
                                                              ),
                                                              child: Text(
                                                                '🔥 ${pr.name}',
                                                                style:
                                                                    const TextStyle(
                                                                  fontSize: 11.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  color: Color(
                                                                      0xFFB45309),
                                                                ),
                                                              ),
                                                            ))
                                                        .toList(),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          )
                      : Container(
                          constraints: const BoxConstraints(maxWidth: 820),
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            gradient: _mode3D
                                ? LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color.lerp(p.surface, Colors.white, 0.06)!,
                                      p.surface,
                                    ],
                                  )
                                : null,
                            color: _mode3D ? null : p.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: _mode3D
                                ? Border(
                                    top: BorderSide(
                                      color: Color.lerp(
                                          p.primary, Colors.white, 0.35)!,
                                      width: 2.2,
                                    ),
                                    left:
                                        BorderSide(color: p.primary, width: 2),
                                    right:
                                        BorderSide(color: p.primary, width: 2),
                                    bottom: BorderSide(
                                      color: Color.lerp(
                                          p.primary, Colors.black, 0.45)!,
                                      width: 7.5,
                                    ),
                                  )
                                : Border.all(color: p.primary, width: 2.5),
                            boxShadow: _mode3D
                                ? [
                                    BoxShadow(
                                      color: p.primary.withValues(alpha: 0.28),
                                      blurRadius: 32,
                                      offset: const Offset(0, 14),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: p.primary.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${art.sku}${art.primaryBarcode.isNotEmpty ? ' · ${art.primaryBarcode}' : ''}',
                                      style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w800,
                                          color: p.primary),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (art.aisleLocation.isNotEmpty)
                                    Chip(
                                      avatar: const Icon(
                                          Icons.location_on_rounded,
                                          size: 16),
                                      label: Text(art.aisleLocation,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800)),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (art.photoUrl.trim().isNotEmpty) ...[
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(16),
                                      child: Container(
                                        width: 128,
                                        height: 128,
                                        decoration: BoxDecoration(
                                          color: p.surfaceAlt,
                                          border: Border.all(color: p.border),
                                          borderRadius: BorderRadius.circular(16),
                                        ),
                                        child: Image.network(
                                          art.photoUrl.trim(),
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => Icon(
                                            Icons.shopping_bag_rounded,
                                            size: 52,
                                            color: p.primary.withValues(alpha: 0.4),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 18),
                                  ],
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: art.photoUrl.trim().isNotEmpty
                                          ? CrossAxisAlignment.start
                                          : CrossAxisAlignment.center,
                                      children: [
                                        Text(
                                          _packaging != null
                                              ? '${_packaging!.label} — ${art.nameFr}'
                                              : art.nameFr,
                                          textAlign: art.photoUrl.trim().isNotEmpty
                                              ? TextAlign.start
                                              : TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 28,
                                            fontWeight: FontWeight.w900,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        if (art.nameAr.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            _packaging != null &&
                                                    _packaging!.labelAr.isNotEmpty
                                                ? _packaging!.labelAr
                                                : art.nameAr,
                                            textAlign: art.photoUrl.trim().isNotEmpty
                                                ? TextAlign.start
                                                : TextAlign.center,
                                            textDirection: TextDirection.rtl,
                                            style: TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700,
                                              color: p.textMuted,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              // Giant Price Display
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 18, horizontal: 20),
                                decoration: BoxDecoration(
                                  gradient: _mode3D
                                      ? LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            const Color(0xFF10B981)
                                                .withValues(alpha: 0.22),
                                            const Color(0xFF059669)
                                                .withValues(alpha: 0.10),
                                          ],
                                        )
                                      : null,
                                  color: _mode3D
                                      ? null
                                      : const Color(0xFF10B981)
                                          .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(18),
                                  border: _mode3D
                                      ? Border(
                                          top: BorderSide(
                                            color: Colors.white
                                                .withValues(alpha: 0.35),
                                            width: 1.5,
                                          ),
                                          left: BorderSide(
                                            color: const Color(0xFF10B981)
                                                .withValues(alpha: 0.6),
                                            width: 1.5,
                                          ),
                                          right: BorderSide(
                                            color: const Color(0xFF10B981)
                                                .withValues(alpha: 0.6),
                                            width: 1.5,
                                          ),
                                          bottom: const BorderSide(
                                            color: Color(0xFF047857),
                                            width: 6,
                                          ),
                                        )
                                      : Border.all(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.45)),
                                  boxShadow: _mode3D
                                      ? [
                                          BoxShadow(
                                            color: const Color(0xFF10B981)
                                                .withValues(alpha: 0.24),
                                            blurRadius: 18,
                                            offset: const Offset(0, 8),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      _weighedPriceMru != null
                                          ? '${_weighedPriceMru!.toStringAsFixed(0)} MRU'
                                          : '${(_packaging?.sellingPriceMru ?? art.retailPriceMru).toStringAsFixed(0)} MRU',
                                      style: const TextStyle(
                                        fontSize: 56,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF059669),
                                        height: 1.0,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _weighedQtyKg != null
                                          ? 'Poids : ${_weighedQtyKg!.toStringAsFixed(3)} kg (${art.retailPriceMru.toStringAsFixed(0)} MRU/kg)'
                                          : 'Par ${_packaging?.label ?? art.baseUnit} · TVA ${art.vatPercent.toStringAsFixed(0)}% incluse',
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              // Wholesale / Pack / Carton Tiers
                              if (art.semiWholesalePriceMru > 0 ||
                                  art.wholesalePriceMru > 0 ||
                                  art.packagings.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    if (art.semiWholesalePriceMru > 0)
                                      Chip(
                                        label: Text(
                                          'Demi-Gros (≥${art.semiWholesaleMinQty.toStringAsFixed(0)}) : ${art.semiWholesalePriceMru.toStringAsFixed(0)} MRU/u',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    if (art.wholesalePriceMru > 0)
                                      Chip(
                                        label: Text(
                                          'Carton / Gros (≥${art.wholesaleMinQty.toStringAsFixed(0)}) : ${(art.wholesalePriceMru * art.wholesaleMinQty).toStringAsFixed(0)} MRU',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ...art.packagings.map((pk) => Chip(
                                          label: Text(
                                            '${pk.label} : ${pk.sellingPriceMru.toStringAsFixed(0)} MRU',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800),
                                          ),
                                        )),
                                  ],
                                ),
                              ],
                              // Active Promotions Banner
                              if (activePromos.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                        color: const Color(0xFFF59E0B)),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.campaign_rounded,
                                          color: Color(0xFFD97706)),
                                      const SizedBox(width: 8),
                                      Text(
                                        'PROMO ACTIVE : ${activePromos.map((pr) => '${pr.name} (${pr.shortRuleBadge})').join(' · ')}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF92400E),
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
            ),
          ),
        ],
      ),
    );
  }
}
