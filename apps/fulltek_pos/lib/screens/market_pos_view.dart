import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/market_models.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/customer_display_bridge.dart';
import '../services/depot_pos_link_service.dart';
import '../services/local_storage.dart';
import '../services/paybridge_service.dart';
import '../services/receipt_formatter.dart';
import '../services/web_printer.dart';
import '../state/market_store.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/paybridge_panel.dart';
import '../widgets/touch_keyboard.dart';

class _MarketCartLine {
  final String lineId;
  final MarketArticle article;
  final MarketPackagingUnit? packaging;
  double qty; // units, packs, or kg
  final double? overrideUnitPriceMru;
  double lineDiscountPercent;
  double lineDiscountFixedMru;

  _MarketCartLine({
    required this.lineId,
    required this.article,
    this.packaging,
    required this.qty,
    this.overrideUnitPriceMru,
    this.lineDiscountPercent = 0.0,
    this.lineDiscountFixedMru = 0.0,
  });

  double get conversionFactor => packaging?.conversionFactor ?? 1.0;

  double get baseUnitsToDeduct => qty * conversionFactor;

  double get effectiveUnitPriceMru {
    if (overrideUnitPriceMru != null) return overrideUnitPriceMru!;
    if (packaging != null) return packaging!.sellingPriceMru;
    return article.unitPriceForQty(qty);
  }

  String get tierTag {
    if (packaging != null) return packaging!.label;
    if (article.wholesalePriceMru > 0 &&
        article.wholesaleMinQty > 0 &&
        qty >= article.wholesaleMinQty) {
      return 'CARTON / GROS';
    }
    if (article.semiWholesalePriceMru > 0 &&
        article.semiWholesaleMinQty > 0 &&
        qty >= article.semiWholesaleMinQty) {
      return 'PACK / 1/2 GROS';
    }
    final pk = article.matchingPackagingForQty(qty);
    if (pk != null) return pk.label;
    return '';
  }

  /// Customer-facing qty & unit price breakdown (e.g. "1x Carton ... 252 MRU" while deducting 12 base units from stock).
  ({String qtyLabel, String designation, double displayedUnitPriceMru})
      displayBreakdown({bool forTicket = false}) {
    if (packaging != null) {
      final base = forTicket && article.shortTicketLabel.isNotEmpty
          ? article.shortTicketLabel
          : article.nameFr;
      return (
        qtyLabel: '${qty.toStringAsFixed(0)}x',
        designation: '${packaging!.label} $base',
        displayedUnitPriceMru: effectiveUnitPriceMru,
      );
    }
    final b = article.displayBreakdownForQty(qty, forTicket: forTicket);
    return (
      qtyLabel: b.qtyLabel,
      designation: b.designation,
      displayedUnitPriceMru: b.displayedUnitPriceMru,
    );
  }

  /// Automatic designation shown in Caisse (switches to Pack / Carton when qty reaches threshold).
  String get displayLabel => displayBreakdown(forTicket: false).designation;

  /// Automatic designation printed on 80mm Thermal Receipt.
  String get ticketLabel => displayBreakdown(forTicket: true).designation;

  /// True si la ligne est vendue en Gros, 1/2 Gros ou Multi-Conditionnement (Carton / Pack)
  /// → Remise automatiquement interdite (identique à un article non remisable).
  bool get isWholesaleOrPackTier => packaging != null || tierTag.isNotEmpty;

  bool get isDiscountAllowed => article.allowDiscount && !isWholesaleOrPackTier;

  double get lineGrossTtc => effectiveUnitPriceMru * qty;

  double get lineDiscountMru {
    if (!isDiscountAllowed) return 0.0;
    if (lineDiscountFixedMru > 0.001) {
      return lineDiscountFixedMru.clamp(0.0, lineGrossTtc);
    }
    if (lineDiscountPercent > 0.001) {
      return (lineGrossTtc * (lineDiscountPercent.clamp(0.0, 100.0) / 100.0));
    }
    return 0.0;
  }

  double get lineTotalTtc => (lineGrossTtc - lineDiscountMru).clamp(0.0, 1e12);

  double get lineTotalHt => article.vatPercent > 0
      ? lineTotalTtc / (1 + article.vatPercent / 100.0)
      : lineTotalTtc;

  double get lineVatMru => lineTotalTtc - lineTotalHt;
}

/// Full·Tek Market — Real Supermarket POS Register (Scanner EAN-13, Balances 20-29,
/// Multi-Packs, Wholesale Tiers, Park/Recall Tickets, Rendu Monnaie & 80mm Receipt).
class MarketPosView extends StatefulWidget {
  final PosStore store;
  const MarketPosView({super.key, required this.store});

  @override
  State<MarketPosView> createState() => _MarketPosViewState();
}

class _MarketPosViewState extends State<MarketPosView> {
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();
  Timer? _scanRefocusTimer;
  final _manualSearchCtrl = TextEditingController();
  final _cashReceivedCtrl = TextEditingController();
  final _cashReceivedFocus = FocusNode();

  final List<_MarketCartLine> _cart = [];
  List<MarketArticle> _crossSellSuggestions = [];
  String _selectedRayonId = 'WEIGHED'; // Priority: WEIGHED | ALL | <rayonId>
  String? _selectedLineId;
  String _keypadBuffer = '';
  double? _pendingScanMultiplier;
  String? _resumedParkedTicketId;
  double _discountPercent = 0.0;
  double _discountFixedMru = 0.0;
  double _tenderedCashMru = 0.0;
  String? _lastReceiptText;
  String? _lastReceiptNumber;
  bool _cfdShowingQr = false;
  String _lastCfdSig = '';
  DateTime? _cfdPaidUntil;
  Timer? _kioskSyncTimer;
  bool _is3dMarketMode = false;
  bool _cartGridCardsMode = false;
  bool _showLeftCatalogBrowser = false;

  MarketStore get _mkt => widget.store.market;

  String _normalizeWalletQrCode(String label) {
    final up = label.trim().toUpperCase();
    if (up.contains('BIM')) return 'BIMBANK';
    if (up.contains('CLICK')) return 'CLICK';
    if (up.contains('BANKILY')) return 'BANKILY';
    if (up.contains('SEDAD')) return 'SEDAD';
    if (up.contains('MASRIVI')) return 'MASRIVI';
    return up;
  }

  void _syncMarketCfdCart({bool force = false}) {
    if (_cfdShowingQr && !force) return;
    if (_cart.isEmpty &&
        !force &&
        _cfdPaidUntil != null &&
        DateTime.now().isBefore(_cfdPaidUntil!)) {
      return;
    }
    final sig = _cart.isEmpty
        ? 'empty'
        : '${_netTotal.toStringAsFixed(2)}:${_cart.map((l) => '${l.lineId}=${l.qty.toStringAsFixed(3)}@${l.lineTotalTtc.toStringAsFixed(0)}').join(',')}';
    if (!force && sig == _lastCfdSig) return;
    _lastCfdSig = sig;
    if (_cart.isEmpty) {
      publishCustomerDisplayState({
        'mode': 'idle',
        'restaurantName': widget.store.tenantName,
      });
      return;
    }
    publishCustomerDisplayState({
      'mode': 'cart',
      'restaurantName': widget.store.tenantName,
      'totalMru': _netTotal,
      'items': _cart.map((l) {
        final b = l.displayBreakdown(forTicket: false);
        return {
          'qty': l.qty,
          'name': b.designation,
          'total': l.lineTotalTtc,
        };
      }).toList(),
    });
  }

