import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/market_models.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/qr_code_widget.dart';

/// Full·Tek Market — Borne Libre-Service (Self-Checkout / Scan & Go)
/// Compatible écran tactile Borne & Terminal Portable Android (POS-Q1/Q2 avec imprimante 58 mm).
class MarketKioskView extends StatefulWidget {
  final PosStore store;
  final VoidCallback onExitKiosk;

  const MarketKioskView({
    super.key,
    required this.store,
    required this.onExitKiosk,
  });

  @override
  State<MarketKioskView> createState() => _MarketKioskViewState();
}

class _MarketKioskViewState extends State<MarketKioskView> {
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();
  final List<MarketKioskTicketLine> _lines = [];
  int _selectedLineIndex = -1;
  double? _pendingMultiplier;
  bool _mode3D = true;
  bool _cartGridCardsMode = false;
  MarketKioskTicket? _issuedTicket;

  MarketStore get _mkt => widget.store.market;

  @override
  void dispose() {
    _scanCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  double get _totalMru =>
      _lines.fold<double>(0.0, (s, l) => s + l.lineTotalMru);

  int get _safeSelectedIndex =>
      (_selectedLineIndex >= 0 && _selectedLineIndex < _lines.length)
          ? _selectedLineIndex
          : (_lines.isNotEmpty ? 0 : -1);

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w700)),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF059669),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addScanned(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;

    // Support prefix multiplier e.g. "5*" before scan
    final multMatch = RegExp(r'^(\d+(?:[.,]\d+)?)\s*[*xX]$').firstMatch(code);
    if (multMatch != null) {
      final m = double.tryParse(multMatch.group(1)!.replaceAll(',', '.'));
      if (m != null && m > 0 && m < 10000) {
        setState(() => _pendingMultiplier = m);
        _scanCtrl.clear();
        _scanFocus.requestFocus();
        _toast(
            'Quantité ×${m % 1 == 0 ? m.toStringAsFixed(0) : m.toStringAsFixed(3)} prête — scannez l’article');
        return;
      }
    }

    final res = _mkt.decodeAndResolveScan(code);
    if (res == null) {
      _toast('Code-barres non reconnu : $code', isError: true);
      _scanCtrl.clear();
      _scanFocus.requestFocus();
      return;
    }

    final mult = (!res.fromScaleBarcode && _pendingMultiplier != null)
        ? _pendingMultiplier!
        : 1.0;
    final finalQty = res.qty * mult;
    setState(() => _pendingMultiplier = null);

    _addLine(
      res.article,
      qty: finalQty,
      packagingBarcode: res.packaging?.barcode,
      unitPriceMru: res.overrideUnitPriceMru ??
          res.article.unitPriceForQty(finalQty),
      overrideLabel: res.packaging?.label,
    );
    _scanCtrl.clear();
    _scanFocus.requestFocus();
  }

  void _addLine(
    MarketArticle art, {
    double qty = 1.0,
    String? packagingBarcode,
    double? unitPriceMru,
    String? overrideLabel,
  }) {
    final effQty = _pendingMultiplier != null ? qty * _pendingMultiplier! : qty;
    setState(() {
      _pendingMultiplier = null;
      final idx = _lines.indexWhere((l) =>
          l.articleId == art.id && l.packagingBarcode == packagingBarcode);
      if (idx != -1) {
        final old = _lines[idx];
        final newQty = old.qty + effQty;
        _lines[idx] = MarketKioskTicketLine(
          articleId: old.articleId,
          articleName: overrideLabel ??
              (old.packagingBarcode != null
                  ? old.articleName
                  : art.displayLabelForQty(newQty)),
          packagingBarcode: old.packagingBarcode,
          qty: newQty,
          unitPriceMru: unitPriceMru ??
              (old.packagingBarcode != null
                  ? old.unitPriceMru
                  : art.unitPriceForQty(newQty)),
        );
        _selectedLineIndex = idx;
      } else {
        _lines.insert(
          0,
          MarketKioskTicketLine(
            articleId: art.id,
            articleName: overrideLabel ?? art.displayLabelForQty(effQty),
            packagingBarcode: packagingBarcode,
            qty: effQty,
            unitPriceMru: unitPriceMru ?? art.unitPriceForQty(effQty),
          ),
        );
        _selectedLineIndex = 0;
      }
    });
  }

  Future<void> _selectArticleOrPackaging(MarketArticle art) async {
    if (art.packagings.isEmpty) {
      _addLine(art, qty: 1);
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    final chosen = await showDialog<MarketPackagingUnit?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Text('📦', style: TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Choisir Conditionnement — ${art.nameFr}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Option 1: Unité
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(ctx).pop(
                  const MarketPackagingUnit(
                    id: '__UNIT__',
                    label: 'Unité',
                    barcode: '',
                    conversionFactor: 1.0,
                    sellingPriceMru: 0,
                  ),
                ),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.primary, width: 1.8),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.primary,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '1',
                          style: TextStyle(
                            color: p.onPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Unité (1 ${art.baseUnit})',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: p.primary,
                          ),
                        ),
                      ),
                      Text(
                        '${art.retailPriceMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: p.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // Options Pack / Carton
              ...art.packagings.map((pk) {
                final factorStr = pk.conversionFactor % 1 == 0
                    ? pk.conversionFactor.toStringAsFixed(0)
                    : pk.conversionFactor.toStringAsFixed(2);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.of(ctx).pop(pk),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.border, width: 1.4),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.inventory_2_rounded,
                              color: p.primary, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${pk.label} (×$factorStr ${art.baseUnit})',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                    color: p.textPrimary,
                                  ),
                                ),
                                if (pk.barcode.trim().isNotEmpty)
                                  Text(
                                    'EAN: ${pk.barcode}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            '${pk.sellingPriceMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: p.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Annuler'),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen.id == '__UNIT__') {
      _addLine(art, qty: 1);
    } else {
      _addLine(
        art,
        qty: 1,
        packagingBarcode:
            chosen.barcode.trim().isNotEmpty ? chosen.barcode : chosen.id,
        unitPriceMru: chosen.sellingPriceMru,
        overrideLabel: chosen.label,
      );
    }
  }

  void _changeLineQty(int index, double delta) {
    if (index < 0 || index >= _lines.length) return;
    final old = _lines[index];
    final nextQty = old.qty + delta;
    if (nextQty <= 0.0001) {
      setState(() {
        _lines.removeAt(index);
        if (_selectedLineIndex >= _lines.length) {
          _selectedLineIndex = _lines.length - 1;
        }
      });
      return;
    }
    final art = _mkt.articles.where((a) => a.id == old.articleId).firstOrNull;
    setState(() {
      _lines[index] = MarketKioskTicketLine(
        articleId: old.articleId,
        articleName: art != null ? art.displayLabelForQty(nextQty) : old.articleName,
        packagingBarcode: old.packagingBarcode,
        qty: nextQty,
        unitPriceMru: (old.packagingBarcode == null && art != null)
            ? art.unitPriceForQty(nextQty)
            : old.unitPriceMru,
      );
      _selectedLineIndex = index;
    });
  }

  Future<void> _openQtyDialog({int? lineIndex}) async {
    final targetIdx = lineIndex ?? _safeSelectedIndex;
    final p = FullTekThemes.paletteOf(context);
    final isForLine = targetIdx >= 0 && targetIdx < _lines.length;
    final initial = isForLine
        ? (_lines[targetIdx].qty % 1 == 0
            ? _lines[targetIdx].qty.toStringAsFixed(0)
            : _lines[targetIdx].qty.toStringAsFixed(3))
        : (_pendingMultiplier != null
            ? _pendingMultiplier!.toStringAsFixed(0)
            : '1');
    final ctrl = TextEditingController(text: initial);
    final val = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isForLine
              ? 'Quantité · ${_lines[targetIdx].articleName}'
              : 'Quantité avant scan (Multiplicateur)',
          style: TextStyle(
              fontWeight: FontWeight.w900, fontSize: 15, color: p.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              onSubmitted: (s) {
                final v = double.tryParse(s.trim().replaceAll(',', '.'));
                Navigator.of(ctx).pop(v);
              },
              decoration: InputDecoration(
                labelText: 'Quantité (ex: 2, 5, 1.5)',
                filled: true,
                fillColor: p.surfaceAlt,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [1, 2, 3, 4, 5, 6, 10, 12].map((q) {
                return ActionChip(
                  label: Text('×$q',
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                  onPressed: () => Navigator.of(ctx).pop(q.toDouble()),
                );
              }).toList(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              final v =
                  double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
              Navigator.of(ctx).pop(v);
            },
            child: const Text('Appliquer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (val == null || val <= 0) return;

    if (isForLine) {
      final old = _lines[targetIdx];
      final art = _mkt.articles.where((a) => a.id == old.articleId).firstOrNull;
      setState(() {
        _lines[targetIdx] = MarketKioskTicketLine(
          articleId: old.articleId,
          articleName:
              art != null ? art.displayLabelForQty(val) : old.articleName,
          packagingBarcode: old.packagingBarcode,
          qty: val,
          unitPriceMru: (old.packagingBarcode == null && art != null)
              ? art.unitPriceForQty(val)
              : old.unitPriceMru,
        );
      });
    } else {
      setState(() => _pendingMultiplier = val);
      _toast(
          'Quantité ×${val % 1 == 0 ? val.toStringAsFixed(0) : val.toStringAsFixed(3)} prête — scannez l’article');
    }
    _scanFocus.requestFocus();
  }

  void _deleteSelectedLine() {
    final idx = _safeSelectedIndex;
    if (idx == -1) return;
    setState(() {
      _lines.removeAt(idx);
      if (_selectedLineIndex >= _lines.length) {
        _selectedLineIndex = _lines.length - 1;
      }
    });
  }

  void _issueKioskTicket() {
    if (_lines.isEmpty) return;
    final tk = _mkt.createKioskTicket(_lines);
    setState(() {
      _issuedTicket = tk;
      _lines.clear();
      _selectedLineIndex = -1;
      _pendingMultiplier = null;
    });
  }

  /// Format compact 58 mm (32 colonnes) pour imprimante thermique intégrée POS-Q1/Q2
  Future<void> _printKioskTicket58mm(MarketKioskTicket tk) async {
    final storeTitle = widget.store.tenantName.trim().isNotEmpty
        ? widget.store.tenantName.trim().toUpperCase()
        : 'FULL-TEK MARKET';
    final buf = StringBuffer()
      ..writeln('================================')
      ..writeln(storeTitle)
      ..writeln('  TICKET BORNE (SCAN & GO 58mm) ')
      ..writeln('--------------------------------')
      ..writeln('CODE BORNE : ${tk.id}')
      ..writeln('--------------------------------');
    for (final l in tk.lines) {
      final q = l.qty % 1 == 0 ? l.qty.toStringAsFixed(0) : l.qty.toStringAsFixed(2);
      final name = l.articleName.length > 18
          ? l.articleName.substring(0, 18)
          : l.articleName;
      buf.writeln('${q}x $name');
      buf.writeln('      ${l.lineTotalMru.toStringAsFixed(0)} MRU');
    }
    buf
      ..writeln('--------------------------------')
      ..writeln('TOTAL : ${tk.totalMru.toStringAsFixed(0)} MRU')
      ..writeln('================================')
      ..writeln('Presentez ${tk.id} en Caisse')
      ..writeln('pour encaissement immediat.');

    await widget.store.sendDirectPrintJob(
      stationKey: 'CAISSE',
      text: buf.toString(),
    );
    _toast('🖨️ Ticket Borne ${tk.id} envoyé à l’imprimante 58 mm');
  }

  Widget _buildStoreLogoBox(PosPalette p, {double height = 46}) {
    final logoUrl = widget.store.receiptLogoDataUrl.trim();
    Widget? imgWidget;
    if (logoUrl.startsWith('data:image/')) {
      final comma = logoUrl.indexOf(',');
      if (comma != -1) {
        try {
          final bytes = base64Decode(logoUrl.substring(comma + 1));
          imgWidget = Image.memory(
            bytes,
            height: height,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );
        } catch (_) {}
      }
    } else if (logoUrl.startsWith('http://') ||
        logoUrl.startsWith('https://')) {
      imgWidget = Image.network(
        logoUrl,
        height: height,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    return Container(
      height: height + 12,
      constraints: const BoxConstraints(minWidth: 58, maxWidth: 150),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: imgWidget != null
            ? Colors.white
            : p.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: imgWidget != null
              ? p.border
              : p.primary.withValues(alpha: 0.45),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: imgWidget ??
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.storefront_rounded, color: p.primary, size: 24),
                const SizedBox(width: 6),
                Text(
                  widget.store.tenantName.trim().isNotEmpty
                      ? widget.store.tenantName.trim()
                      : 'MARKET',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                    color: p.primary,
                  ),
                ),
              ],
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final isAr = widget.store.lang == 'ar';
    final isCompact = MediaQuery.sizeOf(context).width < 760;

    if (_issuedTicket != null) {
      final tk = _issuedTicket!;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 520),
            padding: const EdgeInsets.all(24),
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
              borderRadius: BorderRadius.circular(22),
              border: _mode3D
                  ? Border(
                      top: BorderSide(
                          color: Color.lerp(p.primary, Colors.white, 0.35)!,
                          width: 2),
                      left: BorderSide(color: p.primary, width: 2),
                      right: BorderSide(color: p.primary, width: 2),
                      bottom: BorderSide(
                        color: Color.lerp(p.primary, Colors.black, 0.45)!,
                        width: 7,
                      ),
                    )
                  : Border.all(color: p.primary, width: 2),
              boxShadow: _mode3D
                  ? [
                      BoxShadow(
                        color: p.primary.withValues(alpha: 0.26),
                        blurRadius: 26,
                        offset: const Offset(0, 12),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildStoreLogoBox(p, height: 42),
                const SizedBox(height: 12),
                const Icon(Icons.check_circle_rounded,
                    color: Color(0xFF10B981), size: 52),
                const SizedBox(height: 8),
                Text(
                  isAr ? 'تذكرة الخدمة الذاتية جاهزة!' : 'Ticket Borne Prêt !',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tk.id,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                    color: p.primary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: QrCodeWidget(data: tk.id, size: 145),
                ),
                const SizedBox(height: 12),
                Text(
                  '${tk.lines.length} article(s) · Total : ${tk.totalMru.toStringAsFixed(0)} MRU',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isAr
                      ? 'قدم هذا الرمز في الصندوق للدفع الفوري بدون انتظار.'
                      : 'Présentez ce code en Caisse Market pour régler immédiatement sans attente.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.textMuted),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () => _printKioskTicket58mm(tk),
                    icon: const Icon(Icons.print_rounded, size: 18),
                    label: const Text('Imprimer Ticket Borne (58 mm)'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: widget.onExitKiosk,
                        icon: const Icon(Icons.point_of_sale_rounded),
                        label: const Text('Aller à la Caisse'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          setState(() => _issuedTicket = null);
                          _scanFocus.requestFocus();
                        },
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        label: const Text('Client Suivant'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final quickItems =
        _mkt.articles.where((a) => a.status == 'ACTIVE').take(12).toList();
    final selIdx = _safeSelectedIndex;

    final leftPanel = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: _mode3D
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(p.surface, Colors.white, 0.04)!,
                  p.surface,
                ],
              )
            : null,
        color: _mode3D ? null : p.surface,
        borderRadius: BorderRadius.circular(18),
        border: _mode3D
            ? Border(
                top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.16), width: 1.2),
                left: BorderSide(color: p.border),
                right: BorderSide(color: p.border),
                bottom: BorderSide(
                    color: Color.lerp(p.border, Colors.black, 0.35)!,
                    width: 5),
              )
            : Border.all(color: p.border),
        boxShadow: _mode3D
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 7),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // En-tête présentable avec Logo Magasin
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                _buildStoreLogoBox(p, height: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr
                            ? 'الخدمة الذاتية — امسح منتجاتك'
                            : 'Borne Libre-Service (Scan & Go)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        '${widget.store.tenantName.isNotEmpty ? '${widget.store.tenantName} · ' : ''}Scannez vos articles puis réglez en 2 secondes en caisse',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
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
                      color: _mode3D ? null : p.surface,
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
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: widget.onExitKiosk,
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('Caisse'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Scanner Input
          TextField(
            controller: _scanCtrl,
            focusNode: _scanFocus,
            autofocus: true,
            onSubmitted: _addScanned,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.qr_code_scanner_rounded,
                  color: p.primary, size: 24),
              hintText:
                  'Code-barres (EAN-13 / Balance / Pack) ou 3* + Scan...',
              filled: true,
              fillColor: p.surfaceAlt,
              suffixIcon: FilledButton(
                onPressed: () => _addScanned(_scanCtrl.text),
                child: const Text('Ajouter'),
              ),
            ),
          ),
          if (_pendingMultiplier != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.close_rounded,
                      size: 15, color: Color(0xFF059669)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Quantité ×${_pendingMultiplier! % 1 == 0 ? _pendingMultiplier!.toStringAsFixed(0) : _pendingMultiplier!.toStringAsFixed(3)} active — scannez ou touchez un article',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF059669)),
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(() => _pendingMultiplier = null),
                    child: const Text('Annuler',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFDC2626))),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Barre de boutons de fonctionnement Borne (alignée pleine largeur)
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _openQtyDialog(),
                  icon: const Icon(Icons.numbers_rounded, size: 17),
                  label: const Text('Quantité',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed:
                      selIdx == -1 ? null : () => _changeLineQty(selIdx, 1),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                  label: const Text('+1 Qté',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed:
                      selIdx == -1 ? null : () => _changeLineQty(selIdx, -1),
                  icon:
                      const Icon(Icons.remove_circle_outline_rounded, size: 17),
                  label: const Text('-1 Qté',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: selIdx == -1 ? null : _deleteSelectedLine,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Suppr.',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _lines.isEmpty
                      ? null
                      : () => setState(() {
                            _lines.clear();
                            _selectedLineIndex = -1;
                          }),
                  icon: const Icon(Icons.delete_sweep_rounded, size: 17),
                  label: const Text('Vider',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Articles Rapides / Sans Code-Barres',
            style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 13,
                color: p.textPrimary),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 74,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: quickItems.length,
              itemBuilder: (_, idx) {
                final a = quickItems[idx];
                return Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _selectArticleOrPackaging(a),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: _mode3D
                            ? LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color.lerp(p.surfaceAlt, Colors.white, 0.08)!,
                                  p.surfaceAlt,
                                ],
                              )
                            : null,
                        color: _mode3D ? null : p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: _mode3D
                            ? Border(
                                top: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  width: 1.1,
                                ),
                                left: BorderSide(color: p.border),
                                right: BorderSide(color: p.border),
                                bottom: BorderSide(
                                  color:
                                      Color.lerp(p.border, Colors.black, 0.36)!,
                                  width: 4.2,
                                ),
                              )
                            : Border.all(color: p.border),
                        boxShadow: _mode3D
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.14),
                                  blurRadius: 8,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            a.nameFr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '${a.retailPriceMru.toStringAsFixed(0)} MRU / ${a.baseUnit}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                              color: p.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );

    final rightPanel = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: _mode3D
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(p.surface, Colors.white, 0.04)!,
                  p.surface,
                ],
              )
            : null,
        color: _mode3D ? null : p.surface,
        borderRadius: BorderRadius.circular(18),
        border: _mode3D
            ? Border(
                top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.16), width: 1.2),
                left: BorderSide(color: p.border),
                right: BorderSide(color: p.border),
                bottom: BorderSide(
                    color: Color.lerp(p.border, Colors.black, 0.35)!,
                    width: 5),
              )
            : Border.all(color: p.border),
        boxShadow: _mode3D
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 7),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_cart_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              Text(
                'Mon Panier (${_lines.length})',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: p.surfaceAlt,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: () => setState(() => _cartGridCardsMode = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: !_cartGridCardsMode
                              ? p.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.view_list_rounded,
                              size: 13,
                              color: !_cartGridCardsMode
                                  ? p.onPrimary
                                  : p.textMuted,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              isAr ? 'قائمة' : 'Liste',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: !_cartGridCardsMode
                                    ? p.onPrimary
                                    : p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: () => setState(() => _cartGridCardsMode = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: _cartGridCardsMode
                              ? p.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.grid_view_rounded,
                              size: 13,
                              color: _cartGridCardsMode
                                  ? p.onPrimary
                                  : p.textMuted,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              isAr ? 'مربعات' : 'Carrés',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: _cartGridCardsMode
                                    ? p.onPrimary
                                    : p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (_lines.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _lines.clear();
                    _selectedLineIndex = -1;
                  }),
                  icon: Icon(Icons.delete_sweep_rounded,
                      size: 16, color: p.danger),
                  label: Text('Tout vider', style: TextStyle(color: p.danger)),
                ),
            ],
          ),
          const Divider(height: 12),
          Expanded(
            child: _lines.isEmpty
                ? Center(
                    child: Text(
                      'Scannez votre premier article\npour commencer.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted, fontSize: 14),
                    ),
                  )
                : _cartGridCardsMode
                    ? GridView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 1.05,
                        ),
                        itemCount: _lines.length,
                        itemBuilder: (_, i) {
                          final l = _lines[i];
                          final selected = i == selIdx;
                          final qtyStr = l.qty % 1 == 0
                              ? l.qty.toStringAsFixed(0)
                              : l.qty.toStringAsFixed(2);
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setState(() => _selectedLineIndex = i),
                            child: Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                gradient: _mode3D
                                    ? LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: selected
                                            ? [
                                                p.primary
                                                    .withValues(alpha: 0.22),
                                                p.primary
                                                    .withValues(alpha: 0.08),
                                              ]
                                            : [
                                                Color.lerp(p.surfaceAlt,
                                                    Colors.white, 0.08)!,
                                                p.surfaceAlt,
                                              ],
                                      )
                                    : null,
                                color: _mode3D
                                    ? null
                                    : (selected
                                        ? p.primary.withValues(alpha: 0.12)
                                        : p.surfaceAlt),
                                borderRadius: BorderRadius.circular(14),
                                border: _mode3D
                                    ? Border(
                                        top: BorderSide(
                                          color: Colors.white.withValues(
                                              alpha: selected ? 0.38 : 0.22),
                                          width: 1.2,
                                        ),
                                        left: BorderSide(
                                          color:
                                              selected ? p.primary : p.border,
                                          width: selected ? 1.8 : 1.0,
                                        ),
                                        right: BorderSide(
                                          color:
                                              selected ? p.primary : p.border,
                                          width: selected ? 1.8 : 1.0,
                                        ),
                                        bottom: BorderSide(
                                          color: selected
                                              ? Color.lerp(p.primary,
                                                  Colors.black, 0.44)!
                                              : Color.lerp(p.border,
                                                  Colors.black, 0.36)!,
                                          width: 4.5,
                                        ),
                                      )
                                    : Border.all(
                                        color: selected ? p.primary : p.border,
                                        width: selected ? 1.8 : 1.0,
                                      ),
                                boxShadow: _mode3D
                                    ? [
                                        BoxShadow(
                                          color: selected
                                              ? p.primary
                                                  .withValues(alpha: 0.24)
                                              : Colors.black
                                                  .withValues(alpha: 0.14),
                                          blurRadius: selected ? 12 : 7,
                                          offset: const Offset(0, 4),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: p.primary,
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          '×$qtyStr',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: p.onPrimary,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      InkWell(
                                        onTap: () => setState(() {
                                          _lines.removeAt(i);
                                          if (_selectedLineIndex >=
                                              _lines.length) {
                                            _selectedLineIndex =
                                                _lines.length - 1;
                                          }
                                        }),
                                        child: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 17,
                                            color: p.danger),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Expanded(
                                    child: Text(
                                      l.articleName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12.5,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${l.unitPriceMru.toStringAsFixed(0)} MRU/u',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: p.textMuted,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${l.lineTotalMru.toStringAsFixed(0)} MRU',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13.5,
                                            color: p.primary,
                                          ),
                                        ),
                                      ),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(9),
                                        onTap: () => _changeLineQty(i, -1),
                                        child: Container(
                                          width: 32,
                                          height: 32,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF59E0B)
                                                .withValues(alpha: 0.20),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: const Color(0xFFF59E0B)
                                                  .withValues(alpha: 0.65),
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.remove_rounded,
                                            size: 21,
                                            color: Color(0xFFF59E0B),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(9),
                                        onTap: () => _changeLineQty(i, 1),
                                        child: Container(
                                          width: 32,
                                          height: 32,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF10B981)
                                                .withValues(alpha: 0.22),
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            border: Border.all(
                                              color: const Color(0xFF10B981)
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.add_rounded,
                                            size: 21,
                                            color: Color(0xFF10B981),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    : ListView.separated(
                        itemCount: _lines.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final l = _lines[i];
                          final selected = i == selIdx;
                          final qtyStr = l.qty % 1 == 0
                              ? l.qty.toStringAsFixed(0)
                              : l.qty.toStringAsFixed(2);
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() => _selectedLineIndex = i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                gradient: _mode3D
                                    ? LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: selected
                                            ? [
                                                p.primary
                                                    .withValues(alpha: 0.18),
                                                p.primary
                                                    .withValues(alpha: 0.08),
                                              ]
                                            : [
                                                Color.lerp(p.surfaceAlt,
                                                    Colors.white, 0.07)!,
                                                p.surfaceAlt,
                                              ],
                                      )
                                    : null,
                                color: _mode3D
                                    ? null
                                    : (selected
                                        ? p.primary.withValues(alpha: 0.1)
                                        : p.surfaceAlt),
                                borderRadius: BorderRadius.circular(12),
                                border: _mode3D
                                    ? Border(
                                        top: BorderSide(
                                          color: Colors.white
                                              .withValues(alpha: 0.22),
                                          width: 1.1,
                                        ),
                                        left: BorderSide(
                                          color:
                                              selected ? p.primary : p.border,
                                          width: selected ? 1.5 : 1,
                                        ),
                                        right: BorderSide(
                                          color:
                                              selected ? p.primary : p.border,
                                          width: selected ? 1.5 : 1,
                                        ),
                                        bottom: BorderSide(
                                          color: selected
                                              ? Color.lerp(p.primary,
                                                  Colors.black, 0.42)!
                                              : Color.lerp(p.border,
                                                  Colors.black, 0.34)!,
                                          width: 3.8,
                                        ),
                                      )
                                    : Border.all(
                                        color: selected ? p.primary : p.border,
                                        width: selected ? 1.5 : 1,
                                      ),
                                boxShadow: _mode3D
                                    ? [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.10),
                                          blurRadius: 6,
                                          offset: const Offset(0, 3),
                                        ),
                                      ]
                                    : null,
                              ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l.articleName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: p.textPrimary),
                                    ),
                                    Text(
                                      '${l.unitPriceMru.toStringAsFixed(0)} MRU/u · Total ${l.lineTotalMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              // Contrôles - / Qté / + / Suppr
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 30, minHeight: 30),
                                onPressed: () => _changeLineQty(i, -1),
                                icon: const Icon(
                                    Icons.remove_circle_outline_rounded,
                                    size: 20,
                                    color: Color(0xFFF59E0B)),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _openQtyDialog(lineIndex: i),
                                child: Container(
                                  constraints:
                                      const BoxConstraints(minWidth: 34),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 3),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: p.surface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Text(
                                    qtyStr,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13,
                                        color: p.textPrimary),
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 30, minHeight: 30),
                                onPressed: () => _changeLineQty(i, 1),
                                icon: const Icon(
                                    Icons.add_circle_outline_rounded,
                                    size: 20,
                                    color: Color(0xFF10B981)),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 30, minHeight: 30),
                                onPressed: () => setState(() {
                                  _lines.removeAt(i);
                                  if (_selectedLineIndex >= _lines.length) {
                                    _selectedLineIndex = _lines.length - 1;
                                  }
                                }),
                                icon: Icon(Icons.delete_outline_rounded,
                                    size: 19, color: p.danger),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const Divider(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('TOTAL À RÉGLER',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: p.textPrimary)),
              Text(
                '${_totalMru.toStringAsFixed(0)} MRU',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 26,
                  color: p.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: _mode3D
                ? InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _lines.isEmpty ? null : _issueKioskTicket,
                    child: Opacity(
                      opacity: _lines.isEmpty ? 0.45 : 1.0,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF34D399), Color(0xFF10B981)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          border: Border(
                            top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.42),
                              width: 1.3,
                            ),
                            bottom: const BorderSide(
                              color: Color(0xFF047857),
                              width: 4.8,
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.34),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.confirmation_number_rounded,
                                size: 22, color: Colors.white),
                            SizedBox(width: 8),
                            Text(
                              'Valider & Obtenir Ticket Borne (BRN)',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _lines.isEmpty ? null : _issueKioskTicket,
                    icon: const Icon(Icons.confirmation_number_rounded,
                        size: 22),
                    label: const Text(
                      'Valider & Obtenir Ticket Borne (BRN)',
                      style:
                          TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                    ),
                  ),
          ),
        ],
      ),
    );

    if (isCompact) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Expanded(flex: 5, child: leftPanel),
            const SizedBox(height: 10),
            Expanded(flex: 5, child: rightPanel),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 6, child: leftPanel),
          const SizedBox(width: 14),
          Expanded(flex: 4, child: rightPanel),
        ],
      ),
    );
  }
}