  @override
  void initState() {
    super.initState();
    _is3dMarketMode = localStorageRead('fulltek_market_3d_mode_v1') == 'true';
    _mkt.bindTenant(widget.store.tenantCode);
    _mkt.addListener(_onStoreChanged);
    HardwareKeyboard.instance.addHandler(_onGlobalKey);
    TouchKeyboardController.instance.setAutoOpen(!_mkt.isKeyboardMode && kIsWeb);
    TouchKeyboardController.instance.hide();
    _mkt.syncKioskTicketsFromStorage(notify: false);
    _kioskSyncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) _mkt.syncKioskTicketsFromStorage();
    });
  }

  @override
  void dispose() {
    _kioskSyncTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onGlobalKey);
    _mkt.removeListener(_onStoreChanged);
    _scanRefocusTimer?.cancel();
    _scanCtrl.dispose();
    _scanFocus.dispose();
    _manualSearchCtrl.dispose();
    _cashReceivedCtrl.dispose();
    _cashReceivedFocus.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    final wantTouchKb = !_mkt.isKeyboardMode && kIsWeb;
    if (TouchKeyboardController.instance.autoOpenEnabled != wantTouchKb) {
      TouchKeyboardController.instance.setAutoOpen(wantTouchKb);
    }
    if (mounted) setState(() {});
  }

  /// Gestionnaire clavier GLOBAL (HardwareKeyboard) :
  /// Fonctionne 100% même sans focus sur un champ, intercepte F1–F12 avant Chrome
  /// (empêche F5 de recharger / F3 Find / F12 DevTools) et gère Alt+1..5 sur AZERTY + Pavé Numérique.
  bool _onGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final lk = event.logicalKey;
    final pk = event.physicalKey;
    final alt = HardwareKeyboard.instance.isAltPressed;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (ctrl && (pk == PhysicalKeyboardKey.keyP || lk == LogicalKeyboardKey.keyP)) {
      _reprintLastTicket();
      return true;
    }
    if (ctrl && (pk == PhysicalKeyboardKey.keyT || lk == LogicalKeyboardKey.keyT)) {
      _openMarketCashDrawer();
      return true;
    }
    if (ctrl && (pk == PhysicalKeyboardKey.keyL || lk == LogicalKeyboardKey.keyL)) {
      _openMarketStockLossDialog();
      return true;
    }

    if (shift && !alt && !ctrl) {
      if (lk == LogicalKeyboardKey.f1 || pk == PhysicalKeyboardKey.f1) {
        if (_cart.isNotEmpty) _initiateMarketWalletCheckout('Bankily');
        return true;
      }
      if (lk == LogicalKeyboardKey.f2 || pk == PhysicalKeyboardKey.f2) {
        if (_cart.isNotEmpty) _initiateMarketWalletCheckout('Sedad');
        return true;
      }
      if (lk == LogicalKeyboardKey.f3 || pk == PhysicalKeyboardKey.f3) {
        if (_cart.isNotEmpty) _initiateMarketWalletCheckout('Masrivi');
        return true;
      }
      if (lk == LogicalKeyboardKey.f4 || pk == PhysicalKeyboardKey.f4) {
        if (_cart.isNotEmpty) _initiateMarketWalletCheckout('BIM-Bank');
        return true;
      }
      if (lk == LogicalKeyboardKey.f5 || pk == PhysicalKeyboardKey.f5) {
        if (_cart.isNotEmpty) _initiateMarketWalletCheckout('Carte / Click');
        return true;
      }
    }

    if (alt) {
      final ch = (event.character ?? '').toLowerCase();
      if (pk == PhysicalKeyboardKey.digit1 ||
          pk == PhysicalKeyboardKey.numpad1 ||
          lk == LogicalKeyboardKey.digit1 ||
          lk == LogicalKeyboardKey.numpad1 ||
          lk == LogicalKeyboardKey.ampersand ||
          pk == PhysicalKeyboardKey.keyB ||
          lk == LogicalKeyboardKey.keyB ||
          ch == '1' ||
          ch == '&' ||
          ch == 'b') {
        if (_cart.isNotEmpty) {
          _initiateMarketWalletCheckout('Bankily');
        } else {
          _toast('Scannez au moins un article avant d’encaisser en Bankily.');
        }
        return true;
      }
      if (pk == PhysicalKeyboardKey.digit2 ||
          pk == PhysicalKeyboardKey.numpad2 ||
          lk == LogicalKeyboardKey.digit2 ||
          lk == LogicalKeyboardKey.numpad2 ||
          pk == PhysicalKeyboardKey.keyS ||
          lk == LogicalKeyboardKey.keyS ||
          ch == '2' ||
          ch == 'é' ||
          ch == 's') {
        if (_cart.isNotEmpty) {
          _initiateMarketWalletCheckout('Sedad');
        } else {
          _toast('Scannez au moins un article avant d’encaisser en Sedad.');
        }
        return true;
      }
      if (pk == PhysicalKeyboardKey.digit3 ||
          pk == PhysicalKeyboardKey.numpad3 ||
          lk == LogicalKeyboardKey.digit3 ||
          lk == LogicalKeyboardKey.numpad3 ||
          lk == LogicalKeyboardKey.quote ||
          pk == PhysicalKeyboardKey.keyM ||
          lk == LogicalKeyboardKey.keyM ||
          ch == '3' ||
          ch == '"' ||
          ch == 'm') {
        if (_cart.isNotEmpty) {
          _initiateMarketWalletCheckout('Masrivi');
        } else {
          _toast('Scannez au moins un article avant d’encaisser en Masrivi.');
        }
        return true;
      }
      if (pk == PhysicalKeyboardKey.digit4 ||
          pk == PhysicalKeyboardKey.numpad4 ||
          lk == LogicalKeyboardKey.digit4 ||
          lk == LogicalKeyboardKey.numpad4 ||
          lk == LogicalKeyboardKey.quoteSingle ||
          pk == PhysicalKeyboardKey.keyK ||
          lk == LogicalKeyboardKey.keyK ||
          ch == '4' ||
          ch == "'" ||
          ch == 'k') {
        if (_cart.isNotEmpty) {
          _initiateMarketWalletCheckout('BIM-Bank');
        } else {
          _toast('Scannez au moins un article avant d’encaisser en BIM-Bank.');
        }
        return true;
      }
      if (pk == PhysicalKeyboardKey.digit5 ||
          pk == PhysicalKeyboardKey.numpad5 ||
          lk == LogicalKeyboardKey.digit5 ||
          lk == LogicalKeyboardKey.numpad5 ||
          lk == LogicalKeyboardKey.parenthesisLeft ||
          pk == PhysicalKeyboardKey.keyC ||
          lk == LogicalKeyboardKey.keyC ||
          ch == '5' ||
          ch == '(' ||
          ch == 'c') {
        if (_cart.isNotEmpty) {
          _initiateMarketWalletCheckout('Carte / Click');
        } else {
          _toast('Scannez au moins un article avant d’encaisser par Carte.');
        }
        return true;
      }
      return false;
    }

    if (lk == LogicalKeyboardKey.f1 || pk == PhysicalKeyboardKey.f1) {
      _openShortcutsHelpDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f2 || pk == PhysicalKeyboardKey.f2) {
      _openArticleSearchDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f3 || pk == PhysicalKeyboardKey.f3) {
      _openQuickPriceCheckerDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f4 || pk == PhysicalKeyboardKey.f4) {
      if (_cart.isEmpty) {
        _toast('Ticket vide — scannez un article pour encaisser [F4].');
        return true;
      }
      if (_mkt.isKeyboardMode && !_cashReceivedFocus.hasFocus) {
        _cashReceivedCtrl.text = _tenderedCashMru > 0
            ? _tenderedCashMru.toStringAsFixed(0)
            : '';
        _cashReceivedFocus.requestFocus();
      } else {
        _completeMarketCheckout('Espèces');
      }
      return true;
    }
    if (lk == LogicalKeyboardKey.f5 || pk == PhysicalKeyboardKey.f5) {
      _openQuantityDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f6 || pk == PhysicalKeyboardKey.f6) {
      if (_cart.isNotEmpty) {
        _parkCurrentTicket();
      } else {
        _openParkedTicketsDialog();
      }
      return true;
    }
    if (lk == LogicalKeyboardKey.f7 || pk == PhysicalKeyboardKey.f7) {
      _openParkedTicketsDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f8 || pk == PhysicalKeyboardKey.f8) {
      if (_cart.isNotEmpty) _openDiscountDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f9 || pk == PhysicalKeyboardKey.f9) {
      _openCancellationsDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f10 || pk == PhysicalKeyboardKey.f10) {
      if (_cart.isNotEmpty) {
        _openMarketAccountTransferDialog();
      } else {
        _toast('Ajoutez d’abord un article pour transférer sur un compte Client/Employé [F10].');
      }
      return true;
    }
    if (lk == LogicalKeyboardKey.f11 || pk == PhysicalKeyboardKey.f11) {
      if (_cart.isNotEmpty) _openOtherPaymentMethodsDialog();
      return true;
    }
    if (lk == LogicalKeyboardKey.f12 || pk == PhysicalKeyboardKey.f12) {
      if (_cart.isNotEmpty) _voidCurrentTicketWithReason();
      return true;
    }
    if ((lk == LogicalKeyboardKey.arrowDown ||
            pk == PhysicalKeyboardKey.arrowDown) &&
        _cart.isNotEmpty) {
      final curIdx = _cart.indexWhere((l) => l.lineId == _selectedLineId);
      final nextIdx = curIdx < 0 ? 0 : (curIdx + 1) % _cart.length;
      setState(() {
        _selectedLineId = _cart[nextIdx].lineId;
      });
      return true;
    }
    if ((lk == LogicalKeyboardKey.arrowUp ||
            pk == PhysicalKeyboardKey.arrowUp) &&
        _cart.isNotEmpty) {
      final curIdx = _cart.indexWhere((l) => l.lineId == _selectedLineId);
      final prevIdx = curIdx < 0
          ? _cart.length - 1
          : (curIdx - 1 + _cart.length) % _cart.length;
      setState(() {
        _selectedLineId = _cart[prevIdx].lineId;
      });
      return true;
    }
    if ((lk == LogicalKeyboardKey.delete || pk == PhysicalKeyboardKey.delete) &&
        _cart.isNotEmpty &&
        _scanCtrl.text.isEmpty &&
        _manualSearchCtrl.text.isEmpty &&
        !_cashReceivedFocus.hasFocus) {
      _deleteSelectedLine();
      return true;
    }
    return false;
  }

  double get _grossTtc =>
      _cart.fold<double>(0.0, (s, l) => s + l.lineTotalTtc);

  /// M4: Automatic Supermarket Promotions savings across all cart lines.
  double get _autoPromoMru => _cart.fold<double>(0.0, (s, l) {
        final hit = _mkt.bestPromoForLine(
          article: l.article,
          qty: l.qty,
          unitPriceMru: l.effectiveUnitPriceMru,
          isPackaging: l.packaging != null,
          packMultiplier: l.packaging?.conversionFactor ?? 1.0,
        );
        return s + (hit?.discountMru ?? 0.0);
      });

  double get _afterPromoTtc => (_grossTtc - _autoPromoMru).clamp(0.0, 1e12);

  /// Base éligible à la remise globale : exclut automatiquement les articles non remisables
  /// ainsi que toutes les lignes vendues en Gros, 1/2 Gros ou Multi-Conditionnement (Carton / Pack).
  double get _discountableAfterPromoTtc => _cart.fold<double>(0.0, (s, l) {
        if (!l.isDiscountAllowed) return s;
        final hit = _mkt.bestPromoForLine(
          article: l.article,
          qty: l.qty,
          unitPriceMru: l.effectiveUnitPriceMru,
          isPackaging: l.packaging != null,
          packMultiplier: l.packaging?.conversionFactor ?? 1.0,
        );
        final net = (l.lineTotalTtc - (hit?.discountMru ?? 0.0)).clamp(0.0, 1e12);
        return s + net;
      });

  double get _discountMru {
    final base = _discountableAfterPromoTtc;
    if (base <= 0.001) return 0.0;
    if (_discountFixedMru > 0.001) {
      return _discountFixedMru.clamp(0.0, base);
    }
    return base * (_discountPercent / 100.0);
  }

  double get _netTotal =>
      _mkt.applyCashRounding((_afterPromoTtc - _discountMru).clamp(0.0, 1e12));

  double get _totalVat16 {
    final ratio = _grossTtc > 0 ? (_netTotal / _grossTtc) : 1.0;
    final rawVat = _cart
        .where((l) => l.article.vatPercent > 0)
        .fold<double>(0.0, (s, l) => s + l.lineVatMru);
    return rawVat * ratio;
  }

  double get _totalHt => _netTotal - _totalVat16;

  bool get _isAr => widget.store.lang == 'ar';
  String _t(String fr, String ar) => _isAr ? ar : fr;

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _addLine({
    required MarketArticle article,
    MarketPackagingUnit? packaging,
    double qty = 1.0,
    double? overrideUnitPriceMru,
    bool triggerLinks = true,
  }) {
    // Option activable : interdire la vente d'un article à stock 0 ou négatif
    if (_mkt.blockZeroNegativeStockSale && article.trackStock && !article.isKit) {
      final avail = _mkt.availableStockForArticle(article);
      final inCartBase = _cart
          .where((l) => l.article.id == article.id)
          .fold<double>(0.0, (s, l) => s + l.baseUnitsToDeduct);
      final reqBase = qty * (packaging?.conversionFactor ?? 1.0);
      if (avail <= 0.0001 || (inCartBase + reqBase) > avail + 0.0001) {
        _toast(
          '⛔ Stock insuffisant pour ${article.nameFr} (Disponible : ${avail.toStringAsFixed(article.isWeighed ? 2 : 0)} ${article.baseUnit}) — Vente à stock 0/négatif bloquée.',
          isError: true,
        );
        return;
      }
    }
    // Option activable : Alerte / Interdiction vente à perte ou marge faible
    final costBase = article.effectiveCostMru;
    if (costBase > 0) {
      final packMult = packaging?.conversionFactor ?? 1.0;
      final sellPrice = overrideUnitPriceMru ??
          packaging?.sellingPriceMru ??
          article.retailPriceMru;
      final sellPerBaseHt = article.vatPercent > 0
          ? (sellPrice / packMult) / (1 + article.vatPercent / 100.0)
          : (sellPrice / packMult);
      final isLoss = sellPerBaseHt < costBase - 0.001;
      final marginPct = sellPerBaseHt > 0
          ? ((sellPerBaseHt - costBase) / sellPerBaseHt) * 100.0
          : -100.0;
      final isLowMargin =
          !isLoss && marginPct < _mkt.lowMarginThresholdPercent - 0.001;
      if (_mkt.blockSaleAtLossOrLowMargin && (isLoss || isLowMargin)) {
        _toast(
          isLoss
              ? '⛔ Vente à perte interdite sur ${article.nameFr} (Prix HT ${sellPerBaseHt.toStringAsFixed(0)} < PMP ${costBase.toStringAsFixed(0)} MRU).'
              : '⛔ Marge faible interdite sur ${article.nameFr} (${marginPct.toStringAsFixed(1)}% < seuil ${_mkt.lowMarginThresholdPercent.toStringAsFixed(0)}%).',
          isError: true,
        );
        return;
      } else if (isLoss && _mkt.alertLossOnSale) {
        _toast(
          '⚠️ Alerte vente à perte : ${article.nameFr} (Prix HT ${sellPerBaseHt.toStringAsFixed(0)} < PMP ${costBase.toStringAsFixed(0)} MRU).',
          isError: true,
        );
      } else if (isLowMargin && _mkt.alertLowMarginOnSale) {
        _toast(
          '⚠️ Alerte marge faible : ${article.nameFr} (${marginPct.toStringAsFixed(1)}% < ${_mkt.lowMarginThresholdPercent.toStringAsFixed(0)}%).',
        );
      }
    }
    final addedConsignes = <String>[];
    final suggestions = <MarketArticle>[];
    setState(() {
      final idx = _cart.indexWhere((l) =>
          l.article.id == article.id &&
          l.packaging?.id == packaging?.id &&
          l.overrideUnitPriceMru == overrideUnitPriceMru);
      if (idx != -1) {
        _cart[idx].qty += qty;
        _selectedLineId = _cart[idx].lineId;
      } else {
        final newId = 'ml-${DateTime.now().microsecondsSinceEpoch}';
        _cart.insert(
          0,
          _MarketCartLine(
            lineId: newId,
            article: article,
            packaging: packaging,
            qty: qty,
            overrideUnitPriceMru: overrideUnitPriceMru,
          ),
        );
        _selectedLineId = newId;
      }
      _tenderedCashMru = 0;

      if (triggerLinks) {
        // 1. Consignes automatiques (ex: Bouteille / Caisse consignée ajoutée au scan)
        final baseMult = packaging?.conversionFactor ?? 1.0;
        for (final lnk in article.consigneLinks) {
          if (!lnk.autoAddInPos || lnk.qtyPerUnit <= 0) continue;
          final target = _mkt.articleById(lnk.targetArticleId);
          if (target == null) continue;
          final consQty = qty * baseMult * lnk.qtyPerUnit;
          final cIdx = _cart.indexWhere(
              (l) => l.article.id == target.id && l.packaging == null);
          if (cIdx != -1) {
            _cart[cIdx].qty += consQty;
          } else {
            _cart.insert(
              0,
              _MarketCartLine(
                lineId:
                    'ml-cons-${DateTime.now().microsecondsSinceEpoch}-${target.id}',
                article: target,
                qty: consQty,
              ),
            );
          }
          addedConsignes.add(
              '${consQty.toStringAsFixed(consQty == consQty.roundToDouble() ? 0 : 2)}× ${target.nameFr}');
        }

        // 2. Ventes Croisées (Cross-Sell) : suggestions 1-clic non bloquantes
        for (final lnk in article.crossSellLinks) {
          final target = _mkt.articleById(lnk.targetArticleId);
          if (target == null) continue;
          if (_cart.any((l) => l.article.id == target.id)) continue;
          if (!suggestions.any((s) => s.id == target.id)) {
            suggestions.add(target);
          }
        }
        if (suggestions.isNotEmpty) {
          _crossSellSuggestions = suggestions.take(3).toList();
        } else {
          _crossSellSuggestions
              .removeWhere((s) => _cart.any((l) => l.article.id == s.id));
        }
      }
    });
    if (addedConsignes.isNotEmpty) {
      _toast('♻️ Consigne auto ajoutée : ${addedConsignes.join(', ')}');
    }
  }

  String _formatMult(double m) {
    if (m % 1 == 0) return m.toStringAsFixed(0);
    return m
        .toStringAsFixed(3)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  /// Consumes a pre-typed keypad number (e.g. "1.3" for weight or "4" for qty)
  /// so cashier can tap "1.3" -> tap Pommes, or tap "4" -> scan barcode for instant speed!
  double? _consumeKeypadPrefixQty() {
    if (_keypadBuffer.trim().isEmpty) return null;
    final v = double.tryParse(_keypadBuffer.trim().replaceAll(',', '.'));
    if (v == null || v <= 0 || v >= 100000) return null;
    setState(() => _keypadBuffer = '');
    return v;
  }

  void _loadKioskTicketIntoCart(MarketKioskTicket tk) {
    // Anti-fraud: if another resumed parked ticket is still open in cart,
    // automatically re-park it so it can never be overwritten silently.
    if (_resumedParkedTicketId != null && _cart.isNotEmpty) {
      _mkt.createParkedTicket(
        _cart
            .map((l) => MarketKioskTicketLine(
                  articleId: l.article.id,
                  articleName: l.displayLabel,
                  packagingBarcode: l.packaging?.barcode,
                  qty: l.qty,
                  unitPriceMru: l.effectiveUnitPriceMru,
                ))
            .toList(),
        discountPercent: _discountPercent,
      );
    }
    setState(() {
      _cart.clear();
      _resumedParkedTicketId = tk.id;
      _discountPercent = 0;
      _discountFixedMru = 0;
      _tenderedCashMru = 0;
      for (final kl in tk.lines) {
        final art =
            _mkt.articles.where((a) => a.id == kl.articleId).firstOrNull;
        if (art == null) continue;
        final pk = kl.packagingBarcode != null
            ? art.packagings
                .where((p) => p.barcode == kl.packagingBarcode)
                .firstOrNull
            : null;
        _cart.add(
          _MarketCartLine(
            lineId: 'ml-brn-${DateTime.now().microsecondsSinceEpoch}-${_cart.length}',
            article: art,
            packaging: pk,
            qty: kl.qty,
            overrideUnitPriceMru: pk?.sellingPriceMru,
          ),
        );
      }
      _selectedLineId = _cart.isNotEmpty ? _cart.first.lineId : null;
    });
    _toast('📱 Ticket ${tk.id} chargé (${_cart.length} ligne(s)) — protégé contre suppression sans PIN !');
  }

  void _handleScanSubmit(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    final azCode = MarketStore.normalizeAzertyDigits(code);

    // 0. Recall Self-Checkout Borne ticket (BRN-1001...) in 1 scan!
    if (code.toUpperCase().startsWith('BRN-')) {
      final tk = _mkt.consumeKioskTicketByCode(code);
      _scanCtrl.clear();
      _scanFocus.requestFocus();
      if (tk != null) {
        _loadKioskTicketIntoCart(tk);
      } else {
        _toast('⚠️ Ticket Borne introuvable : $code', isError: true);
      }
      return;
    }

    // 0b. Keyboard multiplier prefix (e.g. "15*" + Enter before scanning barcode, AZERTY-safe)
    final multOnly =
        RegExp(r'^(\d+(?:[.,]\d+)?)\s*[*xX]$').firstMatch(azCode);
    if (multOnly != null) {
      final m = double.tryParse(multOnly.group(1)!.replaceAll(',', '.'));
      if (m != null && m > 0 && m < 100000) {
        setState(() => _pendingScanMultiplier = m);
        _scanCtrl.clear();
        _scanFocus.requestFocus();
        _toast(
          '✖️ Multiplicateur ×${m % 1 == 0 ? m.toStringAsFixed(0) : m.toStringAsFixed(3)} prêt — scannez maintenant l’article',
        );
        return;
      }
    }

    final res = _mkt.decodeAndResolveScan(code);
    if (res != null) {
      final hasExplicitMult = code.contains('*') || code.contains('x') || code.contains('X');
      double? preQty;
      if (!hasExplicitMult && !res.fromScaleBarcode) {
        if (_pendingScanMultiplier != null) {
          preQty = _pendingScanMultiplier;
          setState(() => _pendingScanMultiplier = null);
        } else {
          preQty = _consumeKeypadPrefixQty();
        }
      }
      final finalQty = preQty != null ? (res.qty * preQty) : res.qty;
      _addLine(
        article: res.article,
        packaging: res.packaging,
        qty: finalQty,
        overrideUnitPriceMru: res.overrideUnitPriceMru,
      );
      _scanCtrl.clear();
      _scanFocus.requestFocus();
      if (res.fromScaleBarcode) {
        _toast(
            '⚖️ Balance décodée : ${res.article.nameFr} (${finalQty.toStringAsFixed(3)} kg)');
      } else if (res.packaging != null) {
        _toast(
            '📦 ${finalQty.toStringAsFixed(0)}× ${res.article.nameFr} · ${res.packaging!.label}');
      } else if (preQty != null) {
        _toast(
            '⚡ ${finalQty.toStringAsFixed(finalQty % 1 == 0 ? 0 : 3)}× ${res.article.nameFr} ajouté');
      }
      return;
    }
    // If not a barcode, keep text as live filter and notify if it looked like a barcode
    if (RegExp(r'^\d{6,}$').hasMatch(code)) {
      _toast('⚠️ Code-barres inconnu : $code', isError: true);
      _scanCtrl.clear();
    }
    _scanFocus.requestFocus();
  }

  Future<void> _onTapArticle(MarketArticle art) async {
    if (art.status == 'BLOCKED') {
      _toast('🚫 Article bloqué à la vente.', isError: true);
      return;
    }
    // High-speed cashier shortcut: if multiplier (e.g. "1,33*" / "5*") or keypad prefix is set,
    // add directly without opening any intermediate weight/packaging popup!
    double? preQty;
    if (_pendingScanMultiplier != null) {
      preQty = _pendingScanMultiplier;
      setState(() => _pendingScanMultiplier = null);
    } else {
      preQty = _consumeKeypadPrefixQty();
    }
    if (preQty != null) {
      _addLine(article: art, qty: preQty);
      _toast(
        art.isWeighed
            ? '⚖️ ${_formatMult(preQty)} ${art.baseUnit} ${art.nameFr} ajouté'
            : '⚡ ${_formatMult(preQty)}× ${art.nameFr} ajouté',
      );
      _scanFocus.requestFocus();
      return;
    }
    if (art.isWeighed) {
      await _openWeightDialog(art);
      return;
    }
    if (art.packagings.isNotEmpty) {
      await _openPackChooserDialog(art);
      return;
    }
    _addLine(article: art, qty: 1);
  }

  Future<void> _openWeightDialog(MarketArticle art) async {
    final p = FullTekThemes.paletteOf(context);
    final ctrl = TextEditingController(text: '1.000');
    const presets = ['0.250', '0.500', '0.750', '1.000', '1.500', '2.000'];
    int selectedPreset = 3;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void submitWeight() {
            final w =
                double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0;
            if (w <= 0) return;
            _addLine(article: art, qty: w);
            Navigator.of(ctx).pop();
          }

          return Focus(
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowRight ||
                  pk == PhysicalKeyboardKey.arrowRight) {
                setDlg(() {
                  selectedPreset = (selectedPreset + 1) % presets.length;
                  ctrl.text = presets[selectedPreset];
                  ctrl.selection =
                      TextSelection.collapsed(offset: ctrl.text.length);
                });
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowLeft ||
                  pk == PhysicalKeyboardKey.arrowLeft) {
                setDlg(() {
                  selectedPreset =
                      (selectedPreset - 1 + presets.length) % presets.length;
                  ctrl.text = presets[selectedPreset];
                  ctrl.selection =
                      TextSelection.collapsed(offset: ctrl.text.length);
                });
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.enter ||
                  lk == LogicalKeyboardKey.numpadEnter ||
                  pk == PhysicalKeyboardKey.enter ||
                  pk == PhysicalKeyboardKey.numpadEnter) {
                submitWeight();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: AlertDialog(
              backgroundColor: p.surface,
              title: Text(
                  '⚖️ Pesée — ${art.nameFr} (${art.retailPriceMru.toStringAsFixed(0)} MRU/kg)'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onSubmitted: (_) => submitWeight(),
                      decoration: const InputDecoration(
                        labelText: 'Poids (kg) · ← → préréglages · Entrée ↵',
                        suffixText: 'kg',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(presets.length, (i) {
                        final w = presets[i];
                        final isSel = i == selectedPreset;
                        return ChoiceChip(
                          showCheckmark: false,
                          selected: isSel,
                          selectedColor: p.primary.withValues(alpha: 0.18),
                          side: BorderSide(
                            color: isSel ? p.primary : p.border,
                            width: isSel ? 1.8 : 1.0,
                          ),
                          label: Text(
                            '$w kg',
                            style: TextStyle(
                              fontWeight:
                                  isSel ? FontWeight.w900 : FontWeight.w600,
                              color: isSel ? p.primary : p.textPrimary,
                            ),
                          ),
                          onSelected: (_) {
                            final val = double.parse(w);
                            _addLine(article: art, qty: val);
                            Navigator.of(ctx).pop();
                          },
                        );
                      }),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Annuler [Échap]')),
                FilledButton(
                  onPressed: submitWeight,
                  child: const Text('Ajouter au ticket [Entrée]'),
                ),
              ],
            ),
          );
        },
      ),
    );
    ctrl.dispose();
    _scanFocus.requestFocus();
  }

  Future<void> _openPackChooserDialog(MarketArticle art) async {
    final p = FullTekThemes.paletteOf(context);
    final totalOptions = 1 + art.packagings.length;
    int selectedIdx = 0;
    final dlgFocus = FocusNode();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void confirmSelection(int idx) {
            if (idx == 0) {
              _addLine(article: art, qty: 1);
            } else if (idx > 0 && idx - 1 < art.packagings.length) {
              _addLine(
                  article: art, packaging: art.packagings[idx - 1], qty: 1);
            }
            Navigator.of(ctx).pop();
          }

          return Focus(
            focusNode: dlgFocus,
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.arrowDown ||
                  key == LogicalKeyboardKey.tab) {
                setDlg(() => selectedIdx = (selectedIdx + 1) % totalOptions);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.arrowUp) {
                setDlg(() => selectedIdx =
                    (selectedIdx - 1 + totalOptions) % totalOptions);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter ||
                  key == LogicalKeyboardKey.space) {
                confirmSelection(selectedIdx);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              final ch = event.character;
              if (ch != null && ch.length == 1) {
                final numKey = int.tryParse(ch);
                if (numKey != null &&
                    numKey >= 1 &&
                    numKey <= totalOptions) {
                  confirmSelection(numKey - 1);
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: AlertDialog(
              backgroundColor: p.surface,
              title: Text('📦 Choisir Conditionnement — ${art.nameFr}'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      selected: selectedIdx == 0,
                      selectedTileColor: p.primary.withValues(alpha: 0.14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(
                          color: selectedIdx == 0 ? p.primary : p.border,
                          width: selectedIdx == 0 ? 2 : 1,
                        ),
                      ),
                      leading: Icon(Icons.looks_one_rounded,
                          color: selectedIdx == 0 ? p.primary : p.textMuted),
                      title: Text('Unité (1 ${art.baseUnit})',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      trailing: Text(
                        '${art.retailPriceMru.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: p.primary,
                            fontSize: 14),
                      ),
                      onTap: () => confirmSelection(0),
                    ),
                    ...art.packagings.asMap().entries.map((entry) {
                      final optIdx = entry.key + 1;
                      final pk = entry.value;
                      final isSel = selectedIdx == optIdx;
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ListTile(
                          selected: isSel,
                          selectedTileColor:
                              p.primary.withValues(alpha: 0.14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: isSel
                                  ? p.primary
                                  : p.primary.withValues(alpha: 0.35),
                              width: isSel ? 2 : 1,
                            ),
                          ),
                          leading: Icon(Icons.inventory_2_rounded,
                              color: p.primary),
                          title: Text(
                            '${pk.label} (×${pk.conversionFactor.toStringAsFixed(0)} ${art.baseUnit})',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: pk.barcode.isNotEmpty
                              ? Text('EAN: ${pk.barcode}',
                                  style: const TextStyle(
                                      fontFamily: 'monospace', fontSize: 11))
                              : null,
                          trailing: Text(
                            '${pk.sellingPriceMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: p.primary,
                                fontSize: 14),
                          ),
                          onTap: () => confirmSelection(optIdx),
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                    Text(
                      '⌨️ ↑↓ Naviguer · Entrée Valider · 1-$totalOptions Raccourci · Échap Annuler',
                      style: TextStyle(fontSize: 10.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    dlgFocus.dispose();
    _scanFocus.requestFocus();
  }

  void _parkCurrentTicket() {
    if (_cart.isEmpty) return;
    final tk = _mkt.createParkedTicket(
      _cart
          .map((l) => MarketKioskTicketLine(
                articleId: l.article.id,
                articleName: l.displayLabel,
                packagingBarcode: l.packaging?.barcode,
                qty: l.qty,
                unitPriceMru: l.effectiveUnitPriceMru,
              ))
          .toList(),
      discountPercent: _discountPercent,
    );
    setState(() {
      _cart.clear();
      _resumedParkedTicketId = null;
      _discountPercent = 0;
      _discountFixedMru = 0;
      _tenderedCashMru = 0;
      _cashReceivedCtrl.clear();
    });
    _toast('⏸️ Ticket ${tk.id} mis en attente (persisté) [F6].');
  }

  /// Demande obligatoire du Code PIN Propriétaire / Administrateur / Gérant
  /// pour toute suppression de ticket en attente, annulation de vente ou retour article.
  Future<StaffMember?> _requestManagerPinForAction({
    required String title,
    required String details,
  }) async {
    final p = FullTekThemes.paletteOf(context);
    final pinCtrl = TextEditingController();
    String? err;
    StaffMember? approver;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void submit() {
            final pin = pinCtrl.text.trim();
            final mgr = widget.store.verifyManagerPin(pin);
            if (mgr == null) {
              setDlg(() => err =
                  'Code PIN Propriétaire / Administrateur / Gérant invalide.');
              return;
            }
            approver = mgr;
            Navigator.of(ctx).pop();
          }

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.lock_person_rounded, color: p.danger, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.danger.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: p.danger.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      details,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pinCtrl,
                    autofocus: true,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.vpn_key_rounded),
                      labelText: 'Code PIN Propriétaire / Admin / Gérant',
                      hintText: 'Saisir le PIN puis Entrée',
                      errorText: err,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: p.danger),
                onPressed: submit,
                icon: const Icon(Icons.verified_user_rounded, size: 17),
                label: const Text('Valider par PIN'),
              ),
            ],
          );
        },
      ),
    );
    pinCtrl.dispose();
    return approver;
  }

  Future<void> _openParkedTicketsDialog() async {
    _mkt.syncKioskTicketsFromStorage(notify: false);
    final p = FullTekThemes.paletteOf(context);
    int selectedIdx = 0;
    int gridCols = 3;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final totalCount =
              _mkt.kioskTickets.length + _mkt.parkedTickets.length;
          if (totalCount > 0 && selectedIdx >= totalCount) {
            selectedIdx = totalCount - 1;
          }
          if (selectedIdx < 0) selectedIdx = 0;

          void recallAt(int idx) {
            if (idx < 0 || idx >= totalCount) return;
            if (idx < _mkt.kioskTickets.length) {
              final brn = _mkt.kioskTickets[idx];
              final consumed = _mkt.consumeKioskTicketByCode(brn.id);
              Navigator.of(ctx).pop();
              if (consumed != null) {
                _loadKioskTicketIntoCart(consumed);
              }
              _scanFocus.requestFocus();
            } else {
              final pk = _mkt.parkedTickets[idx - _mkt.kioskTickets.length];
              final consumed = _mkt.consumeParkedTicketById(pk.id);
              Navigator.of(ctx).pop();
              if (consumed != null) {
                _loadKioskTicketIntoCart(consumed);
                if (consumed.discountPercent > 0) {
                  setState(() => _discountPercent = consumed.discountPercent);
                }
              }
              _scanFocus.requestFocus();
            }
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              if (totalCount == 0) return KeyEventResult.ignored;
              if (lk == LogicalKeyboardKey.enter ||
                  lk == LogicalKeyboardKey.numpadEnter ||
                  pk == PhysicalKeyboardKey.enter ||
                  pk == PhysicalKeyboardKey.numpadEnter) {
                recallAt(selectedIdx);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowRight ||
                  pk == PhysicalKeyboardKey.arrowRight) {
                setDlg(() => selectedIdx = (selectedIdx + 1) % totalCount);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowLeft ||
                  pk == PhysicalKeyboardKey.arrowLeft) {
                setDlg(() =>
                    selectedIdx = (selectedIdx - 1 + totalCount) % totalCount);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowDown ||
                  pk == PhysicalKeyboardKey.arrowDown) {
                setDlg(() {
                  final next = selectedIdx + gridCols;
                  selectedIdx = next < totalCount ? next : selectedIdx;
                });
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowUp ||
                  pk == PhysicalKeyboardKey.arrowUp) {
                setDlg(() {
                  final prev = selectedIdx - gridCols;
                  selectedIdx = prev >= 0 ? prev : selectedIdx;
                });
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: p.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 860, maxHeight: 580),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.pause_circle_filled_rounded,
                              color: Color(0xFFF59E0B), size: 26),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Tickets en attente & Borne ($totalCount)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 17,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Utilisez les flèches ← ↑ ↓ → pour choisir puis Entrée ↵ pour reprendre en caisse',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(Icons.close_rounded, color: p.textMuted),
                          ),
                        ],
                      ),
                      const Divider(height: 18),
                      Expanded(
                        child: totalCount == 0
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.receipt_long_outlined,
                                        size: 52,
                                        color:
                                            p.textMuted.withValues(alpha: 0.45)),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Aucun ticket en attente ou Borne.',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: p.textPrimary),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Utilisez « Mise en Attente [F6] » ou la « Borne Client (Scan & Go) ».',
                                      style: TextStyle(
                                          color: p.textMuted, fontSize: 12),
                                    ),
                                  ],
                                ),
                              )
                            : LayoutBuilder(
                                builder: (_, constraints) {
                                  gridCols = (constraints.maxWidth / 270)
                                      .floor()
                                      .clamp(1, 3);
                                  return GridView.builder(
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: gridCols,
                                      mainAxisExtent: 158,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                    ),
                                    itemCount: totalCount,
                                    itemBuilder: (_, idx) {
                                      final isFocused = idx == selectedIdx;
                                      final isKiosk =
                                          idx < _mkt.kioskTickets.length;
                                      final tk = isKiosk
                                          ? _mkt.kioskTickets[idx]
                                          : _mkt.parkedTickets[
                                              idx - _mkt.kioskTickets.length];
                                      final hh = tk.createdAt.hour
                                          .toString()
                                          .padLeft(2, '0');
                                      final mm = tk.createdAt.minute
                                          .toString()
                                          .padLeft(2, '0');
                                      final accent = isKiosk
                                          ? const Color(0xFF06B6D4)
                                          : const Color(0xFFF59E0B);
                                      final accentDark = isKiosk
                                          ? const Color(0xFF0891B2)
                                          : const Color(0xFFD97706);

                                      return Material(
                                        color: isFocused
                                            ? accent.withValues(alpha: 0.14)
                                            : p.surfaceAlt,
                                        borderRadius: BorderRadius.circular(14),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          onTap: () => recallAt(idx),
                                          child: Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: isFocused
                                                    ? accent
                                                    : accent.withValues(
                                                        alpha: 0.45),
                                                width: isFocused ? 2.6 : 1.4,
                                              ),
                                              boxShadow: isFocused
                                                  ? [
                                                      BoxShadow(
                                                        color: accent
                                                            .withValues(
                                                                alpha: 0.28),
                                                        blurRadius: 10,
                                                        offset:
                                                            const Offset(0, 3),
                                                      ),
                                                    ]
                                                  : null,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 3),
                                                      decoration: BoxDecoration(
                                                        color: accent.withValues(
                                                            alpha: 0.18),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(7),
                                                      ),
                                                      child: Text(
                                                        isKiosk
                                                            ? 'BORNE ${tk.id}'
                                                            : tk.id,
                                                        style: TextStyle(
                                                          color: accentDark,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          fontSize: 11.5,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      '$hh:$mm · ${tk.lines.length} art.',
                                                      style: TextStyle(
                                                          fontSize: 11,
                                                          color: p.textMuted),
                                                    ),
                                                    const Spacer(),
                                                    IconButton(
                                                      tooltip:
                                                          'Supprimer (PIN Propriétaire / Gérant requis)',
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      constraints:
                                                          const BoxConstraints(),
                                                      padding: EdgeInsets.zero,
                                                      icon: Icon(
                                                          Icons
                                                              .delete_outline_rounded,
                                                          size: 18,
                                                          color: p.danger),
                                                      onPressed: () async {
                                                        final mgr =
                                                            await _requestManagerPinForAction(
                                                          title:
                                                              'Supprimer le ticket en attente ${tk.id}',
                                                          details:
                                                              'Ticket ${tk.id} · ${tk.lines.length} article(s) · ${tk.totalMru.toStringAsFixed(0)} MRU.\n'
                                                              'La reprise et modification restent libres, mais la suppression définitive exige la validation PIN du Propriétaire / Administrateur / Gérant.',
                                                        );
                                                        if (mgr == null) return;
                                                        if (isKiosk) {
                                                          _mkt.removeKioskTicket(
                                                              tk.id);
                                                        } else {
                                                          _mkt.removeParkedTicket(
                                                              tk.id);
                                                        }
                                                        widget.store
                                                            .logAuditEvent(
                                                          action:
                                                              'SUPPRESSION TICKET ATTENTE',
                                                          comment:
                                                              '${isKiosk ? 'Ticket Borne' : 'Ticket en attente'} ${tk.id} (${tk.totalMru.toStringAsFixed(0)} MRU · ${tk.lines.length} art.) supprimé · Validé par ${mgr.name} (opérateur : ${widget.store.currentStaff?.name ?? 'Caisse'})',
                                                        );
                                                        setDlg(() {});
                                                        _toast(
                                                          '🗑️ ${tk.id} supprimé (validé par ${mgr.name}).',
                                                        );
                                                      },
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 8),
                                                Expanded(
                                                  child: Text(
                                                    tk.lines
                                                        .map((l) =>
                                                            l.articleName)
                                                        .take(3)
                                                        .join(' · '),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: p.textPrimary,
                                                        fontWeight:
                                                            FontWeight.w600),
                                                  ),
                                                ),
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Text(
                                                      '${tk.totalMru.toStringAsFixed(0)} MRU',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        fontSize: 16,
                                                        color: isKiosk
                                                            ? accentDark
                                                            : p.primary,
                                                      ),
                                                    ),
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 10,
                                                          vertical: 5),
                                                      decoration: BoxDecoration(
                                                        color: isFocused
                                                            ? const Color(
                                                                0xFF10B981)
                                                            : (isKiosk
                                                                ? accent
                                                                : p.primary),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                      ),
                                                      child: Text(
                                                        isFocused
                                                            ? 'Reprendre ↵'
                                                            : (isKiosk
                                                                ? 'Encaisser'
                                                                : 'Reprendre'),
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Fermer [Échap]'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openOtherPaymentMethodsDialog() async {
    if (_cart.isEmpty) {
      _toast('Panier vide — scannez un article.', isError: true);
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    final wallets = widget.store.activeWallets;
    final extraModes = <({String label, IconData icon, Color color})>[
      for (final w in wallets)
        (
          label: w,
          icon: Icons.account_balance_wallet_rounded,
          color: const Color(0xFF0EA5E9),
        ),
      (
        label: 'Carte Bancaire (TPE)',
        icon: Icons.credit_card_rounded,
        color: const Color(0xFF6366F1),
      ),
      (
        label: 'Chèque',
        icon: Icons.fact_check_rounded,
        color: const Color(0xFF14B8A6),
      ),
      (
        label: 'Virement Bancaire',
        icon: Icons.account_balance_rounded,
        color: const Color(0xFF2563EB),
      ),
      (
        label: 'Crédit Client (Karni)',
        icon: Icons.person_outline_rounded,
        color: const Color(0xFFF59E0B),
      ),
    ];

    int selectedIdx = 0; // 0 = Multi-Règlement, 1..N = extraModes
    int gridCols = 4;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final totalItems = 1 + extraModes.length;

          void triggerIdx(int idx) {
            Navigator.of(ctx).pop();
            if (idx == 0) {
              _openMultiPaymentDialog();
              return;
            }
            final m = extraModes[idx - 1];
            final low = m.label.toLowerCase();
            final isDirect = low.contains('chèque') ||
                low.contains('virement') ||
                low.contains('karni') ||
                low.contains('crédit');
            if (isDirect) {
              _completeMarketCheckout(m.label);
            } else {
              _initiateMarketWalletCheckout(m.label);
            }
          }

          return Focus(
            autofocus: true,
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.enter ||
                  lk == LogicalKeyboardKey.numpadEnter ||
                  pk == PhysicalKeyboardKey.enter ||
                  pk == PhysicalKeyboardKey.numpadEnter) {
                triggerIdx(selectedIdx);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowRight ||
                  pk == PhysicalKeyboardKey.arrowRight) {
                setDlg(() => selectedIdx = (selectedIdx + 1) % totalItems);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowLeft ||
                  pk == PhysicalKeyboardKey.arrowLeft) {
                setDlg(() =>
                    selectedIdx = (selectedIdx - 1 + totalItems) % totalItems);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowDown ||
                  pk == PhysicalKeyboardKey.arrowDown) {
                setDlg(() {
                  if (selectedIdx == 0) {
                    selectedIdx = 1;
                  } else {
                    final next = selectedIdx + gridCols;
                    if (next < totalItems) selectedIdx = next;
                  }
                });
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowUp ||
                  pk == PhysicalKeyboardKey.arrowUp) {
                setDlg(() {
                  if (selectedIdx == 0) return;
                  if (selectedIdx <= gridCols) {
                    selectedIdx = 0;
                  } else {
                    selectedIdx -= gridCols;
                  }
                });
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: p.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 760, maxHeight: 540),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.payments_rounded,
                              color: p.primary, size: 24),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Tous les Modes de Règlement (${extraModes.length})',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Net : ${_netTotal.toStringAsFixed(0)} MRU · Naviguez avec ← ↑ ↓ → puis Entrée ↵ (Échap pour fermer)',
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: Icon(Icons.close_rounded, color: p.textMuted),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      // Accès direct Multi-Règlement (index 0)
                      Material(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: selectedIdx == 0 ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => triggerIdx(0),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selectedIdx == 0
                                    ? const Color(0xFF059669)
                                    : const Color(0xFF10B981)
                                        .withValues(alpha: 0.55),
                                width: selectedIdx == 0 ? 2.4 : 1.2,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.call_split_rounded,
                                    color: Color(0xFF059669), size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Multi-Règlement (Paiement Mixte)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13.5,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        'Combiner Espèces + Bankily/Sedad/Masrivi ou plusieurs portefeuilles sur le même ticket',
                                        style: TextStyle(
                                            fontSize: 11.5, color: p.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selectedIdx == 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF059669),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text('Entrée ↵',
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900)),
                                  )
                                else
                                  const Icon(Icons.arrow_forward_ios_rounded,
                                      size: 15, color: Color(0xFF059669)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, c) {
                            gridCols = (c.maxWidth / 175).floor().clamp(2, 4);
                            return GridView.builder(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: gridCols,
                                mainAxisExtent: 58,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              ),
                              itemCount: extraModes.length,
                              itemBuilder: (_, i) {
                                final m = extraModes[i];
                                final focused = selectedIdx == (i + 1);
                                return FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: focused
                                        ? p.primary.withValues(alpha: 0.16)
                                        : p.surfaceAlt,
                                    foregroundColor: p.textPrimary,
                                    side: BorderSide(
                                      color: focused ? p.primary : p.border,
                                      width: focused ? 2.4 : 1,
                                    ),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(11)),
                                    alignment: Alignment.centerLeft,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                  ),
                                  onPressed: () => triggerIdx(i + 1),
                                  icon: Icon(m.icon, size: 19, color: m.color),
                                  label: Text(
                                    focused ? '${m.label} ↵' : m.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openMarketAccountTransferDialog() async {
    if (_cart.isEmpty) {
      _toast('Panier vide — scannez un article.', isError: true);
      return;
    }
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    int modeTab = 0; // 0: Compte Client (411), 1: Compte Employé (421 <-> 411), 2: Compte Fournisseur (401)
    String? selectedClientId =
        store.karniCustomers.isNotEmpty ? store.karniCustomers.first.id : null;
    String? selectedEmpId = store.payrollEmployees.isNotEmpty
        ? store.payrollEmployees.first.id
        : null;
    int? selectedSupplierId =
        store.restoSuppliers.isNotEmpty ? store.restoSuppliers.first.id : null;
    final searchCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    bool installmentMode = false;
    int installmentMonths = 2;
    String? err;

    void finalizeMarketStockAndClear(
      String ticketNo,
      String methodLabel,
      double finalChargedMru,
    ) {
      final subAfterPromos = _afterPromoTtc;
      final exactNetFactor =
          subAfterPromos > 0.001 ? (finalChargedMru / subAfterPromos) : 1.0;
      double runningAllocated = 0.0;
      final cartLen = _cart.length;
      final transferLineDiscounts = <double>[];
      _mkt.deductStockForSaleLines(
        ticketNumber: ticketNo,
        paymentMethod: methodLabel,
        staffName: store.currentStaff?.name ?? 'Caisse',
        lines: _cart.asMap().entries.map((entry) {
          final idx = entry.key;
          final l = entry.value;
          final promoHit = _mkt.bestPromoForLine(
            article: l.article,
            qty: l.qty,
            unitPriceMru: l.effectiveUnitPriceMru,
            isPackaging: l.packaging != null,
            packMultiplier: l.packaging?.conversionFactor ?? 1.0,
          );
          final netAfterPromo =
              (l.lineTotalTtc - (promoHit?.discountMru ?? 0.0))
                  .clamp(0.0, 1e12);
          final finalLineTotal = (idx == cartLen - 1)
              ? (finalChargedMru - runningAllocated).clamp(0.0, 1e12)
              : (netAfterPromo * exactNetFactor);
          runningAllocated += finalLineTotal;
          transferLineDiscounts
              .add((l.lineTotalTtc - finalLineTotal).clamp(0.0, 1e12));
          final finalUnit = l.qty > 0 ? finalLineTotal / l.qty : 0.0;
          return (
            articleId: l.article.id,
            qtySold: l.qty,
            baseUnitsQty: l.baseUnitsToDeduct,
            unitPriceTtcMru: finalUnit,
            lineTotalTtcMru: finalLineTotal,
          );
        }).toList(),
        lineDiscountsMru: transferLineDiscounts,
      );
      final receiptText = ReceiptFormatter.formatMarketReceipt80mm(
        ticketNumber: ticketNo,
        storeName: store.tenantName,
        address: store.storeAddress,
        phone: store.storePhone,
        nif: store.storeNif,
        rc: store.storeRc,
        cashierName:
            '${store.currentStaff?.name ?? 'Caisse'} · ${_mkt.activeTerminal.code}',
        footer: store.receiptFooter,
        lines: _cart.map((l) {
          final b = l.displayBreakdown(forTicket: true);
          return (
            qtyLabel: b.qtyLabel,
            designation: b.designation,
            totalMru: l.lineTotalTtc * exactNetFactor,
          );
        }).toList(),
        totalHt: finalChargedMru,
        totalVat: 0,
        netTotal: finalChargedMru,
        discountPercent: _discountPercent,
        discountMru: (_netTotal - finalChargedMru).clamp(0.0, 1e12),
        paymentMethodLabel: 'Compte $methodLabel',
        showTva: store.tvaEnabled,
      );
      final fullAccountLabel = 'Compte $methodLabel';
      final dischargeLines = _cart.map((l) {
        final b = l.displayBreakdown(forTicket: true);
        return (
          qtyLabel: b.qtyLabel,
          name: b.designation,
          totalMru: l.lineTotalTtc * exactNetFactor,
        );
      }).toList();
      final dischargeText = ReceiptFormatter.formatAccountTransferDischarge80mm(
        ticketNumber: ticketNo,
        storeName: store.tenantName,
        accountLabel: fullAccountLabel,
        cashierName: store.currentStaff?.name ?? 'Caissier',
        lines: dischargeLines,
        netTotal: finalChargedMru,
        terminalCode: _mkt.activeTerminal.code,
      );
      setState(() {
        _lastReceiptText = receiptText;
        _lastReceiptNumber = ticketNo;
        _cart.clear();
        _resumedParkedTicketId = null;
        _selectedLineId = null;
        _discountPercent = 0;
        _tenderedCashMru = 0;
      });
      if (!store.receiptTicketOff) {
        Future.microtask(() async {
          final bridgeErr = await store.sendDirectPrintJob(
            stationKey: 'CAISSE',
            text: receiptText,
            openDrawerOverride: false,
          );
          if (bridgeErr == null) {
            // 2e ticket automatique (coupe papier séparée) : Décharge à signer & classer en caisse
            await Future<void>.delayed(const Duration(milliseconds: 250));
            await store.sendDirectPrintJob(
              stationKey: 'CAISSE',
              text: dischargeText,
              openDrawerOverride: false,
            );
          } else {
            printThermal80mm(
              'Ticket $ticketNo + Décharge Caisse',
              '$receiptText\n\n$dischargeText',
              logoDataUrl: store.receiptLogoDataUrl,
              logoPosition: store.receiptLogoPosition,
              includeBarcodeQr: _mkt.printBarcodeQrOnThermalTicket,
            );
          }
        });
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = searchCtrl.text.trim().toLowerCase();
          final clients = store.karniCustomers.where((c) {
            if (c.id.startsWith('karni-emp-') &&
                c.balanceDueMru.abs() < 0.01 &&
                c.prepaidBalanceMru.abs() < 0.01) {
              return false;
            }
            if (q.isEmpty) return true;
            return c.name.toLowerCase().contains(q) ||
                c.phone.toLowerCase().contains(q) ||
                c.accountRef.toLowerCase().contains(q);
          }).toList();
          final emps = store.payrollEmployees.where((e) {
            if (q.isEmpty) return true;
            return e.name.toLowerCase().contains(q) ||
                e.roleLabel.toLowerCase().contains(q);
          }).toList();
          final suppliers = store.restoSuppliers.where((s) {
            if (q.isEmpty) return true;
            return s.name.toLowerCase().contains(q) ||
                s.phone.toLowerCase().contains(q) ||
                s.category.toLowerCase().contains(q) ||
                store.supplierAccountRef(s).toLowerCase().contains(q);
          }).toList();

          final selClient = selectedClientId != null
              ? store.karniCustomers
                  .where((c) => c.id == selectedClientId)
                  .firstOrNull
              : null;
          final selEmp = selectedEmpId != null
              ? store.payrollEmployees
                  .where((e) => e.id == selectedEmpId)
                  .firstOrNull
              : null;
          final selSupplier = selectedSupplierId != null
              ? store.restoSuppliers
                  .where((s) => s.id == selectedSupplierId)
                  .firstOrNull
              : null;

          final clientVip =
              selClient != null ? store.privilegeCardForCustomer(selClient) : null;
          final rawClientVipPct = (clientVip != null &&
                  clientVip.discountPercent > 0 &&
                  _discountPercent <= 0.01)
              ? clientVip.discountPercent
              : 0.0;
          final clientVipDiscountMru = (_discountableAfterPromoTtc > 0.005 &&
                  rawClientVipPct > 0)
              ? (_discountableAfterPromoTtc * rawClientVipPct / 100.0)
                  .clamp(0.0, _discountableAfterPromoTtc)
              : 0.0;
          final clientVipPct =
              clientVipDiscountMru > 0.005 ? rawClientVipPct : 0.0;
          final clientNetPreview =
              (_netTotal - clientVipDiscountMru).clamp(0.0, 1e12);

          final empVip =
              selEmp != null ? store.privilegeCardForEmployee(selEmp) : null;
          final rawEmpVipPct = (empVip != null &&
                  empVip.discountPercent > 0 &&
                  (_discountPercent <= 0.01 ||
                      empVip.discountPercent > _discountPercent))
              ? empVip.discountPercent
              : 0.0;
          final empVipDiscountMru =
              (_discountableAfterPromoTtc > 0.005 && rawEmpVipPct > 0)
                  ? (_discountableAfterPromoTtc * rawEmpVipPct / 100.0)
                      .clamp(0.0, _discountableAfterPromoTtc)
                  : 0.0;
          final empVipPct = empVipDiscountMru > 0.005 ? rawEmpVipPct : 0.0;
          final empNetPreview =
              (_netTotal - empVipDiscountMru).clamp(0.0, 1e12);
          final empExceedsMonth = selEmp != null &&
              !installmentMode &&
              empNetPreview > selEmp.remainingMonthlyAvailableMru + 0.01;

          void submitTransfer() {
            if (modeTab == 0) {
              if (selClient == null) return;
              final checkErr = store.validateCustomerAccountCharge(
                  selClient, clientNetPreview);
              if (checkErr != null) {
                setDlg(() => err = checkErr);
                return;
              }
              final ticketNo = _mkt.nextTicketNumberForActiveTerminal();
              final summary = _cart.map((l) {
                final b = l.displayBreakdown(forTicket: true);
                return '${b.qtyLabel} ${b.designation}';
              }).take(3).join(' + ');
              store.prepareSyntheticActiveOrder(
                ticketNumber: ticketNo,
                itemLabel: summary,
                amountMru: clientNetPreview,
              );
              final finalNet = clientNetPreview;
              final closed = store.completeCheckout([
                PaymentEntry(
                  method: PaymentMethod.karni,
                  amountMru: finalNet,
                  karniCustomerId: selClient.id,
                ),
              ]);
              if (closed == null) {
                setDlg(() => err = 'Impossible de finaliser le transfert.');
                return;
              }
              finalizeMarketStockAndClear(
                ticketNo,
                'Client ${selClient.name} (411)',
                finalNet,
              );
              Navigator.of(ctx).pop();
              _toast(
                '✅ $ticketNo (${finalNet.toStringAsFixed(0)} MRU) transféré sur compte ${selClient.name}${clientVipPct > 0 ? ' (-${clientVipPct.toStringAsFixed(0)}%)' : ''}.',
              );
            } else if (modeTab == 1) {
              if (selEmp == null) return;
              final ticketNo = _mkt.nextTicketNumberForActiveTerminal();
              final summary = _cart.map((l) {
                final b = l.displayBreakdown(forTicket: true);
                return '${b.qtyLabel} ${b.designation}';
              }).take(3).join(' + ');
              store.prepareSyntheticActiveOrder(
                ticketNumber: ticketNo,
                itemLabel: summary,
                amountMru: empNetPreview,
              );
              final r = store.checkoutOrderOnEmployeeAccount(
                employeeId: selEmp.id,
                installmentMode: installmentMode,
                installmentMonths: installmentMonths,
                managerPin: pinCtrl.text.trim(),
                applyPrivilegeDiscount: false,
              );
              if (r.error != null || r.order == null) {
                setDlg(() => err = r.error ?? 'Erreur transfert employé.');
                return;
              }
              finalizeMarketStockAndClear(
                ticketNo,
                'Employé ${selEmp.name} (421)',
                r.order!.netTotal,
              );
              Navigator.of(ctx).pop();
              _toast(
                '✅ $ticketNo (${r.order!.netTotal.toStringAsFixed(0)} MRU) imputé sur salaire ${selEmp.name}${empVipPct > 0 ? ' (-${empVipPct.toStringAsFixed(0)}%)' : ''}.',
              );
            } else {
              if (selSupplier == null) return;
              final ticketNo = _mkt.nextTicketNumberForActiveTerminal();
              final summary = _cart.map((l) {
                final b = l.displayBreakdown(forTicket: true);
                return '${b.qtyLabel} ${b.designation}';
              }).take(3).join(' + ');
              store.prepareSyntheticActiveOrder(
                ticketNumber: ticketNo,
                itemLabel: summary,
                amountMru: _netTotal,
              );
              final r = store.checkoutOrderOnSupplierAccount(
                supplierId: selSupplier.id,
              );
              if (r.error != null || r.order == null) {
                setDlg(() => err = r.error ?? 'Erreur transfert fournisseur.');
                return;
              }
              finalizeMarketStockAndClear(
                ticketNo,
                'Fournisseur ${selSupplier.name} (401)',
                r.order!.netTotal,
              );
              Navigator.of(ctx).pop();
              _toast(
                '✅ $ticketNo (${r.order!.netTotal.toStringAsFixed(0)} MRU) déduit du compte Fournisseur ${selSupplier.name} (401).',
              );
            }
          }

          return Focus(
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              final alt = HardwareKeyboard.instance.isAltPressed;
              if ((lk == LogicalKeyboardKey.arrowRight ||
                      pk == PhysicalKeyboardKey.arrowRight ||
                      lk == LogicalKeyboardKey.arrowLeft ||
                      pk == PhysicalKeyboardKey.arrowLeft) &&
                  (searchCtrl.text.isEmpty || alt)) {
                final delta = (lk == LogicalKeyboardKey.arrowRight ||
                        pk == PhysicalKeyboardKey.arrowRight)
                    ? 1
                    : -1;
                setDlg(() {
                  modeTab = (modeTab + delta + 3) % 3;
                  err = null;
                  if (modeTab == 0 && clients.isNotEmpty) {
                    selectedClientId ??= clients.first.id;
                  } else if (modeTab == 1 && emps.isNotEmpty) {
                    selectedEmpId ??= emps.first.id;
                  } else if (modeTab == 2 && suppliers.isNotEmpty) {
                    selectedSupplierId ??= suppliers.first.id;
                  }
                });
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowDown ||
                  pk == PhysicalKeyboardKey.arrowDown) {
                if (modeTab == 0 && clients.isNotEmpty) {
                  final idx =
                      clients.indexWhere((c) => c.id == selectedClientId);
                  final next = (idx < 0 ? 0 : (idx + 1) % clients.length);
                  setDlg(() {
                    selectedClientId = clients[next].id;
                    err = null;
                  });
                } else if (modeTab == 1 && emps.isNotEmpty) {
                  final idx = emps.indexWhere((e) => e.id == selectedEmpId);
                  final next = (idx < 0 ? 0 : (idx + 1) % emps.length);
                  setDlg(() {
                    selectedEmpId = emps[next].id;
                    err = null;
                  });
                } else if (modeTab == 2 && suppliers.isNotEmpty) {
                  final idx =
                      suppliers.indexWhere((s) => s.id == selectedSupplierId);
                  final next = (idx < 0 ? 0 : (idx + 1) % suppliers.length);
                  setDlg(() {
                    selectedSupplierId = suppliers[next].id;
                    err = null;
                  });
                }
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowUp ||
                  pk == PhysicalKeyboardKey.arrowUp) {
                if (modeTab == 0 && clients.isNotEmpty) {
                  final idx =
                      clients.indexWhere((c) => c.id == selectedClientId);
                  final prev = idx <= 0 ? clients.length - 1 : idx - 1;
                  setDlg(() {
                    selectedClientId = clients[prev].id;
                    err = null;
                  });
                } else if (modeTab == 1 && emps.isNotEmpty) {
                  final idx = emps.indexWhere((e) => e.id == selectedEmpId);
                  final prev = idx <= 0 ? emps.length - 1 : idx - 1;
                  setDlg(() {
                    selectedEmpId = emps[prev].id;
                    err = null;
                  });
                } else if (modeTab == 2 && suppliers.isNotEmpty) {
                  final idx =
                      suppliers.indexWhere((s) => s.id == selectedSupplierId);
                  final prev = idx <= 0 ? suppliers.length - 1 : idx - 1;
                  setDlg(() {
                    selectedSupplierId = suppliers[prev].id;
                    err = null;
                  });
                }
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.enter ||
                  lk == LogicalKeyboardKey.numpadEnter ||
                  pk == PhysicalKeyboardKey.enter ||
                  pk == PhysicalKeyboardKey.numpadEnter) {
                submitTransfer();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: p.surface,
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740, maxHeight: 580),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.swap_horiz_rounded,
                            color: Color(0xFF7C3AED), size: 24),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Transfert Compte Client (411) · Employé (421) · Fournisseur (401)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15.5,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                'Remise Privilège appliquée automatiquement · Ticket : ${_netTotal.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close_rounded, color: p.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Switch Tabs: Client (411) vs Employé (421) vs Fournisseur (401)
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: modeTab == 0,
                            label: Center(
                              child: Text(
                                '👤 Client 411 (${store.karniCustomers.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                            onSelected: (_) => setDlg(() {
                              modeTab = 0;
                              err = null;
                            }),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: modeTab == 1,
                            label: Center(
                              child: Text(
                                '👷 Employé 421 (${store.payrollEmployees.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                            onSelected: (_) => setDlg(() {
                              modeTab = 1;
                              err = null;
                            }),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: modeTab == 2,
                            label: Center(
                              child: Text(
                                '🏭 Fourn. 401 (${store.restoSuppliers.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                            onSelected: (_) => setDlg(() {
                              modeTab = 2;
                              err = null;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      onChanged: (val) => setDlg(() {
                        final nq = val.trim().toLowerCase();
                        if (modeTab == 0) {
                          final filtered = store.karniCustomers.where((c) =>
                              !(c.id.startsWith('karni-emp-') &&
                                  c.balanceDueMru.abs() < 0.01 &&
                                  c.prepaidBalanceMru.abs() < 0.01) &&
                              (nq.isEmpty ||
                                  c.name.toLowerCase().contains(nq) ||
                                  c.phone.toLowerCase().contains(nq) ||
                                  c.accountRef.toLowerCase().contains(nq)));
                          if (filtered.isNotEmpty) {
                            selectedClientId = filtered.first.id;
                          }
                        } else if (modeTab == 1) {
                          final filtered = store.payrollEmployees.where((e) =>
                              nq.isEmpty ||
                              e.name.toLowerCase().contains(nq) ||
                              e.roleLabel.toLowerCase().contains(nq));
                          if (filtered.isNotEmpty) {
                            selectedEmpId = filtered.first.id;
                          }
                        } else {
                          final filtered = store.restoSuppliers.where((s) =>
                              nq.isEmpty ||
                              s.name.toLowerCase().contains(nq) ||
                              s.phone.toLowerCase().contains(nq) ||
                              s.category.toLowerCase().contains(nq) ||
                              store.supplierAccountRef(s).toLowerCase().contains(nq));
                          if (filtered.isNotEmpty) {
                            selectedSupplierId = filtered.first.id;
                          }
                        }
                      }),
                      onSubmitted: (_) => submitTransfer(),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        hintText:
                            'Rechercher par nom, téléphone ou code... (← → onglet · ↑ ↓ choisir · Entrée ↵)',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: modeTab == 0
                          ? (clients.isEmpty
                              ? Center(
                                  child: Text(
                                    'Aucun compte client. Créez-en dans Back-Office ERP → Clients & Karni.',
                                    style: TextStyle(
                                        color: p.textMuted, fontSize: 12),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: clients.length,
                                  separatorBuilder: (_, __) =>
                                      Divider(height: 1, color: p.border),
                                  itemBuilder: (_, i) {
                                    final c = clients[i];
                                    final vip = store.privilegeCardForCustomer(c);
                                    final isSel = selectedClientId == c.id;
                                    return ListTile(
                                      dense: true,
                                      selected: isSel,
                                      selectedTileColor:
                                          p.primary.withValues(alpha: 0.12),
                                      onTap: () => setDlg(() {
                                        selectedClientId = c.id;
                                        err = null;
                                      }),
                                      leading: Icon(
                                        isSel
                                            ? Icons.radio_button_checked_rounded
                                            : Icons.radio_button_off_rounded,
                                        color:
                                            isSel ? p.primary : p.textMuted,
                                      ),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              c.name,
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  color: p.textPrimary),
                                            ),
                                          ),
                                          if (vip != null &&
                                              vip.discountPercent > 0)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.amber
                                                    .withValues(alpha: 0.2),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                '⭐ VIP -${vip.discountPercent.toStringAsFixed(0)}%',
                                                style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w900,
                                                    color: Color(0xFFD97706)),
                                              ),
                                            ),
                                        ],
                                      ),
                                      subtitle: Text(
                                        '${c.accountRef} · ${c.phone} · Solde : ${c.formattedSignedBalance}',
                                        style: TextStyle(
                                            fontSize: 11, color: p.textMuted),
                                      ),
                                    );
                                  },
                                ))
                          : (modeTab == 1
                              ? (emps.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Aucun employé configuré dans Back-Office ERP → Finance (Paie).',
                                        style: TextStyle(
                                            color: p.textMuted, fontSize: 12),
                                      ),
                                    )
                                  : Column(
                                  children: [
                                    Expanded(
                                      child: ListView.separated(
                                        itemCount: emps.length,
                                        separatorBuilder: (_, __) =>
                                            Divider(height: 1, color: p.border),
                                        itemBuilder: (_, i) {
                                          final e = emps[i];
                                          final vip =
                                              store.privilegeCardForEmployee(e);
                                          final isSel = selectedEmpId == e.id;
                                          return ListTile(
                                            dense: true,
                                            selected: isSel,
                                            selectedTileColor: p.primary
                                                .withValues(alpha: 0.12),
                                            onTap: () => setDlg(() {
                                              selectedEmpId = e.id;
                                              err = null;
                                            }),
                                            leading: Icon(
                                              isSel
                                                  ? Icons
                                                      .radio_button_checked_rounded
                                                  : Icons
                                                      .radio_button_off_rounded,
                                              color: isSel
                                                  ? p.primary
                                                  : p.textMuted,
                                            ),
                                            title: Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${e.name} (${e.roleLabel})',
                                                    style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: p.textPrimary),
                                                  ),
                                                ),
                                                if (vip != null &&
                                                    vip.discountPercent > 0)
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: Colors.amber
                                                          .withValues(
                                                              alpha: 0.2),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      '⭐ -${vip.discountPercent.toStringAsFixed(0)}%',
                                                      style: const TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: Color(
                                                              0xFFD97706)),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            subtitle: Text(
                                              'Dispo mois : ${e.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: p.textMuted),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        ChoiceChip(
                                          label: const Text('Retenue Mois'),
                                          selected: !installmentMode,
                                          onSelected: (_) => setDlg(
                                              () => installmentMode = false),
                                        ),
                                        const SizedBox(width: 6),
                                        ChoiceChip(
                                          label: const Text('Échelonnement'),
                                          selected: installmentMode,
                                          onSelected: (_) => setDlg(
                                              () => installmentMode = true),
                                        ),
                                        if (installmentMode) ...[
                                          const SizedBox(width: 8),
                                          DropdownButton<int>(
                                            value: installmentMonths,
                                            isDense: true,
                                            items: [2, 3, 4, 6]
                                                .map((m) => DropdownMenuItem(
                                                      value: m,
                                                      child: Text('$m mois'),
                                                    ))
                                                .toList(),
                                            onChanged: (v) {
                                              if (v != null) {
                                                setDlg(() =>
                                                    installmentMonths = v);
                                              }
                                            },
                                          ),
                                        ],
                                        if (installmentMode ||
                                            empExceedsMonth) ...[
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: TextField(
                                              controller: pinCtrl,
                                              obscureText: true,
                                              keyboardType:
                                                  TextInputType.number,
                                              decoration: const InputDecoration(
                                                labelText: 'PIN Gérant',
                                                isDense: true,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ))
                              : (suppliers.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Aucun fournisseur (401). Créez-en dans Back-Office ERP → Fournisseurs & Achats.',
                                        style: TextStyle(
                                            color: p.textMuted, fontSize: 12),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: suppliers.length,
                                      separatorBuilder: (_, __) =>
                                          Divider(height: 1, color: p.border),
                                      itemBuilder: (_, i) {
                                        final s = suppliers[i];
                                        final isSel =
                                            selectedSupplierId == s.id;
                                        final due = store
                                            .effectiveSupplierBalanceDueMru(s);
                                        final dueTxt = due > 0.01
                                            ? 'Dû : ${due.toStringAsFixed(0)} MRU'
                                            : (due < -0.01
                                                ? 'Avance : ${(-due).toStringAsFixed(0)} MRU'
                                                : 'Soldé (0 MRU)');
                                        return ListTile(
                                          dense: true,
                                          selected: isSel,
                                          selectedTileColor:
                                              const Color(0xFF0D9488)
                                                  .withValues(alpha: 0.14),
                                          onTap: () => setDlg(() {
                                            selectedSupplierId = s.id;
                                            err = null;
                                          }),
                                          leading: Icon(
                                            isSel
                                                ? Icons
                                                    .radio_button_checked_rounded
                                                : Icons
                                                    .radio_button_off_rounded,
                                            color: isSel
                                                ? const Color(0xFF0D9488)
                                                : p.textMuted,
                                          ),
                                          title: Text(
                                            '${store.supplierAccountRef(s)} · ${s.name}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800),
                                          ),
                                          subtitle: Text(
                                            '${s.category}${s.phone.isNotEmpty ? ' · ${s.phone}' : ''} · $dueTxt',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted),
                                          ),
                                        );
                                      },
                                    ))),
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        err!,
                        style: TextStyle(
                            color: p.danger,
                            fontWeight: FontWeight.w800,
                            fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Annuler'),
                        ),
                        const SizedBox(width: 8),
                        if (modeTab == 0)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: selClient == null
                                ? null
                                : () {
                                    final checkErr =
                                        store.validateCustomerAccountCharge(
                                            selClient, clientNetPreview);
                                    if (checkErr != null) {
                                      setDlg(() => err = checkErr);
                                      return;
                                    }
                                    final ticketNo = _mkt.nextTicketNumberForActiveTerminal();
                                    final summary = _cart.map((l) {
                                      final b =
                                          l.displayBreakdown(forTicket: true);
                                      return '${b.qtyLabel} ${b.designation}';
                                    }).take(3).join(' + ');
                                    store.prepareSyntheticActiveOrder(
                                      ticketNumber: ticketNo,
                                      itemLabel: summary,
                                      amountMru: clientNetPreview,
                                    );
                                    final finalNet = clientNetPreview;
                                    final closed = store.completeCheckout([
                                      PaymentEntry(
                                        method: PaymentMethod.karni,
                                        amountMru: finalNet,
                                        karniCustomerId: selClient.id,
                                      ),
                                    ]);
                                    if (closed == null) {
                                      setDlg(() => err =
                                          store.lastCheckoutError ??
                                              'Erreur transfert compte.');
                                      return;
                                    }
                                    finalizeMarketStockAndClear(
                                      ticketNo,
                                      'Client ${selClient.name} (411)',
                                      closed.netTotal,
                                    );
                                    Navigator.of(ctx).pop();
                                    _toast(
                                      '✅ $ticketNo (${closed.netTotal.toStringAsFixed(0)} MRU) transféré sur ${selClient.name}${clientVipPct > 0 ? ' (Remise VIP -${clientVipPct.toStringAsFixed(0)}%)' : ''}.',
                                    );
                                  },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              clientVipPct > 0
                                  ? 'Imputer (${clientNetPreview.toStringAsFixed(0)} MRU · -${clientVipPct.toStringAsFixed(0)}%)'
                                  : 'Imputer sur Compte (${clientNetPreview.toStringAsFixed(0)} MRU)',
                            ),
                          )
                        else if (modeTab == 1)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF7C3AED),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: selEmp == null
                                ? null
                                : () {
                                    final ticketNo = _mkt.nextTicketNumberForActiveTerminal();
                                    final summary = _cart.map((l) {
                                      final b =
                                          l.displayBreakdown(forTicket: true);
                                      return '${b.qtyLabel} ${b.designation}';
                                    }).take(3).join(' + ');
                                    store.prepareSyntheticActiveOrder(
                                      ticketNumber: ticketNo,
                                      itemLabel: summary,
                                      amountMru: empNetPreview,
                                    );
                                    final r =
                                        store.checkoutOrderOnEmployeeAccount(
                                      employeeId: selEmp.id,
                                      installmentMode: installmentMode,
                                      installmentMonths: installmentMonths,
                                      managerPin: pinCtrl.text.trim(),
                                      applyPrivilegeDiscount: false,
                                    );
                                    if (r.error != null || r.order == null) {
                                      setDlg(() => err = r.error ??
                                          'Erreur transfert employé.');
                                      return;
                                    }
                                    finalizeMarketStockAndClear(
                                      ticketNo,
                                      'Employé ${selEmp.name} (421)',
                                      r.order!.netTotal,
                                    );
                                    Navigator.of(ctx).pop();
                                    _toast(
                                      '✅ $ticketNo (${r.order!.netTotal.toStringAsFixed(0)} MRU) imputé sur salaire ${selEmp.name}${empVipPct > 0 ? ' (-${empVipPct.toStringAsFixed(0)}%)' : ''}.',
                                    );
                                  },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              empVipPct > 0
                                  ? 'Imputer Salaire (${empNetPreview.toStringAsFixed(0)} MRU · -${empVipPct.toStringAsFixed(0)}%)'
                                  : 'Imputer Salaire (${empNetPreview.toStringAsFixed(0)} MRU)',
                            ),
                          )
                        else
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: selSupplier == null
                                ? null
                                : () {
                                    final ticketNo =
                                        _mkt.nextTicketNumberForActiveTerminal();
                                    final summary = _cart.map((l) {
                                      final b =
                                          l.displayBreakdown(forTicket: true);
                                      return '${b.qtyLabel} ${b.designation}';
                                    }).take(3).join(' + ');
                                    store.prepareSyntheticActiveOrder(
                                      ticketNumber: ticketNo,
                                      itemLabel: summary,
                                      amountMru: _netTotal,
                                    );
                                    final r =
                                        store.checkoutOrderOnSupplierAccount(
                                      supplierId: selSupplier.id,
                                    );
                                    if (r.error != null || r.order == null) {
                                      setDlg(() => err = r.error ??
                                          'Erreur transfert fournisseur.');
                                      return;
                                    }
                                    finalizeMarketStockAndClear(
                                      ticketNo,
                                      'Fournisseur ${selSupplier.name} (401)',
                                      r.order!.netTotal,
                                    );
                                    Navigator.of(ctx).pop();
                                    _toast(
                                      '✅ $ticketNo (${r.order!.netTotal.toStringAsFixed(0)} MRU) déduit du compte Fournisseur ${selSupplier.name} (401).',
                                    );
                                  },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              'Déduire Fourn. 401 (${_netTotal.toStringAsFixed(0)} MRU)',
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    pinCtrl.dispose();
    _scanFocus.requestFocus();
  }

  Future<void> _openDiscountDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final selLine = _selectedLine;
    bool isLineScope = false; // false = Globale Ticket, true = Article sélectionné
    bool isFixedMru = _discountFixedMru > 0.001;
    final ctrl = TextEditingController(
      text: isFixedMru
          ? _discountFixedMru.toStringAsFixed(0)
          : (_discountPercent > 0 ? _discountPercent.toStringAsFixed(0) : ''),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final presets = isFixedMru ? [0, 10, 20, 50, 100, 200] : [0, 5, 10, 15, 20];
          void applyValue(double raw) {
            final v = raw < 0 ? 0.0 : raw;
            setState(() {
              if (isLineScope && selLine != null) {
                if (!selLine.isDiscountAllowed) {
                  _toast(
                    selLine.isWholesaleOrPackTier
                        ? '⛔ Remise interdite en tarif Gros / 1/2 Gros / Carton-Pack (${selLine.article.nameFr}).'
                        : '⛔ Remise non autorisée sur ${selLine.article.nameFr}.',
                    isError: true,
                  );
                  return;
                }
                if (isFixedMru) {
                  selLine.lineDiscountFixedMru =
                      v.clamp(0.0, selLine.lineGrossTtc);
                  selLine.lineDiscountPercent = 0.0;
                } else {
                  selLine.lineDiscountPercent = v.clamp(0.0, 100.0);
                  selLine.lineDiscountFixedMru = 0.0;
                }
              } else {
                if (isFixedMru) {
                  _discountFixedMru = v.clamp(0.0, _afterPromoTtc);
                  _discountPercent = 0.0;
                } else {
                  _discountPercent = v.clamp(0.0, 100.0);
                  _discountFixedMru = 0.0;
                }
              }
            });
            Navigator.of(ctx).pop();
          }

          return Focus(
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              if (lk == LogicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowRight) {
                final cur = int.tryParse(ctrl.text.trim()) ?? -1;
                final idx = presets.indexOf(cur);
                final next = presets[(idx + 1) % presets.length];
                setDlg(() => ctrl.text = '$next');
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowLeft) {
                final cur = int.tryParse(ctrl.text.trim()) ?? -1;
                final idx = presets.indexOf(cur);
                final prev = idx <= 0
                    ? presets.last
                    : presets[idx - 1];
                setDlg(() => ctrl.text = '$prev');
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowUp ||
                  lk == LogicalKeyboardKey.arrowDown) {
                setDlg(() {
                  isFixedMru = !isFixedMru;
                  ctrl.clear();
                });
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: AlertDialog(
            backgroundColor: p.surface,
            title: const Text('🏷️ Remise (← → préréglages · ↑ ↓ %/MRU · Entrée ↵)'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Scope Toggle: Globale vs Article
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: !isLineScope,
                          label: const Center(
                            child: Text('Ticket Global',
                                style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                          onSelected: (_) => setDlg(() {
                            isLineScope = false;
                            isFixedMru = _discountFixedMru > 0.001;
                            ctrl.text = isFixedMru
                                ? _discountFixedMru.toStringAsFixed(0)
                                : (_discountPercent > 0
                                    ? _discountPercent.toStringAsFixed(0)
                                    : '');
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: isLineScope,
                          label: Center(
                            child: Text(
                              selLine != null
                                  ? 'Article : ${selLine.article.nameFr}'
                                  : 'Par Article',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          onSelected: selLine == null
                              ? null
                              : (_) => setDlg(() {
                                    isLineScope = true;
                                    isFixedMru =
                                        selLine.lineDiscountFixedMru > 0.001;
                                    ctrl.text = isFixedMru
                                        ? selLine.lineDiscountFixedMru
                                            .toStringAsFixed(0)
                                        : (selLine.lineDiscountPercent > 0
                                            ? selLine.lineDiscountPercent
                                                .toStringAsFixed(0)
                                            : '');
                                  }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Mode Toggle: % vs Montant MRU
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: !isFixedMru,
                          label: const Center(
                            child: Text('Pourcentage (%)',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          onSelected: (_) => setDlg(() {
                            isFixedMru = false;
                            ctrl.clear();
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: isFixedMru,
                          label: const Center(
                            child: Text('Montant Fixe (MRU)',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          onSelected: (_) => setDlg(() {
                            isFixedMru = true;
                            ctrl.clear();
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: isFixedMru
                          ? 'Montant de la remise (MRU)'
                          : 'Pourcentage de remise (%)',
                      suffixText: isFixedMru ? 'MRU' : '%',
                      isDense: true,
                    ),
                    onSubmitted: (txt) => applyValue(
                        double.tryParse(txt.replaceAll(',', '.').trim()) ?? 0),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets
                        .map((val) => ActionChip(
                              label: Text(isFixedMru ? '$val MRU' : '$val%'),
                              onPressed: () => applyValue(val.toDouble()),
                            ))
                        .toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler')),
              FilledButton(
                onPressed: () => applyValue(
                    double.tryParse(ctrl.text.replaceAll(',', '.').trim()) ??
                        0),
                child: const Text('Appliquer ↵'),
              ),
            ],
          ),
          );
        },
      ),
    );
    ctrl.dispose();
    _scanFocus.requestFocus();
  }

  /// Multi-Règlement Market (Paiement Mixte : Espèces + 1 ou plusieurs portefeuilles)
  /// Identique au flux Resto, avec affichage automatique du QR sur l'Écran Client pour chaque tranche Wallet.
  Future<void> _openMultiPaymentDialog() async {
    if (_cart.isEmpty) {
      _toast('Panier vide — scannez un article.', isError: true);
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    final total = _netTotal;
    final methods = <String>[
      'Espèces',
      'Bankily',
      'Sedad',
      'Masrivi',
      'BIM-Bank',
      for (final w in widget.store.activeWallets)
        if (!['bankily', 'sedad', 'masrivi', 'masrvi', 'bimbank', 'bim-bank']
            .contains(w.trim().toLowerCase()))
          w,
      'Carte Bancaire (TPE)',
      'Chèque',
      'Virement Bancaire',
    ];

    String selectedMethod = 'Espèces';
    final amountCtrl = TextEditingController(text: total.toStringAsFixed(0));
    final refCtrl = TextEditingController();
    final multiFocus = FocusNode();
    final amountFocus = FocusNode();
    final refFocus = FocusNode();
    final entries = <({String label, double amountMru, String? reference})>[];
    String? errorMsg;

    bool isWalletMethod(String m) {
      final low = m.toLowerCase();
      return !low.contains('esp') &&
          !low.contains('chèque') &&
          !low.contains('virement') &&
          !low.contains('karni');
    }

    void broadcastForSelected(String m, double amt) {
      if (isWalletMethod(m) && amt > 0) {
        _cfdShowingQr = true;
        widget.store.broadcastCustomerDisplayWalletQr(
          walletCode: _normalizeWalletQrCode(m),
          walletLabel: m,
          amountMru: amt,
        );
      } else {
        _cfdShowingQr = false;
        _syncMarketCfdCart(force: true);
      }
    }

    final result = await showDialog<
        List<({String label, double amountMru, String? reference})>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final paidSoFar = entries.fold<double>(0.0, (s, e) => s + e.amountMru);
          final remaining = (total - paidSoFar) > 0 ? (total - paidSoFar) : 0.0;
          final changeDue = (paidSoFar - total) > 0 ? (paidSoFar - total) : 0.0;

          void addTranche() {
            final amt =
                double.tryParse(amountCtrl.text.trim().replaceAll(',', '.')) ??
                    0.0;
            if (amt <= 0) {
              setD(() => errorMsg = 'Montant invalide (> 0 MRU requis).');
              return;
            }
            setD(() {
              errorMsg = null;
              entries.add((
                label: selectedMethod,
                amountMru: amt,
                reference: refCtrl.text.trim().isEmpty
                    ? null
                    : refCtrl.text.trim(),
              ));
              refCtrl.clear();
              final newPaid =
                  entries.fold<double>(0.0, (s, e) => s + e.amountMru);
              final newRem = (total - newPaid) > 0 ? (total - newPaid) : 0.0;
              amountCtrl.text = newRem > 0 ? newRem.toStringAsFixed(0) : '0';
              if (newRem > 0 && selectedMethod == 'Espèces') {
                selectedMethod = 'Bankily';
                broadcastForSelected(selectedMethod, newRem);
              } else if (newRem <= 0) {
                _cfdShowingQr = false;
                _syncMarketCfdCart(force: true);
              } else {
                broadcastForSelected(selectedMethod, newRem);
              }
            });
          }

          void selectMethodByDelta(int delta) {
            if (methods.isEmpty) return;
            final cur = methods.indexOf(selectedMethod);
            final next =
                ((cur < 0 ? 0 : cur) + delta + methods.length) % methods.length;
            final m = methods[next];
            setD(() => selectedMethod = m);
            final curAmt =
                double.tryParse(amountCtrl.text.trim().replaceAll(',', '.')) ??
                    remaining;
            broadcastForSelected(m, curAmt > 0 ? curAmt : remaining);
          }

          return Focus(
            focusNode: multiFocus,
            autofocus: true,
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop(null);
                return KeyEventResult.handled;
              }
              final alt = HardwareKeyboard.instance.isAltPressed;
              final inRef = refFocus.hasFocus;
              if (!inRef || alt) {
                if (lk == LogicalKeyboardKey.arrowRight ||
                    pk == PhysicalKeyboardKey.arrowRight) {
                  selectMethodByDelta(1);
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowLeft ||
                    pk == PhysicalKeyboardKey.arrowLeft) {
                  selectMethodByDelta(-1);
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowDown ||
                    pk == PhysicalKeyboardKey.arrowDown) {
                  if (!amountFocus.hasFocus) {
                    amountFocus.requestFocus();
                    amountCtrl.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: amountCtrl.text.length,
                    );
                  } else {
                    selectMethodByDelta(6);
                  }
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowUp ||
                    pk == PhysicalKeyboardKey.arrowUp) {
                  selectMethodByDelta(-6);
                  return KeyEventResult.handled;
                }
              }
              if (lk == LogicalKeyboardKey.enter ||
                  lk == LogicalKeyboardKey.numpadEnter ||
                  pk == PhysicalKeyboardKey.enter ||
                  pk == PhysicalKeyboardKey.numpadEnter) {
                if (entries.isNotEmpty && remaining <= 0.01) {
                  Navigator.of(ctx).pop(entries);
                } else {
                  addTranche();
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: p.surface,
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680, maxHeight: 640),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.call_split_rounded,
                              color: Color(0xFF10B981), size: 22),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Multi-Règlement Market (Paiement Mixte)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                'Espèces + Portefeuilles ou plusieurs portefeuilles · QR automatique sur Écran Client',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () {
                            widget.store.openCustomerDisplay();
                            final curAmt = double.tryParse(amountCtrl.text
                                    .trim()
                                    .replaceAll(',', '.')) ??
                                remaining;
                            Future<void>.delayed(
                                const Duration(milliseconds: 350), () {
                              broadcastForSelected(selectedMethod, curAmt);
                            });
                          },
                          icon: const Icon(Icons.tv_rounded, size: 16),
                          label: const Text('Écran Client'),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(null),
                          icon: Icon(Icons.close_rounded, color: p.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // 3 compteurs clés : Net / Déjà réglé / Reste (ou Rendu)
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.surfaceAlt,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.border),
                            ),
                            child: Column(
                              children: [
                                Text('TOTAL NET',
                                    style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: p.textMuted)),
                                Text('${total.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.45)),
                            ),
                            child: Column(
                              children: [
                                const Text('DÉJÀ RÉGLÉ',
                                    style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF059669))),
                                Text('${paidSoFar.toStringAsFixed(0)} MRU',
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF059669))),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: (remaining > 0
                                      ? const Color(0xFFF59E0B)
                                      : const Color(0xFF0EA5E9))
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: remaining > 0
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF0EA5E9),
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  remaining > 0
                                      ? 'RESTE À PAYER'
                                      : 'RENDU MONNAIE',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: remaining > 0
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF0284C7),
                                  ),
                                ),
                                Text(
                                  '${(remaining > 0 ? remaining : changeDue).toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: remaining > 0
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF0284C7),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('1. Choisir le mode de cette tranche :',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: p.textMuted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: methods.map((m) {
                        final active = selectedMethod == m;
                        return ChoiceChip(
                          showCheckmark: false,
                          selected: active,
                          selectedColor: p.primary,
                          backgroundColor: p.surfaceAlt,
                          side:
                              BorderSide(color: active ? p.primary : p.border),
                          label: Text(
                            m,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: active ? Colors.white : p.textPrimary,
                            ),
                          ),
                          onSelected: (_) {
                            setD(() => selectedMethod = m);
                            final curAmt = double.tryParse(amountCtrl.text
                                    .trim()
                                    .replaceAll(',', '.')) ??
                                remaining;
                            broadcastForSelected(
                                m, curAmt > 0 ? curAmt : remaining);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: amountCtrl,
                            focusNode: amountFocus,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w900),
                            onChanged: (val) {
                              final v = double.tryParse(
                                      val.trim().replaceAll(',', '.')) ??
                                  0.0;
                              if (isWalletMethod(selectedMethod) && v > 0) {
                                broadcastForSelected(selectedMethod, v);
                              }
                            },
                            onSubmitted: (_) => addTranche(),
                            decoration: InputDecoration(
                              labelText: 'Montant tranche (MRU)',
                              filled: true,
                              fillColor: p.surfaceAlt,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: refCtrl,
                            focusNode: refFocus,
                            onSubmitted: (_) {
                              if (entries.isNotEmpty && remaining <= 0.01) {
                                Navigator.of(ctx).pop(entries);
                              } else {
                                addTranche();
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'Réf. / Tél (optionnel)',
                              filled: true,
                              fillColor: p.surfaceAlt,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: p.primary,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: addTranche,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Ajouter',
                                style: TextStyle(fontWeight: FontWeight.w900)),
                          ),
                        ),
                      ],
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 6),
                      Text(errorMsg!,
                          style: const TextStyle(
                              color: Color(0xFFDC2626),
                              fontSize: 12,
                              fontWeight: FontWeight.w800)),
                    ],
                    const SizedBox(height: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: entries.isEmpty
                            ? Center(
                                child: Text(
                                  'Ajoutez une première tranche (ex: 500 MRU Espèces puis le reste en Bankily / Sedad).',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      fontSize: 12, color: p.textMuted),
                                ),
                              )
                            : ListView.separated(
                                itemCount: entries.length,
                                separatorBuilder: (_, __) =>
                                    const Divider(height: 8),
                                itemBuilder: (_, i) {
                                  final e = entries[i];
                                  return Row(
                                    children: [
                                      CircleAvatar(
                                        radius: 12,
                                        backgroundColor: p.primary
                                            .withValues(alpha: 0.16),
                                        child: Text('${i + 1}',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w900,
                                                color: p.primary)),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${e.label}${e.reference != null ? ' (${e.reference})' : ''}',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: p.textPrimary),
                                        ),
                                      ),
                                      Text(
                                        '${e.amountMru.toStringAsFixed(0)} MRU',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 14,
                                            color: Color(0xFF059669)),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          setD(() {
                                            entries.removeAt(i);
                                            final np = entries.fold<double>(
                                                0.0, (s, x) => s + x.amountMru);
                                            final nr = (total - np) > 0
                                                ? (total - np)
                                                : 0.0;
                                            amountCtrl.text =
                                                nr.toStringAsFixed(0);
                                          });
                                        },
                                        icon: const Icon(Icons.close_rounded,
                                            size: 16,
                                            color: Color(0xFFDC2626)),
                                      ),
                                    ],
                                  );
                                },
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(null),
                          child: const Text('Annuler'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                          ),
                          onPressed: (entries.isNotEmpty && remaining <= 0.01)
                              ? () => Navigator.of(ctx).pop(entries)
                              : null,
                          icon: const Icon(Icons.check_circle_rounded, size: 18),
                          label: Text(
                            remaining > 0.01
                                ? 'Il reste ${remaining.toStringAsFixed(0)} MRU'
                                : 'Valider l’encaissement Mixte [Entrée]',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ),
          );
        },
      ),
    );

    amountCtrl.dispose();
    refCtrl.dispose();
    multiFocus.dispose();
    amountFocus.dispose();
    refFocus.dispose();

    if (result != null && result.isNotEmpty) {
      final summaryMode = result
          .map((e) => '${e.label} (${e.amountMru.toStringAsFixed(0)})')
          .join(' + ');
      await _completeMarketCheckout(
        summaryMode,
        splitPayments: result,
      );
    } else {
      _cfdShowingQr = false;
      _syncMarketCfdCart(force: true);
    }
  }

  /// Étape 1 Écran Client (Double Affichage) :
  /// Dès sélection du mode de règlement (Bankily, Sedad, Masrivi, BIM-Bank...),
  /// affiche immédiatement le QR Code + Montant sur l'écran client arrière AVANT validation.
  Future<void> _initiateMarketWalletCheckout(String paymentMethodLabel) async {
    if (_cart.isEmpty) {
      _toast('Panier vide — scannez un article.', isError: true);
      return;
    }
    final total = _netTotal;
    final walletCode = _normalizeWalletQrCode(paymentMethodLabel);
    final cfg = widget.store.walletMerchantQr[walletCode] ?? const <String, String>{};
    final accNum = (cfg['accountNumber'] ?? '').trim();

    _cfdShowingQr = true;
    widget.store.broadcastCustomerDisplayWalletQr(
      walletCode: walletCode,
      walletLabel: paymentMethodLabel,
      amountMru: total,
    );

    if (!mounted) return;
    final p = FullTekThemes.paletteOf(context);
    int focusedBtn = 2; // 0 = Écran Client, 1 = Annuler, 2 = Valider (par défaut)
    final qrDlgFocus = FocusNode();
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void openCfd() {
            widget.store.openCustomerDisplay();
            Future<void>.delayed(const Duration(milliseconds: 350), () {
              if (_cfdShowingQr) {
                widget.store.broadcastCustomerDisplayWalletQr(
                  walletCode: walletCode,
                  walletLabel: paymentMethodLabel,
                  amountMru: total,
                );
              }
            });
          }

          return Focus(
            focusNode: qrDlgFocus,
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.arrowRight ||
                  key == LogicalKeyboardKey.tab) {
                setDlg(() => focusedBtn = (focusedBtn + 1) % 3);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.arrowLeft) {
                setDlg(() => focusedBtn = (focusedBtn - 1 + 3) % 3);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.escape) {
                Navigator.of(ctx).pop(false);
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter ||
                  key == LogicalKeyboardKey.space) {
                if (focusedBtn == 0) {
                  openCfd();
                } else if (focusedBtn == 1) {
                  Navigator.of(ctx).pop(false);
                } else {
                  Navigator.of(ctx).pop(true);
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: AlertDialog(
              backgroundColor: p.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.qr_code_2_rounded,
                        color: Color(0xFF10B981), size: 24),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Règlement $paymentMethodLabel',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'QR Code affiché sur l’Écran Client (2e écran)',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 410,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.45)),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'MONTANT À SCANNER & PAYER',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${total.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF10B981),
                            ),
                          ),
                          if (accNum.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Compte marchand : $accNum',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    PayBridgeLiveBanner(
                      store: widget.store,
                      walletCode: walletCode,
                      expectedAmountMru: total,
                      onConfirmMatch: (ev) async {
                        final ticketCode =
                            '${_mkt.activeTerminal.code}-${_mkt.activeTerminal.nextTicketSeq}';
                        final ok = await PayBridgeService.claimEvent(
                          widget.store,
                          eventId: ev.id,
                          ticketNumber: ticketCode,
                          claimedBy:
                              widget.store.currentStaff?.name ?? 'Caisse Market',
                        );
                        if (!ctx.mounted) return;
                        if (!ok) {
                          _toast(
                            '⚠️ Ce paiement a déjà été validé sur un autre ticket.',
                            isError: true,
                          );
                          return;
                        }
                        Navigator.of(ctx).pop(true);
                      },
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.tv_rounded,
                              size: 18, color: Color(0xFF0EA5E9)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Le client scanne le QR Code sur l’écran arrière et effectue le paiement. Appuyez sur [Entrée] pour valider.',
                              style:
                                  TextStyle(fontSize: 12, color: p.textPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '⌨️ ←→ Choisir · Entrée Confirmer · Échap Annuler',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    side: focusedBtn == 0
                        ? BorderSide(color: p.primary, width: 2)
                        : null,
                    backgroundColor: focusedBtn == 0
                        ? p.primary.withValues(alpha: 0.12)
                        : null,
                  ),
                  onPressed: openCfd,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Écran Client'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    side: focusedBtn == 1
                        ? BorderSide(color: p.danger, width: 2)
                        : null,
                    backgroundColor: focusedBtn == 1
                        ? p.danger.withValues(alpha: 0.12)
                        : null,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Annuler'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    side: focusedBtn == 2
                        ? const BorderSide(color: Colors.white, width: 2.5)
                        : null,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: const Text('Valider l’encaissement [↵]'),
                ),
              ],
            ),
          );
        },
      ),
    );
    qrDlgFocus.dispose();

    if (confirmed == true) {
      await _completeMarketCheckout(paymentMethodLabel);
    } else {
      _cfdShowingQr = false;
      _syncMarketCfdCart(force: true);
    }
  }

  Future<void> _completeMarketCheckout(
    String paymentMethodLabel, {
    List<({String label, double amountMru, String? reference})>? splitPayments,
  }) async {
    if (_cart.isEmpty) {
      _toast('Panier vide — scannez un article.', isError: true);
      return;
    }
    final total = _netTotal;
    final splitPaidTotal = splitPayments == null
        ? 0.0
        : splitPayments.fold<double>(0.0, (s, e) => s + e.amountMru);

    // Contrôle strict anti-sous-paiement (identique à Resto) :
    if (splitPayments != null && splitPayments.isNotEmpty) {
      if (splitPaidTotal + 0.01 < total) {
        final missing = (total - splitPaidTotal).clamp(0.0, 1e12);
        _toast(
          '⛔ Montant insuffisant : ${splitPaidTotal.toStringAsFixed(0)} MRU reçu sur ${total.toStringAsFixed(0)} MRU (manque ${missing.toStringAsFixed(0)} MRU).',
          isError: true,
        );
        return;
      }
    } else if (paymentMethodLabel == 'Espèces' &&
        _tenderedCashMru > 0.01 &&
        _tenderedCashMru + 0.01 < total) {
      final missing = (total - _tenderedCashMru).clamp(0.0, 1e12);
      _toast(
        '⛔ Montant reçu insuffisant (${_tenderedCashMru.toStringAsFixed(0)} MRU < ${total.toStringAsFixed(0)} MRU — il manque ${missing.toStringAsFixed(0)} MRU). Utilisez « Mixte [F11] » pour un paiement partiel.',
        isError: true,
      );
      if (_mkt.isKeyboardMode) _cashReceivedFocus.requestFocus();
      return;
    }

    final ticketNo = _mkt.nextTicketNumberForActiveTerminal();
    final vat16 = _totalVat16;
    final ht = _totalHt;
    final discountAmt = _discountMru;
    final tendered = splitPayments != null && splitPayments.isNotEmpty
        ? splitPaidTotal
        : (paymentMethodLabel == 'Espèces' && _tenderedCashMru >= total
            ? _tenderedCashMru
            : total);
    final changeDue = (tendered - total).clamp(0.0, 1e12);

    // 1. M1 + M2 + M4: Deduct base-unit stock in FEFO order, log Stock Card movement & record line-level sales/margin analytics (exact pro-rata of final rounded net total so all PCs match to the exact MRU!)
    final subAfterPromos = _afterPromoTtc;
    final exactNetFactor =
        subAfterPromos > 0.001 ? (total / subAfterPromos) : 1.0;
    double runningAllocated = 0.0;
    final cartLen = _cart.length;
    final saleLineDiscounts = <double>[];
    final saleLinesPayload = _cart.asMap().entries.map((entry) {
      final idx = entry.key;
      final l = entry.value;
      final promoHit = _mkt.bestPromoForLine(
        article: l.article,
        qty: l.qty,
        unitPriceMru: l.effectiveUnitPriceMru,
        isPackaging: l.packaging != null,
        packMultiplier: l.packaging?.conversionFactor ?? 1.0,
      );
      final lineNetAfterPromo =
          (l.lineTotalTtc - (promoHit?.discountMru ?? 0.0)).clamp(0.0, 1e12);
      final finalLineTotal = (idx == cartLen - 1)
          ? (total - runningAllocated).clamp(0.0, 1e12)
          : (lineNetAfterPromo * exactNetFactor);
      runningAllocated += finalLineTotal;
      saleLineDiscounts.add((l.lineTotalTtc - finalLineTotal).clamp(0.0, 1e12));
      final finalUnit = l.qty > 0 ? finalLineTotal / l.qty : 0.0;
      return (
        articleId: l.article.id,
        qtySold: l.qty,
        baseUnitsQty: l.baseUnitsToDeduct,
        unitPriceTtcMru: finalUnit,
        lineTotalTtcMru: finalLineTotal,
      );
    }).toList();
    _mkt.deductStockForSaleLines(
      ticketNumber: ticketNo,
      paymentMethod: paymentMethodLabel,
      staffName: widget.store.currentStaff?.name ?? 'Caisse',
      lines: saleLinesPayload,
      lineDiscountsMru: saleLineDiscounts,
    );

    // 2. Record sale in PosStore so X/Z, Sales Journal, Financial Dashboard (Total Remises) & Cloud/LAN Sync stay 100% unified
    final effectiveTotalDiscountMru = (_grossTtc - total).clamp(0.0, 1e12);
    final summaryLabel = _cart.map((l) {
      final b = l.displayBreakdown(forTicket: true);
      return '${b.qtyLabel} ${b.designation}';
    }).take(3).join(' + ');
    widget.store.recordDirectServiceSale(
      serviceTag: 'MARKET',
      ticketId: ticketNo,
      itemLabel: summaryLabel,
      amountMru: total,
      paymentMethodLabel: paymentMethodLabel,
      quantity: _cart.length,
      discountMru: effectiveTotalDiscountMru,
      discountPercent: _discountPercent,
      splitPayments: splitPayments,
    );

    // 3. Build crisp 36-col 80mm Supermarket Thermal Receipt (same alignment engine as Resto — zero overlapping lines!)
    final receiptText = ReceiptFormatter.formatMarketReceipt80mm(
      ticketNumber: ticketNo,
      storeName: widget.store.tenantName,
      address: widget.store.storeAddress,
      phone: widget.store.storePhone,
      nif: widget.store.storeNif,
      rc: widget.store.storeRc,
      cashierName:
          '${widget.store.currentStaff?.name ?? 'Caisse'} · ${_mkt.activeTerminal.code}',
      footer: widget.store.receiptFooter,
      lines: _cart.map((l) {
        final b = l.displayBreakdown(forTicket: true);
        return (
          qtyLabel: b.qtyLabel,
          designation: b.designation,
          totalMru: l.lineTotalTtc,
        );
      }).toList(),
      totalHt: ht,
      totalVat: vat16,
      netTotal: total,
      discountPercent: _discountPercent,
      discountMru: discountAmt,
      paymentMethodLabel: paymentMethodLabel,
      splitPayments: splitPayments,
      tenderedMru: tendered,
      changeDueMru: changeDue,
      showTva: widget.store.tvaEnabled,
    );

    setState(() {
      _lastReceiptText = receiptText;
      _lastReceiptNumber = ticketNo;
      _cart.clear();
      _resumedParkedTicketId = null;
      _discountPercent = 0;
      _discountFixedMru = 0;
      _tenderedCashMru = 0;
      _cashReceivedCtrl.clear();
      _cfdShowingQr = false;
      _cfdPaidUntil = DateTime.now().add(const Duration(seconds: 6));
      _lastCfdSig = 'paid';
    });

    widget.store.broadcastCustomerDisplayPaid(
      totalMru: total,
      changeDueMru: changeDue,
    );

    final hasCashPayment =
        paymentMethodLabel.toLowerCase().contains('esp') ||
            (splitPayments?.any(
                    (e) => e.label.toLowerCase().contains('esp')) ??
                false);
    if (widget.store.receiptTicketOff) {
      final caisseCfg = widget.store.stationPrinters['CAISSE'];
      if (hasCashPayment && caisseCfg != null && caisseCfg['openDrawer'] == true) {
        await widget.store.openCashDrawerNow();
      }
      if (!mounted) return;
      _toast(
        '✅ Ticket $ticketNo encaissé (${total.toStringAsFixed(0)} MRU)'
        '${changeDue > 0 ? ' · Rendu ${changeDue.toStringAsFixed(0)} MRU' : ''}'
        ' · Ticket OFF (Ctrl+P pour imprimer)',
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scanFocus.requestFocus();
      });
      return;
    }

    final bridgeErr = await widget.store.sendDirectPrintJob(
      stationKey: 'CAISSE',
      text: receiptText,
      openDrawerOverride: hasCashPayment ? null : false,
    );
    // Si le pont d'impression silencieuse (Print Bridge) n'est pas actif sur ce poste,
    // impression directe 80mm sans fenêtre intermédiaire bloquante.
    if (bridgeErr != null) {
      printThermal80mm(
        'Ticket $ticketNo',
        receiptText,
        logoDataUrl: widget.store.receiptLogoDataUrl,
        logoPosition: widget.store.receiptLogoPosition,
        includeBarcodeQr: _mkt.printBarcodeQrOnThermalTicket,
      );
    }

    if (!mounted) return;
    _toast(
      '✅ Ticket $ticketNo encaissé (${total.toStringAsFixed(0)} MRU)'
      '${changeDue > 0 ? ' · Rendu ${changeDue.toStringAsFixed(0)} MRU' : ''}'
      ' · Prêt pour le client suivant (Ctrl+P : réimprimer)',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scanFocus.requestFocus();
    });
  }

  /// Passage en Perte (Casse / Périmé / Vol / Conso interne) directement depuis la Caisse Market.
  /// - Si le panier contient déjà des articles scannés, ils sont pré-chargés automatiquement.
  /// - Permet aussi de scanner/rechercher un article directement dans la fenêtre.
  Future<void> _openMarketStockLossDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final bool fromCart = _cart.isNotEmpty;
    final Map<String, ({MarketArticle article, double qtyBase})> lossItems = {};
    if (fromCart) {
      for (final line in _cart) {
        final prev = lossItems[line.article.id];
        final addQty = line.baseUnitsToDeduct;
        lossItems[line.article.id] = (
          article: line.article,
          qtyBase: (prev?.qtyBase ?? 0.0) + addQty,
        );
      }
    }

    String selectedReason = 'CASSE';
    bool printTicket80mm = true;
    bool printBonA4 = false;
    final searchCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String searchQuery = '';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = searchQuery.trim().toLowerCase();
          final matches = q.isEmpty
              ? const <MarketArticle>[]
              : _mkt.articles
                  .where((a) =>
                      a.nameFr.toLowerCase().contains(q) ||
                      a.nameAr.toLowerCase().contains(q) ||
                      a.sku.toLowerCase().contains(q) ||
                      a.primaryBarcode.toLowerCase().contains(q) ||
                      a.aliasBarcodes.any((b) => b.toLowerCase().contains(q)))
                  .take(6)
                  .toList();

          void addArticleToLoss(MarketArticle art, {double delta = 1.0}) {
            setDlg(() {
              final prev = lossItems[art.id];
              final nextQty = ((prev?.qtyBase ?? 0.0) + delta).clamp(0.0, 1e9);
              if (nextQty <= 0.0001) {
                lossItems.remove(art.id);
              } else {
                lossItems[art.id] = (article: art, qtyBase: nextQty);
              }
            });
          }

          final totalPmpMru = lossItems.values.fold<double>(
            0.0,
            (s, e) => s + (e.qtyBase * e.article.effectiveCostMru),
          );

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                const Icon(Icons.report_problem_rounded,
                    color: Color(0xFFBE123C)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Passage en Perte / Casse (Stock Market)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
                if (fromCart)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFBE123C).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      'Depuis le panier',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFBE123C),
                      ),
                    ),
                  ),
              ],
            ),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Dépôt Source -> CASSE ET AVARIES + Motif de perte
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warehouse_rounded,
                              size: 16, color: Color(0xFFBE123C)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Dépôt : CENTRAL  →  CASSE ET AVARIES (Unifié Back-Office)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: printTicket80mm,
                                visualDensity: VisualDensity.compact,
                                onChanged: (v) =>
                                    setDlg(() => printTicket80mm = v ?? true),
                              ),
                              const Text('Ticket 80mm',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(width: 6),
                              Checkbox(
                                value: printBonA4,
                                visualDensity: VisualDensity.compact,
                                onChanged: (v) =>
                                    setDlg(() => printBonA4 = v ?? false),
                              ),
                              const Text('Bon A4',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'Motif de la perte :',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in const [
                          ('CASSE', '💥 Casse / Abîmé'),
                          ('PERIME', '📅 Périmé (DLC)'),
                          ('VOL_DEMARQUE', '🚨 Vol / Démarque'),
                          ('CONSO_INTERNE', '☕ Conso. Interne'),
                        ])
                          ChoiceChip(
                            label: Text(m.$2,
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700)),
                            selected: selectedReason == m.$1,
                            selectedColor:
                                const Color(0xFFBE123C).withValues(alpha: 0.22),
                            onSelected: (_) =>
                                setDlg(() => selectedReason = m.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 2. Scan / Recherche rapide d'un article à passer en perte
                    TextField(
                      controller: searchCtrl,
                      autofocus: !fromCart,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded,
                            size: 18),
                        hintText:
                            'Scanner EAN-13 ou chercher un article par nom/SKU...',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        suffixIcon: searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDlg(() => searchQuery = '');
                                },
                              )
                            : null,
                      ),
                      onChanged: (v) => setDlg(() => searchQuery = v),
                      onSubmitted: (raw) {
                        final code = raw.trim();
                        if (code.isEmpty) return;
                        final found = _mkt.findByBarcode(code)?.article ??
                            _mkt.articles
                                .where((a) =>
                                    a.sku.toLowerCase() == code.toLowerCase())
                                .firstOrNull;
                        if (found != null) {
                          addArticleToLoss(found, delta: 1.0);
                          searchCtrl.clear();
                          setDlg(() => searchQuery = '');
                        } else if (matches.length == 1) {
                          addArticleToLoss(matches.first, delta: 1.0);
                          searchCtrl.clear();
                          setDlg(() => searchQuery = '');
                        }
                      },
                    ),
                    if (matches.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          children: matches
                              .map((a) => ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    title: Text(a.nameFr,
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: p.textPrimary)),
                                    subtitle: Text(
                                      '${a.sku} · Stock: ${a.currentStockBaseUnit.toStringAsFixed(a.isWeighed ? 2 : 0)} ${a.baseUnit} · PMP: ${a.effectiveCostMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontSize: 10.5, color: p.textMuted),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.add_circle_rounded,
                                          color: Color(0xFFBE123C)),
                                      onPressed: () {
                                        addArticleToLoss(a, delta: 1.0);
                                        searchCtrl.clear();
                                        setDlg(() => searchQuery = '');
                                      },
                                    ),
                                  ))
                              .toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),

                    // 3. Liste des articles à passer en perte
                    Container(
                      constraints: const BoxConstraints(maxHeight: 220),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: lossItems.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(18),
                              child: Text(
                                'Aucun article sélectionné.\nScannez ou recherchez un article ci-dessus.',
                                textAlign: TextAlign.center,
                                style:
                                    TextStyle(color: p.textMuted, fontSize: 12),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: lossItems.values.map((entry) {
                                final art = entry.article;
                                final step = art.isWeighed ? 0.5 : 1.0;
                                final linePmp =
                                    entry.qtyBase * art.effectiveCostMru;
                                return ListTile(
                                  dense: true,
                                  title: Text(art.nameFr,
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: p.textPrimary)),
                                  subtitle: Text(
                                    'Stock actuel : ${art.currentStockBaseUnit.toStringAsFixed(art.isWeighed ? 2 : 0)} ${art.baseUnit} · Coût perte : ${linePmp.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                        fontSize: 10.5, color: p.textMuted),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 20),
                                        onPressed: () => addArticleToLoss(art,
                                            delta: -step),
                                      ),
                                      SizedBox(
                                        width: 84,
                                        child: TextFormField(
                                          key: ValueKey(
                                              'pos_loss_qty_${art.id}_${entry.qtyBase}'),
                                          initialValue: entry.qtyBase
                                              .toStringAsFixed(
                                                  art.isWeighed ? 2 : 0),
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: Color(0xFFBE123C),
                                          ),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 6),
                                            suffixText: art.baseUnit,
                                            suffixStyle:
                                                const TextStyle(fontSize: 10),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                          ),
                                          onChanged: (s) {
                                            final v = double.tryParse(s
                                                .trim()
                                                .replaceAll(',', '.'));
                                            if (v != null && v > 0) {
                                              lossItems[art.id] = (
                                                article: art,
                                                qtyBase: v,
                                              );
                                            }
                                          },
                                          onEditingComplete: () =>
                                              setDlg(() {}),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 20),
                                        onPressed: () =>
                                            addArticleToLoss(art, delta: step),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    const SizedBox(height: 10),

                    // 4. Note / Justification
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: 'Note / Détail (optionnel)',
                        hintText: 'Ex: Emballage déchiré, DLC dépassée...',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFBE123C).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: const Color(0xFFBE123C)
                                .withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Valeur estimée de la perte (PMP) · ${lossItems.length} article(s)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '${totalPmpMru.toStringAsFixed(0)} MRU',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFBE123C),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Annuler'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFBE123C),
                  foregroundColor: Colors.white,
                ),
                onPressed: lossItems.isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.check_circle_rounded, size: 17),
                label: const Text('Valider Passage en Perte'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true && lossItems.isNotEmpty) {
      final staffName = widget.store.currentStaff?.name ?? 'Caisse';
      final lines = lossItems.values.map((e) {
        final art = e.article;
        final expected = art.currentStockBaseUnit;
        final counted = (expected - e.qtyBase).clamp(0.0, 1e9);
        return MarketInventoryCountLine(
          articleId: art.id,
          sku: art.sku,
          articleName: art.nameFr,
          expectedQtyBase: expected,
          countedQtyBase: counted,
          unitCostMru: art.effectiveCostMru,
          reason: selectedReason,
        );
      }).toList();

      final totalPmpMru = lossItems.values.fold<double>(
        0.0,
        (s, e) => s + (e.qtyBase * e.article.effectiveCostMru),
      );
      final noteText = noteCtrl.text.trim();
      final invSession = _mkt.recordInventorySession(
        lines: lines,
        note: noteText.isEmpty ? 'Passage en perte depuis Caisse' : noteText,
        staffName: staffName,
        isLossVoucher: true,
        sourceDepot: 'CENTRAL',
        destDepot: 'CASSE ET AVARIES',
      );
      if (printTicket80mm) {
        final dt = DateTime.now();
        final dateStr =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        final sb = StringBuffer()
          ..writeln(widget.store.tenantName.toUpperCase())
          ..writeln('BON DE PASSAGE EN PERTE (80mm)')
          ..writeln('====================================')
          ..writeln('Ref    : ${invSession.id}')
          ..writeln('Date   : $dateStr')
          ..writeln('Motif  : $selectedReason')
          ..writeln('Depot  : CENTRAL -> CASSE ET AVARIES')
          ..writeln('Operat.: $staffName')
          ..writeln('------------------------------------');
        for (final l in lines) {
          final qtyLoss = (l.expectedQtyBase - l.countedQtyBase).abs();
          final lineCost = qtyLoss * l.unitCostMru;
          sb.writeln(l.articleName);
          sb.writeln(
              '  -${qtyLoss.toStringAsFixed(qtyLoss == qtyLoss.roundToDouble() ? 0 : 2)} x ${l.unitCostMru.toStringAsFixed(0)} = ${lineCost.toStringAsFixed(0)} MRU');
        }
        sb
          ..writeln('------------------------------------')
          ..writeln('TOTAL PERTE PMP : ${totalPmpMru.toStringAsFixed(0)} MRU')
          ..writeln('====================================');
        if (noteText.isNotEmpty) {
          sb.writeln('Note: $noteText');
        }
        sb.writeln('Signature Responsable : ____________');
        final ticket80Text = sb.toString();
        await widget.store.sendDirectPrintJob(
          stationKey: 'CAISSE',
          text: ticket80Text,
          openDrawerOverride: false,
        );
        printThermal80mm(
          'Perte ${invSession.id}',
          ticket80Text,
          logoDataUrl: widget.store.receiptLogoDataUrl,
          logoPosition: widget.store.receiptLogoPosition,
          includeBarcodeQr: _mkt.printBarcodeQrOnThermalTicket,
        );
      }
      if (printBonA4) {
        printReportA4Html(
          'Bon de Passage en Perte ${invSession.id}',
          _mkt.formatLossVoucherA4Html(
            invSession,
            storeName: widget.store.tenantName,
          ),
        );
      }
      widget.store.logAuditEvent(
        action: 'PASSAGE EN PERTE ($selectedReason)',
        ticketNumber: invSession.id,
        comment:
            '${lines.length} article(s) · -${totalPmpMru.toStringAsFixed(0)} MRU (PMP)${noteText.isNotEmpty ? ' · $noteText' : ''}',
      );
      if (fromCart && mounted) {
        setState(() {
          _cart.clear();
          _resumedParkedTicketId = null;
          _discountPercent = 0;
          _discountFixedMru = 0;
          _tenderedCashMru = 0;
          _cashReceivedCtrl.clear();
        });
        _syncMarketCfdCart(force: true);
      }
      if (mounted) {
        _toast(
          '✅ Passage en perte ${invSession.id} enregistré (${lines.length} art. · ${totalPmpMru.toStringAsFixed(0)} MRU PMP)',
        );
      }
    }

    searchCtrl.dispose();
    noteCtrl.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scanFocus.requestFocus();
    });
  }

  /// Active/Désactive l'impression automatique du ticket client (Éco-papier · Admin/Gérant).
  void _toggleMarketReceiptTicketOff() {
    final next = !widget.store.receiptTicketOff;
    final err = widget.store.setReceiptTicketOff(next);
    if (err != null) {
      _toast('🔒 $err', isError: true);
    } else {
      setState(() {});
      _toast(next
          ? '🚫 Ticket Caisse OFF (Éco-papier — Ctrl+P reste disponible).'
          : '✅ Ticket Caisse ON (Impression automatique activée).');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scanFocus.requestFocus();
    });
  }

  /// Ouvre le tiroir-caisse sans vente (journalisé dans l'audit) — [Ctrl+T] ou bouton Tiroir.
  Future<void> _openMarketCashDrawer() async {
    widget.store.logAuditEvent(
      action: 'OUVERTURE TIROIR (SANS VENTE)',
      comment: 'Ouverture manuelle depuis Caisse Market',
    );
    final err = await widget.store.openCashDrawerNow();
    if (!mounted) return;
    if (err != null) {
      _toast('⚠️ $err', isError: true);
    } else {
      _toast('💵 Impulsion envoyée au tiroir-caisse ! (Journalisé)');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scanFocus.requestFocus();
    });
  }

  /// Réimprime le dernier ticket encaissé (80mm + aperçu) — [Ctrl+P] ou bouton écran principal.
  Future<void> _reprintLastTicket() async {
    if (_lastReceiptText == null || _lastReceiptText!.trim().isEmpty) {
      _toast('Aucun ticket encaissé à réimprimer dans cette session.',
          isError: true);
      return;
    }
    final duplicateText =
        '*** DUPLICATA / REIMPRESSION ***\n$_lastReceiptText';
    await widget.store.sendDirectPrintJob(
      stationKey: 'CAISSE',
      text: duplicateText,
      openDrawerOverride: false,
    );
    if (!mounted) return;
    final p = FullTekThemes.paletteOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            Icon(Icons.print_rounded, color: p.primary),
            const SizedBox(width: 8),
            Text('Réimpression ${_lastReceiptNumber ?? 'Dernier Ticket'}'),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: SelectableText(
                duplicateText,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
    _scanFocus.requestFocus();
  }

  _MarketCartLine? get _selectedLine {
    if (_cart.isEmpty) return null;
    if (_selectedLineId != null) {
      for (final l in _cart) {
        if (l.lineId == _selectedLineId) return l;
      }
    }
    return _cart.first;
  }

  void _scheduleScanRefocus({int delayMs = 1300}) {
    _scanRefocusTimer?.cancel();
    _scanRefocusTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) return;
      _scanFocus.requestFocus();
    });
  }

  void _tapKeypad(String key) {
    if (key == '×') {
      final raw = _keypadBuffer.trim().replaceAll(',', '.');
      final v = double.tryParse(raw);
      if (v != null && v > 0 && v < 100000) {
        setState(() {
          _pendingScanMultiplier = v;
          _keypadBuffer = '';
        });
        _scanFocus.requestFocus();
        _toast(
          '✖️ Multiplicateur ×${_formatMult(v)} prêt — scannez le code-barres ou touchez l’article !',
        );
      } else {
        _toast('Tapez d’abord une quantité ou un poids (ex: 1.4 ou 5) puis ×');
      }
      return;
    }
    setState(() {
      if (key == 'C') {
        _keypadBuffer = '';
        _pendingScanMultiplier = null;
      } else if (key == '⌫') {
        if (_keypadBuffer.isNotEmpty) {
          _keypadBuffer = _keypadBuffer.substring(0, _keypadBuffer.length - 1);
        }
      } else if (key == '.') {
        if (!_keypadBuffer.contains('.')) {
          _keypadBuffer = _keypadBuffer.isEmpty ? '0.' : '$_keypadBuffer.';
        }
      } else {
        if (_keypadBuffer.length < 13) _keypadBuffer += key;
      }
    });
    // Retour automatique du curseur vers le champ code-barres après 1,3 s
    // pour pouvoir scanner immédiatement l'article avec la quantité saisie (ex: 7 -> scan)
    _scheduleScanRefocus(delayMs: 1300);
  }

  Future<void> _openQuantityDialog() async {
    final target = _selectedLine;
    if (target == null) {
      _toast('Ajoutez ou sélectionnez un article dans le ticket.', isError: true);
      return;
    }
    if (_keypadBuffer.isNotEmpty) {
      final v = double.tryParse(_keypadBuffer.replaceAll(',', '.'));
      if (v != null && v > 0) {
        setState(() {
          target.qty = v;
          _keypadBuffer = '';
        });
        _toast(
            '✅ Quantité mise à jour : ${target.article.isWeighed ? '${v.toStringAsFixed(3)} kg' : v.toStringAsFixed(0)} × ${target.article.nameFr}');
        _scanFocus.requestFocus();
        return;
      }
    }

    final p = FullTekThemes.paletteOf(context);
    final ctrl = TextEditingController(
        text: target.article.isWeighed
            ? target.qty.toStringAsFixed(3)
            : target.qty.toStringAsFixed(0));
    final presets = target.article.isWeighed
        ? [0.25, 0.5, 1.0, 1.5, 2.0, 3.0]
        : [1.0, 2.0, 3.0, 5.0, 6.0, 10.0, 12.0, 24.0];
    int selectedPreset = -1;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Focus(
          onKeyEvent: (_, ev) {
            if (ev is! KeyDownEvent) return KeyEventResult.ignored;
            final lk = ev.logicalKey;
            if (lk == LogicalKeyboardKey.escape) {
              Navigator.of(ctx).pop();
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowRight ||
                lk == LogicalKeyboardKey.arrowDown) {
              setDlg(() {
                selectedPreset = (selectedPreset + 1) % presets.length;
                final v = presets[selectedPreset];
                ctrl.text = target.article.isWeighed
                    ? v.toStringAsFixed(2)
                    : v.toStringAsFixed(0);
              });
              return KeyEventResult.handled;
            }
            if (lk == LogicalKeyboardKey.arrowLeft ||
                lk == LogicalKeyboardKey.arrowUp) {
              setDlg(() {
                selectedPreset = selectedPreset <= 0
                    ? presets.length - 1
                    : selectedPreset - 1;
                final v = presets[selectedPreset];
                ctrl.text = target.article.isWeighed
                    ? v.toStringAsFixed(2)
                    : v.toStringAsFixed(0);
              });
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: AlertDialog(
            backgroundColor: p.surface,
            title: Text('Quantité — ${target.article.nameFr}'),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: target.article.isWeighed
                          ? 'Poids (${target.article.baseUnit}) · ← → préréglages · Entrée ↵'
                          : 'Quantité (${target.article.baseUnit}) · ← → préréglages · Entrée ↵',
                      isDense: true,
                    ),
                    onSubmitted: (_) {
                      final v = double.tryParse(ctrl.text.replaceAll(',', '.'));
                      if (v != null && v > 0) {
                        setState(() => target.qty = v);
                        Navigator.of(ctx).pop();
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < presets.length; i++)
                        ChoiceChip(
                          showCheckmark: false,
                          selected: selectedPreset == i,
                          selectedColor: p.primary,
                          label: Text(
                            target.article.isWeighed
                                ? '${presets[i].toStringAsFixed(2)} kg'
                                : '×${presets[i].toStringAsFixed(0)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: selectedPreset == i
                                  ? Colors.white
                                  : p.textPrimary,
                            ),
                          ),
                          onSelected: (_) {
                            setState(() => target.qty = presets[i]);
                            Navigator.of(ctx).pop();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Pavé numérique tactile intégré (avec virgule/point décimal pour écrans tactiles sans clavier)
                  Builder(builder: (_) {
                    void tapQtyKey(String k) {
                      setDlg(() {
                        var t = ctrl.text;
                        if (k == 'C') {
                          ctrl.text = '';
                        } else if (k == '⌫') {
                          if (t.isNotEmpty) {
                            ctrl.text = t.substring(0, t.length - 1);
                          }
                        } else if (k == '.') {
                          if (!t.contains('.') && !t.contains(',')) {
                            ctrl.text = t.isEmpty ? '0.' : '$t.';
                          }
                        } else {
                          // Si le texte correspond encore exactement à la valeur initiale et qu'on tape un premier chiffre, on la remplace proprement
                          final initStr = target.qty % 1 == 0
                              ? target.qty.toStringAsFixed(0)
                              : target.qty.toStringAsFixed(3);
                          if (t == initStr && ctrl.selection.baseOffset == 0) {
                            ctrl.text = k;
                          } else if (t.length < 10) {
                            ctrl.text = '$t$k';
                          }
                        }
                        ctrl.selection = TextSelection.collapsed(
                            offset: ctrl.text.length);
                      });
                    }

                    return Column(
                      children: [
                        for (final row in const [
                          ['7', '8', '9'],
                          ['4', '5', '6'],
                          ['1', '2', '3'],
                          ['C', '0', '.', '⌫'],
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Row(
                              children: row.map((k) {
                                final isClear = k == 'C';
                                final isBack = k == '⌫';
                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 2.5),
                                    child: SizedBox(
                                      height: 42,
                                      child: Material(
                                        color: isClear
                                            ? p.danger.withValues(alpha: 0.14)
                                            : (isBack
                                                ? const Color(0xFFF59E0B)
                                                    .withValues(alpha: 0.14)
                                                : p.surfaceAlt),
                                        borderRadius: BorderRadius.circular(9),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(9),
                                          onTap: () => tapQtyKey(k),
                                          child: Container(
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              border: Border.all(
                                                color: isClear
                                                    ? p.danger
                                                        .withValues(alpha: 0.4)
                                                    : p.border,
                                              ),
                                            ),
                                            child: Text(
                                              k,
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w900,
                                                color: isClear
                                                    ? p.danger
                                                    : (isBack
                                                        ? const Color(
                                                            0xFFB45309)
                                                        : p.textPrimary),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                      ],
                    );
                  }),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Annuler [Échap]')),
              FilledButton(
                onPressed: () {
                  final v = double.tryParse(ctrl.text.replaceAll(',', '.'));
                  if (v != null && v > 0) {
                    setState(() => target.qty = v);
                    Navigator.of(ctx).pop();
                  }
                },
                child: const Text('Appliquer ↵'),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
    _scanFocus.requestFocus();
  }

  Future<void> _openArticleSearchDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final searchCtrl = TextEditingController(text: _keypadBuffer);
    int selectedIdx = 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = searchCtrl.text.trim().toLowerCase();
          final matches = _mkt.articles.where((a) {
            if (a.status != 'ACTIVE') return false;
            if (q.isEmpty) return true;
            return a.nameFr.toLowerCase().contains(q) ||
                a.nameAr.toLowerCase().contains(q) ||
                a.primaryBarcode.toLowerCase().contains(q) ||
                a.sku.toLowerCase().contains(q) ||
                a.pluCode.toLowerCase().contains(q) ||
                a.packagings.any((pk) => pk.barcode.toLowerCase().contains(q));
          }).toList();

          if (matches.isNotEmpty && selectedIdx >= matches.length) {
            selectedIdx = matches.length - 1;
          }
          if (selectedIdx < 0) selectedIdx = 0;

          void pickArticle(MarketArticle a) {
            Navigator.of(ctx).pop();
            setState(() => _keypadBuffer = '');
            _onTapArticle(a);
          }

          return Focus(
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              if (lk == LogicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              if (matches.isEmpty) return KeyEventResult.ignored;
              if (lk == LogicalKeyboardKey.arrowDown) {
                setDlg(() => selectedIdx = (selectedIdx + 1) % matches.length);
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowUp) {
                setDlg(() => selectedIdx =
                    (selectedIdx - 1 + matches.length) % matches.length);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: AlertDialog(
              backgroundColor: p.surface,
              title: const Row(
                children: [
                  Icon(Icons.search_rounded, color: Color(0xFF10B981)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        'Recherche Article (↑ ↓ choisir · Entrée ↵ ajouter)'),
                  ),
                ],
              ),
              content: SizedBox(
                width: 620,
                height: 440,
                child: Column(
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      onChanged: (_) => setDlg(() => selectedIdx = 0),
                      onSubmitted: (val) {
                        final hit = _mkt.decodeAndResolveScan(val);
                        if (hit != null) {
                          Navigator.of(ctx).pop();
                          _handleScanSubmit(val);
                          return;
                        }
                        if (matches.isNotEmpty) {
                          pickArticle(matches[selectedIdx]);
                        }
                      },
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                        hintText:
                            'Tapez le nom de l’article, EAN-13, SKU ou PLU...',
                        isDense: true,
                        suffixIcon: searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon:
                                    const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDlg(() => selectedIdx = 0);
                                },
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: matches.isEmpty
                          ? Center(
                              child: Text('Aucun article trouvé.',
                                  style: TextStyle(color: p.textMuted)))
                          : ListView.separated(
                              itemCount: matches.length,
                              separatorBuilder: (_, __) =>
                                  Divider(height: 1, color: p.border),
                              itemBuilder: (_, i) {
                                final a = matches[i];
                                final focused = i == selectedIdx;
                                return Container(
                                  decoration: BoxDecoration(
                                    color: focused
                                        ? p.primary.withValues(alpha: 0.13)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                    border: focused
                                        ? Border.all(
                                            color: p.primary, width: 1.6)
                                        : null,
                                  ),
                                  child: ListTile(
                                    dense: true,
                                    onTap: () => pickArticle(a),
                                    leading: Icon(
                                      a.isWeighed
                                          ? Icons.scale_rounded
                                          : Icons.qr_code_2_rounded,
                                      color: a.isWeighed
                                          ? Colors.teal
                                          : p.primary,
                                    ),
                                    title: Text(
                                      a.nameFr,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: p.textPrimary),
                                    ),
                                    subtitle: Text(
                                      '${a.sku}${a.primaryBarcode.isNotEmpty ? ' · EAN: ${a.primaryBarcode}' : ''}${a.pluCode.isNotEmpty ? ' · PLU: ${a.pluCode}' : ''} · Stock: ${a.currentStockBaseUnit.toStringAsFixed(0)} ${a.baseUnit}',
                                      style: TextStyle(
                                          fontSize: 11, color: p.textMuted),
                                    ),
                                    trailing: FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: focused
                                            ? const Color(0xFF10B981)
                                            : p.primary,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10),
                                      ),
                                      onPressed: () => pickArticle(a),
                                      child: Text(
                                        focused
                                            ? '${a.retailPriceMru.toStringAsFixed(0)} MRU ↵'
                                            : '${a.retailPriceMru.toStringAsFixed(0)} MRU',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Fermer [Échap]')),
              ],
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    _scanFocus.requestFocus();
  }

  /// Protection anti-fraude : empêche un caissier de contourner le PIN Gérant
  /// en reprenant un ticket en attente (F7) puis en supprimant ses lignes ou en vidant le panier.
  Future<void> _guardResumedParkedTicketEmpty({
    required String actionLabel,
  }) async {
    final resumedId = _resumedParkedTicketId;
    if (resumedId == null) return;
    final p = FullTekThemes.paletteOf(context);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            const Icon(Icons.shield_rounded, color: Color(0xFFDC2626), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Ticket rappelé $resumedId protégé',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Un ticket repris depuis « Tickets en attente [F7] » ne peut pas être vidé ou supprimé sans autorisation Propriétaire / Administrateur / Gérant.',
                style: TextStyle(fontSize: 12.5, color: p.textMuted),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                ),
                child: Text(
                  'Action demandée : $actionLabel\nMontant en cours : ${_netTotal.toStringAsFixed(0)} MRU (${_cart.length} ligne(s))',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Retour'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop('repark'),
            icon: const Icon(Icons.pause_circle_rounded, size: 17),
            label: const Text('Remettre en attente'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop('pin_void'),
            icon: const Icon(Icons.lock_person_rounded, size: 17),
            label: const Text('Supprimer (PIN Gérant)'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'repark') {
      _parkCurrentTicket();
      _scanFocus.requestFocus();
      return;
    }
    if (choice == 'pin_void') {
      final mgr = await _requestManagerPinForAction(
        title: 'Annulation définitive ticket rappelé $resumedId',
        details:
            '$actionLabel · Montant : ${_netTotal.toStringAsFixed(0)} MRU (${_cart.length} ligne(s))',
      );
      if (mgr == null || !mounted) {
        _scanFocus.requestFocus();
        return;
      }
      _mkt.recordVoidLog(
        type: 'TICKET_VOID',
        refDoc: resumedId,
        description:
            'Annulation ticket en attente rappelé $resumedId (${_cart.length} ligne(s)) · Validé par ${mgr.name}',
        amountMru: _netTotal,
        reason: '$actionLabel · Autorisé par ${mgr.name}',
        staffName: widget.store.currentStaff?.name ?? 'Caissier',
      );
      setState(() {
        _cart.clear();
        _resumedParkedTicketId = null;
        _selectedLineId = null;
        _discountPercent = 0;
        _discountFixedMru = 0;
        _tenderedCashMru = 0;
        _cashReceivedCtrl.clear();
      });
      _toast('🔐 Ticket rappelé $resumedId annulé (validé par ${mgr.name}).');
      _scanFocus.requestFocus();
    }
  }

  void _deleteSelectedLine() {
    final target = _selectedLine;
    if (target == null) return;
    if (_resumedParkedTicketId != null && _cart.length <= 1) {
      _guardResumedParkedTicketEmpty(
        actionLabel: 'Suppression dernière ligne (${target.displayLabel})',
      );
      return;
    }
    _mkt.recordVoidLog(
      type: 'LINE_VOID',
      refDoc: _resumedParkedTicketId ??
          '${_mkt.activeTerminal.code}-${_mkt.activeTerminal.nextTicketSeq}',
      description:
          'Suppression ligne : ${target.qty.toStringAsFixed(target.qty % 1 == 0 ? 0 : 2)}× ${target.displayLabel}',
      amountMru: target.lineTotalTtc,
      reason: 'Suppression ligne caisse',
      staffName: widget.store.currentStaff?.name ?? 'Caissier',
    );
    setState(() {
      _cart.removeWhere((l) => l.lineId == target.lineId);
      _selectedLineId = _cart.isNotEmpty ? _cart.first.lineId : null;
    });
    _scanFocus.requestFocus();
  }

  Future<void> _voidCurrentTicketWithReason() async {
    if (_cart.isEmpty) return;
    if (_resumedParkedTicketId != null) {
      await _guardResumedParkedTicketEmpty(
        actionLabel: 'Vider le panier [F12]',
      );
      return;
    }
    final p = FullTekThemes.paletteOf(context);
    String reason = 'Client a changé d’avis';
    final customCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: p.surface,
          title: const Row(
            children: [
              Icon(Icons.cancel_rounded, color: Color(0xFFDC2626)),
              SizedBox(width: 8),
              Text('Annuler le Ticket en cours [F12]'),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Montant annulé : ${_netTotal.toStringAsFixed(0)} MRU (${_cart.length} ligne(s)).\nCette annulation est tracée dans le journal anti-fraude.',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    'Client a changé d’avis',
                    'Erreur de scan',
                    'Prix contesté',
                    'Article abîmé',
                  ]
                      .map((r) => ChoiceChip(
                            label: Text(r, style: const TextStyle(fontSize: 11.5)),
                            selected: reason == r,
                            onSelected: (_) => setDlg(() => reason = r),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: customCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Précision / Autre motif (optionnel)',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Retour')),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirmer Annulation'),
            ),
          ],
        ),
      ),
    );
    final finalReason = customCtrl.text.trim().isNotEmpty
        ? customCtrl.text.trim()
        : reason;
    customCtrl.dispose();
    if (confirmed != true) return;

    _mkt.recordVoidLog(
      type: 'TICKET_VOID',
      refDoc: '${_mkt.activeTerminal.code}-${_mkt.activeTerminal.nextTicketSeq}',
      description: 'Annulation panier complet (${_cart.length} ligne(s))',
      amountMru: _netTotal,
      reason: finalReason,
      staffName: widget.store.currentStaff?.name ?? 'Caissier',
    );
    setState(() {
      _cart.clear();
      _selectedLineId = null;
      _discountPercent = 0;
      _discountFixedMru = 0;
      _tenderedCashMru = 0;
    });
    _toast('🗑️ Ticket annulé et journalisé ($finalReason).');
    _scanFocus.requestFocus();
  }

  /// [F3] Quick Price Checker Modal directly from Caisse (without adding to cart).
  Future<void> _openQuickPriceCheckerDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final ctrl = TextEditingController();
    MarketArticle? found;
    MarketPackagingUnit? foundPack;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void lookup(String raw) {
            final hit = _mkt.decodeAndResolveScan(raw);
            if (hit == null) {
              setDlg(() {
                found = null;
                foundPack = null;
                err = 'Article introuvable : $raw';
              });
            } else {
              setDlg(() {
                found = hit.article;
                foundPack = hit.packaging;
                err = null;
              });
            }
            ctrl.clear();
          }

          final promos = found == null
              ? const <MarketPromotion>[]
              : _mkt.promotions
                  .where((pr) => pr.isActiveNow() && pr.matchesArticle(found!))
                  .toList();

          return AlertDialog(
            backgroundColor: p.surface,
            title: const Row(
              children: [
                Icon(Icons.price_check_rounded, color: Color(0xFF10B981)),
                SizedBox(width: 8),
                Text('Afficheur / Identificateur de Prix [F3]'),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    onSubmitted: lookup,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.qr_code_scanner_rounded),
                      hintText: 'Scannez un EAN-13, Pack, Balance ou PLU...',
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search_rounded),
                        onPressed: () => lookup(ctrl.text),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (err != null)
                    Text(err!,
                        style: TextStyle(
                            color: p.danger, fontWeight: FontWeight.w800)),
                  if (found != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            foundPack != null
                                ? '${foundPack!.label} — ${found!.nameFr}'
                                : found!.nameFr,
                            style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: p.textPrimary),
                          ),
                          if (found!.nameAr.isNotEmpty)
                            Text(
                              found!.nameAr,
                              textDirection: TextDirection.rtl,
                              style: TextStyle(
                                  fontSize: 13, color: p.textMuted),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            '${(foundPack?.sellingPriceMru ?? found!.retailPriceMru).toStringAsFixed(0)} MRU / ${foundPack?.label ?? found!.baseUnit}',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF059669),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Stock : ${found!.currentStockBaseUnit.toStringAsFixed(0)} ${found!.baseUnit} · TVA ${found!.vatPercent.toStringAsFixed(0)}%${found!.aisleLocation.isNotEmpty ? ' · ${found!.aisleLocation}' : ''}',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                          if (found!.semiWholesalePriceMru > 0 ||
                              found!.wholesalePriceMru > 0) ...[
                            const SizedBox(height: 6),
                            Text(
                              '${found!.semiWholesalePriceMru > 0 ? '1/2 Gros (≥${found!.semiWholesaleMinQty.toStringAsFixed(0)}) : ${found!.semiWholesalePriceMru.toStringAsFixed(0)} MRU  ' : ''}'
                              '${found!.wholesalePriceMru > 0 ? 'Gros/Carton (≥${found!.wholesaleMinQty.toStringAsFixed(0)}) : ${(found!.wholesalePriceMru * found!.wholesaleMinQty).toStringAsFixed(0)} MRU' : ''}',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: p.primary),
                            ),
                          ],
                          if (promos.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              '🎁 Promo : ${promos.map((x) => '${x.name} (${x.shortRuleBadge})').join(', ')}',
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFFD97706)),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Fermer')),
              if (found != null)
                FilledButton.icon(
                  onPressed: () {
                    _addLine(
                      article: found!,
                      packaging: foundPack,
                      qty: 1,
                      overrideUnitPriceMru: foundPack?.sellingPriceMru,
                    );
                    Navigator.of(ctx).pop();
                  },
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
                  label: const Text('Ajouter au ticket'),
                ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    _scanFocus.requestFocus();
  }

  /// [F9] Cancellations:
  /// - Tab 0: Annuler par N° Ticket (scan/saisie + remise en stock auto)
  /// - Tab 1: Annuler par Article (scan EAN -> retire du panier OU retour client + stock)
  /// - Tab 2: Journal Anti-Fraude complet
  Future<void> _openCancellationsDialog() async {
    final p = FullTekThemes.paletteOf(context);
    int tab = 0; // 0: Par N° Ticket, 1: Par Article (Scan), 2: Journal Anti-Fraude
    int selectedSoldIdx = 0;
    final f9Focus = FocusNode();
    final reasonCtrl = TextEditingController(text: 'Retour Client');
    final ticketSearchCtrl = TextEditingController();
    final artScanCtrl = TextEditingController();
    final artQtyCtrl = TextEditingController(text: '1');
    MarketArticle? scannedArt;
    String? scanErr;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final rawQTicket = ticketSearchCtrl.text.trim();
          final normQTicket = rawQTicket.contains('|')
              ? rawQTicket.split('|').last.trim().toLowerCase()
              : rawQTicket
                  .replaceFirst(RegExp(r'^t-', caseSensitive: false), '')
                  .toLowerCase();
          final sold = _mkt.recentSoldTickets
              .where((t) =>
                  normQTicket.isEmpty ||
                  t.ticketNumber.toLowerCase().contains(normQTicket))
              .toList();
          final logs = _mkt.voidLogs;

          void resolveArt(String raw) {
            final code = raw.trim();
            if (code.isEmpty) return;
            final hit = _mkt.decodeAndResolveScan(code);
            if (hit != null) {
              setDlg(() {
                scannedArt = hit.article;
                artQtyCtrl.text = hit.qty % 1 == 0
                    ? hit.qty.toStringAsFixed(0)
                    : hit.qty.toStringAsFixed(3);
                scanErr = null;
              });
            } else {
              final byName = _mkt.searchArticlesFast(code, limit: 1).items;
              if (byName.isNotEmpty) {
                setDlg(() {
                  scannedArt = byName.first;
                  artQtyCtrl.text = '1';
                  scanErr = null;
                });
              } else {
                setDlg(() {
                  scannedArt = null;
                  scanErr = 'Article introuvable pour "$code"';
                });
              }
            }
          }

          final inCartIdx = scannedArt == null
              ? -1
              : _cart.indexWhere((l) => l.article.id == scannedArt!.id);

          if (selectedSoldIdx >= sold.length) {
            selectedSoldIdx = sold.isEmpty ? 0 : sold.length - 1;
          }

          Future<void> refundSelectedSold(int idx) async {
            if (idx < 0 || idx >= sold.length) return;
            final t = sold[idx];
            final mgr = await _requestManagerPinForAction(
              title: 'Annuler le ticket ${t.ticketNumber}',
              details:
                  'Annulation complète du ticket ${t.ticketNumber} (${t.totalMru.toStringAsFixed(0)} MRU) avec remise en stock.\n'
                  'Validation PIN Propriétaire / Administrateur / Gérant obligatoire.',
            );
            if (mgr == null) return;
            final res = _mkt.refundSoldTicket(
              ticketNumber: t.ticketNumber,
              reason: reasonCtrl.text.trim(),
              staffName:
                  '${widget.store.currentStaff?.name ?? 'Caisse'} (Validé: ${mgr.name})',
            );
            if (res != null) {
              widget.store.markMarketTicketRefundedInOrders(t.ticketNumber);
              widget.store.logAuditEvent(
                action: 'ANNULATION TICKET MARKET',
                comment:
                    'Ticket ${t.ticketNumber} annulé (${res.refundedMru.toStringAsFixed(0)} MRU · ${res.restoredLines} ligne(s) stock) · Validé par ${mgr.name} · Motif : ${reasonCtrl.text.trim()}',
              );
              ticketSearchCtrl.clear();
              setDlg(() {
                if (selectedSoldIdx >= sold.length - 1 && selectedSoldIdx > 0) {
                  selectedSoldIdx--;
                }
              });
              _toast(
                '↩️ ${t.ticketNumber} annulé (${res.refundedMru.toStringAsFixed(0)} MRU) · Validé par ${mgr.name}.',
              );
            }
          }

          return Focus(
            focusNode: f9Focus,
            autofocus: true,
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowRight ||
                  pk == PhysicalKeyboardKey.arrowRight) {
                setDlg(() => tab = (tab + 1) % 3);
                if (tab == 2) {
                  WidgetsBinding.instance
                      .addPostFrameCallback((_) => f9Focus.requestFocus());
                }
                return KeyEventResult.handled;
              }
              if (lk == LogicalKeyboardKey.arrowLeft ||
                  pk == PhysicalKeyboardKey.arrowLeft) {
                setDlg(() => tab = (tab + 2) % 3);
                if (tab == 2) {
                  WidgetsBinding.instance
                      .addPostFrameCallback((_) => f9Focus.requestFocus());
                }
                return KeyEventResult.handled;
              }
              if (tab == 0 && sold.isNotEmpty) {
                if (lk == LogicalKeyboardKey.arrowDown ||
                    pk == PhysicalKeyboardKey.arrowDown) {
                  setDlg(() =>
                      selectedSoldIdx = (selectedSoldIdx + 1) % sold.length);
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowUp ||
                    pk == PhysicalKeyboardKey.arrowUp) {
                  setDlg(() => selectedSoldIdx =
                      (selectedSoldIdx - 1 + sold.length) % sold.length);
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.enter ||
                    lk == LogicalKeyboardKey.numpadEnter ||
                    pk == PhysicalKeyboardKey.enter ||
                    pk == PhysicalKeyboardKey.numpadEnter) {
                  refundSelectedSold(selectedSoldIdx);
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
              backgroundColor: p.surface,
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780, maxHeight: 590),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.assignment_return_rounded,
                            color: Color(0xFFDC2626), size: 24),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Annulations (Ticket / Article) & Journal Anti-Fraude [F9]',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15.5,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: Icon(Icons.close_rounded, color: p.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: tab == 0,
                            label: Center(
                              child: Text(
                                'Par N° Ticket (${_mkt.recentSoldTickets.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                            onSelected: (_) => setDlg(() => tab = 0),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: tab == 1,
                            label: const Center(
                              child: Text(
                                'Par Article (Scan EAN)',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                            onSelected: (_) => setDlg(() => tab = 1),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            showCheckmark: false,
                            selected: tab == 2,
                            label: Center(
                              child: Text(
                                'Journal (${logs.length})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12),
                              ),
                            ),
                            onSelected: (_) {
                              setDlg(() => tab = 2);
                              WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => f9Focus.requestFocus());
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (tab == 0 || tab == 1)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: reasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Motif du retour / annulation',
                            isDense: true,
                          ),
                        ),
                      ),
                    if (tab == 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: ticketSearchCtrl,
                          autofocus: true,
                          onChanged: (_) => setDlg(() {}),
                          onSubmitted: (_) {
                            if (sold.length == 1) {
                              refundSelectedSold(0);
                            }
                          },
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.receipt_long_rounded),
                            labelText:
                                'Saisir ou scanner N° Ticket (ex: C1-1001)',
                            isDense: true,
                          ),
                        ),
                      ),
                    Expanded(
                      child: tab == 0
                          ? (sold.isEmpty
                              ? Center(
                                  child: Text(
                                    'Aucun ticket encaissé correspondant.',
                                    style: TextStyle(color: p.textMuted),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: sold.length,
                                  separatorBuilder: (_, __) =>
                                      Divider(height: 1, color: p.border),
                                  itemBuilder: (_, i) {
                                    final t = sold[i];
                                    final isSel = i == selectedSoldIdx;
                                    return Container(
                                      decoration: BoxDecoration(
                                        color: isSel
                                            ? p.primary.withValues(alpha: 0.10)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(8),
                                        border: isSel
                                            ? Border.all(
                                                color: p.primary, width: 1.5)
                                            : null,
                                      ),
                                      child: ListTile(
                                        dense: true,
                                        onTap: () =>
                                            setDlg(() => selectedSoldIdx = i),
                                        title: Text(
                                          '${t.ticketNumber} · ${t.lineCount} ligne(s) — ${t.totalMru.toStringAsFixed(0)} MRU',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w900,
                                              color: isSel
                                                  ? p.primary
                                                  : p.textPrimary),
                                        ),
                                        subtitle: Text(
                                          '${t.soldAt.hour.toString().padLeft(2, '0')}:${t.soldAt.minute.toString().padLeft(2, '0')} · ${t.paymentMethod}${isSel ? ' · [Entrée ↵ pour annuler]' : ''}',
                                          style: TextStyle(
                                              fontSize: 11.5,
                                              color: p.textMuted),
                                        ),
                                        trailing: FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFFDC2626),
                                            foregroundColor: Colors.white,
                                          ),
                                          onPressed: () =>
                                              refundSelectedSold(i),
                                          icon: const Icon(Icons.undo_rounded,
                                              size: 16),
                                          label: const Text('Annuler + Stock'),
                                        ),
                                      ),
                                    );
                                  },
                                ))
                          : (tab == 1
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    TextField(
                                      controller: artScanCtrl,
                                      autofocus: true,
                                      onSubmitted: resolveArt,
                                      decoration: InputDecoration(
                                        prefixIcon: const Icon(
                                            Icons.qr_code_scanner_rounded),
                                        labelText:
                                            'Scanner le code-barres de l’article à annuler',
                                        isDense: true,
                                        suffixIcon: TextButton(
                                          onPressed: () =>
                                              resolveArt(artScanCtrl.text),
                                          child: const Text('Chercher'),
                                        ),
                                      ),
                                    ),
                                    if (scanErr != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(scanErr!,
                                            style: TextStyle(
                                                color: p.danger,
                                                fontWeight: FontWeight.w700)),
                                      ),
                                    const SizedBox(height: 12),
                                    if (scannedArt != null)
                                      Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: p.surfaceAlt,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                              color: const Color(0xFFDC2626)
                                                  .withValues(alpha: 0.45)),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Text(
                                              scannedArt!.nameFr,
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w900,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              'EAN: ${scannedArt!.primaryBarcode} · Prix: ${scannedArt!.retailPriceMru.toStringAsFixed(0)} MRU · Stock: ${scannedArt!.currentStockBaseUnit.toStringAsFixed(0)} ${scannedArt!.baseUnit}',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: p.textMuted),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                SizedBox(
                                                  width: 110,
                                                  child: TextField(
                                                    controller: artQtyCtrl,
                                                    keyboardType:
                                                        const TextInputType
                                                            .numberWithOptions(
                                                            decimal: true),
                                                    decoration: InputDecoration(
                                                      labelText:
                                                          'Qté (${scannedArt!.baseUnit})',
                                                      isDense: true,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                if (inCartIdx != -1) ...[
                                                  OutlinedButton.icon(
                                                    onPressed: () {
                                                      final line =
                                                          _cart[inCartIdx];
                                                      _mkt.recordVoidLog(
                                                        type: 'LINE_VOID',
                                                        refDoc:
                                                            '${_mkt.activeTerminal.code}-${_mkt.activeTerminal.nextTicketSeq}',
                                                        description:
                                                            'Annul. scan: ${line.qty.toStringAsFixed(0)}× ${line.article.nameFr}',
                                                        amountMru:
                                                            line.lineTotalTtc,
                                                        reason: reasonCtrl.text
                                                            .trim(),
                                                        staffName: widget
                                                                .store
                                                                .currentStaff
                                                                ?.name ??
                                                            'Caissier',
                                                      );
                                                      setState(() {
                                                        _cart.removeAt(
                                                            inCartIdx);
                                                        _selectedLineId = _cart
                                                                .isNotEmpty
                                                            ? _cart.first.lineId
                                                            : null;
                                                      });
                                                      setDlg(() {});
                                                      _toast(
                                                          '🗑️ Article retiré du ticket en cours.');
                                                    },
                                                    icon: const Icon(
                                                        Icons
                                                            .remove_shopping_cart_rounded,
                                                        size: 16),
                                                    label: const Text(
                                                        'Retirer panier'),
                                                  ),
                                                  const SizedBox(width: 8),
                                                ],
                                                Expanded(
                                                  child: FilledButton.icon(
                                                    style: FilledButton
                                                        .styleFrom(
                                                      backgroundColor:
                                                          const Color(
                                                              0xFFDC2626),
                                                      foregroundColor:
                                                          Colors.white,
                                                    ),
                                                    onPressed: () async {
                                                      final qty = double
                                                              .tryParse(artQtyCtrl
                                                                  .text
                                                                  .trim()
                                                                  .replaceAll(
                                                                      ',',
                                                                      '.')) ??
                                                          1.0;
                                                      if (qty <= 0) return;
                                                      final mgr =
                                                          await _requestManagerPinForAction(
                                                        title:
                                                            'Retour article : ${scannedArt!.nameFr}',
                                                        details:
                                                            'Remboursement client × ${qty.toStringAsFixed(2)} et remise en stock.\n'
                                                            'Validation PIN Propriétaire / Administrateur / Gérant obligatoire.',
                                                      );
                                                      if (mgr == null) return;
                                                      final res = _mkt
                                                          .returnSingleArticleByScan(
                                                        articleId:
                                                            scannedArt!.id,
                                                        qtyBase: qty,
                                                        reason: reasonCtrl.text
                                                            .trim(),
                                                        staffName:
                                                            '${widget.store.currentStaff?.name ?? 'Caissier'} (Validé: ${mgr.name})',
                                                      );
                                                      if (res != null) {
                                                        widget.store
                                                            .logAuditEvent(
                                                          action:
                                                              'RETOUR ARTICLE MARKET',
                                                          comment:
                                                              '${scannedArt!.nameFr} × ${qty.toStringAsFixed(2)} (-${res.refundedMru.toStringAsFixed(0)} MRU) · Validé par ${mgr.name} · Motif : ${reasonCtrl.text.trim()}',
                                                        );
                                                        artScanCtrl.clear();
                                                        setDlg(() =>
                                                            scannedArt = null);
                                                        _toast(
                                                          '↩️ Retour article validé par ${mgr.name} (-${res.refundedMru.toStringAsFixed(0)} MRU) · Stock: ${res.newStockBase.toStringAsFixed(0)}',
                                                        );
                                                      }
                                                    },
                                                    icon: const Icon(
                                                        Icons.undo_rounded,
                                                        size: 16),
                                                    label: const Text(
                                                        'Rembourser + Stock'),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      Expanded(
                                        child: Center(
                                          child: Text(
                                            'Scannez un code-barres produit pour le retirer du ticket ou rembourser un retour client avec remise en stock.',
                                            textAlign: TextAlign.center,
                                            style:
                                                TextStyle(color: p.textMuted),
                                          ),
                                        ),
                                      ),
                                  ],
                                )
                              : (logs.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Aucune annulation enregistrée.',
                                        style: TextStyle(color: p.textMuted),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: logs.length,
                                      separatorBuilder: (_, __) =>
                                          Divider(height: 1, color: p.border),
                                      itemBuilder: (_, i) {
                                        final v = logs[i];
                                        return ListTile(
                                          dense: true,
                                          leading: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDC2626)
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              v.type == 'SALE_REFUND'
                                                  ? 'RETOUR'
                                                  : (v.type == 'TICKET_VOID'
                                                      ? 'TICKET'
                                                      : 'LIGNE'),
                                              style: const TextStyle(
                                                  color: Color(0xFFDC2626),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900),
                                            ),
                                          ),
                                          title: Text(
                                            '${v.refDoc} · ${v.description}',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12.5,
                                                color: p.textPrimary),
                                          ),
                                          subtitle: Text(
                                            'Motif : ${v.reason} · Par ${v.staffName} · ${v.createdAt.hour.toString().padLeft(2, '0')}:${v.createdAt.minute.toString().padLeft(2, '0')}',
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: p.textMuted),
                                          ),
                                          trailing: Text(
                                            '-${v.amountMru.toStringAsFixed(0)} MRU',
                                            style: const TextStyle(
                                                color: Color(0xFFDC2626),
                                                fontWeight: FontWeight.w900),
                                          ),
                                        );
                                      },
                                    ))),
                    ),
                  ],
                ),
              ),
            ),
            ),
          );
        },
      ),
    );
    reasonCtrl.dispose();
    f9Focus.dispose();
    ticketSearchCtrl.dispose();
    artScanCtrl.dispose();
    artQtyCtrl.dispose();
    _scanFocus.requestFocus();
  }

  /// [F1] Keyboard Shortcuts Reference Dialog.
  Future<void> _openShortcutsHelpDialog() async {
    final p = FullTekThemes.paletteOf(context);
    const items = <(String, String)>[
      ('15* + Scan', 'Multiplicateur clavier avant scan (ex: 15* puis douchette)'),
      ('F1', 'Afficher cette aide Raccourcis Clavier'),
      ('F2', 'Recherche Article par Désignation / Code-Barres'),
      ('F3', 'Afficheur / Identificateur de Prix (sans ajouter)'),
      ('F4', 'Espèces (Mode Clavier : focus Montant Reçu → Entrée valide + Rendu)'),
      ('F5', 'Modifier Quantité (Qté) de la ligne sélectionnée'),
      ('F6', 'Mise en Attente du ticket en cours'),
      ('F7', 'Rappel Tickets en Attente & Borne (BRN)'),
      ('F8', 'Remise (Globale ou par Article · % ou MRU)'),
      ('F9', 'Annulations (Par N° Ticket / Par Scan Article) & Journal'),
      ('F10', 'Transfert Compte Client (411) / Employé (421)'),
      ('F11', 'Autres Modes de Règlement (16+ Portefeuilles)'),
      ('F12', 'Annuler / Vider le Ticket en cours (avec motif)'),
      ('Suppr', 'Supprimer la ligne sélectionnée (journalisé)'),
      ('Alt+1 / B', 'Encaissement rapide Bankily (ou Shift+F1)'),
      ('Alt+2 / S', 'Encaissement rapide Sedad (ou Shift+F2)'),
      ('Alt+3 / M', 'Encaissement rapide Masrivi (ou Shift+F3)'),
      ('Alt+4 / K', 'Encaissement rapide BIM-Bank (ou Shift+F4)'),
      ('Alt+5 / C', 'Encaissement rapide Click / Carte (ou Shift+F5)'),
      ('Ctrl + P', 'Réimprimer le dernier ticket encaissé'),
      ('Ctrl + T', 'Ouvrir le tiroir-caisse (sans vente · journalisé)'),
      ('Ctrl + L', 'Passage en Perte (Casse / Périmé / Vol / Conso interne)'),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: const Row(
          children: [
            Icon(Icons.keyboard_rounded, color: Color(0xFF0EA5E9)),
            SizedBox(width: 8),
            Text('Raccourcis Clavier Caisse Market (F1–F12)'),
          ],
        ),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: items
                  .map((e) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3.5),
                        child: Row(
                          children: [
                            Container(
                              width: 92,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: p.primary.withValues(alpha: 0.45)),
                              ),
                              child: Text(
                                e.$1,
                                maxLines: 1,
                                style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11.5,
                                    color: p.primary),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                e.$2,
                                style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary),
                              ),
                            ),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Compris')),
        ],
      ),
    );
    _scanFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    _syncMarketCfdCart();
    final p = FullTekThemes.paletteOf(context);
    final activeQuery = _manualSearchCtrl.text.trim().isNotEmpty
        ? _manualSearchCtrl.text.trim()
        : _scanCtrl.text.trim();
    final searchRes = _mkt.searchArticlesFast(
      activeQuery,
      rayonFilter: _selectedRayonId,
      limit: 60,
    );
    final filtered = searchRes.items;
    final totalMatches = searchRes.totalMatches;

    final changeDue =
        (_tenderedCashMru > _netTotal) ? (_tenderedCashMru - _netTotal) : 0.0;
    final activeLine = _selectedLine;

    // ═════════════════════════════════════════════════════════════════
    // ZONE MILIEU (flex: 4): SCANNER CODE-BARRES + TICKET EN COURS
    // ═════════════════════════════════════════════════════════════════
    final Widget zoneCart = Expanded(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('market_scanner_input'),
                    controller: _scanCtrl,
                    focusNode: _scanFocus,
                    autofocus: true,
                    // Supprime le clavier virtuel sur les bornes/tablettes tactiles tout en
                    // acceptant à 100 % les douchettes USB HID et claviers physiques.
                    keyboardType: widget.store.market.posInputMode == 'TOUCH'
                        ? TextInputType.none
                        : TextInputType.text,
                    onSubmitted: _handleScanSubmit,
                    onChanged: (val) {
                      final t = val.trim();
                      final mMatch =
                          RegExp(r'^(\d+(?:[.,]\d+)?)\s*[*xX]$').firstMatch(t);
                      if (mMatch != null) {
                        final m = double.tryParse(
                            mMatch.group(1)!.replaceAll(',', '.'));
                        if (m != null && m > 0 && m < 100000) {
                          setState(() => _pendingScanMultiplier = m);
                          _scanCtrl.clear();
                          _scanFocus.requestFocus();
                          _toast(
                            '✖️ Multiplicateur ×${_formatMult(m)} prêt — scannez ou cliquez un article !',
                          );
                          return;
                        }
                      }
                      setState(() {});
                    },
                    decoration: InputDecoration(
                      prefixIcon:
                          Icon(Icons.qr_code_scanner_rounded, color: p.primary),
                      hintText: _t(
                          'Scanner EAN, 1,33* ou 15* + Scan/Clic, Balance (20...) ou Nom',
                          'امسح الباركود EAN، أو 15* + مسح، أو باركود الميزان (22...) أو اسم المنتج'),
                      filled: true,
                      fillColor: p.surfaceAlt,
                      isDense: true,
                      suffixIcon: IconButton(
                        tooltip: 'Valider scan',
                        icon: const Icon(Icons.keyboard_return_rounded),
                        onPressed: () => _handleScanSubmit(_scanCtrl.text),
                      ),
                    ),
                  ),
                  if (_resumedParkedTicketId != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.shield_rounded,
                              size: 14, color: Color(0xFFB45309)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Ticket rappelé $_resumedParkedTicketId — protégé (PIN Gérant requis pour annuler)',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: _parkCurrentTicket,
                            child: const Text(
                              'Remettre en attente',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFB45309),
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_pendingScanMultiplier != null ||
                      RegExp(r'^\d+(?:[.,]\d+)?\s*[*xX]$')
                          .hasMatch(_scanCtrl.text.trim())) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.close_rounded,
                              size: 15, color: Color(0xFF059669)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _pendingScanMultiplier != null
                                  ? 'Multiplicateur ×${_formatMult(_pendingScanMultiplier!)} prêt — scannez le code-barres ou cliquez un article !'
                                  : 'Multiplicateur ${_scanCtrl.text.trim()} détecté — scannez directement le produit !',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ),
                          if (_pendingScanMultiplier != null)
                            InkWell(
                              onTap: () =>
                                  setState(() => _pendingScanMultiplier = null),
                              child: const Text(
                                'Annuler',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_mkt.kioskTickets.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Builder(builder: (_) {
                      final latest = _mkt.kioskTickets.first;
                      final extra = _mkt.kioskTickets.length - 1;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0EA5E9).withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                              color: const Color(0xFF0EA5E9)
                                  .withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.qr_code_scanner_rounded,
                                size: 17, color: Color(0xFF0284C7)),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'Borne ${latest.id} · ${latest.lines.length} art. · ${latest.totalMru.toStringAsFixed(0)} MRU${extra > 0 ? ' (+$extra)' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            if (extra > 0) ...[
                              TextButton(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                ),
                                onPressed: _openParkedTicketsDialog,
                                child: const Text('Liste [F7]',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800)),
                              ),
                              const SizedBox(width: 4),
                            ],
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0284C7),
                                foregroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                              ),
                              onPressed: () {
                                final tk =
                                    _mkt.consumeKioskTicketByCode(latest.id);
                                if (tk != null) _loadKioskTicketIntoCart(tk);
                              },
                              child: const Text('Charger',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.receipt_long_rounded,
                          color: p.primary, size: 19),
                      const SizedBox(width: 6),
                      Text(
                        '${_t('Ticket', 'تذكرة')} #${_mkt.activeTerminal.code}-${_mkt.activeTerminal.nextTicketSeq}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                          color: p.textPrimary,
                        ),
                      ),
                      const Spacer(),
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
                              onTap: () =>
                                  setState(() => _cartGridCardsMode = false),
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
                                      _t('Liste', 'قائمة'),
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
                              onTap: () =>
                                  setState(() => _cartGridCardsMode = true),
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
                                      _t('Carrés', 'مربعات'),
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
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${_cart.length} ${_t('ligne(s)', 'سطر')}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: p.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 12),
                  if (_crossSellSuggestions.isNotEmpty) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              const Color(0xFFF59E0B).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lightbulb_rounded,
                              size: 16, color: Color(0xFFD97706)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'Suggérer :',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                                ..._crossSellSuggestions.map(
                                  (sug) => InkWell(
                                    borderRadius: BorderRadius.circular(99),
                                    onTap: () {
                                      _addLine(article: sug, qty: 1.0);
                                      setState(() {
                                        _crossSellSuggestions
                                            .removeWhere((e) => e.id == sug.id);
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981)
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(99),
                                        border: Border.all(
                                            color: const Color(0xFF10B981)
                                                .withValues(alpha: 0.6)),
                                      ),
                                      child: Text(
                                        '+ ${sug.nameFr} (${sug.retailPriceMru.toStringAsFixed(0)} MRU)',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            onTap: () =>
                                setState(() => _crossSellSuggestions = []),
                            child: Icon(Icons.close_rounded,
                                size: 15, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Expanded(
                    child: _cart.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.qr_code_scanner_rounded,
                                    size: 44,
                                    color: p.textMuted.withValues(alpha: 0.45)),
                                const SizedBox(height: 8),
                                Text(
                                  'Prêt pour le scan code-barres',
                                  style: TextStyle(
                                      color: p.textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Scannez un produit ou utilisez le panneau fonctions / articles pesés',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: p.textMuted, fontSize: 11.5),
                                ),
                              ],
                            ),
                          )
                        : _cartGridCardsMode
                            ? LayoutBuilder(builder: (_, box) {
                                final cols = box.maxWidth >= 520
                                    ? 3
                                    : (box.maxWidth >= 250 ? 2 : 1);
                                return GridView.builder(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: cols,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 1.06,
                                  ),
                                  itemCount: _cart.length,
                                  itemBuilder: (_, idx) {
                                    final l = _cart[idx];
                                    final isSelected =
                                        activeLine?.lineId == l.lineId;
                                    final promoHit = _mkt.bestPromoForLine(
                                      article: l.article,
                                      qty: l.qty,
                                      unitPriceMru: l.effectiveUnitPriceMru,
                                      isPackaging: l.packaging != null,
                                      packMultiplier:
                                          l.packaging?.conversionFactor ?? 1.0,
                                    );
                                    final b =
                                        l.displayBreakdown(forTicket: false);
                                    final hasPhoto =
                                        l.article.photoUrl.trim().isNotEmpty;
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => setState(
                                          () => _selectedLineId = l.lineId),
                                      child: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          gradient: _is3dMarketMode
                                              ? LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: isSelected
                                                      ? [
                                                          p.primary.withValues(
                                                              alpha: 0.24),
                                                          p.primary.withValues(
                                                              alpha: 0.10),
                                                        ]
                                                      : [
                                                          Color.lerp(
                                                              p.surfaceAlt,
                                                              Colors.white,
                                                              0.08)!,
                                                          p.surfaceAlt,
                                                        ],
                                                )
                                              : null,
                                          color: _is3dMarketMode
                                              ? null
                                              : (isSelected
                                                  ? p.primary
                                                      .withValues(alpha: 0.14)
                                                  : p.surfaceAlt),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: _is3dMarketMode
                                              ? Border(
                                                  top: BorderSide(
                                                    color: Colors.white
                                                        .withValues(
                                                            alpha: isSelected
                                                                ? 0.38
                                                                : 0.22),
                                                    width: 1.2,
                                                  ),
                                                  left: BorderSide(
                                                    color: isSelected
                                                        ? p.primary
                                                        : p.border,
                                                    width:
                                                        isSelected ? 1.8 : 1.0,
                                                  ),
                                                  right: BorderSide(
                                                    color: isSelected
                                                        ? p.primary
                                                        : p.border,
                                                    width:
                                                        isSelected ? 1.8 : 1.0,
                                                  ),
                                                  bottom: BorderSide(
                                                    color: isSelected
                                                        ? Color.lerp(
                                                            p.primary,
                                                            Colors.black,
                                                            0.42)!
                                                        : Color.lerp(
                                                            p.border,
                                                            Colors.black,
                                                            0.36)!,
                                                    width: 4.5,
                                                  ),
                                                )
                                              : Border.all(
                                                  color: isSelected
                                                      ? p.primary
                                                      : p.border,
                                                  width:
                                                      isSelected ? 2.0 : 1.0,
                                                ),
                                          boxShadow: _is3dMarketMode
                                              ? [
                                                  BoxShadow(
                                                    color: isSelected
                                                        ? p.primary.withValues(
                                                            alpha: 0.26)
                                                        : Colors.black
                                                            .withValues(
                                                                alpha: 0.14),
                                                    blurRadius:
                                                        isSelected ? 12 : 7,
                                                    offset: const Offset(0, 4),
                                                  ),
                                                ]
                                              : null,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 30,
                                                  height: 30,
                                                  decoration: BoxDecoration(
                                                    color: p.primary
                                                        .withValues(alpha: 0.14),
                                                    borderRadius:
                                                        BorderRadius.circular(8),
                                                  ),
                                                  clipBehavior: Clip.antiAlias,
                                                  child: hasPhoto
                                                      ? Image.network(
                                                          l.article.photoUrl
                                                              .trim(),
                                                          fit: BoxFit.cover,
                                                          errorBuilder:
                                                              (_, __, ___) =>
                                                                  Icon(
                                                            l.article.isWeighed
                                                                ? Icons
                                                                    .scale_rounded
                                                                : Icons
                                                                    .shopping_bag_rounded,
                                                            size: 16,
                                                            color: p.primary,
                                                          ),
                                                        )
                                                      : Icon(
                                                          l.article.isWeighed
                                                              ? Icons
                                                                  .scale_rounded
                                                              : Icons
                                                                  .shopping_bag_rounded,
                                                          size: 16,
                                                          color: p.primary,
                                                        ),
                                                ),
                                                const Spacer(),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: p.primary,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            99),
                                                  ),
                                                  child: Text(
                                                    b.qtyLabel,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      color: p.onPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Expanded(
                                              child: Text(
                                                l.displayLabel,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w900,
                                                  fontSize: 11.5,
                                                  height: 1.15,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                            ),
                                            if (promoHit != null ||
                                                l.tierTag.isNotEmpty)
                                              Text(
                                                promoHit != null
                                                    ? '🎁 -${promoHit.discountMru.toStringAsFixed(0)} MRU'
                                                    : l.tierTag,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF10B981),
                                                ),
                                              ),
                                            const SizedBox(height: 3),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${_mkt.formatCashMru(l.lineTotalTtc)} MRU',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      fontSize: 12.5,
                                                      color: p.primary,
                                                    ),
                                                  ),
                                                ),
                                                if (!l.article.isWeighed) ...[
                                                  InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            9),
                                                    onTap: () {
                                                      if (l.qty <= 1 &&
                                                          _resumedParkedTicketId !=
                                                              null &&
                                                          _cart.length <= 1) {
                                                        _guardResumedParkedTicketEmpty(
                                                          actionLabel:
                                                              'Retrait dernier article (${l.displayLabel})',
                                                        );
                                                        return;
                                                      }
                                                      setState(() {
                                                        if (l.qty > 1) {
                                                          l.qty -= 1;
                                                        } else {
                                                          _cart.removeAt(idx);
                                                        }
                                                      });
                                                    },
                                                    child: Container(
                                                      width: 30,
                                                      height: 30,
                                                      alignment:
                                                          Alignment.center,
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                                0xFFF59E0B)
                                                            .withValues(
                                                                alpha: 0.20),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(9),
                                                        border: Border.all(
                                                          color: const Color(
                                                                  0xFFF59E0B)
                                                              .withValues(
                                                                  alpha: 0.65),
                                                        ),
                                                      ),
                                                      child: const Icon(
                                                        Icons.remove_rounded,
                                                        size: 20,
                                                        color:
                                                            Color(0xFFF59E0B),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            9),
                                                    onTap: () => setState(
                                                        () => l.qty += 1),
                                                    child: Container(
                                                      width: 30,
                                                      height: 30,
                                                      alignment:
                                                          Alignment.center,
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                                0xFF10B981)
                                                            .withValues(
                                                                alpha: 0.22),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(9),
                                                        border: Border.all(
                                                          color: const Color(
                                                                  0xFF10B981)
                                                              .withValues(
                                                                  alpha: 0.7),
                                                        ),
                                                      ),
                                                      child: const Icon(
                                                        Icons.add_rounded,
                                                        size: 20,
                                                        color:
                                                            Color(0xFF10B981),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                );
                              })
                            : ListView.separated(
                                itemCount: _cart.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (_, idx) {
                              final l = _cart[idx];
                              final isSelected =
                                  activeLine?.lineId == l.lineId;
                              final promoHit = _mkt.bestPromoForLine(
                                article: l.article,
                                qty: l.qty,
                                unitPriceMru: l.effectiveUnitPriceMru,
                                isPackaging: l.packaging != null,
                                packMultiplier:
                                    l.packaging?.conversionFactor ?? 1.0,
                              );
                              return InkWell(
                                onTap: () => setState(
                                    () => _selectedLineId = l.lineId),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? p.primary.withValues(alpha: 0.12)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                    border: isSelected
                                        ? Border.all(
                                            color: p.primary
                                                .withValues(alpha: 0.45))
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    l.displayLabel,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 12.5,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                ),
                                                if (l.tierTag.isNotEmpty) ...[
                                                  const SizedBox(width: 4),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 4,
                                                        vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: Colors.amber
                                                          .withValues(
                                                              alpha: 0.22),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: Text(
                                                      l.tierTag,
                                                      style: const TextStyle(
                                                          fontSize: 9,
                                                          fontWeight:
                                                              FontWeight.w900,
                                                          color: Colors.amber),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            Builder(builder: (_) {
                                              final b = l.displayBreakdown(
                                                  forTicket: false);
                                              final lineDisc = l.lineDiscountMru;
                                              return Text(
                                                '${b.qtyLabel} ${b.displayedUnitPriceMru.toStringAsFixed(0)} MRU'
                                                '${b.qtyLabel != '${l.qty.toStringAsFixed(0)}x' && !l.article.isWeighed ? ' (Stock: -${l.baseUnitsToDeduct.toStringAsFixed(0)} ${l.article.baseUnit})' : ''}'
                                                '${lineDisc > 0.01 ? ' · 🏷️ -${lineDisc.toStringAsFixed(0)} MRU' : ''}'
                                                '${promoHit != null ? '  · 🎁 -${promoHit.discountMru.toStringAsFixed(0)} MRU' : ''}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: (promoHit != null ||
                                                          lineDisc > 0.01)
                                                      ? const Color(0xFF10B981)
                                                      : p.textMuted,
                                                  fontWeight: (promoHit != null ||
                                                          lineDisc > 0.01)
                                                      ? FontWeight.w800
                                                      : FontWeight.w500,
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      ),
                                      SizedBox(
                                        width: 54,
                                        child: l.article.isWeighed
                                            ? const SizedBox.shrink()
                                            : Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  IconButton(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    constraints:
                                                        const BoxConstraints(),
                                                    padding:
                                                        const EdgeInsets.all(3),
                                                    icon: const Icon(
                                                        Icons
                                                            .remove_circle_outline,
                                                        size: 18),
                                                    onPressed: () {
                                                      if (l.qty <= 1 &&
                                                          _resumedParkedTicketId !=
                                                              null &&
                                                          _cart.length <= 1) {
                                                        _guardResumedParkedTicketEmpty(
                                                          actionLabel:
                                                              'Retrait dernier article (${l.displayLabel})',
                                                        );
                                                        return;
                                                      }
                                                      setState(() {
                                                        if (l.qty > 1) {
                                                          l.qty -= 1;
                                                        } else {
                                                          _cart.removeAt(idx);
                                                        }
                                                      });
                                                    },
                                                  ),
                                                  IconButton(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    constraints:
                                                        const BoxConstraints(),
                                                    padding:
                                                        const EdgeInsets.all(3),
                                                    icon: const Icon(
                                                        Icons
                                                            .add_circle_outline,
                                                        size: 18),
                                                    onPressed: () => setState(
                                                        () => l.qty += 1),
                                                  ),
                                                ],
                                              ),
                                      ),
                                      const SizedBox(width: 4),
                                      SizedBox(
                                        width: 82,
                                        child: Text(
                                          '${_mkt.formatCashMru(l.lineTotalTtc)} MRU',
                                          textAlign: TextAlign.right,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Total HT · TVA (16%)',
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted)),
                            Text(
                                '${_totalHt.toStringAsFixed(0)} · ${_totalVat16.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary)),
                          ],
                        ),
                        if (_autoPromoMru > 0.01) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('🎁 Promos Auto (2+1 / Offres)',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF10B981))),
                              Text('-${_autoPromoMru.toStringAsFixed(0)} MRU',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF10B981))),
                            ],
                          ),
                        ],
                        if (_discountMru > 0.01) ...[
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  _discountFixedMru > 0.01
                                      ? 'Remise Globale (Montant)'
                                      : 'Remise Globale (-${_discountPercent.toStringAsFixed(0)}%)',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.warning)),
                              Text('-${_discountMru.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.warning)),
                            ],
                          ),
                        ],
                        const Divider(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(_t('NET À PAYER', 'الصافي للدفع'),
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                    color: p.textPrimary)),
                            Text(
                              '${_mkt.formatCashMru(_netTotal)} MRU',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 22,
                                color: p.primary,
                              ),
                            ),
                          ],
                        ),
                        if (_tenderedCashMru > 0) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  '${_t('Reçu Cash', 'المستلم نقداً')} : ${_tenderedCashMru.toStringAsFixed(0)} MRU',
                                  style: TextStyle(
                                      fontSize: 11.5, color: p.textMuted)),
                              Text(
                                '${_t('Rendu', 'الباقي')} : ${changeDue.toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.amber,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );

    // ═════════════════════════════════════════════════════════════════
    // ZONE DROITE (flex: 4): GRAND PANNEAU BOUTONS DE FONCTION CAISSE
    // + PAVÉ NUMÉRIQUE TACTILE + RÈGLEMENTS EXPRESS
    // ═════════════════════════════════════════════════════════════════
    final Widget zoneControls = Expanded(
            flex: 4,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _t('Fonctions Caisse Supermarché',
                              'وظائف صندوق السوبرماركت'),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12.5,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: _openShortcutsHelpDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: p.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.keyboard_rounded,
                                  size: 13, color: p.primary),
                              const SizedBox(width: 4),
                              Text(
                                'F1–F12',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: p.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _funcBtn(
                          icon: Icons.numbers_rounded,
                          label: _t('Qté [F5]', 'الكمية [F5]'),
                          color: const Color(0xFF0EA5E9),
                          onTap: _openQuantityDialog,
                          compact: true,
                          height: 40,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _funcBtn(
                          icon: Icons.qr_code_scanner_rounded,
                          label: _t('Code/Nom [F2]', 'بحث منتج [F2]'),
                          color: p.primary,
                          onTap: _openArticleSearchDialog,
                          compact: true,
                          height: 40,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _funcBtn(
                          icon: Icons.remove_shopping_cart_rounded,
                          label: _t('Suppr. [Del]', 'حذف [Del]'),
                          color: const Color(0xFFEA580C),
                          onTap: _cart.isEmpty ? null : _deleteSelectedLine,
                          compact: true,
                          height: 40,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_mkt.isKeyboardMode)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: _is3dMarketMode
                              ? LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color.lerp(p.surfaceAlt, Colors.white, 0.06)!,
                                    p.surfaceAlt,
                                  ],
                                )
                              : null,
                          color: _is3dMarketMode ? null : p.surfaceAlt,
                          borderRadius: BorderRadius.circular(14),
                          border: _is3dMarketMode
                              ? Border(
                                  top: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    width: 1.2,
                                  ),
                                  left: BorderSide(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.45),
                                  ),
                                  right: BorderSide(
                                    color: const Color(0xFF10B981)
                                        .withValues(alpha: 0.45),
                                  ),
                                  bottom: BorderSide(
                                    color: Color.lerp(
                                        const Color(0xFF10B981),
                                        Colors.black,
                                        0.48)!,
                                    width: 4.5,
                                  ),
                                )
                              : Border.all(
                                  color: const Color(0xFF10B981)
                                      .withValues(alpha: 0.45),
                                ),
                          boxShadow: _is3dMarketMode
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    blurRadius: 12,
                                    offset: const Offset(0, 5),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.keyboard_rounded,
                                    size: 16, color: Color(0xFF10B981)),
                                const SizedBox(width: 6),
                                Text(
                                  _t('Encaissement 100% Clavier (Sans Tactile)',
                                      'التحصيل السريع بلوحة المفاتيح'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Container(
                              decoration: _is3dMarketMode
                                  ? BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color.lerp(
                                              p.surface, Colors.white, 0.08)!,
                                          p.surface,
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border(
                                        top: BorderSide(
                                          color: Colors.white
                                              .withValues(alpha: 0.28),
                                          width: 1.2,
                                        ),
                                        left: BorderSide(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.45),
                                        ),
                                        right: BorderSide(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.45),
                                        ),
                                        bottom: const BorderSide(
                                          color: Color(0xFF047857),
                                          width: 4.0,
                                        ),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF10B981)
                                              .withValues(alpha: 0.16),
                                          blurRadius: 10,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    )
                                  : null,
                              child: TextField(
                              controller: _cashReceivedCtrl,
                              focusNode: _cashReceivedFocus,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w900),
                              onChanged: (val) {
                                final v = double.tryParse(
                                    val.trim().replaceAll(',', '.'));
                                setState(() => _tenderedCashMru = v ?? 0.0);
                              },
                              onSubmitted: (val) {
                                if (_cart.isEmpty) return;
                                final v = double.tryParse(
                                    val.trim().replaceAll(',', '.'));
                                setState(() {
                                  _tenderedCashMru =
                                      (v != null && v > 0) ? v : _netTotal;
                                });
                                _completeMarketCheckout('Espèces');
                              },
                              decoration: InputDecoration(
                                labelText: _t(
                                    'Montant Reçu Cash (MRU) [F4] → Entrée valide',
                                    'المبلغ المستلم نقداً (MRU) [F4] ← Enter للتأكيد'),
                                hintText: _netTotal > 0
                                    ? _t('Ex: ${_netTotal.toStringAsFixed(0)} ou 2000',
                                        'مثال: ${_netTotal.toStringAsFixed(0)} أو 2000')
                                    : _t('Tapez le montant remis par le client',
                                        'أدخل المبلغ المسلم من الزبون'),
                                filled: !_is3dMarketMode,
                                fillColor: p.surface,
                                border: _is3dMarketMode
                                    ? InputBorder.none
                                    : null,
                                enabledBorder: _is3dMarketMode
                                    ? InputBorder.none
                                    : null,
                                focusedBorder: _is3dMarketMode
                                    ? InputBorder.none
                                    : null,
                                contentPadding: _is3dMarketMode
                                    ? const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 10)
                                    : null,
                                prefixIcon: const Icon(Icons.payments_rounded,
                                    color: Color(0xFF10B981)),
                                suffixIcon: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.white,
                                      elevation: _is3dMarketMode ? 4 : 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    onPressed: _cart.isEmpty
                                        ? null
                                        : () {
                                            final v = double.tryParse(
                                                _cashReceivedCtrl.text
                                                    .trim()
                                                    .replaceAll(',', '.'));
                                            setState(() {
                                              _tenderedCashMru =
                                                  (v != null && v > 0)
                                                      ? v
                                                      : _netTotal;
                                            });
                                            _completeMarketCheckout('Espèces');
                                          },
                                    child: Text(_t('Encaisser ↵', 'تأكيد ↵'),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900)),
                                  ),
                                ),
                              ),
                            ),
                            ),
                            const SizedBox(height: 10),
                            Builder(builder: (_) {
                              final isShort = _cart.isNotEmpty &&
                                  _tenderedCashMru > 0.01 &&
                                  _tenderedCashMru + 0.01 < _netTotal;
                              final shortfall = isShort
                                  ? (_netTotal - _tenderedCashMru)
                                  : 0.0;
                              final accentBorder = isShort
                                  ? const Color(0xFFDC2626)
                                  : (changeDue > 0
                                      ? const Color(0xFFF59E0B)
                                      : p.border);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: _is3dMarketMode
                                      ? LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: isShort
                                              ? [
                                                  const Color(0xFFDC2626)
                                                      .withValues(alpha: 0.22),
                                                  const Color(0xFFDC2626)
                                                      .withValues(alpha: 0.10),
                                                ]
                                              : (changeDue > 0
                                                  ? [
                                                      const Color(0xFFF59E0B)
                                                          .withValues(
                                                              alpha: 0.24),
                                                      const Color(0xFFF59E0B)
                                                          .withValues(
                                                              alpha: 0.12),
                                                    ]
                                                  : [
                                                      Color.lerp(
                                                          p.surface,
                                                          Colors.white,
                                                          0.08)!,
                                                      p.surface,
                                                    ]),
                                        )
                                      : null,
                                  color: _is3dMarketMode
                                      ? null
                                      : (isShort
                                          ? const Color(0xFFDC2626)
                                              .withValues(alpha: 0.14)
                                          : (changeDue > 0
                                              ? const Color(0xFFF59E0B)
                                                  .withValues(alpha: 0.16)
                                              : p.surface)),
                                  borderRadius: BorderRadius.circular(12),
                                  border: _is3dMarketMode
                                      ? Border(
                                          top: BorderSide(
                                            color: Colors.white
                                                .withValues(alpha: 0.28),
                                            width: 1.2,
                                          ),
                                          left: BorderSide(color: accentBorder),
                                          right:
                                              BorderSide(color: accentBorder),
                                          bottom: BorderSide(
                                            color: Color.lerp(accentBorder,
                                                Colors.black, 0.38)!,
                                            width: 4.0,
                                          ),
                                        )
                                      : Border.all(color: accentBorder),
                                  boxShadow: _is3dMarketMode
                                      ? [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.12),
                                            blurRadius: 8,
                                            offset: const Offset(0, 4),
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      isShort
                                          ? _t('⛔ MANQUE À PAYER', '⛔ المبلغ المتبقي')
                                          : _t('RENDU MONNAIE', 'الباقي للزبون'),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: isShort
                                            ? const Color(0xFFDC2626)
                                            : p.textMuted,
                                      ),
                                    ),
                                    Text(
                                      isShort
                                          ? '-${shortfall.toStringAsFixed(0)} MRU'
                                          : '${changeDue.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w900,
                                        color: isShort
                                            ? const Color(0xFFDC2626)
                                            : (changeDue > 0
                                                ? const Color(0xFFD97706)
                                                : p.textPrimary),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 8),
                            // Tableau permanent des raccourcis clavier (FR + عربي)
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: p.border),
                                ),
                                child: SingleChildScrollView(
                                  child: Builder(builder: (_) {
                                    const shortcuts = [
                                      ('15*+Scan', 'Qté × Scan', 'الكمية × المسح'),
                                      ('F2', 'Recherche', 'بحث منتج'),
                                      ('F3', 'Prix', 'عارض السعر'),
                                      ('F4', 'Espèces', 'نقداً'),
                                      ('F5', 'Quantité', 'تعديل الكمية'),
                                      ('F6', 'Attente', 'تعليق تذكرة'),
                                      ('F7', 'Rappel', 'استرجاع تذكرة'),
                                      ('F8', 'Remise', 'تخفيض'),
                                      ('F9', 'Annul.', 'إلغاء / إرجاع'),
                                      ('F10', 'Client/Emp', 'حساب زبون/موظف'),
                                      ('F11', 'Autres', 'وسائل أخرى'),
                                      ('F12', 'Vider', 'مسح التذكرة'),
                                      ('Suppr', 'Suppr Ligne', 'حذف سطر'),
                                      ('Ctrl+P', 'Dern. Ticket', 'إعادة طباعة'),
                                      ('Alt+1/B', 'Bankily', 'بنكيلي'),
                                      ('Alt+2/S', 'Sedad', 'سداد'),
                                      ('Alt+3/M', 'Masrivi', 'مصرفي'),
                                      ('Alt+4/K', 'BIM-Bank', 'بيم بنك'),
                                    ];
                                    Widget cell((String, String, String) sc) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 8),
                                        decoration: _is3dMarketMode
                                            ? BoxDecoration(
                                                gradient: LinearGradient(
                                                  colors: [
                                                    p.surface,
                                                    p.surfaceAlt,
                                                  ],
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border(
                                                  top: BorderSide(
                                                    color: Colors.white
                                                        .withValues(alpha: 0.30),
                                                    width: 1.2,
                                                  ),
                                                  left: BorderSide(
                                                      color: p.border),
                                                  right: BorderSide(
                                                      color: p.border),
                                                  bottom: BorderSide(
                                                    color: p.primary.withValues(
                                                        alpha: 0.65),
                                                    width: 3.5,
                                                  ),
                                                ),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black
                                                        .withValues(
                                                            alpha: 0.16),
                                                    blurRadius: 4,
                                                    offset: const Offset(0, 2),
                                                  ),
                                                ],
                                              )
                                            : BoxDecoration(
                                                color: p.surfaceAlt,
                                                borderRadius:
                                                    BorderRadius.circular(7),
                                                border:
                                                    Border.all(color: p.border),
                                              ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 74,
                                              alignment: Alignment.center,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                      vertical: 3),
                                              decoration: _is3dMarketMode
                                                  ? BoxDecoration(
                                                      gradient: LinearGradient(
                                                        colors: [
                                                          p.primary,
                                                          Color.alphaBlend(
                                                              Colors.black
                                                                  .withValues(
                                                                      alpha:
                                                                          0.25),
                                                              p.primary),
                                                        ],
                                                        begin:
                                                            Alignment.topCenter,
                                                        end: Alignment
                                                            .bottomCenter,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              5),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: p.primary
                                                              .withValues(
                                                                  alpha: 0.35),
                                                          blurRadius: 3,
                                                          offset: const Offset(
                                                              0, 1.5),
                                                        ),
                                                      ],
                                                    )
                                                  : BoxDecoration(
                                                      color: p.primary
                                                          .withValues(
                                                              alpha: 0.15),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  sc.$1,
                                                  maxLines: 1,
                                                  textAlign: TextAlign.center,
                                                  style: TextStyle(
                                                    fontFamily: 'monospace',
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w900,
                                                    color: _is3dMarketMode
                                                        ? Colors.white
                                                        : p.primary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      sc.$2,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      textAlign: TextAlign.left,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: p.textPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      sc.$3,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      textAlign: TextAlign.right,
                                                      textDirection:
                                                          TextDirection.rtl,
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: p.textMuted,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }

                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (var i = 0;
                                            i < shortcuts.length;
                                            i += 2)
                                          Padding(
                                            padding: EdgeInsets.only(
                                                bottom:
                                                    i + 2 < shortcuts.length
                                                        ? 4
                                                        : 0),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                    child: cell(shortcuts[i])),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                    child: cell(
                                                        shortcuts[i + 1])),
                                              ],
                                            ),
                                          ),
                                      ],
                                    );
                                  }),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _keypadBuffer.isEmpty
                                  ? 'Tapez Qté/Poids (ex: 1.3 ou 4) puis scannez / touchez'
                                  : _keypadBuffer,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w900,
                                fontSize: _keypadBuffer.isEmpty ? 11.5 : 17,
                                color: _keypadBuffer.isEmpty
                                    ? p.textMuted
                                    : p.textPrimary,
                              ),
                            ),
                          ),
                          if (_keypadBuffer.isNotEmpty) ...[
                            TextButton(
                              style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact),
                              onPressed: _openQuantityDialog,
                              child: const Text('→ Qté'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact),
                              onPressed: () {
                                final v = double.tryParse(
                                    _keypadBuffer.replaceAll(',', '.'));
                                if (v != null && v > 0) {
                                  setState(() {
                                    _tenderedCashMru = v;
                                    _keypadBuffer = '';
                                  });
                                }
                              },
                              child: const Text('→ Cash'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact),
                              onPressed: () {
                                final code = _keypadBuffer;
                                setState(() => _keypadBuffer = '');
                                _handleScanSubmit(code);
                              },
                              child: const Text('→ Code'),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Column(
                        children: [
                          for (final row in const [
                            ['7', '8', '9'],
                            ['4', '5', '6'],
                            ['1', '2', '3'],
                            ['C', '0', '.', '×'],
                          ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Row(
                                  children: row.map((k) {
                                    final isClear = k == 'C';
                                    final isMult = k == '×';
                                    return Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 2.5),
                                        child: Material(
                                          color: isClear
                                              ? p.danger.withValues(alpha: 0.14)
                                              : (isMult
                                                  ? const Color(0xFF059669)
                                                      .withValues(alpha: 0.18)
                                                  : p.surfaceAlt),
                                          borderRadius:
                                              BorderRadius.circular(9),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(9),
                                            onTap: () => _tapKeypad(k),
                                            child: Container(
                                              alignment: Alignment.center,
                                              decoration: _is3dMarketMode
                                                  ? BoxDecoration(
                                                      gradient: LinearGradient(
                                                        colors: isClear
                                                            ? [
                                                                p.danger.withValues(
                                                                    alpha: 0.25),
                                                                p.danger.withValues(
                                                                    alpha: 0.10),
                                                              ]
                                                            : (isMult
                                                                ? [
                                                                    const Color(
                                                                            0xFF10B981)
                                                                        .withValues(
                                                                            alpha:
                                                                                0.28),
                                                                    const Color(
                                                                            0xFF059669)
                                                                        .withValues(
                                                                            alpha:
                                                                                0.12),
                                                                  ]
                                                                : [
                                                                    p.surface,
                                                                    p.surfaceAlt,
                                                                  ]),
                                                        begin:
                                                            Alignment.topCenter,
                                                        end: Alignment
                                                            .bottomCenter,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                      border: Border(
                                                        top: BorderSide(
                                                          color: Colors.white
                                                              .withValues(
                                                                  alpha: 0.26),
                                                          width: 1.3,
                                                        ),
                                                        left: BorderSide(
                                                            color: isClear
                                                                ? p.danger
                                                                    .withValues(
                                                                        alpha:
                                                                            0.45)
                                                                : (isMult
                                                                    ? const Color(
                                                                            0xFF059669)
                                                                        .withValues(
                                                                            alpha:
                                                                                0.6)
                                                                    : p.border)),
                                                        right: BorderSide(
                                                            color: isClear
                                                                ? p.danger
                                                                    .withValues(
                                                                        alpha:
                                                                            0.45)
                                                                : (isMult
                                                                    ? const Color(
                                                                            0xFF059669)
                                                                        .withValues(
                                                                            alpha:
                                                                                0.6)
                                                                    : p.border)),
                                                        bottom: BorderSide(
                                                          color: isClear
                                                              ? p.danger
                                                              : (isMult
                                                                  ? const Color(
                                                                      0xFF059669)
                                                                  : p.primary
                                                                      .withValues(
                                                                          alpha:
                                                                              0.55)),
                                                          width: 4.0,
                                                        ),
                                                      ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: Colors.black
                                                              .withValues(
                                                                  alpha: 0.24),
                                                          blurRadius: 6,
                                                          offset: const Offset(
                                                              0, 3),
                                                        ),
                                                      ],
                                                    )
                                                  : BoxDecoration(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              9),
                                                      border: Border.all(
                                                          color: isClear
                                                              ? p.danger
                                                                  .withValues(
                                                                      alpha:
                                                                          0.35)
                                                              : (isMult
                                                                  ? const Color(
                                                                          0xFF059669)
                                                                      .withValues(
                                                                          alpha:
                                                                              0.55)
                                                                  : p.border)),
                                                    ),
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  k,
                                                  style: TextStyle(
                                                    fontSize: isMult ? 20 : 17,
                                                    fontWeight: FontWeight.w900,
                                                    color: isClear
                                                        ? p.danger
                                                        : (isMult
                                                            ? const Color(
                                                                0xFF059669)
                                                            : p.textPrimary),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      for (final (idx, entry) in <(String, double?)>[
                        ('Exact', null),
                        ('200', 200),
                        ('500', 500),
                        ('1000', 1000),
                        ('2000', 2000),
                        ('5000', 5000),
                      ].indexed) ...[
                        if (idx > 0) const SizedBox(width: 5),
                        Expanded(
                          child: _is3dMarketMode
                              ? Opacity(
                                  opacity: _cart.isEmpty ? 0.45 : 1.0,
                                  child: SizedBox(
                                    height: 32,
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: _cart.isEmpty
                                            ? null
                                            : () => setState(() {
                                                  _tenderedCashMru =
                                                      entry.$2 ?? _netTotal;
                                                  if (_mkt.isKeyboardMode) {
                                                    _cashReceivedCtrl.text =
                                                        _tenderedCashMru
                                                            .toStringAsFixed(0);
                                                  }
                                                }),
                                        child: Container(
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [p.surface, p.surfaceAlt],
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border(
                                              top: BorderSide(
                                                color: Colors.white
                                                    .withValues(alpha: 0.30),
                                              ),
                                              left: BorderSide(color: p.border),
                                              right:
                                                  BorderSide(color: p.border),
                                              bottom: BorderSide(
                                                color: p.primary
                                                    .withValues(alpha: 0.70),
                                                width: 3.5,
                                              ),
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black
                                                    .withValues(alpha: 0.18),
                                                blurRadius: 4,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Text(
                                            entry.$1,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w900,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : SizedBox(
                                  height: 40,
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      backgroundColor: p.surfaceAlt,
                                      foregroundColor: p.textPrimary,
                                      side: BorderSide(color: p.border),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(9)),
                                    ),
                                    onPressed: _cart.isEmpty
                                        ? null
                                        : () => setState(() {
                                              _tenderedCashMru =
                                                  entry.$2 ?? _netTotal;
                                              if (_mkt.isKeyboardMode) {
                                                _cashReceivedCtrl.text =
                                                    _tenderedCashMru
                                                        .toStringAsFixed(0);
                                              }
                                            }),
                                    child: Text(
                                      entry.$1,
                                      maxLines: 1,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _payBtn(
                          label: 'Espèces [F4]',
                          color: const Color(0xFF10B981),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _completeMarketCheckout('Espèces'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Bankily [Alt+1/B]',
                          color: const Color(0xFFF59E0B),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _initiateMarketWalletCheckout('Bankily'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Sedad [Alt+2/S]',
                          color: const Color(0xFF0EA5E9),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _initiateMarketWalletCheckout('Sedad'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _payBtn(
                          label: 'Masrivi [Alt+3/M]',
                          color: const Color(0xFF2563EB),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _initiateMarketWalletCheckout('Masrivi'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Bimbank [Alt+4/K]',
                          color: const Color(0xFFEF4444),
                          onTap: _cart.isEmpty
                              ? null
                              : () => _initiateMarketWalletCheckout('BIM-Bank'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _payBtn(
                          label: 'Mixte / Autres [F11]',
                          color: const Color(0xFF8B5CF6),
                          onTap: _cart.isEmpty
                              ? null
                              : _openOtherPaymentMethodsDialog,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

    // ═════════════════════════════════════════════════════════════════
    // ZONE GAUCHE (flex: 3): LOGO MAGASIN EN HAUT + FAMILLES & ARTICLES
    // (Fruits, Légumes, Boucherie, Articles sans code-barres)
    // ═════════════════════════════════════════════════════════════════
    final Widget zoneQuickAndLogo = Expanded(
            flex: 3,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo du Supermarché en HAUT de la colonne gauche
                  _buildStoreLogoCard(context),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.scale_rounded,
                          color: Colors.teal, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Builder(builder: (_) {
                          final dep =
                              DepotPosLinkService.linkedDepotForTerminal(
                            widget.store.tenantCode,
                            _mkt.activeTerminal.code,
                            isMarket: true,
                          );
                          return Text(
                            '${dep.iconEmoji} ${dep.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              color: p.textPrimary,
                            ),
                          );
                        }),
                      ),
                      InkWell(
                        key: const Key('market_pos_3d_toggle_btn'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          setState(() => _is3dMarketMode = !_is3dMarketMode);
                          localStorageWrite(
                            'fulltek_market_3d_mode_v1',
                            _is3dMarketMode ? 'true' : 'false',
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            gradient: _is3dMarketMode
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFF10B981),
                                      Color(0xFF047857)
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  )
                                : null,
                            color: _is3dMarketMode ? null : p.surfaceAlt,
                            borderRadius: BorderRadius.circular(8),
                            border: Border(
                              top: BorderSide(
                                  color: _is3dMarketMode
                                      ? const Color(0xFF6EE7B7)
                                      : p.border),
                              left: BorderSide(
                                  color: _is3dMarketMode
                                      ? const Color(0xFF059669)
                                      : p.border),
                              right: BorderSide(
                                  color: _is3dMarketMode
                                      ? const Color(0xFF059669)
                                      : p.border),
                              bottom: BorderSide(
                                color: _is3dMarketMode
                                    ? const Color(0xFF064E3B)
                                    : p.border,
                                width: _is3dMarketMode ? 2.5 : 1.0,
                              ),
                            ),
                          ),
                          child: Text(
                            _is3dMarketMode ? '🧊 3D ON' : '🧊 3D',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              color:
                                  _is3dMarketMode ? Colors.white : p.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // High-Speed Read-Only Article Search (2-4 letters, handles 100k+ articles)
                  TextField(
                    key: const Key('market_manual_name_search'),
                    controller: _manualSearchCtrl,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (filtered.length == 1) {
                        _onTapArticle(filtered.first);
                        setState(() => _manualSearchCtrl.clear());
                      }
                    },
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded,
                          size: 18, color: p.primary),
                      hintText: _t('Rechercher par nom (2–4 lettres)...',
                          'ابحث عن منتج بالاسم...'),
                      filled: true,
                      fillColor: p.surfaceAlt,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      suffixIcon: _manualSearchCtrl.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Effacer',
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () =>
                                  setState(() => _manualSearchCtrl.clear()),
                            )
                          : null,
                    ),
                  ),
                  if (totalMatches > filtered.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Top ${filtered.length} sur $totalMatches résultats — tapez 1–2 lettres de plus',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: p.textMuted),
                      ),
                    ),
                  const SizedBox(height: 6),
                  // Accès rapide 2 boutons : Pesés/Sans EAN + Familles/Articles (libère tout l'espace pour les fonctions!)
                  Row(
                    children: [
                      Expanded(
                        child: _funcBtn(
                          icon: Icons.scale_rounded,
                          label: _t('Pesés / Sans EAN', 'الموزون / بدون باركود'),
                          color: (_showLeftCatalogBrowser &&
                                  _selectedRayonId == 'WEIGHED')
                              ? const Color(0xFF047857)
                              : const Color(0xFF059669),
                          onTap: () => setState(() {
                            if (_showLeftCatalogBrowser &&
                                _selectedRayonId == 'WEIGHED' &&
                                _manualSearchCtrl.text.trim().isEmpty) {
                              _showLeftCatalogBrowser = false;
                            } else {
                              _selectedRayonId = 'WEIGHED';
                              _showLeftCatalogBrowser = true;
                            }
                          }),
                          compact: true,
                          height: 38,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _funcBtn(
                          icon: _showLeftCatalogBrowser
                              ? Icons.apps_rounded
                              : Icons.folder_open_rounded,
                          label: _showLeftCatalogBrowser
                              ? _t('← Fonctions Caisse', '← وظائف الصندوق')
                              : _t('Familles / Articles (${_mkt.articles.length})',
                                  'العائلات والمنتجات (${_mkt.articles.length})'),
                          color: _showLeftCatalogBrowser
                              ? const Color(0xFF475569)
                              : p.primary,
                          onTap: () => setState(() {
                            if (_showLeftCatalogBrowser) {
                              _showLeftCatalogBrowser = false;
                              _manualSearchCtrl.clear();
                            } else {
                              _selectedRayonId = 'ALL';
                              _showLeftCatalogBrowser = true;
                            }
                          }),
                          compact: true,
                          height: 38,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_showLeftCatalogBrowser ||
                      _manualSearchCtrl.text.trim().isNotEmpty) ...[
                  Builder(builder: (_) {
                    final filters = <({String id, String label})>[
                      (
                        id: 'WEIGHED',
                        label: _t('⚖️ Pesés / Sans EAN', '⚖️ الموزون / بدون باركود')
                      ),
                      (
                        id: 'ALL',
                        label: _t('Tout (${_mkt.articles.length})',
                            'الكل (${_mkt.articles.length})')
                      ),
                      for (final r in (_mkt.famillesOf(null).isNotEmpty
                          ? _mkt.famillesOf(null)
                          : _mkt.rayons))
                        (
                          id: r.id,
                          label: (_isAr && r.nameAr.trim().isNotEmpty)
                              ? r.nameAr
                              : r.nameFr
                        ),
                    ];
                    final rows = <Widget>[];
                    for (var i = 0; i < filters.length; i += 2) {
                      final left = filters[i];
                      final right =
                          (i + 1 < filters.length) ? filters[i + 1] : null;
                      Widget buildCell(({String id, String label}) item) {
                        final selected = _selectedRayonId == item.id;
                        return Tooltip(
                          message: item.label,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () =>
                                setState(() => _selectedRayonId = item.id),
                            child: Container(
                              height: 30,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
                              alignment: Alignment.center,
                              decoration: _is3dMarketMode
                                  ? BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: selected
                                            ? const [
                                                Color(0xFF10B981),
                                                Color(0xFF047857)
                                              ]
                                            : [p.surface, p.surfaceAlt],
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border(
                                        top: BorderSide(
                                          color: Colors.white.withValues(
                                              alpha: selected ? 0.38 : 0.22),
                                        ),
                                        left: BorderSide(
                                          color: selected
                                              ? const Color(0xFF059669)
                                              : p.border,
                                        ),
                                        right: BorderSide(
                                          color: selected
                                              ? const Color(0xFF059669)
                                              : p.border,
                                        ),
                                        bottom: BorderSide(
                                          color: selected
                                              ? const Color(0xFF064E3B)
                                              : p.primary
                                                  .withValues(alpha: 0.55),
                                          width: 3.5,
                                        ),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.22),
                                          blurRadius: 5,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    )
                                  : BoxDecoration(
                                      color: selected
                                          ? const Color(0xFF10B981)
                                          : p.surfaceAlt,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: selected
                                            ? const Color(0xFF059669)
                                            : p.border,
                                      ),
                                    ),
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: selected
                                      ? Colors.white
                                      : p.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        );
                      }

                      rows.add(
                        Padding(
                          padding: EdgeInsets.only(
                              bottom: i + 2 < filters.length ? 4 : 0),
                          child: Row(
                            children: [
                              Expanded(child: buildCell(left)),
                              if (right != null) ...[
                                const SizedBox(width: 5),
                                Expanded(child: buildCell(right)),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 112),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: rows,
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'Aucun article dans ce filtre.\nTouchez « Tout » ou scannez un code-barres.',
                              textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: p.textMuted, fontSize: 11.5),
                              ),
                            )
                          : (_is3dMarketMode
                              ? GridView.builder(
                                  itemCount: filtered.length,
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 1.38,
                                  ),
                                  itemBuilder: (_, idx) {
                                    final a = filtered[idx];
                                    return Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => _onTapArticle(a),
                                        child: Container(
                                          padding: const EdgeInsets.all(9),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                p.surface,
                                                p.surfaceAlt
                                                    .withValues(alpha: 0.9),
                                              ],
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border(
                                              top: BorderSide(
                                                color: Colors.white
                                                    .withValues(alpha: 0.25),
                                                width: 1.3,
                                              ),
                                              left: BorderSide(color: p.border),
                                              right:
                                                  BorderSide(color: p.border),
                                              bottom: BorderSide(
                                                color: a.isWeighed
                                                    ? Colors.teal
                                                    : const Color(0xFF059669),
                                                width: 4.5,
                                              ),
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black
                                                    .withValues(alpha: 0.22),
                                                blurRadius: 8,
                                                offset: const Offset(0, 4),
                                              ),
                                            ],
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                (_isAr &&
                                                        a.nameAr
                                                            .trim()
                                                            .isNotEmpty)
                                                    ? a.nameAr
                                                    : a.nameFr,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w900,
                                                  fontSize: 11.5,
                                                  height: 1.15,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      a.isWeighed
                                                          ? '⚖️ PLU ${a.pluCode}'
                                                          : 'Stk ${a.currentStockBaseUnit.toStringAsFixed(0)}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 9.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: a.currentStockBaseUnit <
                                                                -0.0001
                                                            ? Colors.redAccent
                                                            : p.textMuted,
                                                      ),
                                                    ),
                                                  ),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2.5),
                                                    decoration: BoxDecoration(
                                                      gradient:
                                                          const LinearGradient(
                                                        colors: [
                                                          Color(0xFF10B981),
                                                          Color(0xFF059669),
                                                        ],
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      '${a.retailPriceMru.toStringAsFixed(0)} MRU',
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontWeight:
                                                            FontWeight.w900,
                                                        fontSize: 10.5,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                )
                              : ListView.separated(
                                  itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, idx) {
                              final a = filtered[idx];
                              return Material(
                                color: p.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _onTapArticle(a),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 9),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: a.isWeighed
                                            ? Colors.teal
                                                .withValues(alpha: 0.45)
                                            : p.border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                (_isAr &&
                                                        a.nameAr
                                                            .trim()
                                                            .isNotEmpty)
                                                    ? a.nameAr
                                                    : a.nameFr,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 12.5,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                              Text(
                                                a.isWeighed
                                                    ? '⚖️ PLU ${a.pluCode} · ${_t('Saisie poids', 'إدخال الوزن')}'
                                                    : '${a.sku} · ${_t('Stock', 'المخزون')} ${a.currentStockBaseUnit.toStringAsFixed(0)}',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  color: a.currentStockBaseUnit <
                                                          -0.0001
                                                      ? Colors.redAccent
                                                      : (a.isWeighed
                                                          ? Colors.teal
                                                          : p.textMuted),
                                                  fontWeight: a.isWeighed
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '${a.retailPriceMru.toStringAsFixed(0)} MRU/${a.baseUnit}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 12,
                                            color: p.primary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        )),
                  ),
                  ] else ...[
                    // Espace libéré : Gros boutons de Fonctions Caisse super lisibles
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.percent_rounded,
                                    label: _t('Remise [F8]', 'تخفيض [F8]'),
                                    color: const Color(0xFF0284C7),
                                    onTap: _cart.isEmpty
                                        ? null
                                        : _openDiscountDialog,
                                    height: 46,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.pause_circle_filled_rounded,
                                    label: _t('Attente [F6]', 'تعليق [F6]'),
                                    color: const Color(0xFFF59E0B),
                                    onTap: _cart.isEmpty
                                        ? null
                                        : _parkCurrentTicket,
                                    height: 46,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.history_rounded,
                                    label: _t(
                                      'Rappel (${_mkt.parkedTickets.length + _mkt.kioskTickets.length}) [F7]',
                                      'استرجاع (${_mkt.parkedTickets.length + _mkt.kioskTickets.length}) [F7]',
                                    ),
                                    color: const Color(0xFF8B5CF6),
                                    onTap: _openParkedTicketsDialog,
                                    height: 46,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.swap_horiz_rounded,
                                    label: _t(
                                        'Transf. [F10]', 'كريدي/تحويل [F10]'),
                                    color: const Color(0xFF7C3AED),
                                    onTap: _cart.isEmpty
                                        ? null
                                        : _openMarketAccountTransferDialog,
                                    height: 46,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.price_check_rounded,
                                    label: _t('Prix [F3]', 'السعر [F3]'),
                                    color: const Color(0xFF059669),
                                    onTap: _openQuickPriceCheckerDialog,
                                    height: 46,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.assignment_return_rounded,
                                    label: _t(
                                        'Annul. [F9]', 'إلغاء/إرجاع [F9]'),
                                    color: const Color(0xFFD97706),
                                    onTap: _openCancellationsDialog,
                                    height: 46,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.delete_sweep_rounded,
                                    label: _t('Vider [F12]', 'مسح [F12]'),
                                    color: const Color(0xFFDC2626),
                                    onTap: _cart.isEmpty
                                        ? null
                                        : _voidCurrentTicketWithReason,
                                    height: 46,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.account_balance_wallet_rounded,
                                    label: _t(
                                        'Règlements', 'التسديدات والمصاريف'),
                                    color: const Color(0xFF059669),
                                    onTap: () => _openMarketTreasuryDialog(0),
                                    height: 46,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.report_problem_rounded,
                                    label: _t(
                                        'Perte [Ctrl+L]', 'خسارة [Ctrl+L]'),
                                    color: const Color(0xFFBE123C),
                                    onTap: _openMarketStockLossDialog,
                                    height: 46,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.point_of_sale_rounded,
                                    label: _t('Tiroir', 'الدرج'),
                                    color: const Color(0xFFD97706),
                                    onTap: _openMarketCashDrawer,
                                    height: 46,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: _funcBtn(
                                    icon: widget.store.receiptTicketOff
                                        ? Icons.print_disabled_rounded
                                        : Icons.receipt_rounded,
                                    label: widget.store.receiptTicketOff
                                        ? _t('Ticket OFF', 'تذكرة OFF')
                                        : _t('Ticket ON', 'تذكرة ON'),
                                    color: widget.store.receiptTicketOff
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF10B981),
                                    onTap: _toggleMarketReceiptTicketOff,
                                    height: 46,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: _funcBtn(
                                    icon: Icons.print_rounded,
                                    label: _t('Réimpr.', 'إعادة طباعة'),
                                    color: const Color(0xFF0284C7),
                                    onTap: _lastReceiptText == null
                                        ? null
                                        : _reprintLastTicket,
                                    height: 46,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          zoneQuickAndLogo, // GAUCHE : Logo en haut + Familles & Articles en bas
          const SizedBox(width: 10),
          zoneCart, // MILIEU : Scanner + Ticket / Panier + Net à payer
          const SizedBox(width: 10),
          zoneControls, // DROITE : Fonctions Caisse + Pavé Numérique + Paiements
        ],
      ),
    );
  }

  /// Opérations de Trésorerie depuis la Caisse Market :
  /// 0 = Règlement Client (411), 1 = Règlement Fournisseur (401), 2 = Dépense Caisse
  Future<void> _openMarketTreasuryDialog(int initialTab) async {
    final p = FullTekThemes.paletteOf(context);
    final store = widget.store;
    int tab = initialTab.clamp(0, 2);
    String? selectedClientId = store.karniCustomers.isNotEmpty
        ? store.karniCustomers.first.id
        : null;
    String selectedSupplierName = store.restoSuppliers.isNotEmpty
        ? store.restoSuppliers.first.name
        : '';
    final supplierCtrl = TextEditingController(text: selectedSupplierName);
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String payMethod = 'Cash';
    String expenseCategory = 'Achats divers';
    String? err;
    final amountFocus = FocusNode();
    final noteFocus = FocusNode();
    final dialogFocus = FocusNode();
    const payMethodsList = [
      'Cash',
      'Bankily',
      'Sedad',
      'Masrivi',
      'BIM-Bank',
      'Virement',
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Future<void> submitTreasury() async {
            final amt = double.tryParse(
                    amountCtrl.text.trim().replaceAll(',', '.')) ??
                0.0;
            if (amt <= 0) {
              setDlg(() => err = 'Saisissez un montant valide.');
              amountFocus.requestFocus();
              return;
            }
            if (tab == 0) {
              if (selectedClientId == null) {
                setDlg(() => err = 'Sélectionnez un client.');
                return;
              }
              final rec = store.recordClientSettlement(
                customerId: selectedClientId!,
                amountMru: amt,
                paymentMethod: payMethod,
                source: 'CAISSE',
                note: noteCtrl.text.trim(),
              );
              if (rec == null) {
                setDlg(() => err = 'Impossible d’enregistrer.');
                return;
              }
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              _toast(
                '✅ Règlement Client ${rec.tierName} : +${amt.toStringAsFixed(0)} MRU ($payMethod)',
              );
            } else if (tab == 1) {
              final res = store.recordSupplierPayment(
                supplierName: supplierCtrl.text.trim(),
                amountMru: amt,
                paymentMethod: payMethod,
                source: 'CAISSE',
                note: noteCtrl.text.trim(),
                managerPin: pinCtrl.text.trim(),
              );
              if (res.error != null) {
                setDlg(() => err = res.error);
                return;
              }
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              _toast(
                '✅ Règlement Fournisseur ${supplierCtrl.text.trim()} : -${amt.toStringAsFixed(0)} MRU ($payMethod)',
              );
            } else {
              final lbl = noteCtrl.text.trim().isNotEmpty
                  ? noteCtrl.text.trim()
                  : expenseCategory;
              final expErr = await store.addRestoExpense(
                category: expenseCategory,
                label: lbl,
                amountMru: amt,
                payMethod: payMethod,
                notes: 'Sortie Caisse Market',
              );
              if (expErr != null) {
                setDlg(() => err = expErr);
                return;
              }
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              final now = DateTime.now();
              String two(int n) => n.toString().padLeft(2, '0');
              final refNo = 'DEP-${now.millisecondsSinceEpoch % 100000}';
              final dtStr =
                  '${two(now.day)}/${two(now.month)}/${now.year} ${two(now.hour)}:${two(now.minute)}';
              final expTicket = StringBuffer()
                ..writeln('====================================')
                ..writeln(store.tenantName.toUpperCase())
                ..writeln('BON DE DEPENSE CAISSE')
                ..writeln('------------------------------------')
                ..writeln('Ref    : $refNo')
                ..writeln('Date   : $dtStr')
                ..writeln(
                    'Caiss. : ${store.currentStaff?.name ?? 'Caisse'} (${_mkt.activeTerminal.code})')
                ..writeln('------------------------------------')
                ..writeln('Nature : $expenseCategory')
                ..writeln('Motif  : $lbl')
                ..writeln('Mode   : $payMethod')
                ..writeln('TOTAL  : ${amt.toStringAsFixed(0)} MRU')
                ..writeln('------------------------------------')
                ..writeln('Signature : ________________________');
              final expTxt = expTicket.toString();
              final isCashExp = payMethod.toLowerCase().contains('esp') ||
                  payMethod.toLowerCase().contains('cash');
              Future.microtask(() async {
                final bErr = await store.sendDirectPrintJob(
                  stationKey: 'CAISSE',
                  text: expTxt,
                  openDrawerOverride: isCashExp ? true : false,
                );
                if (bErr != null) {
                  printThermal80mm(
                    'Depense $refNo',
                    expTxt,
                    logoDataUrl: store.receiptLogoDataUrl,
                    logoPosition: store.receiptLogoPosition,
                    includeBarcodeQr: _mkt.printBarcodeQrOnThermalTicket,
                  );
                }
              });
              _toast(
                '✅ Dépense Caisse enregistrée : $lbl (-${amt.toStringAsFixed(0)} MRU · $payMethod)',
              );
            }
          }

          return Focus(
            focusNode: dialogFocus,
            autofocus: true,
            onKeyEvent: (_, ev) {
              if (ev is! KeyDownEvent) return KeyEventResult.ignored;
              final lk = ev.logicalKey;
              final pk = ev.physicalKey;
              if (lk == LogicalKeyboardKey.escape ||
                  pk == PhysicalKeyboardKey.escape) {
                Navigator.of(ctx).pop();
                return KeyEventResult.handled;
              }
              final primary = FocusManager.instance.primaryFocus;
              final fCtx = primary?.context;
              final editing = fCtx != null &&
                  (fCtx.widget is EditableText ||
                      fCtx.findAncestorWidgetOfExactType<EditableText>() !=
                          null);
              final alt = HardwareKeyboard.instance.isAltPressed;
              if (!editing || alt) {
                if (lk == LogicalKeyboardKey.arrowRight ||
                    pk == PhysicalKeyboardKey.arrowRight) {
                  setDlg(() {
                    tab = (tab + 1) % 3;
                    err = null;
                  });
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowLeft ||
                    pk == PhysicalKeyboardKey.arrowLeft) {
                  setDlg(() {
                    tab = (tab + 2) % 3;
                    err = null;
                  });
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowDown ||
                    pk == PhysicalKeyboardKey.arrowDown) {
                  amountFocus.requestFocus();
                  return KeyEventResult.handled;
                }
                if (lk == LogicalKeyboardKey.arrowUp ||
                    pk == PhysicalKeyboardKey.arrowUp) {
                  final idx = payMethodsList.indexOf(payMethod);
                  setDlg(() => payMethod =
                      payMethodsList[(idx + 1) % payMethodsList.length]);
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Dialog(
            backgroundColor: p.surface,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.account_balance_wallet_rounded,
                          color: p.primary, size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _t('Trésorerie Caisse — Règlements & Dépenses',
                              'خزينة الصندوق — التسديدات والمصاريف'),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15.5,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(Icons.close_rounded, color: p.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: tab == 0,
                          label: Center(
                            child: Text(
                                _t('Règl. Client (411)', 'تسديد زبون (411)'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12)),
                          ),
                          onSelected: (_) => setDlg(() {
                            tab = 0;
                            err = null;
                          }),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: tab == 1,
                          label: Center(
                            child: Text(
                                _t('Règl. Fourn. (401)', 'تسديد مورد (401)'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12)),
                          ),
                          onSelected: (_) => setDlg(() {
                            tab = 1;
                            err = null;
                          }),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ChoiceChip(
                          showCheckmark: false,
                          selected: tab == 2,
                          label: Center(
                            child: Text(_t('Dépense Caisse', 'مصروف الصندوق'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 12)),
                          ),
                          onSelected: (_) => setDlg(() {
                            tab = 2;
                            err = null;
                          }),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (tab == 0) ...[
                            if (store.karniCustomers.isEmpty)
                              Text(
                                _t('Aucun client (411) enregistré.',
                                    'لا يوجد زبون (411) مسجل.'),
                                style: TextStyle(color: p.textMuted),
                              )
                            else
                              DropdownButtonFormField<String>(
                                initialValue: selectedClientId,
                                isDense: true,
                                decoration: InputDecoration(
                                  labelText: _t('Client (Compte 411) *',
                                      'الزبون (حساب 411) *'),
                                  isDense: true,
                                ),
                                items: store.karniCustomers
                                    .map((c) => DropdownMenuItem(
                                          value: c.id,
                                          child: Text(
                                            '${c.name} · ${_t('Solde', 'الرصيد')}: ${c.formattedSignedBalance}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (v) =>
                                    setDlg(() => selectedClientId = v),
                              ),
                          ] else if (tab == 1) ...[
                            if (store.restoSuppliers.isNotEmpty) ...[
                              DropdownButtonFormField<String>(
                                initialValue: selectedSupplierName.isNotEmpty
                                    ? selectedSupplierName
                                    : null,
                                isDense: true,
                                decoration: InputDecoration(
                                  labelText: _t(
                                      'Fournisseur (401)', 'المورد (حساب 401)'),
                                  isDense: true,
                                ),
                                items: store.restoSuppliers
                                    .map((s) => DropdownMenuItem(
                                          value: s.name,
                                          child: Text(
                                            '${s.name} (${_t('Dû', 'مستحق')}: ${s.balanceDueMru.toStringAsFixed(0)} MRU)',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ))
                                    .toList(),
                                onChanged: (v) => setDlg(() {
                                  selectedSupplierName = v ?? '';
                                  supplierCtrl.text = selectedSupplierName;
                                }),
                              ),
                              const SizedBox(height: 8),
                            ],
                            TextField(
                              controller: supplierCtrl,
                              decoration: InputDecoration(
                                labelText: _t(
                                    'Nom Fournisseur *', 'اسم المورد *'),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: pinCtrl,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: _t(
                                    'PIN Gérant (si caissier non manager)',
                                    'الرمز السري للمدير (إن لزم)'),
                                isDense: true,
                              ),
                            ),
                          ] else ...[
                            DropdownButtonFormField<String>(
                              initialValue: expenseCategory,
                              isDense: true,
                              decoration: InputDecoration(
                                labelText: _t(
                                    'Catégorie Dépense', 'فئة المصروف'),
                                isDense: true,
                              ),
                              items: const [
                                'Achats divers',
                                'Transport / Livraison',
                                'Électricité / Eau',
                                'Entretien / Nettoyage',
                                'Fournitures caisse',
                                'Autre dépense',
                              ]
                                  .map((c) => DropdownMenuItem(
                                      value: c, child: Text(c)))
                                  .toList(),
                              onChanged: (v) => setDlg(() =>
                                  expenseCategory = v ?? 'Achats divers'),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: amountCtrl,
                                  focusNode: amountFocus,
                                  textInputAction: TextInputAction.next,
                                  onSubmitted: (_) => noteFocus.requestFocus(),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration: InputDecoration(
                                    labelText: _t('Montant (MRU) * [↵]',
                                        'المبلغ (MRU) * [↵]'),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  initialValue: payMethod,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    labelText: _t(
                                        'Mode de paiement', 'طريقة الدفع'),
                                    isDense: true,
                                  ),
                                  items: const [
                                    'Cash',
                                    'Bankily',
                                    'Sedad',
                                    'Masrivi',
                                    'BIM-Bank',
                                    'Virement',
                                  ]
                                      .map((m) => DropdownMenuItem(
                                          value: m, child: Text(m)))
                                      .toList(),
                                  onChanged: (v) =>
                                      setDlg(() => payMethod = v ?? 'Cash'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: noteCtrl,
                            focusNode: noteFocus,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => submitTreasury(),
                            decoration: InputDecoration(
                              labelText: tab == 2
                                  ? _t('Libellé / Motif de la dépense * [↵ Valider]',
                                      'بيان / سبب المصروف * [↵ تأكيد]')
                                  : _t('Note / Référence reçu (optionnel) [↵ Valider]',
                                      'ملاحظة / مرجع الوصل (اختياري) [↵ تأكيد]'),
                              isDense: true,
                            ),
                          ),
                          if (err != null) ...[
                            const SizedBox(height: 8),
                            Text(err!,
                                style: TextStyle(
                                    color: p.danger,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12)),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(_t('Annuler', 'إلغاء')),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: submitTreasury,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(_t('Valider [Entrée]', 'تأكيد [Enter]')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        );
        },
      ),
    );
    supplierCtrl.dispose();
    amountCtrl.dispose();
    noteCtrl.dispose();
    pinCtrl.dispose();
    amountFocus.dispose();
    noteFocus.dispose();
    dialogFocus.dispose();
    _scanFocus.requestFocus();
  }

  Widget _buildStoreLogoCard(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final logoUrl = widget.store.receiptLogoDataUrl.trim();
    final storeName = widget.store.tenantName.trim().isNotEmpty
        ? widget.store.tenantName.trim()
        : 'Full·Tek Market';

    Widget? logoWidget;
    if (logoUrl.startsWith('data:image/')) {
      final comma = logoUrl.indexOf(',');
      if (comma != -1) {
        try {
          final bytes = base64Decode(logoUrl.substring(comma + 1));
          logoWidget = Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );
        } catch (_) {}
      }
    } else if (logoUrl.startsWith('http://') ||
        logoUrl.startsWith('https://')) {
      logoWidget = Image.network(
        logoUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    return Container(
      height: 164,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.primary.withValues(alpha: 0.35), width: 1.3),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: logoWidget != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: double.infinity,
                        height: 112,
                        child: logoWidget,
                      ),
                    )
                  : Container(
                      width: 82,
                      height: 82,
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.border),
                      ),
                      child: Icon(
                        Icons.storefront_rounded,
                        size: 48,
                        color: p.primary.withValues(alpha: 0.8),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            storeName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 15.5,
              color: p.textPrimary,
              letterSpacing: 0.2,
            ),
          ),
          if (logoWidget == null)
            Text(
              'Logo configurable dans Back-Office ERP',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10, color: p.textMuted),
            ),
        ],
      ),
    );
  }

  Widget _funcBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
    bool compact = false,
    double? height,
  }) {
    final h = height ?? (compact ? 40.0 : 46.0);
    if (_is3dMarketMode) {
      final enabled = onTap != null;
      final darkLip = Color.alphaBlend(
          Colors.black.withValues(alpha: 0.36), color);
      return Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: SizedBox(
          height: h,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color.alphaBlend(
                          Colors.white.withValues(alpha: 0.14), color),
                      color,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.35),
                      width: 1.2,
                    ),
                    left: BorderSide(color: darkLip.withValues(alpha: 0.5)),
                    right: BorderSide(color: darkLip.withValues(alpha: 0.5)),
                    bottom: BorderSide(color: darkLip, width: 4.0),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: compact ? 15 : 18, color: Colors.white),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: compact ? 11 : 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: h,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: color.withValues(alpha: 0.25),
          padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: compact ? 15 : 18),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: compact ? 11 : 12.5,
          ),
        ),
      ),
    );
  }

  Widget _payBtn({
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    if (_is3dMarketMode) {
      final enabled = onTap != null;
      final darkLip = Color.alphaBlend(
          Colors.black.withValues(alpha: 0.36), color);
      return Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: SizedBox(
          height: 52,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color.alphaBlend(
                          Colors.white.withValues(alpha: 0.16), color),
                      color,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.38),
                      width: 1.2,
                    ),
                    left: BorderSide(color: darkLip.withValues(alpha: 0.5)),
                    right: BorderSide(color: darkLip.withValues(alpha: 0.5)),
                    bottom: BorderSide(color: darkLip, width: 4.0),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 52,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: onTap,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
          ),
        ),
      ),
    );
  }
}
