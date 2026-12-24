import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/backoffice_models.dart';
import '../models/pos_models.dart';
import '../services/export_helper.dart';
import '../services/local_storage.dart';
import '../services/paybridge_service.dart';
import '../services/receipt_formatter.dart';
import '../services/web_file_picker.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/dish_image.dart';
import '../widgets/paybridge_panel.dart';
import '../widgets/touch_keyboard.dart';
import '../widgets/touch_numpad.dart';
import 'checkout_dialog.dart';
import 'modifiers_dialog.dart';
import 'parking_kids_view.dart';
import 'remake_comp_dialog.dart';
import 'shift_handover_dialog.dart';
import 'split_bill_dialog.dart';

class PosRegisterView extends StatefulWidget {
  final PosStore store;
  final VoidCallback onOpenFloorPlan;

  const PosRegisterView({
    super.key,
    required this.store,
    required this.onOpenFloorPlan,
  });

  @override
  State<PosRegisterView> createState() => _PosRegisterViewState();
}

class _PosRegisterViewState extends State<PosRegisterView> {
  String _selectedCategoryId = 'all';
  String _query = '';
  String? _selectedLineId;
  String? _lastTappedItemId;
  DateTime? _lastTappedItemAt;
  int _mobilePaneTab = 0; // Smartphone (<600px): 0 = Menu, 1 = Panier
  String _categoryBarPos = 'TOP'; // TOP (En haut, défaut) | CENTER (Entre Plats & Panier) | LEFT (Gauche)
  bool _is3dCardsMode = false;
  final ScrollController _catTopScrollCtrl = ScrollController();
  final ScrollController _catVertScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    final savedPos = localStorageRead('fulltek_resto_cat_pos_v1');
    if (savedPos == 'TOP' || savedPos == 'CENTER' || savedPos == 'LEFT') {
      _categoryBarPos = savedPos!;
    }
    _is3dCardsMode = localStorageRead('fulltek_resto_3d_cards_v1') == 'true';
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  void _cycleCategoryBarPosition() {
    final next = switch (_categoryBarPos) {
      'TOP' => 'CENTER',
      'CENTER' => 'LEFT',
      _ => 'TOP',
    };
    setState(() => _categoryBarPos = next);
    localStorageWrite('fulltek_resto_cat_pos_v1', next);
    final label = switch (next) {
      'TOP' => 'En haut (Main droite rapide)',
      'CENTER' => 'Centre (entre Plats & Panier)',
      _ => 'À gauche (Classique)',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('📐 Position des familles : $label'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    _catTopScrollCtrl.dispose();
    _catVertScrollCtrl.dispose();
    super.dispose();
  }

  void _stepCategory(int delta) {
    final ids = <String>[
      'all',
      ...widget.store.visibleCategoriesForTerminal.map((c) => c.id),
    ];
    if (ids.length <= 1) return;
    final cur = ids.indexOf(_selectedCategoryId);
    final nextIdx = cur == -1
        ? 0
        : ((cur + delta) % ids.length + ids.length) % ids.length;
    setState(() => _selectedCategoryId = ids[nextIdx]);
    if (_categoryBarPos == 'TOP' && _catTopScrollCtrl.hasClients) {
      final target = (nextIdx * 155.0 - 120.0)
          .clamp(0.0, _catTopScrollCtrl.position.maxScrollExtent);
      _catTopScrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    } else if (_categoryBarPos != 'TOP' && _catVertScrollCtrl.hasClients) {
      final target = (nextIdx * 92.0 - 80.0)
          .clamp(0.0, _catVertScrollCtrl.position.maxScrollExtent);
      _catVertScrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _scrollCategoryStrip(ScrollController ctrl, double delta) {
    if (!ctrl.hasClients) return;
    final target =
        (ctrl.offset + delta).clamp(0.0, ctrl.position.maxScrollExtent);
    ctrl.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final primaryFocus = FocusManager.instance.primaryFocus;
    final isTyping = primaryFocus?.context?.widget is EditableText;

    final store = widget.store;
    final order = store.activeOrder;
    final items = order?.items ?? const <OrderItem>[];
    final hasUnsent = items.any((i) => !i.sentToKitchen);
    final canPay = items.isNotEmpty && store.canCurrent(PosPermission.checkout);
    final key = event.logicalKey;

    OrderItem? resolveTargetLine() {
      if (items.isEmpty) return null;
      if (_selectedLineId != null) {
        for (final it in items) {
          if (it.lineId == _selectedLineId) return it;
        }
      }
      return items.last;
    }

    if (key == LogicalKeyboardKey.f1) {
      _openKeyboardShortcutsDialog();
      return true;
    }
    if (key == LogicalKeyboardKey.f2) {
      if (canPay) _openCheckout();
      return true;
    }
    if (key == LogicalKeyboardKey.f3) {
      if (hasUnsent) _sendToKitchen();
      return true;
    }
    if (key == LogicalKeyboardKey.f4) {
      if (canPay) _quickPaySingle(PaymentMethod.cash);
      return true;
    }
    if (key == LogicalKeyboardKey.f5) {
      if (items.isNotEmpty) _printAddition();
      return true;
    }
    if (key == LogicalKeyboardKey.f6) {
      _openQuickTableByNumberDialog();
      return true;
    }
    if (key == LogicalKeyboardKey.f7) {
      if (items.isNotEmpty) _openDiscountAndPrivilegeDialog();
      return true;
    }
    if (key == LogicalKeyboardKey.f8) {
      final target = resolveTargetLine();
      if (target != null) _openQuantityDialog(target);
      return true;
    }
    if (key == LogicalKeyboardKey.f9) {
      _openPosQuickFunctionsSheet();
      return true;
    }
    if (key == LogicalKeyboardKey.f10) {
      widget.onOpenFloorPlan();
      return true;
    }
    if (!isTyping) {
      if (key == LogicalKeyboardKey.arrowRight ||
          (_categoryBarPos != 'TOP' && key == LogicalKeyboardKey.arrowDown)) {
        _stepCategory(1);
        return true;
      }
      if (key == LogicalKeyboardKey.arrowLeft ||
          (_categoryBarPos != 'TOP' && key == LogicalKeyboardKey.arrowUp)) {
        _stepCategory(-1);
        return true;
      }
    }
    if (key == LogicalKeyboardKey.delete && !isTyping) {
      final target = resolveTargetLine();
      if (target != null) {
        if (target.sentToKitchen) {
          _openCancelSentLineDialog(target);
        } else {
          store.removeLineFromActiveOrder(target.lineId);
          if (_selectedLineId == target.lineId) {
            setState(() => _selectedLineId = null);
          }
        }
        return true;
      }
    }
    return false;
  }

  String _normalizeTableToken(String raw) {
    var s = raw.trim().toLowerCase();
    s = s.replaceAll(RegExp(r'^(table|tbl|t|#|\s|-)+'), '');
    s = s.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    return s;
  }

  DiningTable? _matchTableByInput(String raw) {
    final q = raw.trim().toLowerCase();
    if (q.isEmpty) return null;
    final tables = widget.store.tables;
    for (final t in tables) {
      if (t.code.trim().toLowerCase() == q) return t;
    }
    final normQ = _normalizeTableToken(q);
    if (normQ.isNotEmpty) {
      for (final t in tables) {
        if (_normalizeTableToken(t.code) == normQ) return t;
      }
    }
    for (final t in tables) {
      if (t.code.trim().toLowerCase().contains(q)) return t;
    }
    return null;
  }

  Future<void> _openQuickTableByNumberDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final isAr = store.lang == 'ar';
    final ctrl = TextEditingController();
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void submit([String? directCode]) {
            final input = (directCode ?? ctrl.text).trim();
            if (input.isEmpty) {
              setD(() => error = isAr
                  ? 'أدخل رقم الطاولة'
                  : 'Saisissez un numéro de table');
              return;
            }
            final matched = _matchTableByInput(input);
            if (matched == null) {
              setD(() => error = isAr
                  ? 'الطاولة "$input" غير موجودة'
                  : 'Table "$input" introuvable');
              return;
            }
            store.openOrSelectTable(matched.id);
            Navigator.of(ctx).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                duration: const Duration(seconds: 2),
                content: Text(
                  isAr
                      ? 'تم فتح الطاولة ${matched.code}'
                      : 'Table ${matched.code} ouverte',
                ),
              ),
            );
          }

          Widget padBtn(String label, {VoidCallback? onTap, Color? bg}) {
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: onTap ??
                        () {
                          ctrl.text = '${ctrl.text}$label';
                          ctrl.selection = TextSelection.collapsed(
                              offset: ctrl.text.length);
                          setD(() => error = null);
                        },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: bg ?? p.surfaceAlt,
                      foregroundColor: p.textPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: p.border),
                      ),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          return AlertDialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.border),
            ),
            title: Row(
              children: [
                Icon(Icons.dialpad_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAr ? 'فتح طاولة بالرقم (F6)' : 'Ouvrir Table par N° (F6)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('quick_table_number_input'),
                      controller: ctrl,
                      autofocus: true,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                      decoration: InputDecoration(
                        hintText: isAr ? 'مثال : 5 أو T5' : 'Ex : 5 ou T5',
                        prefixIcon: const Icon(Icons.tag_rounded),
                        errorText: error,
                      ),
                      onChanged: (_) {
                        if (error != null) setD(() => error = null);
                      },
                      onSubmitted: (_) => submit(),
                    ),
                    const SizedBox(height: 10),
                    // Integrated numpad for touch / quick entry
                    Row(children: [padBtn('1'), padBtn('2'), padBtn('3')]),
                    Row(children: [padBtn('4'), padBtn('5'), padBtn('6')]),
                    Row(children: [padBtn('7'), padBtn('8'), padBtn('9')]),
                    Row(children: [
                      padBtn(
                        'C',
                        bg: p.danger.withValues(alpha: 0.14),
                        onTap: () {
                          ctrl.clear();
                          setD(() => error = null);
                        },
                      ),
                      padBtn('0'),
                      padBtn(
                        '⌫',
                        onTap: () {
                          if (ctrl.text.isNotEmpty) {
                            ctrl.text =
                                ctrl.text.substring(0, ctrl.text.length - 1);
                            ctrl.selection = TextSelection.collapsed(
                                offset: ctrl.text.length);
                            setD(() => error = null);
                          }
                        },
                      ),
                    ]),
                    if (store.tables.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        isAr
                            ? 'أو اختر مباشرة (${store.tables.length}) :'
                            : 'Ou choisir directement (${store.tables.length}) :',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: store.tables.take(24).map((t) {
                          final occ = store.orderForTable(t.id) != null;
                          return ActionChip(
                            label: Text(
                              t.code,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: occ ? Colors.orange.shade800 : p.textPrimary,
                              ),
                            ),
                            backgroundColor: occ
                                ? Colors.orange.withValues(alpha: 0.16)
                                : p.surfaceAlt,
                            side: BorderSide(
                              color: occ ? Colors.orange : p.border,
                            ),
                            onPressed: () => submit(t.code),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isAr ? 'إلغاء' : 'Annuler'),
              ),
              FilledButton.icon(
                key: const Key('quick_table_open_btn'),
                onPressed: () => submit(),
                icon: const Icon(Icons.table_restaurant_rounded, size: 18),
                label: Text(isAr ? 'فتح الطاولة' : 'Ouvrir Table'),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openKeyboardShortcutsDialog() async {
    final p = FullTekThemes.paletteOf(context);
    final isAr = widget.store.lang == 'ar';
    final shortcuts = <(String, String)>[
      ('F1', isAr ? 'عرض اختصارات لوحة المفاتيح' : 'Afficher cette aide raccourcis'),
      ('F2', isAr ? 'التحصيل / فتح شاشة الدفع' : 'Encaisser (Ouvrir Paiement)'),
      ('F3', isAr ? 'إرسال الطلب إلى المطبخ' : 'Envoyer en cuisine'),
      ('F4', isAr ? 'دفع نقدي سريع بضغطة واحدة' : 'Encaissement Cash 1-clic'),
      ('F5', isAr ? 'طباعة الفاتورة / الحساب' : 'Imprimer Note / Addition'),
      ('F6', isAr ? 'فتح طاولة سريعة بالرقم' : 'Sélection rapide Table par N°'),
      ('F7', isAr ? 'تخفيض / بطاقة VIP' : 'Remise / Carte Privilège VIP'),
      ('F8', isAr ? 'تعديل كمية السطر المحدد' : 'Modifier Quantité (ligne active)'),
      ('F9', isAr ? 'المزيد (الدرج، المواقف، ...)' : 'Fonctions rapides (Plus / Tiroir)'),
      ('F10', isAr ? 'مخطط الصالة والطاولات' : 'Ouvrir le Plan de salle'),
      ('Suppr', isAr ? 'حذف السطر المحدد من السلة' : 'Supprimer la ligne sélectionnée'),
      ('Échap', isAr ? 'إغلاق النافذة الحالية' : 'Fermer la fenêtre active'),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
        title: Row(
          children: [
            Icon(Icons.keyboard_rounded, color: p.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isAr ? 'اختصارات لوحة المفاتيح (الصندوق)' : 'Raccourcis Clavier Caisse',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: p.textPrimary,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: shortcuts
                  .map(
                    (s) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 66,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: p.primary.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              s.$1,
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                color: p.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              s.$2,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _openQuantityDialog(OrderItem line) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    String digits = '';
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final currentVal = digits.isEmpty ? '${line.quantity}' : digits;
          void tapDigit(String d) {
            setD(() {
              error = null;
              if (digits.length < 4) digits += d;
            });
          }

          void applyQty(int qty) {
            if (qty <= 0) {
              setD(() => error = 'Quantité minimale : 1');
              return;
            }
            final ok = store.setLineQuantity(line.lineId, qty);
            if (!ok) {
              setD(() => error = store.lastVoidError ??
                  'Impossible de modifier la quantité.');
              return;
            }
            Navigator.of(ctx).pop();
          }

          Widget numBtn(String label, {VoidCallback? onTap, Color? bg}) {
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    key: Key('qty_pad_$label'),
                    onPressed: onTap ?? () => tapDigit(label),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: bg ?? p.surfaceAlt,
                      foregroundColor: p.textPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: BorderSide(color: p.border),
                      ),
                    ),
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }

          return AlertDialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: p.border),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quantité · ${line.item.label(store.lang)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                    color: p.textPrimary,
                  ),
                ),
                Text(
                  'Prix unitaire : ${line.unitPriceWithModifiers.toStringAsFixed(0)} MRU',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
            content: SizedBox(
              width: 310,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.primary, width: 1.5),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Quantité :',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.textMuted,
                          ),
                        ),
                        Text(
                          currentVal,
                          key: const Key('qty_dialog_display'),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            color: p.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [2, 3, 5, 10, 15, 20]
                        .map((preset) => ActionChip(
                              key: Key('qty_preset_$preset'),
                              label: Text(
                                '×$preset',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800),
                              ),
                              onPressed: () => applyQty(preset),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [numBtn('1'), numBtn('2'), numBtn('3')]),
                  Row(children: [numBtn('4'), numBtn('5'), numBtn('6')]),
                  Row(children: [numBtn('7'), numBtn('8'), numBtn('9')]),
                  Row(children: [
                    numBtn('C',
                        bg: p.danger.withValues(alpha: 0.14),
                        onTap: () => setD(() {
                              digits = '';
                              error = null;
                            })),
                    numBtn('0'),
                    numBtn('⌫',
                        bg: p.warning.withValues(alpha: 0.14),
                        onTap: () => setD(() {
                              error = null;
                              if (digits.isNotEmpty) {
                                digits =
                                    digits.substring(0, digits.length - 1);
                              }
                            })),
                  ]),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(
                        color: p.danger,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(store.i18n.t('cancel')),
              ),
              ElevatedButton.icon(
                key: const Key('confirm_qty_btn'),
                onPressed: () {
                  final parsed = int.tryParse(currentVal) ?? line.quantity;
                  applyQty(parsed);
                },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Valider'),
              ),
            ],
          );
        },
      ),
    );
  }

  List<MenuItem> get _filteredItems {
    final q = _query.trim().toLowerCase();
    return widget.store.menuItems.where((m) {
      if (!widget.store.isMenuItemVisibleOnTerminal(m)) {
        return false;
      }
      if (_selectedCategoryId != 'all' && m.categoryId != _selectedCategoryId) {
        return false;
      }
      if (q.isEmpty) return true;
      return m.nameFr.toLowerCase().contains(q) ||
          m.nameAr.toLowerCase().contains(q) ||
          m.nameEn.toLowerCase().contains(q) ||
          m.sku.toLowerCase().contains(q);
    }).toList();
  }

  Future<double?> _promptManualPrice(MenuItem item) async {
    final ctrl = TextEditingController(
      text: item.priceMru > 0 ? item.priceMru.toStringAsFixed(0) : '',
    );
    String? err;
    final res = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Prix manuel — ${item.label(widget.store.lang)}'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ),
                  TextField(
                    key: const Key('manual_price_input'),
                    controller: ctrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Montant (MRU) *',
                      suffixText: 'MRU',
                    ),
                    onSubmitted: (_) {
                      final v = double.tryParse(
                          ctrl.text.trim().replaceAll(',', '.'));
                      if (v == null || v <= 0) {
                        setD(() => err = 'Veuillez saisir un montant > 0.');
                        return;
                      }
                      Navigator.of(ctx).pop(v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TouchNumpadGrid(
                    keyHeight: 46,
                    onDigit: (d) => setD(() {
                      ctrl.text = (ctrl.text == '0') ? d : '${ctrl.text}$d';
                      err = null;
                    }),
                    onBackspace: () => setD(() {
                      if (ctrl.text.isNotEmpty) {
                        ctrl.text =
                            ctrl.text.substring(0, ctrl.text.length - 1);
                      }
                    }),
                    onClear: () => setD(() => ctrl.text = ''),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(widget.store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('confirm_manual_price_btn'),
              onPressed: () {
                final v =
                    double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
                if (v == null || v <= 0) {
                  setD(() => err = 'Veuillez saisir un montant > 0.');
                  return;
                }
                Navigator.of(ctx).pop(v);
              },
              child: Text(widget.store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    return res;
  }

  Future<void> _onTapItem(MenuItem item) async {
    if (!item.available) return;
    // Protection anti-rafale / anti-rebond (clavier Entrée/Espace, double-clic matériel, pavé tactile)
    final now = DateTime.now();
    if (_lastTappedItemId == item.id &&
        _lastTappedItemAt != null &&
        now.difference(_lastTappedItemAt!).inMilliseconds < 220) {
      return;
    }
    _lastTappedItemId = item.id;
    _lastTappedItemAt = now;
    if (widget.store.isActiveOrderLockedOnlinePaid) {
      final order = widget.store.activeOrder;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            '🔒 Commande déjà réglée en ligne. Déverrouillez-la pour ajouter un supplément.',
          ),
          action: order != null
              ? SnackBarAction(
                  label: '🔓 Déverrouiller',
                  onPressed: () => widget.store.unlockOnlinePaidOrder(order),
                )
              : null,
        ),
      );
      return;
    }
    double? customPrice;
    if (item.manualPrice) {
      customPrice = await _promptManualPrice(item);
      if (customPrice == null || !mounted) return;
    }
    if (!item.hasModifiers) {
      widget.store.addItemToActiveOrder(item, customPriceMru: customPrice);
      return;
    }
    final res = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => ModifiersDialog(
        item: item,
        lang: widget.store.lang,
        basePriceOverrideMru:
            customPrice ?? item.priceForChannel(widget.store.serviceMode),
      ),
    );
    if (res != null && mounted) {
      widget.store.addItemToActiveOrder(
        item,
        note: (res['note'] as String?)?.isEmpty == true
            ? null
            : res['note'] as String?,
        selectedModifiers:
            (res['modifiers'] as List<SelectedModifier>?) ?? const [],
        customPriceMru: customPrice,
      );
    }
  }

  Future<void> _handlePostCheckoutReceipt(PosOrder closed) async {
    final store = widget.store;
    final baseReceipt = buildReceiptForClosedOrder(closed, store: store);
    store.broadcastCustomerDisplayPaid(
      totalMru: closed.netTotal,
      changeDueMru: closed.changeDue,
    );
    final kitchenSlip = store.lastCheckoutKitchenTicketText;
    final changeBanner = closed.changeDue > 0
        ? '💰 MONNAIE À RENDRE : ${closed.changeDue.toStringAsFixed(0)} MRU'
        : (kitchenSlip != null
            ? '🍳 Envoyé en Cuisine + Écran Appel Client · ${store.i18n.t('open_drawer')}'
            : store.i18n.t('open_drawer'));

    if (store.shouldAutoPrintLastReceipt) {
      final caisseCfg = store.stationPrinters['CAISSE'];
      final caisseEnabled = store.silentDirectPrintEnabled &&
          caisseCfg != null &&
          caisseCfg['enabled'] == true &&
          '${caisseCfg['target'] ?? ''}'.trim().isNotEmpty;

      // Customer receipt NEVER glues the kitchen/prep slip onto it;
      // prep slips print separately on their own configured prep printers.
      // When "Ticket Caisse OFF" (Admin eco-paper mode) is active, NO print job is sent
      // to the CAISSE printer or Windows spooler (so zero old receipts ever queue up).
      String? caisseErr;
      bool printedCaisse = false;
      if (caisseEnabled && !store.receiptTicketOff) {
        caisseErr = await store.sendDirectPrintJob(
          stationKey: 'CAISSE',
          text: baseReceipt,
        );
        printedCaisse = caisseErr == null;
        if (printedCaisse && kitchenSlip != null && kitchenSlip.trim().isNotEmpty) {
          // Small pause so Windows USB spooler finishes CAISSE job before starting PREP job
          await Future<void>.delayed(const Duration(milliseconds: 280));
        }
      } else if (caisseEnabled && store.receiptTicketOff) {
        // Still kick cash drawer on Cash payments without printing paper receipt
        final hasCashPayment = closed.payments
            .any((pay) => pay.method == PaymentMethod.cash && pay.amountMru > 0);
        if (hasCashPayment && caisseCfg['openDrawer'] == true) {
          await store.openCashDrawerNow();
        }
      }
      List<String> prepErrors = const [];
      if (kitchenSlip != null && kitchenSlip.trim().isNotEmpty) {
        final prepRes = await store.dispatchKitchenTicketsSilently(closed);
        prepErrors = prepRes.errors;
      }
      // When "Impression Directe Sans Aperçu" is ON (default), NEVER open the receipt preview
      // modal or browser print dialog — even if no printer is connected yet!
      if (store.silentDirectPrintEnabled) {
        if (!mounted) return;
        if (caisseErr != null || prepErrors.isNotEmpty) {
          final allErrs = [
            if (caisseErr != null) 'Imprimante Caisse : $caisseErr',
            ...prepErrors,
          ].join(' · ');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 6),
              backgroundColor: Colors.red.shade700,
              content: Text('⚠️ Imprimante non connectée — $allErrs'),
            ),
          );
        } else if (closed.changeDue > 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '💰 MONNAIE À RENDRE : ${closed.changeDue.toStringAsFixed(0)} MRU',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      showReceiptPreviewDialog(
        context,
        title: 'Ticket Final · ${store.i18n.t('receipt_preview')}',
        subtitle: changeBanner,
        receiptText: baseReceipt,
        logoDataUrl: store.receiptLogoDataUrl,
        logoPosition: store.receiptLogoPosition,
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          closed.changeDue > 0
              ? '✅ Encaissé · 💰 MONNAIE À RENDRE : ${closed.changeDue.toStringAsFixed(0)} MRU (Note déjà sortie)'
              : '✅ Encaissé (${closed.netTotal.toStringAsFixed(0)} MRU) · Note déjà sortie (ticket non réimprimé)',
        ),
        action: SnackBarAction(
          label: 'Imprimer Ticket Final',
          onPressed: () {
            if (!mounted) return;
            showReceiptPreviewDialog(
              context,
              title: 'Ticket Final · ${widget.store.i18n.t('receipt_preview')}',
              subtitle: changeBanner,
              receiptText: baseReceipt,
              logoDataUrl: widget.store.receiptLogoDataUrl,
              logoPosition: widget.store.receiptLogoPosition,
            );
          },
        ),
      ),
    );
  }

  Future<void> _openCheckout() async {
    final closed = await showDialog<PosOrder>(
      context: context,
      builder: (_) => CheckoutDialog(store: widget.store),
    );
    if (closed != null && mounted) {
      _handlePostCheckoutReceipt(closed);
    }
  }

  PaymentMethod _methodFromWalletCode(String walletCode) {
    final w = PayBridgeLiveBus.normalizeWallet(walletCode);
    return switch (w) {
      'BANKILY' => PaymentMethod.bankily,
      'MASRIVI' => PaymentMethod.masrivi,
      'SEDAD' => PaymentMethod.sedad,
      'BIMBANK' => PaymentMethod.bimbank,
      'CLICK' => PaymentMethod.click,
      _ => PaymentMethod.bankily,
    };
  }

  void _quickPaySingle(PaymentMethod method, {PayBridgeEvent? matchedEvent}) {
    final order = widget.store.activeOrder;
    if (order == null || order.items.isEmpty) return;

    // Si un paiement PayBridge correspondant est en attente, on le verrouille anti-doublon
    // et on fait disparaître instantanément sa notification flottante !
    final pbEv = matchedEvent ??
        (method != PaymentMethod.cash && method != PaymentMethod.karni
            ? PayBridgeLiveBus.findMatching(
                wallet: method.name,
                amountMru: order.netTotal,
              )
            : null);
    if (pbEv != null) {
      PayBridgeLiveBus.dismissLocal(pbEv.id);
      PayBridgeService.claimEvent(
        widget.store,
        eventId: pbEv.id,
        ticketNumber: order.ticketNumber,
        claimedBy: widget.store.currentStaff?.name ?? 'Caisse',
      );
    }

    final closed = widget.store.completeCheckout([
      PaymentEntry(
        method: method,
        amountMru: order.netTotal,
        reference: pbEv != null
            ? (pbEv.txRef.isNotEmpty
                ? pbEv.txRef
                : '${pbEv.wallet}-${pbEv.senderPhone}')
            : null,
      ),
    ]);
    if (closed != null && mounted) {
      _handlePostCheckoutReceipt(closed);
    }
  }

  Future<void> _showManageDriversDialog(
    BuildContext parentCtx,
    PosStore store,
  ) async {
    final p = FullTekThemes.paletteOf(parentCtx);
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: '+222 ');
    final vehCtrl = TextEditingController(text: 'Moto');
    await showDialog<void>(
      context: parentCtx,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.two_wheeler_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '🏍️ Liste des Livreurs (Nom & Tél)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nom du livreur *',
                            hintText: 'Ex: Moussa, Sidi...',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Téléphone *',
                            hintText: '+222 36...',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: vehCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Véhicule / Note',
                            hintText: 'Moto 1, Voiture...',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () {
                          final n = nameCtrl.text.trim();
                          if (n.isEmpty) return;
                          store.upsertDeliveryDriver(
                            name: n,
                            phone: phoneCtrl.text.trim(),
                            vehicle: vehCtrl.text.trim(),
                          );
                          nameCtrl.clear();
                          phoneCtrl.text = '+222 ';
                          setD(() {});
                        },
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('Ajouter'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  if (store.deliveryDrivers.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        'Aucun livreur enregistré. Ajoutez vos livreurs ci-dessus pour les sélectionner en 1 clic.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    )
                  else
                    ...store.deliveryDrivers.map(
                      (d) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: p.primary.withValues(alpha: 0.16),
                          child: Icon(Icons.two_wheeler_rounded,
                              size: 16, color: p.primary),
                        ),
                        title: Text(
                          d.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        subtitle: Text(
                          '${d.phone.isNotEmpty ? d.phone : 'Sans numéro'} · ${d.vehicle}',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                        trailing: IconButton(
                          tooltip: 'Supprimer',
                          icon: Icon(Icons.delete_outline_rounded,
                              color: p.danger, size: 19),
                          onPressed: () {
                            store.deleteDeliveryDriver(d.id);
                            setD(() {});
                          },
                        ),
                      ),
                    ),
                ],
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
      ),
    );
  }

  Future<bool> _openDeliveryClientDriverDialog({
    bool isBeforeKitchen = false,
  }) async {
    final store = widget.store;
    final i18n = store.i18n;
    final p = FullTekThemes.paletteOf(context);
    final order = store.activeOrder;
    final nameCtrl = TextEditingController(text: order?.customerName ?? '');
    final phoneCtrl =
        TextEditingController(text: order?.customerPhone ?? '+222 ');
    final addrCtrl = TextEditingController(text: order?.deliveryAddress ?? '');
    final driverCtrl =
        TextEditingController(text: order?.deliveryDriverName ?? '');
    final driverPhoneCtrl =
        TextEditingController(text: order?.deliveryDriverPhone ?? '');
    DeliveryZone? selectedZone = order?.deliveryZone ??
        store.selectedDeliveryZone ??
        (store.deliveryZones.isNotEmpty ? store.deliveryZones.first : null);
    final initialFee = (order != null &&
            order.serviceMode == ServiceMode.delivery &&
            order.deliveryFeeMru > 0)
        ? order.deliveryFeeMru
        : (selectedZone?.feeMru ?? 100.0);
    final feeCtrl = TextEditingController(text: initialFee.toStringAsFixed(0));

    final driverSuggestions = <String>{
      for (final s in store.staff.where((s) => s.isActive)) s.name,
      'Livreur Moto 1',
      'Livreur Moto 2',
    }.toList();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.delivery_dining_rounded, color: p.primary, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isBeforeKitchen
                      ? 'Informations Livraison avant cuisine'
                      : 'Livraison : Client, Zone & Livreur',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (store.deliveryZones.isNotEmpty && selectedZone != null) ...[
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: selectedZone!.id,
                            decoration: const InputDecoration(
                              labelText: 'Zone de livraison',
                              prefixIcon: Icon(Icons.map_outlined),
                            ),
                            items: store.deliveryZones
                                .map(
                                  (z) => DropdownMenuItem(
                                    value: z.id,
                                    child: Text(
                                      '${z.label(store.lang)} (${z.feeMru.toStringAsFixed(0)} MRU)',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (id) {
                              if (id == null) return;
                              setD(() {
                                selectedZone = store.deliveryZones
                                    .firstWhere((e) => e.id == id);
                                feeCtrl.text =
                                    selectedZone!.feeMru.toStringAsFixed(0);
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            key: const Key('delivery_custom_fee_input'),
                            controller: feeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Frais (MRU)',
                              suffixText: 'MRU',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    key: const Key('delivery_name_input'),
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nom du client',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('delivery_phone_input'),
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: 'Téléphone (+222...)',
                      prefixIcon: const Icon(Icons.phone_outlined),
                      suffixIcon: IconButton(
                        tooltip: 'Pavé tactile',
                        icon: const Icon(Icons.dialpad_rounded, size: 19),
                        onPressed: () => showTouchNumpad(
                          context: ctx,
                          controller: phoneCtrl,
                          title: 'Téléphone client',
                          allowDecimal: false,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('delivery_address_input'),
                    controller: addrCtrl,
                    maxLines: 2,
                    onChanged: (_) => setD(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Quartier / Point de repère / Lien GPS',
                      hintText: 'Ex: Près Pharmacie ou lien Google Maps / 18.094,-15.978',
                      prefixIcon: Icon(Icons.place_outlined),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        key: const Key('capture_delivery_gps_btn'),
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.my_location_rounded,
                            size: 15, color: p.primary),
                        label: const Text(
                          'Capteur GPS',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        onPressed: () async {
                          final url = await requestCurrentGpsMapsUrl();
                          if (url != null) {
                            setD(() {
                              final cur = addrCtrl.text.trim();
                              if (!cur.contains(url)) {
                                addrCtrl.text = cur.isEmpty
                                    ? '📍 GPS: $url'
                                    : '$cur · 📍 GPS: $url';
                              }
                            });
                          } else if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'Autorisez la localisation GPS dans le navigateur ou collez le lien WhatsApp du client.'),
                              ),
                            );
                          }
                        },
                      ),
                      ActionChip(
                        key: const Key('paste_delivery_gps_btn'),
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(Icons.content_paste_rounded,
                            size: 15, color: p.accent),
                        label: const Text(
                          'Coller position WhatsApp',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        onPressed: () async {
                          final data = await Clipboard.getData('text/plain');
                          final txt = data?.text?.trim() ?? '';
                          if (txt.isNotEmpty) {
                            setD(() {
                              final cur = addrCtrl.text.trim();
                              addrCtrl.text =
                                  cur.isEmpty ? txt : '$cur · $txt';
                            });
                          }
                        },
                      ),
                      if (PosOrder.extractGpsMapsUrl(addrCtrl.text) != null)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: p.success.withValues(alpha: 0.16),
                          side: BorderSide(color: p.success),
                          avatar: Icon(Icons.map_rounded,
                              size: 15, color: p.success),
                          label: Text(
                            'Ouvrir GPS Maps ↗',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: p.success,
                            ),
                          ),
                          onPressed: () {
                            final url =
                                PosOrder.extractGpsMapsUrl(addrCtrl.text);
                            if (url != null) openExternalUrl(url);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const Key('delivery_driver_input'),
                          controller: driverCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Livreur assigné',
                            hintText: 'Ex: Moussa, Moto 1...',
                            prefixIcon: Icon(Icons.two_wheeler_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const Key('delivery_driver_phone_input'),
                          controller: driverPhoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: 'Tél. Livreur',
                            hintText: '+222 36...',
                            prefixIcon: const Icon(Icons.phone_in_talk_rounded),
                            suffixIcon: IconButton(
                              tooltip: 'Pavé tactile',
                              icon: const Icon(Icons.dialpad_rounded, size: 17),
                              onPressed: () => showTouchNumpad(
                                context: ctx,
                                controller: driverPhoneCtrl,
                                title: 'Téléphone Livreur',
                                allowDecimal: false,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '🏍️ Livreurs enregistrés (${store.deliveryDrivers.where((d) => d.isActive).length})',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted,
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.person_add_alt_1_rounded,
                            size: 15),
                        label: const Text(
                          '+ Gérer livreurs',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        onPressed: () async {
                          await _showManageDriversDialog(ctx, store);
                          setD(() {});
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ...store.deliveryDrivers
                          .where((d) => d.isActive)
                          .map((drv) {
                        final sel = driverCtrl.text.trim() == drv.name;
                        return ActionChip(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: sel
                              ? p.primary.withValues(alpha: 0.22)
                              : p.surfaceAlt,
                          side: BorderSide(color: sel ? p.primary : p.border),
                          label: Text(
                            drv.phone.isNotEmpty
                                ? '🏍️ ${drv.name} · ${drv.phone}'
                                : '🏍️ ${drv.name}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          onPressed: () => setD(() {
                            driverCtrl.text = drv.name;
                            driverPhoneCtrl.text = drv.phone;
                          }),
                        );
                      }),
                      if (store.deliveryDrivers
                          .where((d) => d.isActive)
                          .isEmpty)
                        ...driverSuggestions.take(4).map((d) {
                          final sel = driverCtrl.text.trim() == d;
                          return ActionChip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: sel
                                ? p.primary.withValues(alpha: 0.2)
                                : p.surfaceAlt,
                            side: BorderSide(color: sel ? p.primary : p.border),
                            label: Text(
                              '🏍️ $d',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            onPressed: () => setD(() => driverCtrl.text = d),
                          );
                        }),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(i18n.t('cancel')),
            ),
            if (order != null)
              OutlinedButton.icon(
                key: const Key('dialog_notify_customer_driver_btn'),
                onPressed: () {
                  final drv = driverCtrl.text.trim();
                  final drvPhone = driverPhoneCtrl.text.trim();
                  final parsedFee = double.tryParse(
                      feeCtrl.text.trim().replaceAll(',', '.'));
                  store.setDeliveryInfo(
                    customerName: nameCtrl.text.trim(),
                    customerPhone: phoneCtrl.text.trim(),
                    deliveryAddress: addrCtrl.text.trim(),
                    deliveryDriverName: drv.isEmpty ? null : drv,
                    deliveryDriverPhone: drvPhone.isEmpty ? null : drvPhone,
                    clearDeliveryDriver: drv.isEmpty,
                    zone: selectedZone,
                    customDeliveryFeeMru: parsedFee,
                  );
                  openExternalUrl(
                    order.whatsappCustomerDriverNotifyUrl(store.tenantName),
                  );
                },
                icon: Icon(Icons.send_to_mobile_rounded,
                    size: 16, color: p.success),
                label: Text(
                  '📲 Informer Client (Livreur)',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      color: p.success),
                ),
              ),
            ElevatedButton.icon(
              key: const Key('save_delivery_info_btn'),
              onPressed: () {
                final drv = driverCtrl.text.trim();
                final drvPhone = driverPhoneCtrl.text.trim();
                final parsedFee = double.tryParse(
                    feeCtrl.text.trim().replaceAll(',', '.'));
                store.setDeliveryInfo(
                  customerName: nameCtrl.text.trim(),
                  customerPhone: phoneCtrl.text.trim(),
                  deliveryAddress: addrCtrl.text.trim(),
                  deliveryDriverName: drv.isEmpty ? null : drv,
                  deliveryDriverPhone: drvPhone.isEmpty ? null : drvPhone,
                  clearDeliveryDriver: drv.isEmpty,
                  zone: selectedZone,
                  customDeliveryFeeMru: parsedFee,
                );
                Navigator.of(ctx).pop(true);
              },
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(isBeforeKitchen
                  ? 'Valider & Envoyer Cuisine'
                  : i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    addrCtrl.dispose();
    driverCtrl.dispose();
    driverPhoneCtrl.dispose();
    feeCtrl.dispose();
    return saved == true;
  }

  Future<void> _openAttachOnlineReceiptDialog(PosOrder order) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final existing = store.paymentProofForOrder(order);
    String method = existing?.method ?? 'Bankily';
    final refCtrl = TextEditingController(text: existing?.ref ?? '');
    final paidCtrl = TextEditingController(
      text: (existing?.paidMru ?? order.netTotal).toStringAsFixed(0),
    );
    final dataUrlCtrl =
        TextEditingController(text: existing?.receiptDataUrl ?? '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.receipt_long_rounded, color: p.success, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Archiver Règlement / Capture · ${order.ticketNumber}',
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Conservez la référence ou capture de paiement en ligne (Bankily, Masrvi, Sedad...) pour la retrouver à tout moment dans les Rapports.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      'Bankily',
                      'Masrvi',
                      'Sedad',
                      'Bimbank',
                      'Click',
                      'Amanty'
                    ].map((w) {
                      final sel = method.toLowerCase() == w.toLowerCase();
                      return ChoiceChip(
                        label: Text(w,
                            style: const TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w800)),
                        selected: sel,
                        onSelected: (_) => setD(() => method = w),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: refCtrl,
                          decoration: const InputDecoration(
                            labelText: 'N° Transaction / Réf. Règlement',
                            hintText: 'Ex: BKL-984512 ou Tél client',
                            prefixIcon: Icon(Icons.tag_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 135,
                        child: TextField(
                          controller: paidCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Montant réglé',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: dataUrlCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Capture / Image (URL ou data:image/...)',
                      hintText:
                          'Collez le lien ou data:image de la capture WhatsApp...',
                      suffixIcon: IconButton(
                        tooltip: 'Coller depuis le presse-papiers',
                        icon: const Icon(Icons.content_paste_rounded, size: 18),
                        onPressed: () async {
                          final clip = await Clipboard.getData('text/plain');
                          if ((clip?.text ?? '').trim().isNotEmpty) {
                            setD(() => dataUrlCtrl.text = clip!.text!.trim());
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton.icon(
              key: const Key('save_payment_proof_btn'),
              onPressed: () {
                final paid = double.tryParse(
                        paidCtrl.text.trim().replaceAll(',', '.')) ??
                    order.netTotal;
                store.saveOrderPaymentProof(
                  order,
                  method: method,
                  ref: refCtrl.text.trim(),
                  receiptDataUrl: dataUrlCtrl.text.trim(),
                  paidMru: paid,
                  unlocked: existing?.unlocked ?? false,
                );
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '✅ Preuve de règlement $method (${paid.toStringAsFixed(0)} MRU) archivée pour ${order.ticketNumber}.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.save_rounded, size: 17),
              label: const Text('Archiver Règlement'),
            ),
          ],
        ),
      ),
    );
    refCtrl.dispose();
    paidCtrl.dispose();
    dataUrlCtrl.dispose();
  }

  Future<void> _openDiscountAndPrivilegeDialog({OrderItem? initialLine}) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final order = store.activeOrder;
    if (order == null) return;

    int tabIdx = initialLine != null ? 1 : 0; // 0=Global, 1=Par Article, 2=Carte Privilège
    bool isPercent = true;
    String selectedLineId = initialLine?.lineId ??
        (_selectedLineId != null &&
                order.items.any((l) => l.lineId == _selectedLineId)
            ? _selectedLineId!
            : (order.items.isNotEmpty ? order.items.first.lineId : ''));

    final valCtrl = TextEditingController(
      text: order.discountAmountFixedMru > 0
          ? order.discountAmountFixedMru.toStringAsFixed(0)
          : (order.discountPercent > 0
              ? order.discountPercent.toStringAsFixed(0)
              : ''),
    );
    if (order.discountAmountFixedMru > 0 && initialLine == null) {
      isPercent = false;
    }

    // New Privilege Card controllers
    bool showNewCardForm = false;
    final cardNameCtrl = TextEditingController();
    final cardPhoneCtrl = TextEditingController(text: '+222 ');
    final cardCodeCtrl = TextEditingController(
      text: 'VIP-${1000 + store.privilegeCards.length + 1}',
    );
    String cardTier = 'Or';
    final cardPctCtrl = TextEditingController(text: '10');
    String cardSearch = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final currentOrder = store.activeOrder;
          final items = currentOrder?.items ?? const [];
          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.local_offer_rounded, color: p.vipGold, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Remises (% / MRU) & Cartes Clients Privilège',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 3 Tabs
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            key: const Key('discount_tab_global'),
                            selected: tabIdx == 0,
                            onSelected: (_) => setD(() => tabIdx = 0),
                            label: const Center(
                              child: Text('🏷️ Facture Globale',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            key: const Key('discount_tab_line'),
                            selected: tabIdx == 1,
                            onSelected: (_) => setD(() => tabIdx = 1),
                            label: const Center(
                              child: Text('🍽️ Par Article',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            key: const Key('discount_tab_privilege'),
                            selected: tabIdx == 2,
                            onSelected: (_) => setD(() => tabIdx = 2),
                            label: const Center(
                              child: Text('💳 Carte Privilège',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (tabIdx == 0 || tabIdx == 1) ...[
                      if (tabIdx == 1) ...[
                        if (items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'Ajoutez d\'abord un article dans le panier.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        else ...[
                          DropdownButtonFormField<String>(
                            initialValue: items.any((l) => l.lineId == selectedLineId)
                                ? selectedLineId
                                : items.first.lineId,
                            decoration: const InputDecoration(
                              labelText: 'Article à remiser',
                              prefixIcon: Icon(Icons.restaurant_menu_rounded),
                            ),
                            items: items.map((l) {
                              return DropdownMenuItem(
                                value: l.lineId,
                                child: Text(
                                  '${l.quantity}x ${l.item.nameFr} (${l.grossLineTotal.toStringAsFixed(0)} MRU${l.lineDiscountMru > 0 ? ' · Remise -${l.lineDiscountMru.toStringAsFixed(0)}' : ''})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => selectedLineId = v);
                            },
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              key: const Key('discount_mode_percent'),
                              selected: isPercent,
                              onSelected: (_) => setD(() => isPercent = true),
                              label: const Center(
                                child: Text('En Pourcentage (%)',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              key: const Key('discount_mode_fixed_mru'),
                              selected: !isPercent,
                              onSelected: (_) => setD(() => isPercent = false),
                              label: const Center(
                                child: Text('En Montant (MRU)',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('discount_value_input'),
                        controller: valCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: isPercent
                              ? 'Pourcentage de remise (%)'
                              : 'Montant de la remise (MRU)',
                          suffixText: isPercent ? '%' : 'MRU',
                          prefixIcon: Icon(isPercent
                              ? Icons.percent_rounded
                              : Icons.money_off_csred_rounded),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.dialpad_rounded, size: 19),
                            onPressed: () => showTouchNumpad(
                              context: ctx,
                              controller: valCtrl,
                              title: isPercent
                                  ? 'Remise en %'
                                  : 'Remise en MRU',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: (isPercent
                                ? const [5, 10, 15, 20, 25, 50]
                                : const [50, 100, 150, 200, 300, 500])
                            .map((preset) {
                          return ActionChip(
                            label: Text(
                              isPercent ? '-$preset%' : '-$preset MRU',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w800),
                            ),
                            onPressed: () =>
                                setD(() => valCtrl.text = '$preset'),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                              if (tabIdx == 0) {
                                store.applyOrderDiscount(0);
                                store.applyOrderFixedDiscountMru(0);
                                store.applyPrivilegeCardToActiveOrder(null);
                              } else if (selectedLineId.isNotEmpty) {
                                store.applyLineDiscount(
                                    lineId: selectedLineId, amountMru: 0);
                              }
                              setD(() => valCtrl.text = '0');
                            },
                            icon: const Icon(Icons.clear_rounded, size: 16),
                            label: const Text('Supprimer remise'),
                          ),
                          const Spacer(),
                          ElevatedButton.icon(
                            key: const Key('apply_discount_confirm_btn'),
                            onPressed: () {
                              final v = double.tryParse(valCtrl.text
                                      .trim()
                                      .replaceAll(',', '.')) ??
                                  0.0;
                              if (tabIdx == 0) {
                                if (isPercent) {
                                  store.applyOrderDiscount(v);
                                } else {
                                  store.applyOrderFixedDiscountMru(v);
                                }
                              } else if (selectedLineId.isNotEmpty) {
                                if (isPercent) {
                                  store.applyLineDiscount(
                                      lineId: selectedLineId, percent: v);
                                } else {
                                  store.applyLineDiscount(
                                      lineId: selectedLineId, amountMru: v);
                                }
                              }
                              Navigator.of(ctx).pop();
                            },
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(tabIdx == 0
                                ? 'Appliquer à la facture'
                                : 'Appliquer à l\'article'),
                          ),
                        ],
                      ),
                    ] else ...[
                      // Tab 2: Carte Client Privilège
                      if ((currentOrder?.privilegeCardCode ?? '')
                          .trim()
                          .isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.vipGold.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.vipGold),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.workspace_premium_rounded,
                                  color: p.vipGold),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Carte active : ${currentOrder!.privilegeCardCode} · ${currentOrder.customerName ?? ''} (-${currentOrder.discountPercent.toStringAsFixed(0)}%)',
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                      color: p.textPrimary),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  store.applyPrivilegeCardToActiveOrder(null);
                                  setD(() {});
                                },
                                child: const Text('Retirer'),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              onChanged: (v) => setD(() => cardSearch = v),
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText:
                                    'Rechercher client, code VIP ou téléphone...',
                                prefixIcon: Icon(Icons.search_rounded, size: 18),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            key: const Key('new_privilege_card_toggle_btn'),
                            onPressed: () => setD(
                                () => showNewCardForm = !showNewCardForm),
                            icon: Icon(
                                showNewCardForm
                                    ? Icons.close_rounded
                                    : Icons.add_card_rounded,
                                size: 17),
                            label: Text(showNewCardForm
                                ? 'Fermer'
                                : '+ Nouvelle Carte'),
                          ),
                        ],
                      ),
                      if (showNewCardForm) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.vipGold),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: TextField(
                                      key: const Key('priv_card_code_input'),
                                      controller: cardCodeCtrl,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Code Carte *',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 3,
                                    child: TextField(
                                      key: const Key('priv_card_name_input'),
                                      controller: cardNameCtrl,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Nom du Client VIP *',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: TextField(
                                      key: const Key('priv_card_phone_input'),
                                      controller: cardPhoneCtrl,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Téléphone',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: DropdownButtonFormField<String>(
                                      initialValue: cardTier,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Niveau',
                                      ),
                                      items: const ['Or', 'Platine', 'Privilège']
                                          .map((t) => DropdownMenuItem(
                                                value: t,
                                                child: Text(t),
                                              ))
                                          .toList(),
                                      onChanged: (v) {
                                        if (v == null) return;
                                        setD(() {
                                          cardTier = v;
                                          cardPctCtrl.text = v == 'Privilège'
                                              ? '20'
                                              : (v == 'Platine' ? '15' : '10');
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 80,
                                    child: TextField(
                                      key: const Key('priv_card_pct_input'),
                                      controller: cardPctCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Remise %',
                                        suffixText: '%',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ElevatedButton.icon(
                                key: const Key('save_new_privilege_card_btn'),
                                onPressed: () {
                                  if (cardNameCtrl.text.trim().isEmpty) return;
                                  final pct = double.tryParse(cardPctCtrl.text
                                          .trim()
                                          .replaceAll(',', '.')) ??
                                      10.0;
                                  store.savePrivilegeCard(
                                    cardCode: cardCodeCtrl.text.trim(),
                                    name: cardNameCtrl.text.trim(),
                                    phone: cardPhoneCtrl.text.trim(),
                                    tier: cardTier,
                                    discountPercent: pct,
                                  );
                                  final created =
                                      store.privilegeCards.lastOrNull;
                                  if (created != null) {
                                    store.applyPrivilegeCardToActiveOrder(
                                        created);
                                  }
                                  setD(() => showNewCardForm = false);
                                },
                                icon: const Icon(Icons.check_rounded, size: 16),
                                label: const Text(
                                    'Créer & Appliquer sur cette commande'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      ...store.privilegeCards.where((c) {
                        final q = cardSearch.trim().toLowerCase();
                        if (q.isEmpty) return true;
                        return c.name.toLowerCase().contains(q) ||
                            c.cardCode.toLowerCase().contains(q) ||
                            c.phone.toLowerCase().contains(q);
                      }).map((c) {
                        final isApplied =
                            currentOrder?.privilegeCardCode == c.cardCode;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: isApplied
                                ? p.vipGold.withValues(alpha: 0.16)
                                : p.surfaceAlt,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: isApplied ? p.vipGold : p.border),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.credit_card_rounded,
                                  color: p.vipGold, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${c.name} · ${c.cardCode} (${c.tier})',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '📞 ${c.phone} · Remise -${c.discountPercent.toStringAsFixed(0)}% · ⭐ ${c.points} pts · Cumul ${c.totalSpentMru.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                          fontSize: 11, color: p.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton(
                                key: Key('apply_priv_card_${c.cardCode}'),
                                onPressed: () {
                                  store.applyPrivilegeCardToActiveOrder(c);
                                  Navigator.of(ctx).pop();
                                },
                                child: Text(
                                  '-${c.discountPercent.toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    valCtrl.dispose();
    cardNameCtrl.dispose();
    cardPhoneCtrl.dispose();
    cardCodeCtrl.dispose();
    cardPctCtrl.dispose();
  }

  Future<void> _openManageDeliveryZonesDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final nameCtrl = TextEditingController();
    final feeCtrl = TextEditingController(text: '100');
    final freeCtrl = TextEditingController(
      text: store.freeDeliveryAboveMru.toStringAsFixed(0),
    );
    String? editingId;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: p.surface,
          title: Row(
            children: [
              Icon(Icons.local_shipping_rounded, color: p.primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Tarifs & Zones de Livraison',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Adaptez les quartiers et tarifs (MRU) selon la localisation de votre restaurant :',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  ...store.deliveryZones.map((z) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: editingId == z.id ? p.primary : p.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              z.nameFr,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: p.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${z.feeMru.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: p.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Modifier',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(Icons.edit_rounded,
                                size: 17, color: p.primary),
                            onPressed: () {
                              setD(() {
                                editingId = z.id;
                                nameCtrl.text = z.nameFr;
                                feeCtrl.text = z.feeMru.toStringAsFixed(0);
                              });
                            },
                          ),
                          if (store.deliveryZones.length > 1)
                            IconButton(
                              tooltip: 'Supprimer',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.delete_outline_rounded,
                                  size: 17, color: p.danger),
                              onPressed: () {
                                setD(() {
                                  if (editingId == z.id) {
                                    editingId = null;
                                    nameCtrl.clear();
                                    feeCtrl.text = '100';
                                  }
                                  store.deleteDeliveryZone(z.id);
                                });
                              },
                            ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const Key('manage_dz_name_input'),
                          controller: nameCtrl,
                          decoration: InputDecoration(
                            labelText: editingId == null
                                ? 'Nouveau quartier / zone'
                                : 'Modifier le nom de zone',
                            hintText: 'Ex: Tevragh Zeina Nord...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          key: const Key('manage_dz_fee_input'),
                          controller: feeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Tarif',
                            suffixText: 'MRU',
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton(
                        key: const Key('manage_dz_save_btn'),
                        onPressed: () {
                          final n = nameCtrl.text.trim();
                          final f = double.tryParse(
                                  feeCtrl.text.trim().replaceAll(',', '.')) ??
                              100.0;
                          if (n.isEmpty) return;
                          setD(() {
                            store.saveDeliveryZone(
                              existingId: editingId,
                              nameFr: n,
                              feeMru: f,
                            );
                            editingId = null;
                            nameCtrl.clear();
                            feeCtrl.text = '100';
                          });
                        },
                        child: Text(editingId == null ? '+' : 'OK'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('manage_dz_free_above_input'),
                          controller: freeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Livraison offerte dès (0 = désactivé)',
                            suffixText: 'MRU',
                            prefixIcon: Icon(Icons.card_giftcard_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          final v = double.tryParse(
                                  freeCtrl.text.trim().replaceAll(',', '.')) ??
                              0.0;
                          setD(() => store.setFreeDeliveryAboveMru(v));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(v > 0
                                  ? 'Livraison gratuite dès ${v.toStringAsFixed(0)} MRU.'
                                  : 'Livraison gratuite automatique désactivée.'),
                            ),
                          );
                        },
                        child: const Text('Appliquer'),
                      ),
                    ],
                  ),
                ],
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
      ),
    );
    nameCtrl.dispose();
    feeCtrl.dispose();
    freeCtrl.dispose();
  }

  Future<void> _sendToKitchen() async {
    final store = widget.store;
    final order = store.activeOrder;
    if (order == null || order.items.isEmpty) return;

    // Prompt Delivery info (Client / Phone / Zone / Driver) if missing in Delivery mode
    if (order.serviceMode == ServiceMode.delivery) {
      final cleanPhone =
          (order.customerPhone ?? '').replaceAll('+222', '').trim();
      final cleanName = (order.customerName ?? '').trim();
      if (cleanPhone.isEmpty && cleanName.isEmpty) {
        final ok = await _openDeliveryClientDriverDialog(isBeforeKitchen: true);
        if (!ok || !mounted) return;
      }
    }

    // Mandatory table selection before sending to kitchen in Sur place (dineIn) mode
    // Strictly enforced even if 0 tables are configured yet (never sends without a table!)
    final isDineIn = order.serviceMode == ServiceMode.dineIn ||
        store.serviceMode == ServiceMode.dineIn;
    final hasTable = (order.tableId ?? '').trim().isNotEmpty &&
        (order.tableCode ?? '').trim().isNotEmpty;
    if (isDineIn && !hasTable) {
      final p = FullTekThemes.paletteOf(context);
      if (store.tables.isEmpty) {
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: p.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: p.border),
            ),
            title: Row(
              children: [
                Icon(Icons.table_restaurant_rounded,
                    color: p.warning, size: 24),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'N° de table obligatoire',
                    style:
                        TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: Text(
              'Impossible d\'envoyer une commande « Sur place » en cuisine sans numéro de table.\n\n'
              'Aucune table n\'est encore créée dans votre Plan de salle. Créez vos tables dans le Plan de salle ou passez cette commande en mode « Emporter ».',
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(store.i18n.t('cancel')),
              ),
              OutlinedButton.icon(
                key: const Key('switch_takeaway_from_table_guard_btn'),
                onPressed: () => Navigator.of(ctx).pop('takeaway'),
                icon: const Icon(Icons.takeout_dining_rounded, size: 17),
                label: const Text('Passer en Emporter'),
              ),
              ElevatedButton.icon(
                key: const Key('goto_floor_from_table_guard_btn'),
                onPressed: () => Navigator.of(ctx).pop('floor'),
                icon: const Icon(Icons.table_restaurant_rounded, size: 17),
                label: const Text('Créer une table'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (action == 'floor') {
          widget.onOpenFloorPlan();
          return;
        }
        if (action == 'takeaway') {
          store.setServiceMode(ServiceMode.takeaway);
        } else {
          return;
        }
      } else {
        final activeStaff = store.staff.where((s) => s.isActive).toList()
          ..sort((a, b) {
            final aw = a.role == PosRole.waiter ? 0 : 1;
            final bw = b.role == PosRole.waiter ? 0 : 1;
            if (aw != bw) return aw.compareTo(bw);
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
        String? selectedServer =
            (order.serverName != null && order.serverName!.trim().isNotEmpty)
                ? order.serverName!.trim()
                : store.currentStaff?.name;
        final commentCtrl =
            TextEditingController(text: order.orderComment ?? '');

        final chosen = await showDialog<
            ({String tableId, String? serverName, String comment})>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setD) => Dialog(
              backgroundColor: p.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: p.border),
              ),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 580, maxHeight: 620),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.table_restaurant_rounded,
                              color: p.warning, size: 24),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Table, Serveur & Commentaire cuisine',
                              style: TextStyle(
                                  fontSize: 16.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      if (activeStaff.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          '1. Serveur en charge :',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: p.textMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: activeStaff.map((s) {
                            final isSel = selectedServer == s.name;
                            return ChoiceChip(
                              key: Key('pick_server_kitchen_${s.id}'),
                              selected: isSel,
                              selectedColor: p.primary,
                              backgroundColor: p.surfaceAlt,
                              side: BorderSide(
                                color: isSel ? p.primary : p.border,
                                width: isSel ? 1.6 : 1,
                              ),
                              avatar: Icon(
                                Icons.person_rounded,
                                size: 16,
                                color: isSel ? p.onPrimary : p.primary,
                              ),
                              label: Text(
                                s.name,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: isSel ? p.onPrimary : p.textPrimary,
                                ),
                              ),
                              onSelected: (_) =>
                                  setD(() => selectedServer = s.name),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        '💬 Commentaire cuisine (optionnel) :',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(height: 5),
                      TextField(
                        key: const Key('kitchen_dialog_comment_input'),
                        controller: commentCtrl,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText:
                              'Ex: Sans piment, client pressé, servir ensemble...',
                          prefixIcon: const Icon(Icons.chat_bubble_outline,
                              size: 18),
                          suffixIcon: commentCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 16),
                                  onPressed: () =>
                                      setD(() => commentCtrl.clear()),
                                )
                              : null,
                        ),
                        onChanged: (_) => setD(() {}),
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: store.quickComments.take(8).map((c) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: p.surfaceAlt,
                                side: BorderSide(color: p.border),
                                label: Text(c,
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary)),
                                onPressed: () {
                                  setD(() {
                                    final cur = commentCtrl.text.trim();
                                    commentCtrl.text =
                                        cur.isEmpty ? c : '$cur, $c';
                                  });
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        activeStaff.isNotEmpty
                            ? '2. Sélectionnez la table du client :'
                            : 'Sélectionnez la table du client pour envoyer la commande en cuisine :',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: p.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: GridView.builder(
                          shrinkWrap: true,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 1.7,
                          ),
                          itemCount: store.tables.length,
                          itemBuilder: (_, idx) {
                            final t = store.tables[idx];
                            final occ = t.status != TableStatus.free;
                            final col = occ ? p.warning : p.success;
                            return InkWell(
                              key: Key('pick_table_kitchen_${t.id}'),
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => Navigator.of(ctx).pop((
                                tableId: t.id,
                                serverName: selectedServer,
                                comment: commentCtrl.text.trim(),
                              )),
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: col.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: col, width: 1.6),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      'Table ${t.code}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      occ ? 'Occupée (ajouter)' : 'Libre',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: col,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        commentCtrl.dispose();
        if (chosen == null || !mounted) return;
        store.assignTableToActiveOrder(chosen.tableId);
        if (chosen.serverName != null && chosen.serverName!.trim().isNotEmpty) {
          store.setActiveOrderServer(chosen.serverName!.trim());
        }
        store.setActiveOrderComment(chosen.comment);
      }
    }

    final freshOrder = store.activeOrder ?? order;
    if (store.shouldGateActiveOrderAtCashier) {
      final parked = store.submitActiveOrderForCashierApproval();
      if (parked != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            backgroundColor: Colors.orange.shade800,
            content: Text(
              '📤 Commande ${parked.ticketNumber} envoyée à la Caisse pour validation avant Cuisine.',
            ),
          ),
        );
      }
      return;
    }
    final sentMode = freshOrder.serviceMode;
    final unsentBeforeSend =
        freshOrder.items.where((i) => !i.sentToKitchen && i.quantity > 0).toList();
    final kdsTicket = store.sendActiveOrderToKitchenAndPark();
    if (kdsTicket == null || !mounted) return;

    // Zero-preview direct printing split strictly per assigned prep printer (Pizza, Fast-Food, Bar, Grill, Cuisine...)
    final prepRes = await store.dispatchKitchenTicketsSilently(
      freshOrder,
      onlyItems: unsentBeforeSend.isNotEmpty ? unsentBeforeSend : freshOrder.items,
    );

    if (!mounted) return;
    if (store.silentDirectPrintEnabled) {
      if (prepRes.errors.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            backgroundColor: Colors.red.shade700,
            content: Text(
              '⚠️ Imprimante non connectée — ${prepRes.errors.join(' · ')}',
            ),
          ),
        );
      }
      return;
    }
    if (sentMode == ServiceMode.delivery || sentMode == ServiceMode.takeaway) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            sentMode == ServiceMode.delivery
                ? '🛵 Livraison envoyée en cuisine ! Cliquez sur « En attente / Encaisser » en haut du panier pour l\'encaisser.'
                : '🛍️ Commande à emporter envoyée ! Cliquez sur « En attente / Encaisser » en haut du panier pour l\'encaisser.',
          ),
        ),
      );
    }
    showReceiptPreviewDialog(
      context,
      title: '${store.i18n.t('kitchen_sent')} · Mise en attente',
      receiptText: kdsTicket,
      isKitchenTicket: true,
    );
  }

  Future<void> _printAddition() async {
    final store = widget.store;
    final additionTicket = store.requestAdditionForActiveOrder();
    if (additionTicket == null) return;
    final caisseCfg = store.stationPrinters['CAISSE'];
    final caisseEnabled = store.silentDirectPrintEnabled &&
        caisseCfg != null &&
        caisseCfg['enabled'] == true &&
        '${caisseCfg['target'] ?? ''}'.trim().isNotEmpty;
    if (store.silentDirectPrintEnabled) {
      if (caisseEnabled) {
        final err = await store.sendDirectPrintJob(
          stationKey: 'CAISSE',
          text: additionTicket,
          openDrawerOverride: false,
        );
        if (!mounted) return;
        if (err != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 6),
              backgroundColor: Colors.red.shade700,
              content: Text('⚠️ Imprimante Caisse non connectée — $err'),
            ),
          );
        }
      }
      return;
    }
    showReceiptPreviewDialog(
      context,
      title: '🧾 Note (sans encaissement)',
      subtitle: 'Table marquée « Note sortie » · Document non encaissé',
      receiptText: additionTicket,
      logoDataUrl: store.receiptLogoDataUrl,
      logoPosition: store.receiptLogoPosition,
    );
  }

  /// "Abandonner toute la commande" — clears the entire cart in 1 tap.
  /// Shows a simple confirmation if unsent, or Manager PIN + Reason if sent to kitchen.
  Future<void> _openAbandonOrderDialog() async {
    final store = widget.store;
    final order = store.activeOrder;
    if (order == null || order.items.isEmpty) return;
    final p = FullTekThemes.paletteOf(context);
    final hasSent = order.items.any((i) => i.sentToKitchen);
    final needsPin = hasSent && !store.canCurrent(PosPermission.voidOrComp);
    final reasonCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String? error;

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.delete_sweep_rounded, color: p.danger, size: 24),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Abandonner toute la commande ?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  hasSent
                      ? '⚠️ Attention : certains plats (${order.items.where((i) => i.sentToKitchen).length}) ont déjà été envoyés en cuisine.\n'
                          'Un motif et une validation gérant sont obligatoires. Un ticket d\'annulation sera imprimé en cuisine.'
                      : 'Voulez-vous vraiment abandonner cette commande (${order.items.length} ligne(s) · ${order.netTotal.toStringAsFixed(0)} MRU) ?',
                  style: TextStyle(fontSize: 13, color: p.textPrimary),
                ),
                if (hasSent) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('abandon_order_reason_input'),
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Motif d\'abandon *',
                      hintText: 'Ex: Client parti / Erreur de table',
                    ),
                  ),
                  if (needsPin) ...[
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('abandon_order_pin_input'),
                      controller: pinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      onTap: () => showTouchNumpad(
                        context: ctx,
                        controller: pinCtrl,
                        title: 'Code PIN Gérant / Propriétaire',
                        suffix: '',
                        obscure: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Code PIN Gérant / Propriétaire *',
                        prefixIcon: Icon(Icons.vpn_key_outlined),
                        suffixIcon: Icon(Icons.dialpad_rounded, size: 20),
                      ),
                    ),
                  ],
                ],
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: TextStyle(
                      color: p.danger,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton.icon(
              key: const Key('confirm_abandon_order_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: p.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final res = store.abandonActiveOrder(
                  reason: reasonCtrl.text,
                  managerPin: pinCtrl.text,
                );
                if (res == null) {
                  setD(() => error =
                      store.lastVoidError ?? 'Abandon refusé.');
                  return;
                }
                Navigator.of(ctx).pop(res);
              },
              icon: const Icon(Icons.delete_forever_rounded, size: 18),
              label: const Text('Abandonner tout'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    pinCtrl.dispose();

    if (result != null && result.isNotEmpty && mounted) {
      showReceiptPreviewDialog(
        context,
        title: '❌ Annulation commande (Cuisine)',
        subtitle: 'À remettre en cuisine · Trace enregistrée dans l\'historique',
        receiptText: result,
        isKitchenTicket: true,
      );
    }
  }

  Future<void> _openCancelSentLineDialog(
    OrderItem line, {
    int? cancelQty,
  }) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final qty =
        (cancelQty == null || cancelQty >= line.quantity) ? line.quantity : cancelQty;
    final needsPin = !store.canCurrent(PosPermission.voidOrComp);
    final reasonCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    const quickReasons = [
      'Client a changé d\'avis',
      'Erreur de saisie',
      'Rupture ingrédient',
      'Attente trop longue',
      'Plat retourné',
    ];
    String? error;

    final cancelTicket = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.lock_outline_rounded, color: p.danger, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Annulation après envoi cuisine',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.danger.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.danger.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      '🔥 Article déjà envoyé en cuisine : ${qty}x ${line.item.label(store.lang)} (${(line.unitPriceWithModifiers * qty).toStringAsFixed(0)} MRU).\n'
                      'Un ticket d\'annulation sera imprimé en cuisine et enregistré dans l\'historique.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: quickReasons
                        .map(
                          (r) => ActionChip(
                            label: Text(r, style: const TextStyle(fontSize: 11)),
                            onPressed: () {
                              reasonCtrl.text = r;
                              setD(() => error = null);
                            },
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('void_kitchen_reason_input'),
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Motif d\'annulation *',
                      hintText: 'Ex: Client a changé d\'avis / Erreur saisie',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (needsPin)
                    TextField(
                      key: const Key('void_kitchen_pin_input'),
                      controller: pinCtrl,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      onTap: () => showTouchNumpad(
                        context: ctx,
                        controller: pinCtrl,
                        title: 'Code PIN Gérant / Propriétaire',
                        suffix: '',
                        obscure: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Code PIN Gérant / Propriétaire *',
                        hintText: 'Touchez pour ouvrir le pavé numérique',
                        prefixIcon: Icon(Icons.vpn_key_outlined),
                        suffixIcon: Icon(Icons.dialpad_rounded, size: 20),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: p.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: p.success.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '✅ Autorisé par ${store.currentStaff?.name ?? 'Gérant'} (profil autorisé)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.success,
                        ),
                      ),
                    ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(
                        color: p.danger,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton.icon(
              key: const Key('confirm_void_kitchen_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: p.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final ticket = store.voidSentLineWithAuth(
                  lineId: line.lineId,
                  cancelQty: cancelQty,
                  reason: reasonCtrl.text,
                  managerPin: pinCtrl.text,
                );
                if (ticket == null) {
                  setD(() => error =
                      store.lastVoidError ?? 'Annulation refusée.');
                  return;
                }
                Navigator.of(ctx).pop(ticket);
              },
              icon: const Icon(Icons.print_rounded, size: 16),
              label: const Text('Annuler & Imprimer cuisine'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    pinCtrl.dispose();

    if (cancelTicket != null && mounted) {
      showReceiptPreviewDialog(
        context,
        title: '❌ Ticket d\'annulation cuisine',
        subtitle: 'À remettre en cuisine · Trace enregistrée dans l\'historique',
        receiptText: cancelTicket,
        isKitchenTicket: true,
      );
    }
  }

  /// Large touch-first Waiter / Server selector modal (easy to tap with a finger).
  Future<void> _openServerPickerDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final activeStaff = store.staff.where((s) => s.isActive).toList();
    final currentServer =
        store.activeOrder?.serverName ?? store.currentStaff?.name;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 500),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.badge_rounded, color: p.primary, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Choisir le Serveur (Tactile)',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: GridView.builder(
                    shrinkWrap: true,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 2.5,
                    ),
                    itemCount: activeStaff.length,
                    itemBuilder: (_, idx) {
                      final s = activeStaff[idx];
                      final selected = s.name == currentServer;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          store.setActiveOrderServer(s.name);
                          Navigator.of(ctx).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: selected
                                ? p.primary.withValues(alpha: 0.16)
                                : p.surfaceAlt,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? p.primary : p.border,
                              width: selected ? 2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: selected
                                    ? p.primary
                                    : p.primary.withValues(alpha: 0.14),
                                child: Text(
                                  s.name.isNotEmpty
                                      ? s.name[0].toUpperCase()
                                      : 'S',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color:
                                        selected ? p.onPrimary : p.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      s.role.label(store.lang),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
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
  }

  Future<void> _handleMarkOrderReady(PosOrder targetOrder) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    if (targetOrder.serviceMode == ServiceMode.delivery) {
      final hasDriverPhone =
          (targetOrder.deliveryDriverPhone ?? '').trim().isNotEmpty;
      if (!hasDriverPhone) {
        final driverCtrl = TextEditingController(
          text: targetOrder.deliveryDriverName ?? 'Livreur Moto 1',
        );
        final phoneCtrl = TextEditingController(
          text: targetOrder.deliveryDriverPhone ?? '',
        );
        final driverSuggestions = <String>{
          'Livreur Moto 1',
          'Livreur Moto 2',
          for (final s in store.staff.where((s) => s.isActive)) s.name,
        }.toList();

        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setD) => AlertDialog(
              backgroundColor: p.surface,
              title: Row(
                children: [
                  Icon(Icons.two_wheeler_rounded, color: p.success, size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '🛵 Commande Prête (${targetOrder.ticketNumber}) — Coordonnées Livreur',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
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
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: p.success.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        '📲 Le nom et le numéro du livreur s\'afficheront directement dans l\'étape « Prête ! » sur le téléphone du client (menu.full-tek.com).',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: driverSuggestions.take(6).map((d) {
                        final sel = driverCtrl.text.trim() == d;
                        return ActionChip(
                          visualDensity: VisualDensity.compact,
                          backgroundColor: sel
                              ? p.primary.withValues(alpha: 0.2)
                              : p.surfaceAlt,
                          side: BorderSide(color: sel ? p.primary : p.border),
                          label: Text(
                            '🏍️ $d',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                            ),
                          ),
                          onPressed: () => setD(() => driverCtrl.text = d),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: driverCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nom du livreur',
                        prefixIcon: Icon(Icons.two_wheeler_rounded),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneCtrl,
                      autofocus: true,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Téléphone du livreur (affiché au client) *',
                        hintText: 'Ex: 36 12 34 56 ou +222 46...',
                        prefixIcon: const Icon(Icons.phone_in_talk_rounded),
                        suffixIcon: IconButton(
                          tooltip: 'Pavé tactile',
                          icon: const Icon(Icons.dialpad_rounded, size: 18),
                          onPressed: () => showTouchNumpad(
                            context: ctx,
                            controller: phoneCtrl,
                            title: 'Téléphone Livreur',
                            allowDecimal: false,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Annuler'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.success,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: const Text('Valider Prête & Afficher au Client'),
                ),
              ],
            ),
          ),
        );
        final drvName = driverCtrl.text.trim();
        final drvPhone = phoneCtrl.text.trim();
        driverCtrl.dispose();
        phoneCtrl.dispose();
        if (confirmed != true) return;
        final prevActiveId = store.activeOrder?.id;
        store.resumeWaitingOrder(targetOrder.id);
        store.setDeliveryInfo(
          deliveryDriverName: drvName.isEmpty ? 'Livreur' : drvName,
          deliveryDriverPhone: drvPhone.isEmpty ? null : drvPhone,
        );
        if (prevActiveId != null && prevActiveId != targetOrder.id) {
          store.resumeWaitingOrder(prevActiveId);
        }
      }
    }
    await store.markOrderReadyForPickup(targetOrder.id);
    if (mounted) {
      final updated = store.waitingOrders
              .where((o) => o.id == targetOrder.id)
              .firstOrNull ??
          (store.activeOrder?.id == targetOrder.id
              ? store.activeOrder!
              : targetOrder);
      final drvInfo = (updated.deliveryDriverPhone ?? '').trim().isNotEmpty
          ? ' · 🛵 ${updated.deliveryDriverName ?? 'Livreur'} (${updated.deliveryDriverPhone}) envoyé au client !'
          : ' (client notifié sur son suivi QR) !';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ Commande ${updated.ticketNumber} marquée PRÊTE$drvInfo',
          ),
        ),
      );
    }
  }

  Future<void> _openKioskOrdersDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    await store.fetchIncomingKioskOrders();
    if (!mounted) return;
    String search = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final q = search.trim().toLowerCase();
          final list = store.incomingKioskOrders.where((o) {
            if (q.isEmpty) return true;
            return '${o['orderCode'] ?? ''}'.toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.tablet_mac_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '🖥️ Commandes Borne à encaisser (${list.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: () async {
                    await store.fetchIncomingKioskOrders();
                    setD(() {});
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
            content: SizedBox(
              width: 560,
              height: 410,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    onChanged: (v) => setD(() => search = v),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Rechercher N° ticket Borne (ex: B-001 ou 014)...',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: list.isEmpty
                        ? Center(
                            child: Text(
                              'Aucune commande Borne en attente d\'encaissement.',
                              style: TextStyle(color: p.textMuted),
                            ),
                          )
                        : ListView.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: p.border),
                            itemBuilder: (_, idx) {
                              final ko = list[idx];
                              final code = '${ko['orderCode'] ?? 'B-001'}';
                              final total =
                                  ((ko['totalMru'] ?? 0) as num).toDouble();
                              final itemsList = (ko['items'] as List?) ?? const [];
                              final summary = itemsList
                                  .whereType<Map>()
                                  .map((it) =>
                                      '${it['qty'] ?? 1}x ${it['nameFr'] ?? 'Article'}')
                                  .join(', ');
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 8),
                                      decoration: BoxDecoration(
                                        color:
                                            p.primary.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            color: p.primary, width: 1.5),
                                      ),
                                      child: Text(
                                        code,
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w900,
                                          color: p.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${total.toStringAsFixed(0)} MRU · ${itemsList.length} article(s)',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w900,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            summary,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: p.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Annuler ticket Borne',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () async {
                                        await store.cancelKioskOrder(code);
                                        setD(() {});
                                      },
                                      icon: Icon(Icons.delete_outline_rounded,
                                          size: 19, color: p.danger),
                                    ),
                                    OutlinedButton(
                                      onPressed: () {
                                        store.openKioskOrderForCheckout(ko);
                                        Navigator.of(ctx).pop();
                                      },
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 6),
                                      ),
                                      child: const Text('Ouvrir',
                                          style: TextStyle(fontSize: 11.5)),
                                    ),
                                    const SizedBox(width: 6),
                                    FilledButton.icon(
                                      key: Key('kiosk_pay_$code'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: p.success,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                      ),
                                      onPressed: () {
                                        store.openKioskOrderForCheckout(ko);
                                        Navigator.of(ctx).pop();
                                        _openCheckout();
                                      },
                                      icon: const Icon(
                                          Icons.point_of_sale_rounded,
                                          size: 15),
                                      label: const Text(
                                        'Encaisser',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w900),
                                      ),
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
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openWaitingOrdersDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final waiting = store.waitingOrders;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final screenSize = MediaQuery.sizeOf(ctx);
        final isNarrow = screenSize.width < 600;
        return AlertDialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: isNarrow ? 10 : 32,
            vertical: isNarrow ? 16 : 24,
          ),
          titlePadding: EdgeInsets.fromLTRB(
            isNarrow ? 14 : 24,
            isNarrow ? 16 : 20,
            isNarrow ? 14 : 24,
            8,
          ),
          contentPadding: EdgeInsets.fromLTRB(
            isNarrow ? 12 : 24,
            8,
            isNarrow ? 12 : 24,
            8,
          ),
          title: Text(
            'Commandes en attente & Tables (${waiting.length})',
            style: TextStyle(
              fontSize: isNarrow ? 16 : 19,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: SizedBox(
            width: isNarrow ? screenSize.width - 44 : 560,
            height: isNarrow
                ? (screenSize.height * 0.62).clamp(280.0, 480.0)
                : 400,
            child: waiting.isEmpty
                ? const Center(
                    child: Text('Aucune commande en attente.'),
                  )
                : ListView.separated(
                    itemCount: waiting.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final o = waiting[idx];
                      final label = o.tableCode != null
                          ? 'Table ${o.tableCode}'
                          : '${o.serviceMode.emoji} ${o.serviceMode.label(store.lang)}';
                      final srv = o.serverName ?? o.staffName;
                      final tbl = o.tableId != null
                          ? store.tables
                              .where((t) => t.id == o.tableId)
                              .firstOrNull
                          : null;
                      final since = tbl?.occupiedSince ?? o.createdAt;
                      final hm =
                          '${since.hour.toString().padLeft(2, '0')}:${since.minute.toString().padLeft(2, '0')}';
                      final mins = DateTime.now().difference(since).inMinutes;
                      final chrono = mins < 60
                          ? '${mins < 0 ? 0 : mins}m'
                          : '${mins ~/ 60}h ${(mins % 60).toString().padLeft(2, '0')}m';
                      final deliverySummary = [
                        if (o.serviceMode == ServiceMode.delivery &&
                            o.deliveryZone != null)
                          '📍 ${o.deliveryZone!.nameFr}',
                        if ((o.customerName ?? '').trim().isNotEmpty)
                          '🧑 ${o.customerName!.trim()}',
                        if ((o.customerPhone ?? '').trim().isNotEmpty)
                          '📞 ${o.customerPhone!.trim()}',
                        if (o.serviceMode == ServiceMode.delivery &&
                            (o.deliveryDriverName ?? '').trim().isNotEmpty)
                          '🏍️ ${o.deliveryDriverName!.trim()}',
                      ].join(' · ');
                      final isReady = o.status == 'ready';
                      return Container(
                        padding: EdgeInsets.all(isNarrow ? 10 : 12),
                        decoration: BoxDecoration(
                          color: p.surfaceAlt,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isReady
                                ? p.success.withValues(alpha: 0.55)
                                : p.border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Icon(
                                  isReady
                                      ? Icons.check_circle_rounded
                                      : (o.serviceMode == ServiceMode.delivery
                                          ? Icons.delivery_dining_rounded
                                          : Icons.hourglass_top_rounded),
                                  size: 20,
                                  color: isReady ? p.success : p.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${o.ticketNumber} · $label',
                                    style: TextStyle(
                                      fontSize: isNarrow ? 13.5 : 14.5,
                                      fontWeight: FontWeight.w900,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.primary.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${o.netTotal.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                      color: p.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (deliverySummary.isNotEmpty) ...[
                              Text(
                                deliverySummary,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                            ],
                            Text(
                              '👤 $srv · 🕒 $hm · ⏱ $chrono · ${o.items.length} article(s)',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                FilledButton(
                                  key: Key('waiting_pay_${o.id}'),
                                  onPressed: () {
                                    store.resumeWaitingOrder(o.id);
                                    Navigator.of(ctx).pop();
                                    _openCheckout();
                                  },
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  child: const Text(
                                    'Encaisser',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                OutlinedButton(
                                  onPressed: () {
                                    store.resumeWaitingOrder(o.id);
                                    Navigator.of(ctx).pop();
                                  },
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  child: const Text(
                                    'Ouvrir',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                                if (!isReady)
                                  OutlinedButton(
                                    onPressed: () async {
                                      if (ctx.mounted) Navigator.of(ctx).pop();
                                      await _handleMarkOrderReady(o);
                                    },
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: p.success,
                                      side: BorderSide(color: p.success),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 7,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text(
                                      '✓ Prête',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  tooltip: 'Annuler la commande',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    store.resumeWaitingOrder(o.id);
                                    Navigator.of(ctx).pop();
                                    _openAbandonOrderDialog();
                                  },
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 19,
                                    color: p.danger,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openPendingCashierOrdersDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: store,
          builder: (ctx, _) {
            final pending = store.pendingCashierOrders;
            final screenSize = MediaQuery.sizeOf(ctx);
            final isNarrow = screenSize.width < 600;
            return AlertDialog(
              insetPadding: EdgeInsets.symmetric(
                horizontal: isNarrow ? 10 : 32,
                vertical: isNarrow ? 16 : 24,
              ),
              title: Text(
                '🛡️ Commandes Serveur à Valider (${pending.length})',
                style: TextStyle(
                  fontSize: isNarrow ? 16 : 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              content: SizedBox(
                width: isNarrow ? screenSize.width - 44 : 560,
                height: isNarrow
                    ? (screenSize.height * 0.62).clamp(280.0, 480.0)
                    : 420,
                child: pending.isEmpty
                    ? const Center(
                        child: Text('Aucune commande serveur en attente.'),
                      )
                    : ListView.separated(
                        itemCount: pending.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final o = pending[idx];
                          final label = o.tableCode != null
                              ? 'Table ${o.tableCode}'
                              : '${o.serviceMode.emoji} ${o.serviceMode.label(store.lang)}';
                          final srv = o.serverName ?? o.staffName;
                          final itemsText = o.items
                              .map((it) => '${it.quantity}× ${it.item.nameFr}')
                              .join(', ');
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: p.warning.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: p.warning.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.restaurant_menu_rounded,
                                        size: 19, color: p.warning),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${o.ticketNumber} · $label',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${o.netTotal.toStringAsFixed(0)} MRU',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5,
                                        color: p.primary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '👤 Serveur : $srv · ${o.items.length} article(s)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  itemsText,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: () async {
                                        final unsent = o.items
                                            .where((i) =>
                                                !i.sentToKitchen &&
                                                i.quantity > 0)
                                            .toList();
                                        store.resumeWaitingOrder(o.id);
                                        final kds = store
                                            .sendActiveOrderToKitchenAndPark();
                                        if (kds != null) {
                                          await store
                                              .dispatchKitchenTicketsSilently(
                                            o,
                                            onlyItems: unsent.isNotEmpty
                                                ? unsent
                                                : o.items,
                                          );
                                        }
                                        if (mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              backgroundColor: p.success,
                                              content: Text(
                                                '✅ Commande ${o.ticketNumber} validée et envoyée en Cuisine !',
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                          Icons.check_circle_rounded,
                                          size: 16),
                                      label: const Text(
                                        'Valider → Cuisine',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: p.danger,
                                        side: BorderSide(color: p.danger),
                                      ),
                                      onPressed: () {
                                        store.rejectPendingCashierOrder(o.id);
                                      },
                                      icon: const Icon(Icons.close_rounded,
                                          size: 16),
                                      label: const Text(
                                        'Refuser',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Fermer'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openQuickCategoryImageDialog(MenuCategory cat) async {
    final store = widget.store;
    final imgCtrl = TextEditingController(text: cat.imageUrl);
    final nameCtrl = TextEditingController(text: cat.nameFr);
    final iconCtrl = TextEditingController(text: cat.icon);
    const presetImages = <String, String>{
      'Plats': 'assets/images/menu/resto_thieboudienne.jpg',
      'Grillades': 'assets/images/menu/resto_mechoui.jpg',
      'Burger/Sandwich': 'assets/images/menu/burger_chameau.jpg',
      'Poulet': 'assets/images/menu/poulet_braise.jpg',
      'Pizza/Snack': 'assets/images/menu/chawarma_royal.jpg',
      'Salades': 'assets/images/menu/salade_fattouch.jpg',
      'Boissons': 'assets/images/menu/jus_bissap.jpg',
      'Thé/Café': 'assets/images/menu/resto_atay.jpg',
      'Desserts': 'assets/images/menu/resto_dattes.jpg',
    };
    bool isSaving = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Catégorie · ${cat.nameFr}'),
          content: SizedBox(
            width: 390,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isSaving) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      SizedBox(
                        width: 64,
                        child: TextField(
                          controller: iconCtrl,
                          textAlign: TextAlign.center,
                          decoration: const InputDecoration(labelText: 'Icône'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: nameCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Nom famille'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      SizedBox(
                        width: 48,
                        height: 44,
                        child: DishImage(
                          imageUrl: imgCtrl.text.trim(),
                          fallbackIcon: iconCtrl.text.trim(),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: imgCtrl,
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: 'Image (URL, PC ou Galerie)',
                            suffixIcon: imgCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 16),
                                    onPressed: () =>
                                        setD(() => imgCtrl.clear()),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 12),
                        ),
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: const Text('Parcourir',
                            style: TextStyle(fontSize: 11.5)),
                        onPressed: () async {
                          final picked = await pickLogoImageDataUrl();
                          if (picked != null &&
                              picked.isNotEmpty &&
                              picked != '__TOO_LARGE__') {
                            setD(() => imgCtrl.text = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presetImages.entries.map((e) {
                      return ChoiceChip(
                        label:
                            Text(e.key, style: const TextStyle(fontSize: 11)),
                        selected: imgCtrl.text.trim() == e.value,
                        onSelected: (_) => setD(() => imgCtrl.text = e.value),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Annuler'),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      setD(() => isSaving = true);
                      var cleanUrl = imgCtrl.text.trim();
                      if (cleanUrl.contains('google.') &&
                          cleanUrl.contains('imgurl=')) {
                        final extracted =
                            Uri.tryParse(cleanUrl)?.queryParameters['imgurl'];
                        if (extracted != null && extracted.trim().isNotEmpty) {
                          cleanUrl = extracted.trim();
                        }
                      }
                      await store.saveCategory(
                        existingId: cat.id,
                        nameFr: nameCtrl.text,
                        icon: iconCtrl.text,
                        imageUrl: cleanUrl,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    imgCtrl.dispose();
    nameCtrl.dispose();
    iconCtrl.dispose();
  }

  Future<String?> _showCommentPickerDialog({
    required String title,
    required String initialText,
    bool initialIsBar = false,
  }) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final ctrl = TextEditingController(text: initialText);
    bool isBarTab = initialIsBar;
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final activeList =
              isBarTab ? store.barComments : store.kitchenComments;
          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(
                  isBarTab
                      ? Icons.local_cafe_rounded
                      : Icons.restaurant_rounded,
                  color: p.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 2 tabs: Cuisine vs Café / Bar
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            key: const Key('comment_tab_kitchen'),
                            selected: !isBarTab,
                            selectedColor: p.primary,
                            label: Center(
                              child: Text(
                                '🍳 Cuisine (${store.kitchenComments.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: !isBarTab
                                      ? p.onPrimary
                                      : p.textPrimary,
                                ),
                              ),
                            ),
                            onSelected: (_) => setD(() => isBarTab = false),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            key: const Key('comment_tab_bar'),
                            selected: isBarTab,
                            selectedColor: p.primary,
                            label: Center(
                              child: Text(
                                '☕ Café / Bar (${store.barComments.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color:
                                      isBarTab ? p.onPrimary : p.textPrimary,
                                ),
                              ),
                            ),
                            onSelected: (_) => setD(() => isBarTab = true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('comment_picker_input'),
                      controller: ctrl,
                      autofocus: true,
                      maxLines: 2,
                      onChanged: (_) => setD(() {}),
                      decoration: InputDecoration(
                        hintText: isBarTab
                            ? 'Ex: Sans sucre, peu sucré, sans glaçons, lait chaud...'
                            : 'Ex: Sans piment, bien cuit, sauce à part, client pressé...',
                        suffixIcon: ctrl.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Effacer',
                                icon:
                                    const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () => setD(() => ctrl.clear()),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isBarTab
                              ? 'Commentaires Café / Bar (1 clic) :'
                              : 'Commentaires Cuisine (1 clic) :',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: p.textMuted,
                          ),
                        ),
                        if (ctrl.text.trim().isNotEmpty &&
                            !activeList.any((c) =>
                                c.toLowerCase() ==
                                ctrl.text.trim().toLowerCase()))
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () {
                              store.addQuickComment(ctrl.text.trim(),
                                  isBar: isBarTab);
                              setD(() {});
                            },
                            icon: const Icon(Icons.bookmark_add_outlined,
                                size: 15),
                            label: const Text('Enregistrer favori',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: activeList.map((c) {
                        return ActionChip(
                          backgroundColor: p.surfaceAlt,
                          side: BorderSide(color: p.border),
                          label: Text(
                            c,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          onPressed: () {
                            setD(() {
                              final cur = ctrl.text.trim();
                              ctrl.text = cur.isEmpty ? c : '$cur, $c';
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(store.i18n.t('cancel')),
              ),
              ElevatedButton.icon(
                key: const Key('confirm_comment_btn'),
                onPressed: () => Navigator.of(ctx).pop(ctrl.text),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text(store.i18n.t('confirm')),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    return saved;
  }

  Future<void> _editNote(OrderItem line) async {
    final isBar = widget.store.isBarMenuItem(line.item);
    final saved = await _showCommentPickerDialog(
      title: 'Commentaire · ${line.item.label(widget.store.lang)}',
      initialText: line.kitchenNote ?? '',
      initialIsBar: isBar,
    );
    if (saved != null) {
      widget.store.updateLineNote(line.lineId, saved);
    }
  }

  Future<void> _openOrderCommentDialog() async {
    final order = widget.store.activeOrder;
    if (order == null) return;
    final saved = await _showCommentPickerDialog(
      title: 'Commentaire cuisine (commande)',
      initialText: order.orderComment ?? '',
    );
    if (saved != null) {
      widget.store.setActiveOrderComment(saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 820;
            final catalogPane = _buildCatalogPane(store, p);
            final cartPane = _buildCartPane(store, p);
            if (wide) {
              final ticketLeft = store.themeSpec.ticketLeft;
              final ticketW = constraints.maxWidth >= 1200 ? 390.0 : 330.0;
              final ticket = SizedBox(width: ticketW, child: cartPane);
              final divider = VerticalDivider(width: 1, color: p.border);
              final catalog = Expanded(flex: 65, child: catalogPane);
              return Row(
                children: ticketLeft
                    ? [ticket, divider, catalog]
                    : [catalog, divider, ticket],
              );
            }
        // Smartphone (<600px): full-height 2-tab switcher (Menu | Panier) so nothing is squished or clipped
        if (constraints.maxWidth < 600) {
          final order = store.activeOrder;
          final items = order?.items ?? const [];
          final itemCount = items.fold<int>(0, (s, l) => s + l.quantity);
          final totalMru = (order?.netTotal ?? 0).toStringAsFixed(0);
          return Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _mobilePaneTab = 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _mobilePaneTab == 0
                                ? p.primary
                                : p.surfaceAlt,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _mobilePaneTab == 0
                                  ? p.primary
                                  : p.border,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.restaurant_menu_rounded,
                                size: 16,
                                color: _mobilePaneTab == 0
                                    ? p.onPrimary
                                    : p.textPrimary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Menu',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  color: _mobilePaneTab == 0
                                      ? p.onPrimary
                                      : p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => setState(() => _mobilePaneTab = 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: _mobilePaneTab == 1
                                ? p.primary
                                : (itemCount > 0
                                    ? p.primary.withValues(alpha: 0.14)
                                    : p.surfaceAlt),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _mobilePaneTab == 1 || itemCount > 0
                                  ? p.primary
                                  : p.border,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.shopping_bag_rounded,
                                size: 16,
                                color: _mobilePaneTab == 1
                                    ? p.onPrimary
                                    : p.primary,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  itemCount > 0
                                      ? 'Panier ($itemCount) · $totalMru'
                                      : 'Panier (0)',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    color: _mobilePaneTab == 1
                                        ? p.onPrimary
                                        : p.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _mobilePaneTab == 0 ? catalogPane : cartPane,
              ),
              if (_mobilePaneTab == 0 && itemCount > 0)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    decoration: BoxDecoration(
                      color: p.surface,
                      border: Border(top: BorderSide(color: p.border)),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.primary,
                          foregroundColor: p.onPrimary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => setState(() => _mobilePaneTab = 1),
                        icon: const Icon(Icons.shopping_cart_checkout_rounded,
                            size: 19),
                        label: Text(
                          'Voir le Panier ($itemCount art.) · $totalMru MRU →',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 55, child: catalogPane),
            Divider(height: 1, color: p.border),
            Expanded(flex: 45, child: cartPane),
          ],
        );
      },
    ),
        Positioned(
          top: 10,
          right: 14,
          child: PayBridgeFloatingDock(
            store: store,
            currentCartTotalMru: store.activeOrder?.netTotal ?? 0.0,
            onQuickPayEvent: (ev) {
              _quickPaySingle(
                _methodFromWalletCode(ev.wallet),
                matchedEvent: ev,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCatalogPane(PosStore store, PosPalette p) {
    final isNarrowPhone = MediaQuery.of(context).size.width < 600;
    if (isNarrowPhone) {
      return _catalogInner(store, p, showTopTabs: true);
    }
    final i18n = store.i18n;
    String unwrapGoogleImg(String raw) {
      final s = raw.trim();
      if (s.contains('google.') && s.contains('imgurl=')) {
        final extracted = Uri.tryParse(s)?.queryParameters['imgurl'];
        if (extracted != null && extracted.trim().isNotEmpty) {
          return extracted.trim();
        }
      }
      return s;
    }

    String defaultAssetForCategory(String label) {
      final l = label.toLowerCase();
      if (l.contains('grill') || l.contains('viand') || l.contains('mechoui')) {
        return 'assets/images/menu/resto_mechoui.jpg';
      }
      if (l.contains('sandwich') || l.contains('burger') || l.contains('tacos')) {
        return 'assets/images/menu/burger_chameau.jpg';
      }
      if (l.contains('pizza') || l.contains('chawarma') || l.contains('snack')) {
        return 'assets/images/menu/chawarma_royal.jpg';
      }
      if (l.contains('poulet') || l.contains('volaille')) {
        return 'assets/images/menu/poulet_braise.jpg';
      }
      if (l.contains('chaud') || l.contains('cafe') || l.contains('café') || l.contains('thé') || l.contains('the')) {
        return 'assets/images/menu/the_saharien.jpg';
      }
      if (l.contains('jus') || l.contains('boisson')) {
        return 'assets/images/menu/bissap.jpg';
      }
      if (l.contains('salade') || l.contains('entr')) {
        return 'assets/images/menu/salade_fatouche.jpg';
      }
      return 'assets/images/menu/resto_thieboudienne.jpg';
    }

    Widget railItem({
      required String id,
      required String icon,
      required String label,
      String imageUrl = '',
      MenuCategory? category,
    }) {
      final sel = _selectedCategoryId == id;
      var cleanImg = unwrapGoogleImg(imageUrl);
      if (cleanImg.isEmpty && category != null) {
        // Fallback 1: use first dish photo in this category
        for (final item in store.menuItems) {
          if (item.categoryId == category.id &&
              item.imageUrl.trim().isNotEmpty) {
            cleanImg = unwrapGoogleImg(item.imageUrl);
            break;
          }
        }
        // Fallback 2: bundled local food photo matching category name
        if (cleanImg.isEmpty) {
          cleanImg = defaultAssetForCategory(label);
        }
      }
      final fallbackAsset = defaultAssetForCategory(label);
      Widget thumb;
      if (cleanImg.isNotEmpty) {
        final isNet = cleanImg.startsWith('http://') ||
            cleanImg.startsWith('https://') ||
            cleanImg.startsWith('data:');
        thumb = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 46,
            height: 40,
            child: isNet
                ? Image.network(
                    cleanImg,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Image.asset(
                      fallbackAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Center(
                          child: Text(icon, style: const TextStyle(fontSize: 20))),
                    ),
                  )
                : Image.asset(
                    cleanImg,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        Center(child: Text(icon, style: const TextStyle(fontSize: 20))),
                  ),
          ),
        );
      } else {
        thumb = Text(icon, style: const TextStyle(fontSize: 22));
      }

      const catPalette = <Color>[
        Color(0xFF10B981),
        Color(0xFFF59E0B),
        Color(0xFF3B82F6),
        Color(0xFFEC4899),
        Color(0xFF8B5CF6),
        Color(0xFF06B6D4),
        Color(0xFFEF4444),
        Color(0xFF14B8A6),
        Color(0xFFF97316),
        Color(0xFF6366F1),
      ];
      final catIndex = category == null
          ? 0
          : store.categories.indexWhere((c) => c.id == category.id);
      final accentCol = id == 'all'
          ? p.primary
          : catPalette[(catIndex < 0 ? id.hashCode.abs() : catIndex) %
              catPalette.length];

      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: sel ? accentCol : accentCol.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(p.radius),
          child: InkWell(
            key: Key('rail_cat_$id'),
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(p.radius),
            onTap: () => setState(() => _selectedCategoryId = id),
            onLongPress: category != null
                ? () => _openQuickCategoryImageDialog(category)
                : null,
            child: Container(
              decoration: _is3dCardsMode
                  ? BoxDecoration(
                      gradient: LinearGradient(
                        colors: sel
                            ? [
                                accentCol,
                                Color.alphaBlend(
                                    Colors.black.withValues(alpha: 0.25),
                                    accentCol),
                              ]
                            : [
                                Color.alphaBlend(
                                    accentCol.withValues(alpha: 0.22),
                                    p.surface),
                                Color.alphaBlend(
                                    accentCol.withValues(alpha: 0.08),
                                    p.surfaceAlt),
                              ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(p.radius + 2),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white
                              .withValues(alpha: sel ? 0.45 : 0.25),
                          width: 1.4,
                        ),
                        left: BorderSide(
                          color: sel
                              ? accentCol
                              : accentCol.withValues(alpha: 0.5),
                        ),
                        right: BorderSide(
                          color: sel
                              ? accentCol
                              : accentCol.withValues(alpha: 0.5),
                        ),
                        bottom: BorderSide(
                          color: sel
                              ? Color.alphaBlend(
                                  Colors.black.withValues(alpha: 0.35),
                                  accentCol)
                              : accentCol.withValues(alpha: 0.85),
                          width: 4.5,
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 7,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    )
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(p.radius),
                      border: Border.all(
                        color: sel
                            ? accentCol
                            : accentCol.withValues(alpha: 0.45),
                        width: sel ? 2 : 1.2,
                      ),
                    ),
              child: Stack(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      child: Column(
                        children: [
                          thumb,
                          const SizedBox(height: 4),
                          Text(
                            label,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: sel ? Colors.white : p.textPrimary,
                            ),
                          ),
                          if (category != null &&
                              category.nameAr.trim().isNotEmpty &&
                              category.nameAr.trim().toLowerCase() !=
                                  label.trim().toLowerCase())
                            Text(
                              category.nameAr.trim(),
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.rtl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: sel
                                    ? Colors.white.withValues(alpha: 0.9)
                                    : p.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (category != null)
                    Positioned(
                      top: 2,
                      right: 2,
                      child: InkWell(
                        onTap: () => _openQuickCategoryImageDialog(category),
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(Icons.photo_camera_outlined,
                              size: 11, color: Colors.white),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget horizontalCatCard({
      required String id,
      required String icon,
      required String label,
      String imageUrl = '',
      MenuCategory? category,
    }) {
      final sel = _selectedCategoryId == id;
      var cleanImg = unwrapGoogleImg(imageUrl);
      if (cleanImg.isEmpty && category != null) {
        for (final item in store.menuItems) {
          if (item.categoryId == category.id &&
              item.imageUrl.trim().isNotEmpty) {
            cleanImg = unwrapGoogleImg(item.imageUrl);
            break;
          }
        }
        if (cleanImg.isEmpty) {
          cleanImg = defaultAssetForCategory(label);
        }
      }
      final fallbackAsset = defaultAssetForCategory(label);
      final catCardBg = sel
          ? p.primary
          : Color.alphaBlend(
              const Color(0xFF38BDF8).withValues(alpha: 0.14),
              p.surfaceAlt,
            );
      final catCardBorder = sel
          ? p.primary
          : const Color(0xFF38BDF8).withValues(alpha: 0.38);

      final Widget thumb;
      if (id == 'all') {
        thumb = Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: sel
                ? Colors.white.withValues(alpha: 0.22)
                : p.primary.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.center,
          child: Icon(Icons.restaurant_menu_rounded,
              size: 24, color: sel ? Colors.white : p.primary),
        );
      } else if (cleanImg.isNotEmpty) {
        final isNet = cleanImg.startsWith('http://') ||
            cleanImg.startsWith('https://') ||
            cleanImg.startsWith('data:');
        thumb = ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: SizedBox(
            width: 48,
            height: 48,
            child: isNet
                ? Image.network(
                    cleanImg,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Image.asset(
                      fallbackAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Center(
                          child: Text(icon, style: const TextStyle(fontSize: 22))),
                    ),
                  )
                : Image.asset(
                    cleanImg,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Center(
                        child: Text(icon, style: const TextStyle(fontSize: 22))),
                  ),
          ),
        );
      } else {
        thumb = Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: sel ? Colors.white.withValues(alpha: 0.20) : p.surfaceAlt,
            borderRadius: BorderRadius.circular(11),
          ),
          alignment: Alignment.center,
          child: Text(icon, style: const TextStyle(fontSize: 22)),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Material(
          color: catCardBg,
          borderRadius: BorderRadius.circular(p.radius + 2),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(p.radius + 2),
            onTap: () => setState(() => _selectedCategoryId = id),
            onLongPress: category != null
                ? () => _openQuickCategoryImageDialog(category)
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: _is3dCardsMode
                  ? BoxDecoration(
                      gradient: LinearGradient(
                        colors: sel
                            ? [
                                catCardBg,
                                Color.alphaBlend(
                                    Colors.black.withValues(alpha: 0.25),
                                    catCardBg),
                              ]
                            : [
                                catCardBg,
                                Color.alphaBlend(
                                    Colors.black.withValues(alpha: 0.14),
                                    catCardBg),
                              ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(p.radius + 3),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white
                              .withValues(alpha: sel ? 0.45 : 0.24),
                          width: 1.5,
                        ),
                        left: BorderSide(color: catCardBorder),
                        right: BorderSide(color: catCardBorder),
                        bottom: BorderSide(
                          color: sel
                              ? Color.alphaBlend(
                                  Colors.black.withValues(alpha: 0.38),
                                  catCardBg)
                              : catCardBorder,
                          width: 4.5,
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    )
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(p.radius + 2),
                      border: Border.all(
                        color: catCardBorder,
                        width: sel ? 2.0 : 1.2,
                      ),
                    ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  thumb,
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 138),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.2,
                            color: sel ? Colors.white : p.textPrimary,
                          ),
                        ),
                        if (category != null &&
                            category.nameAr.trim().isNotEmpty &&
                            category.nameAr.trim().toLowerCase() !=
                                label.trim().toLowerCase())
                          Text(
                            category.nameAr.trim(),
                            textDirection: TextDirection.rtl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: sel
                                  ? Colors.white.withValues(alpha: 0.9)
                                  : p.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final Widget verticalRail = Container(
      width: 120,
      padding: const EdgeInsets.fromLTRB(6, 6, 4, 6),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          const Color(0xFF38BDF8).withValues(alpha: 0.08),
          p.surfaceAlt,
        ),
        border: _categoryBarPos == 'CENTER'
            ? Border(left: BorderSide(color: p.border))
            : Border(right: BorderSide(color: p.border)),
      ),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            height: 28,
            child: Tooltip(
              message: 'Monter les familles (↑)',
              child: Material(
                color: p.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _scrollCategoryStrip(_catVertScrollCtrl, -220),
                  child: Icon(Icons.keyboard_arrow_up_rounded,
                      size: 22, color: p.primary),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Scrollbar(
              controller: _catVertScrollCtrl,
              thumbVisibility: true,
              thickness: 8,
              radius: const Radius.circular(6),
              child: ListView(
                controller: _catVertScrollCtrl,
                padding: const EdgeInsets.only(right: 13),
                children: [
                  railItem(
                      id: 'all', icon: '🍽', label: i18n.t('all_categories')),
                  ...store.visibleCategoriesForTerminal.map((c) => railItem(
                        id: c.id,
                        icon: c.icon,
                        label: c.label(store.lang),
                        imageUrl: c.imageUrl,
                        category: c,
                      )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: 28,
            child: Tooltip(
              message: 'Descendre les familles (↓)',
              child: Material(
                color: p.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _scrollCategoryStrip(_catVertScrollCtrl, 220),
                  child: Icon(Icons.keyboard_arrow_down_rounded,
                      size: 22, color: p.primary),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (_categoryBarPos == 'TOP') {
      final Widget topStrip = SizedBox(
        height: 74,
        child: Row(
          children: [
            Tooltip(
              message: 'Familles précédentes (←)',
              child: Material(
                color: Color.alphaBlend(
                  const Color(0xFF38BDF8).withValues(alpha: 0.18),
                  p.surfaceAlt,
                ),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _scrollCategoryStrip(_catTopScrollCtrl, -280),
                  child: Container(
                    width: 36,
                    height: 70,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Icon(Icons.chevron_left_rounded,
                        size: 26, color: p.primary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Listener(
                onPointerSignal: (ps) {
                  if (ps is PointerScrollEvent && _catTopScrollCtrl.hasClients) {
                    final delta = ps.scrollDelta.dy != 0
                        ? ps.scrollDelta.dy
                        : ps.scrollDelta.dx;
                    final next = (_catTopScrollCtrl.offset + delta)
                        .clamp(0.0, _catTopScrollCtrl.position.maxScrollExtent);
                    _catTopScrollCtrl.jumpTo(next);
                  }
                },
                child: Scrollbar(
                  controller: _catTopScrollCtrl,
                  thumbVisibility: true,
                  thickness: 5,
                  radius: const Radius.circular(4),
                  child: ListView(
                    controller: _catTopScrollCtrl,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 7),
                    children: [
                      horizontalCatCard(
                          id: 'all',
                          icon: '🍽',
                          label: i18n.t('all_categories')),
                      ...store.visibleCategoriesForTerminal
                          .map((c) => horizontalCatCard(
                                id: c.id,
                                icon: c.icon,
                                label: c.label(store.lang),
                                imageUrl: c.imageUrl,
                                category: c,
                              )),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Familles suivantes (→)',
              child: Material(
                color: Color.alphaBlend(
                  const Color(0xFF38BDF8).withValues(alpha: 0.18),
                  p.surfaceAlt,
                ),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _scrollCategoryStrip(_catTopScrollCtrl, 280),
                  child: Container(
                    width: 36,
                    height: 70,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Icon(Icons.chevron_right_rounded,
                        size: 26, color: p.primary),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      return _catalogInner(
        store,
        p,
        showTopTabs: false,
        customTopCategoryStrip: topStrip,
      );
    }

    if (_categoryBarPos == 'CENTER') {
      return Row(
        children: [
          Expanded(child: _catalogInner(store, p, showTopTabs: false)),
          verticalRail,
        ],
      );
    }

    return Row(
      children: [
        verticalRail,
        Expanded(child: _catalogInner(store, p, showTopTabs: false)),
      ],
    );
  }

  Widget _catalogInner(PosStore store, PosPalette p,
      {bool showTopTabs = false, Widget? customTopCategoryStrip}) {
    final i18n = store.i18n;
    final items = _filteredItems;
    final showTabs = showTopTabs;

    const catPalette = <Color>[
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFF3B82F6),
      Color(0xFFEC4899),
      Color(0xFF8B5CF6),
      Color(0xFF06B6D4),
      Color(0xFFEF4444),
      Color(0xFF14B8A6),
      Color(0xFFF97316),
      Color(0xFF6366F1),
    ];

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          // Search bar + Table switcher
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('menu_search_input'),
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: i18n.t('search_menu'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: IconButton(
                      tooltip: 'Clavier tactile',
                      icon: const Icon(Icons.keyboard_rounded, size: 20),
                      onPressed: () => TouchKeyboardController.instance
                          .openForCurrentFocus(),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const Key('quick_table_number_btn'),
                onPressed: _openQuickTableByNumberDialog,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                icon: const Icon(Icons.dialpad_rounded, size: 17),
                label: Text(
                  store.lang == 'ar' ? '# طاولة (F6)' : '# Table (F6)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: widget.onOpenFloorPlan,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
                icon: const Icon(Icons.table_restaurant_rounded, size: 18),
                label: Text(i18n.t('nav_floor')),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: store.lang == 'ar'
                    ? 'تغيير موضع العائلات (أعلى / وسط / يسار)'
                    : 'Position Familles : ${_categoryBarPos == 'TOP' ? 'Haut' : (_categoryBarPos == 'CENTER' ? 'Centre' : 'Gauche')} (cliquer pour changer)',
                child: OutlinedButton.icon(
                  key: const Key('pos_cat_layout_btn'),
                  onPressed: _cycleCategoryBarPosition,
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    minimumSize: Size.zero,
                  ),
                  icon: Icon(
                    _categoryBarPos == 'TOP'
                        ? Icons.view_day_outlined
                        : (_categoryBarPos == 'CENTER'
                            ? Icons.view_sidebar_outlined
                            : Icons.vertical_split_outlined),
                    size: 16,
                  ),
                  label: Text(
                    _categoryBarPos == 'TOP'
                        ? (store.lang == 'ar' ? 'أعلى' : 'Haut')
                        : (_categoryBarPos == 'CENTER'
                            ? (store.lang == 'ar' ? 'وسط' : 'Centre')
                            : (store.lang == 'ar' ? 'يسار' : 'Gauche')),
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: 'Basculer Affichage Caisse 2D ↔ Relief 3D',
                child: InkWell(
                  key: const Key('pos_3d_mode_toggle_btn'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    setState(() => _is3dCardsMode = !_is3dCardsMode);
                    localStorageWrite(
                      'fulltek_resto_3d_cards_v1',
                      _is3dCardsMode ? 'true' : 'false',
                    );
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      gradient: _is3dCardsMode
                          ? const LinearGradient(
                              colors: [Color(0xFF10B981), Color(0xFF047857)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            )
                          : null,
                      color: _is3dCardsMode ? null : p.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        top: BorderSide(
                            color: _is3dCardsMode
                                ? const Color(0xFF6EE7B7)
                                : p.border),
                        left: BorderSide(
                            color: _is3dCardsMode
                                ? const Color(0xFF059669)
                                : p.border),
                        right: BorderSide(
                            color: _is3dCardsMode
                                ? const Color(0xFF059669)
                                : p.border),
                        bottom: BorderSide(
                          color: _is3dCardsMode
                              ? const Color(0xFF064E3B)
                              : p.border,
                          width: _is3dCardsMode ? 3.0 : 1.0,
                        ),
                      ),
                    ),
                    child: Text(
                      _is3dCardsMode ? '🧊 3D ON' : '🧊 3D',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: _is3dCardsMode ? Colors.white : p.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                key: const Key('pos_shortcuts_help_btn'),
                tooltip: store.lang == 'ar'
                    ? 'اختصارات لوحة المفاتيح (F1)'
                    : 'Raccourcis clavier Caisse (F1)',
                onPressed: _openKeyboardShortcutsDialog,
                icon: const Icon(Icons.keyboard_alt_outlined, size: 20),
              ),
            ],
          ),

          const SizedBox(height: 10),

          if (customTopCategoryStrip != null) ...[
            customTopCategoryStrip,
            const SizedBox(height: 10),
          ],

          if (showTabs)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: _selectedCategoryId == 'all',
                      onSelected: (_) =>
                          setState(() => _selectedCategoryId = 'all'),
                      label: Text(i18n.t('all_categories')),
                    ),
                  ),
                  ...store.visibleCategoriesForTerminal.asMap().entries.map((entry) {
                    final cat = entry.value;
                    final col = catPalette[entry.key % catPalette.length];
                    final sel = _selectedCategoryId == cat.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        selected: sel,
                        selectedColor: col,
                        backgroundColor: col.withValues(alpha: 0.14),
                        side: BorderSide(
                          color: sel ? col : col.withValues(alpha: 0.45),
                          width: sel ? 1.8 : 1,
                        ),
                        onSelected: (_) =>
                            setState(() => _selectedCategoryId = cat.id),
                        label: Text(
                          '${cat.icon} ${cat.label(store.lang)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: sel ? Colors.white : p.textPrimary,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          if (showTabs) const SizedBox(height: 12),

          // Rich Bilingual Menu Grid (FR + AR, icon pill, TOP & ÉPUISÉ badges)
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final cols = c.maxWidth >= 1020
                    ? 5
                    : (c.maxWidth >= 720
                        ? 4
                        : (c.maxWidth >= 480 ? 3 : 2));
                final aspect = c.maxWidth < 400 ? 0.90 : 1.02;
                return GridView.builder(
                  itemCount: items.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: aspect,
                  ),
                  itemBuilder: (context, idx) {
                    final item = items[idx];
                    final oos = !item.available;
                    return Opacity(
                      opacity: oos ? 0.45 : 1.0,
                      child: Material(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(p.radius),
                        child: InkWell(
                          key: Key('menu_item_${item.id}'),
                          canRequestFocus: false,
                          onTap: oos ? null : () => _onTapItem(item),
                          borderRadius: BorderRadius.circular(p.radius),
                          child: Container(
                            decoration: _is3dCardsMode
                                ? BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        p.surface,
                                        p.surfaceAlt.withValues(alpha: 0.85),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius:
                                        BorderRadius.circular(p.radius + 2),
                                    border: Border(
                                      top: BorderSide(
                                        color: oos
                                            ? p.danger
                                            : Colors.white
                                                .withValues(alpha: 0.28),
                                        width: 1.5,
                                      ),
                                      left: BorderSide(
                                          color: oos ? p.danger : p.border),
                                      right: BorderSide(
                                          color: oos ? p.danger : p.border),
                                      bottom: BorderSide(
                                        color: oos
                                            ? p.danger
                                            : p.primary.withValues(alpha: 0.85),
                                        width: 5.0,
                                      ),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.28),
                                        blurRadius: 10,
                                        offset: const Offset(0, 5),
                                      ),
                                    ],
                                  )
                                : BoxDecoration(
                                    borderRadius:
                                        BorderRadius.circular(p.radius),
                                    border: Border.all(
                                        color: oos ? p.danger : p.border),
                                  ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      DishImage(
                                        imageUrl: item.imageUrl,
                                        fallbackIcon: item.icon,
                                        backgroundColor: p.surfaceAlt,
                                        borderRadius: BorderRadius.vertical(
                                          top: Radius.circular(
                                              (p.radius - 1).clamp(4, 24)),
                                        ),
                                      ),
                                      if (oos)
                                        Positioned(
                                          top: 6,
                                          right: 6,
                                          child: Container(
                                            key: Key('badge_oos_${item.id}'),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: p.danger,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              i18n.t('badge_out_of_stock'),
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w900,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        )
                                      else if (item.isTop)
                                        Positioned(
                                          top: 6,
                                          right: 6,
                                          child: Container(
                                            key: Key('badge_top_${item.id}'),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: p.vipGold,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              i18n.t('badge_top'),
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w900,
                                                color: Colors.black,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(8, 6, 8, 7),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        item.nameFr,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.nameAr,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: p.textPrimary
                                              .withValues(alpha: 0.78),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          if (item.isCombo && !oos) ...[
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: p.accent
                                                    .withValues(alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                'COMBO',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: p.accent,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                          ] else if (item.hasModifiers &&
                                              !oos) ...[
                                            Icon(Icons.tune_rounded,
                                                size: 16, color: p.accent),
                                            const SizedBox(width: 4),
                                          ],
                                          if (item.remainingPortions != null &&
                                              !oos) ...[
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: (item.remainingPortions! <=
                                                            3
                                                        ? p.danger
                                                        : p.warning)
                                                    .withValues(alpha: 0.16),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                              ),
                                              child: Text(
                                                '${item.remainingPortions} rest.',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: item.remainingPortions! <=
                                                          3
                                                      ? p.danger
                                                      : p.warning,
                                                ),
                                              ),
                                            ),
                                          ],
                                          const Spacer(),
                                          if (_is3dCardsMode)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                gradient: const LinearGradient(
                                                  colors: [
                                                    Color(0xFF10B981),
                                                    Color(0xFF059669),
                                                  ],
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: const Color(
                                                            0xFF059669)
                                                        .withValues(
                                                            alpha: 0.35),
                                                    blurRadius: 6,
                                                    offset: const Offset(0, 2),
                                                  ),
                                                ],
                                              ),
                                              child: Text(
                                                '${item.priceForChannel(store.serviceMode).toStringAsFixed(0)} ${i18n.t('mru')}',
                                                style: const TextStyle(
                                                  fontSize: 15.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            )
                                          else
                                            Text(
                                              '${item.priceForChannel(store.serviceMode).toStringAsFixed(0)} ${i18n.t('mru')}',
                                              textAlign: TextAlign.right,
                                              style: TextStyle(
                                                fontSize: 17.5,
                                                fontWeight: FontWeight.w900,
                                                color: p.primary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCartPane(PosStore store, PosPalette p) {
    final i18n = store.i18n;
    final order = store.activeOrder;
    final items = order?.items ?? const [];
    final hasUnsent = items.any((i) => !i.sentToKitchen);
    final canPay = items.isNotEmpty && store.canCurrent(PosPermission.checkout);

    return LayoutBuilder(
      builder: (context, cartBox) {
        final isCompact = cartBox.maxWidth < 430;
        final hPad = isCompact ? 10.0 : 14.0;
        final chipPad = isCompact ? 6.0 : 10.0;
        final gap = isCompact ? 4.0 : 8.0;

        return Container(
          color: p.surface,
          padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Touch-friendly Ticket Header: Table | Large Waiter Button | Waiting Orders
              Row(
                children: [
                  // Table / Counter selector button (opens floor plan on tap)
                  Flexible(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: widget.onOpenFloorPlan,
                      child: Container(
                        height: 40,
                        padding: EdgeInsets.symmetric(horizontal: chipPad),
                        decoration: BoxDecoration(
                          color: p.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: p.primary.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.table_restaurant_rounded,
                                size: 15, color: p.primary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                order?.tableCode != null
                                    ? '${i18n.t('table_label')} ${order!.tableCode}'
                                    : '${store.serviceMode.emoji} ${store.serviceMode.label(store.lang)}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: p.primary,
                                  fontSize: isCompact ? 11.5 : 12.5,
                                ),
                              ),
                            ),
                            if (order != null &&
                                order.tableCode != null &&
                                order.items.isEmpty) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: 'Désélectionner la table (panier vide)',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(99),
                                  onTap: store.deselectEmptyActiveTable,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: p.danger.withValues(alpha: 0.16),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(Icons.close_rounded,
                                        size: 14, color: p.danger),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: gap),
                  // Large Touch Server / Waiter button (opens big touch grid dialog)
                  if (store.staff.isNotEmpty)
                    Expanded(
                      child: InkWell(
                        key: const Key('select_server_menu'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _openServerPickerDialog,
                        child: Container(
                          height: 40,
                          padding: EdgeInsets.symmetric(horizontal: chipPad),
                          decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.person_rounded,
                                  size: 16, color: p.accent),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  order?.serverName ??
                                      store.currentStaff?.name ??
                                      'Serveur',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isCompact ? 11.5 : 12.5,
                                    fontWeight: FontWeight.w900,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              if (!isCompact)
                                Icon(Icons.touch_app_rounded,
                                    size: 15, color: p.textMuted),
                            ],
                          ),
                        ),
                      ),
                    ),
                  SizedBox(width: gap),
                  // Large Touch Waiting Orders button ("En attente")
                  InkWell(
                    key: const Key('waiting_orders_btn'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: _openWaitingOrdersDialog,
                    child: Container(
                      height: 40,
                      padding: EdgeInsets.symmetric(horizontal: chipPad),
                      decoration: BoxDecoration(
                        color: store.waitingOrders.isNotEmpty
                            ? p.warning.withValues(alpha: 0.18)
                            : p.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: store.waitingOrders.isNotEmpty
                              ? p.warning
                              : p.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.hourglass_top_rounded,
                            size: 15,
                            color: store.waitingOrders.isNotEmpty
                                ? p.warning
                                : p.textMuted,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${store.waitingOrders.length}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: store.waitingOrders.isNotEmpty
                                  ? p.warning
                                  : p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (store.registerHandlesKioskCheckout) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Commandes Borne Client à encaisser (B-xxx)',
                      child: InkWell(
                        key: const Key('kiosk_orders_btn'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _openKioskOrdersDialog,
                        child: Container(
                          height: 40,
                          padding: EdgeInsets.symmetric(horizontal: chipPad),
                          decoration: BoxDecoration(
                            color: store.incomingKioskOrders.isNotEmpty
                                ? p.primary.withValues(alpha: 0.2)
                                : p.surfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: store.incomingKioskOrders.isNotEmpty
                                  ? p.primary
                                  : p.border,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.tablet_mac_rounded,
                                size: 15,
                                color: store.incomingKioskOrders.isNotEmpty
                                    ? p.primary
                                    : p.textMuted,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${store.incomingKioskOrders.length}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                  color: store.incomingKioskOrders.isNotEmpty
                                      ? p.primary
                                      : p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  if (items.isNotEmpty)
                    Tooltip(
                      message: 'Abandonner toute la commande',
                      child: InkWell(
                        key: const Key('abandon_order_btn'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: _openAbandonOrderDialog,
                        child: Container(
                          height: 40,
                          padding: EdgeInsets.symmetric(horizontal: chipPad),
                          decoration: BoxDecoration(
                            color: p.danger.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: p.danger.withValues(alpha: 0.45)),
                          ),
                          child: Icon(Icons.delete_sweep_rounded,
                              size: 19, color: p.danger),
                        ),
                      ),
                    )
                  else
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 36),
                      tooltip: i18n.t('counter_sale'),
                      onPressed: store.startCounterOrder,
                      icon: Icon(Icons.add_shopping_cart_rounded,
                          size: 19, color: p.textMuted),
                    ),
                ],
              ),
          const SizedBox(height: 8),
          // Service Modes allowed on this register (Sur place | Emporter | Livraison)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: store.allowedServiceModesForRegister.map((m) {
                final active = store.serviceMode == m;
                return Expanded(
                  child: InkWell(
                    key: Key('service_mode_${m.name}'),
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => store.setServiceMode(m),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? p.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${m.emoji} ${m.label(store.lang)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: active ? p.onPrimary : p.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          // Persistent Client Name & Phone bar for Emporter (and Sur place when customer info is attached)
          if (store.serviceMode != ServiceMode.delivery &&
              (store.serviceMode == ServiceMode.takeaway ||
                  (order?.customerName ?? '').trim().isNotEmpty ||
                  (order?.customerPhone ?? '').trim().isNotEmpty)) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const Key('takeaway_client_btn'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openDeliveryClientDriverDialog,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: ((order?.customerName ?? '').trim().isNotEmpty ||
                                (order?.customerPhone ?? '').trim().isNotEmpty)
                            ? p.success.withValues(alpha: 0.12)
                            : p.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color:
                              ((order?.customerName ?? '').trim().isNotEmpty ||
                                      (order?.customerPhone ?? '')
                                          .trim()
                                          .isNotEmpty)
                                  ? p.success
                                  : p.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.person_pin_circle_rounded,
                            size: 16,
                            color: ((order?.customerName ?? '')
                                        .trim()
                                        .isNotEmpty ||
                                    (order?.customerPhone ?? '')
                                        .trim()
                                        .isNotEmpty)
                                ? p.success
                                : p.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              ((order?.customerName ?? '').trim().isNotEmpty ||
                                      (order?.customerPhone ?? '')
                                          .trim()
                                          .isNotEmpty)
                                  ? '👤 ${(order?.customerName ?? '').trim()}${(order?.customerPhone ?? '').trim().isNotEmpty ? ' · 📞 ${order!.customerPhone!.trim()}' : ''}'
                                  : '👤 Ajouter nom & téléphone client (Emporter)...',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: ((order?.customerName ?? '')
                                            .trim()
                                            .isNotEmpty ||
                                        (order?.customerPhone ?? '')
                                            .trim()
                                            .isNotEmpty)
                                    ? p.textPrimary
                                    : p.textMuted,
                              ),
                            ),
                          ),
                          Icon(Icons.edit_rounded,
                              size: 14, color: p.textMuted),
                        ],
                      ),
                    ),
                  ),
                ),
                if (order != null &&
                    order.status != 'ready' &&
                    (order.ticketNumber.startsWith('QR-') ||
                        order.items.any((i) => i.sentToKitchen))) ...[
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: () => _handleMarkOrderReady(order),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.success,
                      side: BorderSide(color: p.success),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 7),
                    ),
                    icon: const Icon(Icons.check_circle_outline_rounded,
                        size: 15),
                    label: const Text('Prête',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w900)),
                  ),
                ],
              ],
            ),
          ],
          // Prominent quick-access banner whenever there are pending Deliveries / Takeaway / Waiting orders
          Builder(builder: (_) {
            final waitingAll = store.waitingOrders;
            final waitingDelivery = waitingAll
                .where((o) => o.serviceMode == ServiceMode.delivery)
                .toList();
            final waitingTakeaway = waitingAll
                .where((o) => o.serviceMode == ServiceMode.takeaway)
                .toList();
            final showBanner = waitingDelivery.isNotEmpty ||
                waitingTakeaway.isNotEmpty ||
                (items.isEmpty && waitingAll.isNotEmpty);
            if (!showBanner) return const SizedBox.shrink();
            final parts = <String>[
              if (waitingDelivery.isNotEmpty)
                '🛵 ${waitingDelivery.length} Livraison(s)',
              if (waitingTakeaway.isNotEmpty)
                '🛍️ ${waitingTakeaway.length} Emporter',
            ];
            final bannerText = parts.isNotEmpty
                ? '${parts.join(' · ')} en cours'
                : '⏳ ${waitingAll.length} commande(s) en attente';
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: InkWell(
                key: const Key('waiting_delivery_banner_btn'),
                borderRadius: BorderRadius.circular(11),
                onTap: _openWaitingOrdersDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.warning.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: p.warning, width: 1.3),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          bannerText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: p.warning,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'Encaisser →',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (store.serviceMode == ServiceMode.delivery) ...[
            const SizedBox(height: 8),
            Container(
              key: const Key('cart_delivery_card'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: p.primary.withValues(alpha: 0.55),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!store.deliveryFeeEnabled)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.delivery_dining_rounded,
                              size: 16, color: p.textMuted),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Frais livraison désactivés (0 MRU · réglés au livreur)',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (store.deliveryZones.isNotEmpty)
                    Row(
                      children: [
                        Icon(Icons.delivery_dining_rounded,
                            size: 18, color: p.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              key: const Key('delivery_zone_dropdown'),
                              isDense: true,
                              isExpanded: true,
                              value: store.deliveryZones.any((z) =>
                                      z.id ==
                                      (order?.deliveryZone ??
                                              store.selectedDeliveryZone ??
                                              store.deliveryZones.first)
                                          .id)
                                  ? (order?.deliveryZone ??
                                          store.selectedDeliveryZone ??
                                          store.deliveryZones.first)
                                      .id
                                  : store.deliveryZones.first.id,
                              items: store.deliveryZones.map((z) {
                                return DropdownMenuItem(
                                  value: z.id,
                                  child: Text(
                                    '${z.label(store.lang)} (+${z.feeMru.toStringAsFixed(0)} MRU)',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                );
                              }).toList(),
                              onChanged: (id) {
                                if (id == null) return;
                                final z = store.deliveryZones
                                    .firstWhere((e) => e.id == id);
                                store.setDeliveryZone(z);
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          key: const Key('manage_delivery_zones_btn'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: _openManageDeliveryZonesDialog,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.tune_rounded,
                                    size: 14, color: p.primary),
                                const SizedBox(width: 3),
                                Text(
                                  'Tarifs',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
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
                        child: InkWell(
                          key: const Key('delivery_client_btn'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: _openDeliveryClientDriverDialog,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 7),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: ((order?.customerName ?? '')
                                            .trim()
                                            .isNotEmpty ||
                                        (order?.customerPhone ?? '')
                                            .replaceAll('+222', '')
                                            .trim()
                                            .isNotEmpty)
                                    ? p.success
                                    : p.warning,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.person_pin_circle_rounded,
                                  size: 16,
                                  color: ((order?.customerName ?? '')
                                              .trim()
                                              .isNotEmpty ||
                                          (order?.customerPhone ?? '')
                                              .replaceAll('+222', '')
                                              .trim()
                                              .isNotEmpty)
                                      ? p.success
                                      : p.warning,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    (order?.customerName ?? '')
                                            .trim()
                                            .isNotEmpty
                                        ? '${order!.customerName!.trim()}${(order.customerPhone ?? '').trim().isNotEmpty ? ' · ${order.customerPhone!.trim()}' : ''}'
                                        : 'Client & Tél',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: InkWell(
                          key: const Key('delivery_driver_btn'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: _openDeliveryClientDriverDialog,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 7),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.two_wheeler_rounded,
                                    size: 16, color: p.accent),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    (order?.deliveryDriverName ?? '')
                                            .trim()
                                            .isNotEmpty
                                        ? '${order!.deliveryDriverName!.trim()}${(order.deliveryDriverPhone ?? '').trim().isNotEmpty ? ' · ${order.deliveryDriverPhone!.trim()}' : ''}'
                                        : 'Livreur & Tél',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          key: const Key('cart_delivery_open_gps_btn'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: () {
                            if (order != null &&
                                (order.gpsMapsUrl != null ||
                                    order.cleanDeliveryAddress.isNotEmpty ||
                                    order.deliveryZone != null)) {
                              openExternalUrl(order.googleMapsSearchUrl);
                            } else {
                              _openDeliveryClientDriverDialog();
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 6),
                            decoration: BoxDecoration(
                              color: order?.gpsMapsUrl != null
                                  ? p.success.withValues(alpha: 0.16)
                                  : p.surface,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: order?.gpsMapsUrl != null
                                    ? p.success
                                    : p.border,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.location_on_rounded,
                                  size: 14,
                                  color: order?.gpsMapsUrl != null
                                      ? p.success
                                      : p.primary,
                                ),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    order?.gpsMapsUrl != null
                                        ? 'GPS Client ↗'
                                        : 'Carte GPS',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: order?.gpsMapsUrl != null
                                          ? p.success
                                          : p.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: InkWell(
                          key: const Key('cart_delivery_share_driver_btn'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: () async {
                            if (order == null) return;
                            await Clipboard.setData(
                              ClipboardData(text: order.googleMapsSearchUrl),
                            );
                            final opened =
                                openExternalUrl(order.whatsappDriverShareUrl);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(opened
                                      ? '📲 Fiche livraison + Position GPS prête à envoyer au livreur sur WhatsApp !'
                                      : '📍 Lien GPS copié dans le presse-papiers : ${order.googleMapsSearchUrl}'),
                                ),
                              );
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 6),
                            decoration: BoxDecoration(
                              color: p.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                  color: p.primary.withValues(alpha: 0.5)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.share_location_rounded,
                                    size: 14, color: p.primary),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    'GPS → Livreur',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: p.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: InkWell(
                          key: const Key(
                              'cart_delivery_notify_client_driver_btn'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: () async {
                            if (order == null) return;
                            if ((order.deliveryDriverName ?? '')
                                    .trim()
                                    .isEmpty &&
                                (order.deliveryDriverPhone ?? '')
                                    .trim()
                                    .isEmpty) {
                              final ok =
                                  await _openDeliveryClientDriverDialog();
                              if (!ok || !mounted) return;
                            }
                            openExternalUrl(
                              order.whatsappCustomerDriverNotifyUrl(
                                  store.tenantName),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 6),
                            decoration: BoxDecoration(
                              color: p.success.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                  color: p.success.withValues(alpha: 0.6)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.send_to_mobile_rounded,
                                    size: 14, color: p.success),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    'Livreur → Client',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      color: p.success,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (order != null && order.status != 'ready') ...[
                        const SizedBox(width: 5),
                        InkWell(
                          key: const Key('cart_delivery_mark_ready_btn'),
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => _handleMarkOrderReady(order),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: p.success,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle_rounded,
                                    size: 14, color: Colors.white),
                                SizedBox(width: 3),
                                Text(
                                  '✓ Prête',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (store.pendingCashierOrders.isNotEmpty &&
              store.currentStaff?.role != PosRole.waiter) ...[
            const SizedBox(height: 6),
            InkWell(
              key: const Key('pending_cashier_orders_banner'),
              borderRadius: BorderRadius.circular(11),
              onTap: _openPendingCashierOrdersDialog,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: p.danger.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: p.danger, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(Icons.notifications_active_rounded,
                        size: 18, color: p.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🛡️ ${store.pendingCashierOrders.length} commande(s) serveur à valider avant Cuisine',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: p.danger,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.danger,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Valider →',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (order != null && store.paymentProofForOrder(order) != null) ...[
            const SizedBox(height: 6),
            Builder(builder: (_) {
              final proof = store.paymentProofForOrder(order)!;
              final paidOnline =
                  proof.paidMru > 0 ? proof.paidMru : order.netTotal;
              final supplement = (order.netTotal - paidOnline) > 0.01
                  ? (order.netTotal - paidOnline)
                  : 0.0;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: proof.unlocked
                      ? p.warning.withValues(alpha: 0.14)
                      : p.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: proof.unlocked ? p.warning : p.success),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          proof.unlocked
                              ? Icons.lock_open_rounded
                              : Icons.lock_rounded,
                          size: 15,
                          color: proof.unlocked ? p.warning : p.success,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: InkWell(
                            key: const Key('cart_online_receipt_btn'),
                            onTap: () {
                              Uint8List? bytes;
                              if (proof.receiptDataUrl
                                      .startsWith('data:image/') &&
                                  proof.receiptDataUrl.contains(',')) {
                                try {
                                  bytes = base64Decode(
                                      proof.receiptDataUrl.split(',').last);
                                } catch (_) {}
                              }
                              showDialog<void>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: p.surface,
                                  title: Text(
                                      '🧾 Reçu Paiement En Ligne · ${order.ticketNumber}'),
                                  content: SizedBox(
                                    width: 400,
                                    child: SingleChildScrollView(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Text(
                                            'Mode : ${proof.method} · Payé : ${paidOnline.toStringAsFixed(0)} MRU',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                color: p.success),
                                          ),
                                          if (proof.ref.isNotEmpty)
                                            Text('Réf : ${proof.ref}',
                                                style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    color: p.textPrimary)),
                                          const SizedBox(height: 10),
                                          if (bytes != null)
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              child: Image.memory(bytes,
                                                  fit: BoxFit.contain),
                                            )
                                          else
                                            Text('Aucune image jointe.',
                                                style: TextStyle(
                                                    color: p.textMuted)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  actions: [
                                    if (bytes != null)
                                      OutlinedButton.icon(
                                        onPressed: () {
                                          final isPng = proof.receiptDataUrl
                                              .split(',')
                                              .first
                                              .toLowerCase()
                                              .contains('png');
                                          final safe = order.ticketNumber
                                              .replaceAll(
                                                  RegExp(r'[^A-Za-z0-9_-]'),
                                                  '_');
                                          downloadBinaryFile(
                                            'Recu_$safe.${isPng ? 'png' : 'jpg'}',
                                            bytes!,
                                            mimeType: isPng
                                                ? 'image/png'
                                                : 'image/jpeg',
                                          );
                                        },
                                        icon: const Icon(Icons.download_rounded,
                                            size: 16),
                                        label: const Text('Télécharger'),
                                      ),
                                    TextButton(
                                      onPressed: () {
                                        Navigator.of(ctx).pop();
                                        _openAttachOnlineReceiptDialog(order);
                                      },
                                      child: const Text('Modifier / Remplacer'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.of(ctx).pop(),
                                      child: const Text('Fermer'),
                                    ),
                                  ],
                                ),
                              );
                            },
                            child: Text(
                              '💳 ${proof.method} (${paidOnline.toStringAsFixed(0)} MRU)${proof.ref.isNotEmpty ? ' · ${proof.ref}' : ''} · Voir ↗',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: p.success,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (!proof.unlocked)
                          InkWell(
                            key: const Key('unlock_online_paid_order_btn'),
                            borderRadius: BorderRadius.circular(7),
                            onTap: () => store.unlockOnlinePaidOrder(order),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: p.warning,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: const Text(
                                '🔓 Déverrouiller (Ajout)',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (proof.unlocked && supplement > 0) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '💰 Supplément reste à encaisser : +${supplement.toStringAsFixed(0)} MRU',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: p.warning,
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              final rawPhone = (order.customerPhone ?? '')
                                  .replaceAll(RegExp(r'[^0-9]'), '');
                              final cleanPhone = rawPhone.length == 8
                                  ? '222$rawPhone'
                                  : rawPhone;
                              final msg =
                                  '🧾 *${store.tenantName} — Modification Commande ${order.ticketNumber}*\n'
                                  '• Déjà réglé (${proof.method}) : *${paidOnline.toStringAsFixed(0)} MRU*\n'
                                  '• Nouveau total : *${order.netTotal.toStringAsFixed(0)} MRU*\n'
                                  '👉 *Supplément à régler : +${supplement.toStringAsFixed(0)} MRU*';
                              final url = cleanPhone.isNotEmpty
                                  ? 'https://wa.me/$cleanPhone?text=${Uri.encodeComponent(msg)}'
                                  : 'https://wa.me/?text=${Uri.encodeComponent(msg)}';
                              openExternalUrl(url);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: p.success,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: const Text(
                                '📲 WhatsApp Supplément',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }),
          ] else if (order != null &&
              items.isNotEmpty &&
              (store.serviceMode == ServiceMode.delivery ||
                  store.serviceMode == ServiceMode.takeaway)) ...[
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                key: const Key('attach_online_receipt_btn'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openAttachOnlineReceiptDialog(order),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_photo_alternate_outlined,
                          size: 14, color: p.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Archiver Capture / Réf. Règlement',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: p.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Divider(height: 1, color: p.border),

          // Cart Lines with square qty badge
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      i18n.t('cart_empty'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textMuted, fontSize: 13),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: items.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: p.border),
                    itemBuilder: (context, idx) {
                      final line = items[idx];
                      final isSelected = _selectedLineId == line.lineId;
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () =>
                            setState(() => _selectedLineId = line.lineId),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              vertical: 8, horizontal: 4),
                          decoration: isSelected
                              ? BoxDecoration(
                                  color: p.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                )
                              : null,
                          child: Row(
                            children: [
                              Tooltip(
                                message: 'Toucher pour saisir la quantité',
                                child: InkWell(
                                  key: Key('line_qty_btn_${line.lineId}'),
                                  borderRadius: BorderRadius.circular(9),
                                  onTap: () {
                                    setState(
                                        () => _selectedLineId = line.lineId);
                                    _openQuantityDialog(line);
                                  },
                                  child: Container(
                                    constraints: const BoxConstraints(
                                        minWidth: 34, minHeight: 32),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6),
                                    alignment: Alignment.center,
                                    margin: const EdgeInsets.only(right: 10),
                                    decoration: BoxDecoration(
                                      color: p.primary.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(
                                          color:
                                              p.primary.withValues(alpha: 0.5)),
                                    ),
                                    child: Text(
                                      '${line.quantity}',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w900,
                                        color: p.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    line.item.label(store.lang),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: p.textPrimary,
                                      decoration: line.isComp
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  for (final m in line.selectedModifiers)
                                    Text('+ ${m.label(store.lang)}',
                                        style: TextStyle(
                                            fontSize: 11, color: p.accent)),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        line.isComp
                                            ? 'OFFERT'
                                            : '${line.lineTotal.toStringAsFixed(0)} ${i18n.t('mru')}',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: line.isComp
                                              ? p.success
                                              : p.primary,
                                        ),
                                      ),
                                      if (line.lineDiscountMru > 0)
                                        InkWell(
                                          onTap: () =>
                                              _openDiscountAndPrivilegeDialog(
                                                  initialLine: line),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: p.success
                                                  .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(7),
                                              border:
                                                  Border.all(color: p.success),
                                            ),
                                            child: Text(
                                              '🏷️ -${line.lineDiscountMru.toStringAsFixed(0)} MRU',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w900,
                                                color: p.success,
                                              ),
                                            ),
                                          ),
                                        ),
                                      InkWell(
                                        key: Key('line_mode_${line.lineId}'),
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () => store
                                            .toggleLineTakeaway(line.lineId),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 9, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: line.isTakeaway
                                                ? p.warning
                                                    .withValues(alpha: 0.16)
                                                : p.primary
                                                    .withValues(alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: line.isTakeaway
                                                  ? p.warning
                                                      .withValues(alpha: 0.4)
                                                  : p.primary
                                                      .withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: Text(
                                            line.isTakeaway
                                                ? (store.lang == 'ar'
                                                    ? '🥡 سفري'
                                                    : '🥡 Emporter')
                                                : (store.lang == 'ar'
                                                    ? '🍽 في الصالة'
                                                    : '🍽 Sur place'),
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: line.isTakeaway
                                                  ? p.warning
                                                  : p.primary,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (line.sentToKitchen)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: p.danger
                                                .withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: p.danger
                                                  .withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: Text(
                                            '🔒 En cuisine',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: p.danger,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (line.kitchenNote != null &&
                                      line.kitchenNote!.isNotEmpty)
                                    Text(
                                      '📝 ${line.kitchenNote}',
                                      style: TextStyle(
                                          fontSize: 11.5, color: p.warning),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: i18n.t('add_note'),
                              onPressed: () => _editNote(line),
                              icon: Icon(Icons.edit_note_rounded,
                                  size: 20, color: p.textMuted),
                            ),
                            IconButton(
                              tooltip: line.sentToKitchen
                                  ? 'Annuler 1 unité (code gérant + motif)'
                                  : 'Diminuer quantité',
                              onPressed: () {
                                if (line.sentToKitchen) {
                                  _openCancelSentLineDialog(line, cancelQty: 1);
                                } else {
                                  store.updateLineQuantity(line.lineId, -1);
                                }
                              },
                              icon: Icon(
                                line.sentToKitchen
                                    ? Icons.lock_outline_rounded
                                    : Icons.remove_circle_outline,
                                size: 22,
                                color: line.sentToKitchen ? p.warning : null,
                              ),
                            ),
                            IconButton(
                              onPressed: () =>
                                  store.updateLineQuantity(line.lineId, 1),
                              icon: const Icon(Icons.add_circle_outline,
                                  size: 22),
                            ),
                            IconButton(
                              tooltip: line.sentToKitchen
                                  ? 'Annuler après cuisine (code gérant + motif)'
                                  : 'Supprimer la ligne',
                              onPressed: () {
                                if (line.sentToKitchen) {
                                  _openCancelSentLineDialog(line);
                                } else {
                                  store.removeLineFromActiveOrder(line.lineId);
                                }
                              },
                              icon: Icon(
                                line.sentToKitchen
                                    ? Icons.cancel_outlined
                                    : Icons.delete_outline_rounded,
                                size: 21,
                                color: p.danger,
                              ),
                            ),
                          ],
                        ),
                        ),
                      );
                    },
                  ),
          ),

          if (items.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      key: const Key('order_comment_btn'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: _openOrderCommentDialog,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: (order?.orderComment ?? '').trim().isNotEmpty
                              ? p.warning.withValues(alpha: 0.14)
                              : p.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                (order?.orderComment ?? '').trim().isNotEmpty
                                    ? p.warning
                                    : p.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 16,
                              color:
                                  (order?.orderComment ?? '').trim().isNotEmpty
                                      ? p.warning
                                      : p.textMuted,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                (order?.orderComment ?? '').trim().isNotEmpty
                                    ? '💬 ${order!.orderComment!.trim()}'
                                    : (store.lang == 'ar'
                                        ? 'ملاحظة للمطبخ...'
                                        : (isCompact
                                            ? 'Note cuisine...'
                                            : 'Commentaire cuisine...')),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: isCompact ? 11 : 12,
                                  fontWeight: (order?.orderComment ?? '')
                                          .trim()
                                          .isNotEmpty
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: (order?.orderComment ?? '')
                                          .trim()
                                          .isNotEmpty
                                      ? p.warning
                                      : p.textMuted,
                                ),
                              ),
                            ),
                            if (!isCompact)
                              Icon(Icons.edit_rounded,
                                  size: 14, color: p.textMuted),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Totals + Dont TVA 16 % + Delivery Fee + Discounts
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(p.radius),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                _totalRow(i18n.t('subtotal'),
                    '${(order?.subtotal ?? 0).toStringAsFixed(0)} ${i18n.t('mru')}', p),
                if ((order?.lineDiscountsTotalMru ?? 0) > 0)
                  _totalRow(
                    store.lang == 'ar'
                        ? 'تخفيضات المواد'
                        : 'Remises articles',
                    '-${order!.lineDiscountsTotalMru.toStringAsFixed(0)} ${i18n.t('mru')}',
                    p,
                    color: p.success,
                  ),
                if ((order?.discountAmount ?? 0) > 0)
                  _totalRow(
                    (order?.privilegeCardCode ?? '').trim().isNotEmpty
                        ? (store.lang == 'ar'
                            ? '💳 بطاقة امتياز (${order!.privilegeCardCode} · -${order.discountPercent.toStringAsFixed(0)}%)'
                            : '💳 Carte Privilège (${order!.privilegeCardCode} · -${order.discountPercent.toStringAsFixed(0)}%)')
                        : (order!.discountAmountFixedMru > 0
                            ? (store.lang == 'ar'
                                ? 'تخفيض إجمالي'
                                : 'Remise globale (MRU)')
                            : (store.lang == 'ar'
                                ? 'تخفيض إجمالي (-${order.discountPercent.toStringAsFixed(0)}%)'
                                : 'Remise globale (-${order.discountPercent.toStringAsFixed(0)}%)')),
                    '-${order.discountAmount.toStringAsFixed(0)} ${i18n.t('mru')}',
                    p,
                    color: p.vipGold,
                  ),
                if ((order?.deliveryFeeMru ?? 0) > 0)
                  _totalRow(
                    i18n.t('delivery_fee'),
                    '+${order!.deliveryFeeMru.toStringAsFixed(0)} ${i18n.t('mru')}',
                    p,
                    color: p.accent,
                  ),
                if ((order?.arbounDepositMru ?? 0) > 0)
                  _totalRow(
                    i18n.t('arboun_deducted'),
                    '-${order!.arbounDepositMru.toStringAsFixed(0)} MRU',
                    p,
                    color: p.vipGold,
                  ),
                if (store.tvaEnabled && store.tvaRatePercent > 0)
                  _totalRow(
                    'Dont TVA ${store.tvaRatePercent.toStringAsFixed(0)} %',
                    '${((order?.grossTotal ?? 0) <= 0 ? 0 : ((order!.grossTotal * store.tvaRatePercent) / (100.0 + store.tvaRatePercent)).round())} MRU',
                    p,
                    key: const Key('cart_tva_16_text'),
                  ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      i18n.t('total_to_pay'),
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          color: p.textPrimary),
                    ),
                    Text(
                      '${(order?.netTotal ?? 0).toStringAsFixed(0)} ${i18n.t('mru')}',
                      key: const Key('cart_net_total'),
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: p.primary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Uniform 3x3 POS Action & Payment Grid — all 9 buttons share the exact same size
          // with distinct colors, icons & Mauritanian wallet badges.
          Column(
            children: [
              // Row 1: Envoyer Cuisine [F3] | Note [F5] | Plus [F9]
              Row(
                children: [
                  _quickPayChip(
                    key: const Key('send_kitchen_btn'),
                    label: store.lang == 'ar' ? 'المطبخ' : 'Cuisine',
                    sublabel: '[F3]',
                    color: const Color(0xFFEA580C),
                    icon: Icons.soup_kitchen_rounded,
                    onTap: hasUnsent ? _sendToKitchen : null,
                  ),
                  const SizedBox(width: 6),
                  _quickPayChip(
                    key: const Key('print_addition_btn'),
                    label: store.lang == 'ar' ? 'فاتورة' : 'Note',
                    sublabel: '[F5]',
                    color: const Color(0xFF0284C7),
                    icon: Icons.receipt_long_rounded,
                    onTap: items.isNotEmpty ? _printAddition : null,
                  ),
                  const SizedBox(width: 6),
                  _quickPayChip(
                    key: const Key('pos_quick_functions_btn'),
                    label: store.lang == 'ar' ? 'المزيد' : 'Plus',
                    sublabel: '[F9]',
                    color: const Color(0xFF6D28D9),
                    icon: Icons.apps_rounded,
                    onTap: _openPosQuickFunctionsSheet,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Row 2: Cash | Bankily | Sedad
              Row(
                children: [
                  _quickPayChip(
                    key: const Key('quick_pay_cash_btn'),
                    label: store.lang == 'ar' ? 'نقداً' : 'Cash',
                    sublabel: '[F4]',
                    color: const Color(0xFF059669),
                    icon: Icons.payments_rounded,
                    onTap: canPay
                        ? () => _quickPaySingle(PaymentMethod.cash)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  _quickPayChip(
                    key: const Key('quick_pay_bankily_btn'),
                    label: 'Bankily',
                    color: const Color(0xFFD97706),
                    badgeCode: 'B',
                    badgeAccent: const Color(0xFFB45309),
                    onTap: canPay
                        ? () => _quickPaySingle(PaymentMethod.bankily)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  _quickPayChip(
                    key: const Key('quick_pay_sedad_btn'),
                    label: 'Sedad',
                    color: const Color(0xFF0891B2),
                    badgeCode: 'S',
                    badgeAccent: const Color(0xFF0E7490),
                    onTap: canPay
                        ? () => _quickPaySingle(PaymentMethod.sedad)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Row 3: Masrivi | Bimbank | Encaisser [F2] (or Clôturer Offert)
              Row(
                children: [
                  _quickPayChip(
                    key: const Key('quick_pay_masrivi_btn'),
                    label: 'Masrivi',
                    color: const Color(0xFF1D4ED8),
                    badgeCode: 'M',
                    badgeAccent: const Color(0xFF1E3A8A),
                    onTap: canPay
                        ? () => _quickPaySingle(PaymentMethod.masrivi)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  _quickPayChip(
                    key: const Key('quick_pay_bimbank_btn'),
                    label: 'Bimbank',
                    color: const Color(0xFFB91C1C),
                    badgeCode: 'BB',
                    badgeAccent: const Color(0xFF991B1B),
                    onTap: canPay
                        ? () => _quickPaySingle(PaymentMethod.bimbank)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  if (items.isNotEmpty && (order?.netTotal ?? 0) <= 0.01)
                    _quickPayChip(
                      key: const Key('close_comp_ticket_btn'),
                      label: store.lang == 'ar' ? 'ضيافة' : 'Offert',
                      sublabel: '0 MRU',
                      color: const Color(0xFF16A34A),
                      icon: Icons.card_giftcard_rounded,
                      onTap: store.canCurrent(PosPermission.checkout)
                          ? () {
                              final closed = store.completeCheckout(const []);
                              if (closed != null && mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      store.lang == 'ar'
                                          ? '🎁 تم إغلاق التذكرة ${closed.ticketNumber} (ضيافة · 0 أوقية)'
                                          : '🎁 Ticket ${closed.ticketNumber} clôturé (OFFERT · 0 MRU)',
                                    ),
                                  ),
                                );
                              }
                            }
                          : null,
                    )
                  else
                    _quickPayChip(
                      key: const Key('open_checkout_btn'),
                      label: store.lang == 'ar' ? 'تحصيل [F2]' : 'Encaisser [F2]',
                      sublabel:
                          '${(order?.netTotal ?? 0).toStringAsFixed(0)} ${i18n.t('mru')}',
                      color: const Color(0xFF0F172A),
                      icon: Icons.point_of_sale_rounded,
                      onTap: canPay ? _openCheckout : null,
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
      },
    );
  }

  Future<void> _reprintLastCustomerTicket() async {
    final store = widget.store;
    if (store.completedOrders.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aucun ticket encaissé pour le moment.')),
      );
      return;
    }
    final last = store.completedOrders.first;
    final txt =
        '*** DUPLICATA ***\n${buildReceiptForClosedOrder(last, store: store)}';
    final caisseCfg = store.stationPrinters['CAISSE'];
    final canDirect = store.silentDirectPrintEnabled &&
        caisseCfg != null &&
        caisseCfg['enabled'] == true &&
        '${caisseCfg['target'] ?? ''}'.trim().isNotEmpty;
    if (canDirect) {
      final err = await store.sendDirectPrintJob(
        stationKey: 'CAISSE',
        text: txt,
        openDrawerOverride: false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: err != null ? Colors.red.shade700 : null,
          content: Text(err != null
              ? '⚠️ Imprimante Caisse : $err'
              : '🖨️ Dernier ticket (#${last.ticketNumber}) réimprimé !'),
        ),
      );
      return;
    }
    if (!mounted) return;
    showReceiptPreviewDialog(
      context,
      title: 'Dernier ticket · #${last.ticketNumber}',
      receiptText: txt,
      logoDataUrl: store.receiptLogoDataUrl,
      logoPosition: store.receiptLogoPosition,
    );
  }

  Future<void> _openPosQuickFunctionsSheet() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    final lastTicketNum = store.completedOrders.isNotEmpty
        ? '#${store.completedOrders.first.ticketNumber}'
        : null;

    final isAr = store.lang == 'ar';
    final order = store.activeOrder;
    final items = order?.items ?? const [];
    final canPay = items.isNotEmpty && store.canCurrent(PosPermission.checkout);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.apps_rounded, size: 22),
            const SizedBox(width: 8),
            Text(isAr ? 'الوظائف السريعة للصندوق (المزيد)' : 'Fonctions Caisse (Plus [F9])'),
          ],
        ),
        content: SizedBox(
          width: 675,
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _quickFuncTile(
                  key: const Key('cart_qty_btn'),
                  icon: Icons.dialpad_rounded,
                  label: isAr ? 'تعديل الكمية\n(Qté)' : 'Modifier Quantité\n(Qté article)',
                  color: p.primary,
                  onTap: items.isNotEmpty
                      ? () {
                          Navigator.of(ctx).pop();
                          final target = items.firstWhere(
                            (l) => l.lineId == _selectedLineId,
                            orElse: () => items.last,
                          );
                          _openQuantityDialog(target);
                        }
                      : null,
                ),
                _quickFuncTile(
                  key: const Key('cart_discount_vip_btn'),
                  icon: Icons.local_offer_rounded,
                  label: isAr ? 'تخفيض / بطاقة VIP\n(Remise)' : 'Remise / Carte VIP\n(Article ou Global)',
                  color: p.vipGold,
                  onTap: items.isNotEmpty
                      ? () {
                          Navigator.of(ctx).pop();
                          _openDiscountAndPrivilegeDialog();
                        }
                      : null,
                ),
                _quickFuncTile(
                  key: const Key('split_bill_btn'),
                  icon: Icons.call_split_rounded,
                  label: isAr ? 'تقسيم الفاتورة\n(Diviser Note)' : 'Diviser Note\n(Séparer articles)',
                  color: const Color(0xFF7C3AED),
                  onTap: items.length >= 2
                      ? () {
                          Navigator.of(ctx).pop();
                          showDialog<void>(
                            context: context,
                            builder: (_) => SplitBillDialog(store: store),
                          );
                        }
                      : null,
                ),
                _quickFuncTile(
                  key: const Key('remake_comp_btn'),
                  icon: Icons.card_giftcard_rounded,
                  label: isAr ? 'إرجاع / ضيافة\n(Retour / Offert)' : 'Retour / Offert\n(Annulation · Comp)',
                  color: const Color(0xFFE11D48),
                  onTap: items.isNotEmpty
                      ? () {
                          Navigator.of(ctx).pop();
                          showDialog<void>(
                            context: context,
                            builder: (_) => RemakeCompDialog(store: store),
                          );
                        }
                      : null,
                ),
                _quickFuncTile(
                  key: const Key('quick_pay_mixte_btn'),
                  icon: Icons.account_balance_wallet_rounded,
                  label: isAr ? 'دفع مختلط\n(Mixte / متعدد)' : 'Paiement Mixte\n(Multi-modes)',
                  color: const Color(0xFF6366F1),
                  onTap: canPay
                      ? () {
                          Navigator.of(ctx).pop();
                          _openCheckout();
                        }
                      : null,
                ),
                _quickFuncTile(
                  key: const Key('quick_pay_customer_transfer_btn'),
                  icon: Icons.person_outline_rounded,
                  label: isAr ? 'حساب الزبون / كرني\n(Compte Client)' : 'Compte Client\n(Karni / Crédit 411)',
                  color: const Color(0xFF0EA5E9),
                  onTap: canPay
                      ? () {
                          Navigator.of(ctx).pop();
                          _openCustomerAccountTransferDialog();
                        }
                      : null,
                ),
              _quickFuncTile(
                key: const Key('reprint_last_ticket_btn'),
                icon: Icons.print_rounded,
                label: lastTicketNum != null
                    ? (isAr
                        ? 'طباعة آخر تذكرة\n($lastTicketNum)'
                        : 'Imprimer dernier ticket\n($lastTicketNum)')
                    : (isAr ? 'طباعة آخر تذكرة' : 'Imprimer dernier ticket'),
                color: p.primary,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _reprintLastCustomerTicket();
                },
              ),
              _quickFuncTile(
                key: const Key('quick_open_drawer_btn'),
                icon: Icons.point_of_sale_outlined,
                label: isAr
                    ? 'فتح درج النقد\n(بدون بيع)'
                    : 'Ouvrir tiroir-caisse\n(Sans vente)',
                color: p.accent,
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final err = await store.openCashDrawerNow();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: err != null ? Colors.red.shade700 : null,
                      content: Text(err ??
                          (isAr
                              ? '💵 تم إرسال أمر فتح درج النقد!'
                              : '💵 Impulsion envoyée au tiroir-caisse !')),
                    ),
                  );
                },
              ),
              _quickFuncTile(
                key: const Key('quick_report_x_btn'),
                icon: Icons.receipt_long_rounded,
                label: isAr
                    ? 'تقرير X سريع\n(بدون إغلاق)'
                    : 'Rapport X Rapide\n(Sans clôture)',
                color: const Color(0xFF0EA5E9),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showReportXDialog(context, store);
                },
              ),
              _quickFuncTile(
                key: const Key('quick_order_comment_btn'),
                icon: Icons.comment_outlined,
                label: isAr
                    ? 'ملاحظة\nلطلب المطبخ'
                    : 'Commentaire\ncommande cuisine',
                color: const Color(0xFFF59E0B),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openOrderCommentDialog();
                },
              ),
              _quickFuncTile(
                key: const Key('quick_thirdparty_settlements_btn'),
                icon: Icons.payments_rounded,
                label: isAr
                    ? 'تسويات الحسابات\n(زبون 411 / مورد 401)'
                    : 'Règlements Tiers\n(411 Client / 401 Fourn.)',
                color: const Color(0xFF10B981),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _openThirdPartySettlementDialog();
                },
              ),
              _quickFuncTile(
                key: const Key('quick_customer_display_btn'),
                icon: Icons.desktop_windows_rounded,
                label: isAr
                    ? 'شاشة الزبون\n(الشاشة الثانية QR)'
                    : 'Écran Client\n(2e Écran QR)',
                color: const Color(0xFF06B6D4),
                onTap: () {
                  Navigator.of(ctx).pop();
                  store.openCustomerDisplay();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(isAr
                          ? '🖥️ تم فتح شاشة الزبون! اسحب النافذة إلى الشاشة الثانية ثم اضغط ملء الشاشة.'
                          : '🖥️ Écran Client ouvert ! Glissez la fenêtre sur votre 2e écran puis cliquez sur Plein Écran.'),
                    ),
                  );
                },
              ),
              _quickFuncTile(
                key: const Key('quick_parking_kids_btn'),
                icon: Icons.local_parking_rounded,
                label: isAr
                    ? 'موقف السيارات والألعاب\n(Parking & Attractions)'
                    : 'Parking & Parc\nAttractions Enfants',
                color: const Color(0xFF8B5CF6),
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (routeCtx) => Scaffold(
                        appBar: AppBar(
                          title: Text(isAr
                              ? '🅿️ موقف السيارات والألعاب'
                              : '🅿️ Parking & Parc d’Attractions'),
                        ),
                        body: ParkingKidsView(store: store),
                      ),
                    ),
                  );
                },
              ),
              _quickFuncTile(
                key: const Key('quick_ticket_off_btn'),
                icon: store.receiptTicketOff
                    ? Icons.print_disabled_rounded
                    : Icons.receipt_rounded,
                label: store.receiptTicketOff
                    ? (isAr
                        ? 'تذكرة الصندوق : معطّلة\n(توفير الورق · المدير)'
                        : 'Ticket Caisse : OFF\n(Éco-papier · Admin)')
                    : (isAr
                        ? 'تذكرة الصندوق : مفعّلة\n(تعطيل · المدير)'
                        : 'Ticket Caisse : ON\n(Désactiver · Admin)'),
                color: store.receiptTicketOff
                    ? Colors.redAccent
                    : (store.canToggleReceiptTicketOff
                        ? p.success
                        : p.textMuted),
                onTap: () {
                  Navigator.of(ctx).pop();
                  final next = !store.receiptTicketOff;
                  final err = store.setReceiptTicketOff(next);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: err != null
                          ? Colors.red.shade700
                          : (next ? Colors.orange.shade800 : Colors.green.shade700),
                      content: Text(
                        err ??
                            (next
                                ? (isAr
                                    ? '🚫 تذكرة الصندوق معطّلة (توفير الورق) — تذاكر المطبخ تبقى مفعّلة.'
                                    : '🚫 Ticket Caisse OFF (Éco-papier) — aucun reçu envoyé à l’imprimante. Bons Cuisine actifs.')
                                : (isAr
                                    ? '✅ تذكرة الصندوق مفعّلة — تم استئناف طباعة تذاكر الزبون.'
                                    : '✅ Ticket Caisse ON — impression des reçus clients réactivée.')),
                      ),
                    ),
                  );
                },
              ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isAr ? 'إغلاق' : 'Fermer'),
          ),
        ],
      ),
    );
  }

  /// 💸 Règlements Tiers depuis la Caisse :
  /// - Onglet 1 : Encaisser un Client (411 / كَرْنَ / Recharge Carte Prépayée) → Reçu 80mm + ligne dédiée X/Z
  /// - Onglet 2 : Payer un Fournisseur (401 · Sortie Caisse Livreur + PIN Gérant) → Bon de Sortie 80mm signé + ligne X/Z
  Future<void> _openThirdPartySettlementDialog() async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    int tab = 0; // 0 = Client 411, 1 = Fournisseur 401, 2 = Employé 421

    String? selectedClientId =
        store.karniCustomers.isNotEmpty ? store.karniCustomers.first.id : null;
    final clientAmtCtrl = TextEditingController();
    final clientNoteCtrl = TextEditingController();
    String clientMethod = 'Espèces';

    final supNameCtrl = TextEditingController();
    final supRefCtrl = TextEditingController(
      text:
          '401${(store.thirdPartySettlements.where((s) => s.tierType == 'SUPPLIER_401').length + 1).toString().padLeft(3, '0')}',
    );
    int? selectedSupplierId;
    if (store.restoSuppliers.isNotEmpty) {
      final firstSup = store.restoSuppliers.first;
      selectedSupplierId = firstSup.id;
      supNameCtrl.text = firstSup.name;
      supRefCtrl.text = store.supplierAccountRef(firstSup);
    }
    bool fetchedSuppliers = false;
    final supAmtCtrl = TextEditingController();
    final supNoteCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    String supMethod = 'Espèces';

    String? selectedEmployeeId = store.payrollEmployees.isNotEmpty
        ? store.payrollEmployees.first.id
        : null;
    final empAmtCtrl = TextEditingController();
    final empNoteCtrl = TextEditingController();
    String empMethod = 'Cash (Tiroir POS)';

    String? err;

    final isManager = store.currentStaff?.role == PosRole.owner ||
        store.currentStaff?.role == PosRole.adminSite ||
        store.currentStaff?.role == PosRole.manager;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          if (!fetchedSuppliers && store.restoSuppliers.isEmpty) {
            fetchedSuppliers = true;
            store.fetchBackOfficeData().then((_) {
              if (!ctx.mounted) return;
              if (store.restoSuppliers.isNotEmpty &&
                  selectedSupplierId == null &&
                  supNameCtrl.text.trim().isEmpty) {
                final firstSup = store.restoSuppliers.first;
                setD(() {
                  selectedSupplierId = firstSup.id;
                  supNameCtrl.text = firstSup.name;
                  supRefCtrl.text = store.supplierAccountRef(firstSup);
                });
              } else {
                setD(() {});
              }
            });
          }
          final selClient = store.karniCustomers
              .cast<KarniCustomer?>()
              .firstWhere((c) => c?.id == selectedClientId, orElse: () => null);
          final selSupplier = selectedSupplierId == null
              ? null
              : store.restoSuppliers
                  .cast<RestoSupplier?>()
                  .firstWhere((s) => s?.id == selectedSupplierId,
                      orElse: () => null);
          final selSupDue = selSupplier != null
              ? store.effectiveSupplierBalanceDueMru(selSupplier)
              : 0.0;
          final selEmployee = selectedEmployeeId == null
              ? null
              : store.payrollEmployees
                  .cast<PayrollEmployee?>()
                  .firstWhere((e) => e?.id == selectedEmployeeId,
                      orElse: () => null);
          return AlertDialog(
            backgroundColor: p.surface,
            title: const Text('💸 Règlements & Sorties Caisse (411 / 401 / 421)'),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('👤 Encaisser Client (411)'),
                          selected: tab == 0,
                          onSelected: (_) => setD(() {
                            tab = 0;
                            err = null;
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('🏭 Payer Fournisseur (401)'),
                          selected: tab == 1,
                          onSelected: (_) => setD(() {
                            tab = 1;
                            err = null;
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('👨‍💼 Avance Employé (421)'),
                          selected: tab == 2,
                          onSelected: (_) => setD(() {
                            tab = 2;
                            err = null;
                          }),
                        ),
                      ],
                    ),
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(err!,
                          style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ],
                    const SizedBox(height: 12),
                    if (tab == 0) ...[
                      if (store.karniCustomers.isEmpty)
                        Text(
                          'Aucun compte client (411) créé. Créez-en un via "👤 Compte" ou "Clients (CRM)".',
                          style: TextStyle(color: p.textMuted),
                        )
                      else ...[
                        DropdownButtonFormField<String>(
                          initialValue: selectedClientId,
                          decoration: const InputDecoration(
                            labelText: 'Client (411 · Avance + / Dette -)',
                            isDense: true,
                          ),
                          items: store.karniCustomers.map((c) {
                            return DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                '${c.accountRef.isNotEmpty ? '${c.accountRef} · ' : ''}${c.name} (Solde: ${c.formattedSignedBalance})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (v) => setD(() => selectedClientId = v),
                        ),
                        if (selClient != null &&
                            store.activeOrder != null &&
                            store.activeOrder!.items.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: p.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: p.primary.withValues(alpha: 0.4)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  '🧾 Panier en cours : ${store.activeOrder!.netTotal.toStringAsFixed(0)} MRU · Solde actuel ${selClient.name} : ${selClient.formattedSignedBalance}',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 6),
                                FilledButton.tonalIcon(
                                  icon: const Icon(Icons.drive_file_move_rounded,
                                      size: 17),
                                  label: Text(
                                    'Transférer ce ticket (${store.activeOrder!.netTotal.toStringAsFixed(0)} MRU) sur le compte ${selClient.name}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12),
                                  ),
                                  onPressed: () async {
                                    final ord = store.activeOrder!;
                                    final checkErr =
                                        store.validateCustomerAccountCharge(
                                            selClient, ord.netTotal);
                                    if (checkErr != null) {
                                      setD(() => err = checkErr);
                                      return;
                                    }
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                    final closed = store.completeCheckout([
                                      PaymentEntry(
                                        method: PaymentMethod.karni,
                                        amountMru: ord.netTotal,
                                        karniCustomerId: selClient.id,
                                      ),
                                    ]);
                                    if (closed != null) {
                                      await _handlePostCheckoutReceipt(closed);
                                      if (mounted) {
                                        final updated = store.karniCustomers
                                            .firstWhere(
                                                (c) => c.id == selClient.id);
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                                '✅ Ticket ${closed.ticketNumber} (-${closed.netTotal.toStringAsFixed(0)} MRU) imputé sur ${updated.name} · Nouveau solde : ${updated.formattedSignedBalance}'),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: clientAmtCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Montant Encaissement / Avance (MRU)',
                                  suffixText: 'MRU',
                                  isDense: true,
                                ),
                              ),
                            ),
                            if (selClient != null &&
                                selClient.balanceDueMru > 0) ...[
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () => setD(() => clientAmtCtrl.text =
                                    selClient.balanceDueMru.toStringAsFixed(0)),
                                child: const Text('Solder tout'),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: ['Espèces', 'Bankily', 'Masrivi', 'Sedad']
                              .map((m) => ChoiceChip(
                                    label: Text(m,
                                        style: const TextStyle(fontSize: 12)),
                                    selected: clientMethod == m,
                                    onSelected: (_) =>
                                        setD(() => clientMethod = m),
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: clientNoteCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Référence / Note (optionnel)',
                            isDense: true,
                          ),
                        ),
                      ],
                    ] else if (tab == 1) ...[
                      if (store.restoSuppliers.isNotEmpty) ...[
                        DropdownButtonFormField<int?>(
                          initialValue: selectedSupplierId,
                          decoration: const InputDecoration(
                            labelText: 'Sélectionner un Fournisseur enregistré (401)',
                            isDense: true,
                          ),
                          items: [
                            ...store.restoSuppliers.map((s) {
                              final due = store.effectiveSupplierBalanceDueMru(s);
                              final dueTxt = due > 0
                                  ? 'Dû: ${due.toStringAsFixed(0)} MRU'
                                  : (due < 0
                                      ? 'Avance: ${(-due).toStringAsFixed(0)} MRU'
                                      : 'Soldé');
                              return DropdownMenuItem<int?>(
                                value: s.id,
                                child: Text(
                                  '${store.supplierAccountRef(s)} · ${s.name} ($dueTxt)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('✏️ Autre fournisseur / saisie libre'),
                            ),
                          ],
                          onChanged: (v) => setD(() {
                            selectedSupplierId = v;
                            if (v != null) {
                              final sup = store.restoSuppliers
                                  .firstWhere((s) => s.id == v);
                              supRefCtrl.text = store.supplierAccountRef(sup);
                              supNameCtrl.text = sup.name;
                            } else {
                              supRefCtrl.text =
                                  '401${(store.restoSuppliers.length + store.thirdPartySettlements.where((s) => s.tierType == 'SUPPLIER_401').length + 1).toString().padLeft(3, '0')}';
                              supNameCtrl.clear();
                            }
                          }),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          SizedBox(
                            width: 120,
                            child: TextField(
                              controller: supRefCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Compte 401',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: supNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nom Fournisseur / Livreur *',
                                hintText: 'Ex: Boulangerie, Boissons, Viande…',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: supAmtCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Montant payé (MRU) *',
                                suffixText: 'MRU',
                                isDense: true,
                              ),
                            ),
                          ),
                          if (selSupplier != null && selSupDue > 0) ...[
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => setD(() => supAmtCtrl.text =
                                  selSupDue.toStringAsFixed(0)),
                              child: const Text('Solder tout'),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        children: ['Espèces', 'Bankily', 'Masrivi']
                            .map((m) => ChoiceChip(
                                  label: Text(m,
                                      style: const TextStyle(fontSize: 12)),
                                  selected: supMethod == m,
                                  onSelected: (_) => setD(() => supMethod = m),
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: supNoteCtrl,
                        decoration: const InputDecoration(
                          labelText: 'N° Facture / BL / Motif',
                          isDense: true,
                        ),
                      ),
                      if (!isManager) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: pinCtrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '🔒 PIN Gérant requis (Sortie Caisse)',
                            isDense: true,
                          ),
                        ),
                      ],
                    ] else ...[
                      if (store.payrollEmployees.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: Colors.amber.withValues(alpha: 0.4)),
                          ),
                          child: const Text(
                            'Aucun employé enregistré dans le module Paie (421).\nAjoutez vos employés dans Back-Office → Paie, Avances & Prêts (421).',
                            style: TextStyle(fontSize: 12),
                          ),
                        )
                      else ...[
                        DropdownButtonFormField<String>(
                          initialValue: selectedEmployeeId,
                          decoration: const InputDecoration(
                            labelText: 'Employé (Compte 421)',
                            isDense: true,
                          ),
                          items: store.payrollEmployees.map((e) {
                            return DropdownMenuItem(
                              value: e.id,
                              child: Text(
                                '${e.accountRef} · ${e.name} (Dispo: ${e.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (v) => setD(() => selectedEmployeeId = v),
                        ),
                        if (selEmployee != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: selEmployee.remainingMonthlyAvailableMru < 0
                                  ? Colors.redAccent.withValues(alpha: 0.12)
                                  : Colors.teal.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: selEmployee.remainingMonthlyAvailableMru < 0
                                    ? Colors.redAccent.withValues(alpha: 0.45)
                                    : Colors.teal.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              'Salaire: ${selEmployee.baseSalaryMru.toStringAsFixed(0)} MRU · Avances mois: ${selEmployee.currentMonthAdvancesMru.toStringAsFixed(0)} MRU · Prêt/mois: ${(selEmployee.monthlyLoanInstallmentMru + selEmployee.parallelMonthlyInstallmentSum).toStringAsFixed(0)} MRU → Net dispo: ${selEmployee.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        TextField(
                          controller: empAmtCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Montant de l\'avance (MRU) *',
                            suffixText: 'MRU',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            'Cash (Tiroir POS)',
                            'Bankily',
                            'Masrivi',
                            'Sedad',
                          ]
                              .map((m) => ChoiceChip(
                                    label: Text(m,
                                        style: const TextStyle(fontSize: 12)),
                                    selected: empMethod == m,
                                    onSelected: (_) =>
                                        setD(() => empMethod = m),
                                  ))
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: empNoteCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Motif de l\'avance (optionnel)',
                            hintText: 'Ex: Acompte 1ère quinzaine, urgence…',
                            isDense: true,
                          ),
                        ),
                        if (!isManager) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: pinCtrl,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText:
                                  '🔒 PIN Gérant requis (Avance Salaire Caisse)',
                              isDense: true,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Fermer'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.print_rounded, size: 17),
                onPressed: () async {
                  if (tab == 0) {
                    if (selClient == null) return;
                    final amt = double.tryParse(clientAmtCtrl.text.trim()) ?? 0;
                    if (amt <= 0) {
                      setD(() => err = 'Saisissez un montant supérieur à 0.');
                      return;
                    }
                    final oldBalStr = selClient.formattedSignedBalance;
                    final rec = store.recordClientSettlement(
                      customerId: selClient.id,
                      amountMru: amt,
                      paymentMethod: clientMethod,
                      source: 'CAISSE',
                      isPrepaidRecharge: selClient.isPrepaid,
                      note: clientNoteCtrl.text.trim(),
                    );
                    if (rec == null) return;
                    final updated = store.karniCustomers
                        .firstWhere((c) => c.id == selClient.id);
                    final newBalStr = updated.formattedSignedBalance;
                    final receiptTxt = [
                      '====================================',
                      '    RECU REGLEMENT CLIENT (411)',
                      '          ${store.tenantName}',
                      '------------------------------------',
                      'Piece: ${rec.id}',
                      'Compte: ${rec.tierRef} - ${rec.tierName}',
                      'Caissier: ${rec.staffName}',
                      'Mode: ${rec.paymentMethod}',
                      if (rec.note.isNotEmpty) 'Note: ${rec.note}',
                      '------------------------------------',
                      'Ancien solde:           $oldBalStr',
                      'Montant verse:          +${ReceiptFormatter.formatMru(amt)}',
                      'NOUVEAU SOLDE:          $newBalStr',
                      '------------------------------------',
                      'Merci ! (Encaissement Compte Client)',
                      '====================================',
                    ].join('\n');
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await store.sendDirectPrintJob(
                      stationKey: 'CAISSE',
                      text: receiptTxt,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              '✅ Règlement ${rec.tierName} (+${amt.toStringAsFixed(0)} MRU · $clientMethod) · Nouveau solde : $newBalStr'),
                        ),
                      );
                    }
                  } else if (tab == 1) {
                    final amt = double.tryParse(supAmtCtrl.text.trim()) ?? 0;
                    final res = store.recordSupplierPayment(
                      supplierName: supNameCtrl.text.trim(),
                      supplierRef: supRefCtrl.text.trim(),
                      amountMru: amt,
                      paymentMethod: supMethod,
                      source: 'CAISSE',
                      note: supNoteCtrl.text.trim(),
                      managerPin: pinCtrl.text.trim(),
                    );
                    if (res.error != null) {
                      setD(() => err = res.error);
                      return;
                    }
                    final rec = res.record!;
                    final voucherTxt = [
                      '====================================',
                      '  BON DE SORTIE FOURNISSEUR (401)',
                      '          ${store.tenantName}',
                      '------------------------------------',
                      'Piece: ${rec.id}',
                      'Fournisseur: ${rec.tierRef} - ${rec.tierName}',
                      'Caissier: ${rec.staffName}',
                      'Mode: ${rec.paymentMethod}',
                      if (rec.note.isNotEmpty) 'Motif/BL: ${rec.note}',
                      '------------------------------------',
                      'TOTAL TTC:              ${ReceiptFormatter.formatMru(amt)}',
                      '------------------------------------',
                      'Signature Livreur / Fournisseur :',
                      '',
                      '______________________________',
                      '====================================',
                    ].join('\n');
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await store.sendDirectPrintJob(
                      stationKey: 'CAISSE',
                      text: voucherTxt,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              '✅ Sortie fournisseur ${rec.tierName} (-${amt.toStringAsFixed(0)} MRU · $supMethod) enregistrée & bon envoyé.'),
                        ),
                      );
                    }
                  } else {
                    if (selEmployee == null) {
                      setD(() => err =
                          'Sélectionnez un employé (ou créez-le dans Back-Office → Paie 421).');
                      return;
                    }
                    final amt = double.tryParse(empAmtCtrl.text.trim()) ?? 0;
                    if (amt <= 0) {
                      setD(() => err = 'Saisissez un montant supérieur à 0.');
                      return;
                    }
                    if (!isManager) {
                      final approver =
                          store.verifyManagerPin(pinCtrl.text.trim());
                      if (approver == null) {
                        setD(() => err =
                            '🔒 PIN Gérant invalide ou manquant pour une avance sur salaire.');
                        return;
                      }
                    }
                    final tx = store.recordEmployeeAdvance(
                      employeeId: selEmployee.id,
                      amountMru: amt,
                      treasuryAccount: empMethod,
                      note: empNoteCtrl.text.trim(),
                    );
                    if (tx == null) {
                      setD(() => err = 'Impossible d\'enregistrer l\'avance.');
                      return;
                    }
                    final updatedEmp = store.payrollEmployees
                        .firstWhere((e) => e.id == selEmployee.id);
                    final voucherTxt = [
                      '====================================',
                      '     BON D\'AVANCE SALAIRE (421)',
                      '          ${store.tenantName}',
                      '------------------------------------',
                      'Piece: ${tx.id}',
                      'Employe: ${tx.employeeRef} - ${tx.employeeName}',
                      'Poste: ${updatedEmp.roleLabel}',
                      'Caissier: ${tx.staffName}',
                      'Compte: ${tx.treasuryAccount}',
                      if (tx.note.isNotEmpty) 'Motif: ${tx.note}',
                      '------------------------------------',
                      'MONTANT AVANCE:         ${ReceiptFormatter.formatMru(amt)}',
                      'Cumul avances mois:     ${ReceiptFormatter.formatMru(updatedEmp.currentMonthAdvancesMru)}',
                      'Net restant estime:     ${ReceiptFormatter.formatMru(updatedEmp.remainingMonthlyAvailableMru)}',
                      'Encours pret restant:   ${ReceiptFormatter.formatMru(updatedEmp.totalOutstandingLoansMru)}',
                      '------------------------------------',
                      'Signature Employe (Lu et recu) :',
                      '',
                      '______________________________',
                      '====================================',
                    ].join('\n');
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await store.sendDirectPrintJob(
                      stationKey: 'CAISSE',
                      text: voucherTxt,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                              '✅ Avance ${updatedEmp.name} (-${amt.toStringAsFixed(0)} MRU · $empMethod) enregistrée & bon 80mm envoyé.'),
                        ),
                      );
                    }
                  }
                },
                label: Text(tab == 0
                    ? 'Valider & Reçu 80mm'
                    : (tab == 1
                        ? 'Valider & Bon Sortie 80mm'
                        : 'Valider & Bon Avance 80mm')),
              ),
            ],
          );
        },
      ),
    );

    clientAmtCtrl.dispose();
    clientNoteCtrl.dispose();
    supNameCtrl.dispose();
    supRefCtrl.dispose();
    supAmtCtrl.dispose();
    supNoteCtrl.dispose();
    empAmtCtrl.dispose();
    empNoteCtrl.dispose();
    pinCtrl.dispose();
  }

  /// 👤 Transfert Client à Crédit (Compte Débit/Crédit + Scan Carte Code-Barres / Magnétique)
  Future<void> _openCustomerAccountTransferDialog() async {
    final store = widget.store;
    final order = store.activeOrder;
    if (order == null || order.items.isEmpty) return;
    final p = FullTekThemes.paletteOf(context);
    final scanCtrl = TextEditingController();
    String? selectedId =
        store.karniCustomers.isNotEmpty ? store.karniCustomers.first.id : null;
    String? err;

    final chosen = await showDialog<KarniCustomer>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final q = scanCtrl.text.trim().toLowerCase();
          final filtered = store.karniCustomers.where((c) {
            if (q.isEmpty) return true;
            return c.name.toLowerCase().contains(q) ||
                c.phone.toLowerCase().contains(q) ||
                c.cardCode.toLowerCase().contains(q);
          }).toList();
          final currentSel = store.karniCustomers
              .cast<KarniCustomer?>()
              .firstWhere((c) => c?.id == selectedId, orElse: () => null);

          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.badge_rounded, color: p.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Transfert sur Compte Client (Crédit)',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        'Montant à imputer : ${order.netTotal.toStringAsFixed(0)} MRU',
                        style: TextStyle(
                            fontSize: 12.5,
                            color: p.primary,
                            fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('customer_card_scan_input'),
                    controller: scanCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText:
                          'Scanner Carte Code-Barres / Badge ou chercher Nom / Tél',
                      prefixIcon: Icon(Icons.qr_code_scanner_rounded),
                      isDense: true,
                    ),
                    onChanged: (v) {
                      setD(() {
                        err = null;
                        final match = store.findCustomerByCardOrQuery(v);
                        if (match != null) selectedId = match.id;
                      });
                    },
                    onSubmitted: (v) {
                      final match = store.findCustomerByCardOrQuery(v);
                      if (match != null) {
                        Navigator.of(ctx).pop(match);
                      } else {
                        setD(() => err = 'Aucun client trouvé pour « $v ».');
                      }
                    },
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 6),
                    Text(err!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                  ],
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                'Aucun client compte trouvé. Cliquez sur "+ Nouveau Client".',
                                style: TextStyle(color: p.textMuted),
                              ),
                            ),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final c = filtered[i];
                              final sel = c.id == selectedId;
                              final isPrepaid = c.isPrepaid;
                              final insufficientPrepaid = isPrepaid &&
                                  (c.prepaidBalanceMru + 0.01 < order.netTotal);
                              final nextBal = c.balanceDueMru + order.netTotal;
                              final overLimit = !isPrepaid &&
                                  c.creditLimitMru > 0 &&
                                  nextBal > c.creditLimitMru;
                              return Card(
                                color: sel
                                    ? p.primary.withValues(alpha: 0.14)
                                    : p.surfaceAlt,
                                margin: const EdgeInsets.only(bottom: 6),
                                child: ListTile(
                                  dense: true,
                                  selected: sel,
                                  onTap: () => setD(() {
                                    selectedId = c.id;
                                    err = insufficientPrepaid
                                        ? '⚠️ Solde prépayé insuffisant (${c.prepaidBalanceMru.toStringAsFixed(0)} MRU disponibles). Rechargez la carte !'
                                        : null;
                                  }),
                                  leading: CircleAvatar(
                                    backgroundColor: (isPrepaid
                                            ? p.success
                                            : p.primary)
                                        .withValues(alpha: 0.18),
                                    child: Icon(
                                      isPrepaid
                                          ? Icons.credit_card_rounded
                                          : Icons.menu_book_rounded,
                                      size: 18,
                                      color: isPrepaid ? p.success : p.primary,
                                    ),
                                  ),
                                  title: Builder(
                                    builder: (_) {
                                      final vip =
                                          store.privilegeCardForCustomer(c);
                                      return Text(
                                        '${c.name}${c.cardCode.isNotEmpty ? ' · 🪪 ${c.cardCode}' : ''}${vip != null ? ' · ⭐ -${vip.discountPercent.toStringAsFixed(0)}%' : ''}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800),
                                      );
                                    },
                                  ),
                                  subtitle: Text(
                                    isPrepaid
                                        ? '💳 PRÉPAYÉ · Solde : ${c.prepaidBalanceMru.toStringAsFixed(0)} MRU${insufficientPrepaid ? ' (INSUFFISANT !)' : ''}'
                                        : '📑 POST-PAYÉ (${c.paymentTermDays}j) · Encours : ${c.balanceDueMru.toStringAsFixed(0)} / ${c.creditLimitMru.toStringAsFixed(0)} MRU',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: insufficientPrepaid
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: (insufficientPrepaid || overLimit)
                                          ? Colors.redAccent
                                          : (isPrepaid
                                              ? p.success
                                              : p.textMuted),
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isPrepaid)
                                        TextButton(
                                          onPressed: () async {
                                            final depC = TextEditingController(
                                                text: '5000');
                                            final okDep =
                                                await showDialog<bool>(
                                              context: ctx,
                                              builder: (dCtx) => AlertDialog(
                                                title: Text(
                                                    'Recharger ${c.name}'),
                                                content: TextField(
                                                  controller: depC,
                                                  keyboardType:
                                                      TextInputType.number,
                                                  decoration:
                                                      const InputDecoration(
                                                    labelText:
                                                        'Montant dépôt (MRU)',
                                                    suffixText: 'MRU',
                                                  ),
                                                ),
                                                actions: [
                                                  TextButton(
                                                      onPressed: () =>
                                                          Navigator.of(dCtx)
                                                              .pop(false),
                                                      child: const Text(
                                                          'Annuler')),
                                                  FilledButton(
                                                      onPressed: () =>
                                                          Navigator.of(dCtx)
                                                              .pop(true),
                                                      child: const Text(
                                                          'Recharger')),
                                                ],
                                              ),
                                            );
                                            if (okDep == true) {
                                              final amt = double.tryParse(
                                                      depC.text.trim()) ??
                                                  0;
                                              if (amt > 0) {
                                                store.rechargePrepaidCustomer(
                                                    c.id, amt);
                                                setD(() => err = null);
                                              }
                                            }
                                            depC.dispose();
                                          },
                                          child: const Text('+ Recharger',
                                              style: TextStyle(fontSize: 11)),
                                        ),
                                      if (sel)
                                        Icon(Icons.check_circle_rounded,
                                            color: p.primary),
                                    ],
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
              OutlinedButton.icon(
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                label: const Text('+ Nouveau Client'),
                onPressed: () async {
                  final nameC = TextEditingController();
                  final phoneC = TextEditingController();
                  final cardC = TextEditingController(text: scanCtrl.text.trim());
                  final limitC = TextEditingController(text: '50000');
                  final depositC = TextEditingController(text: '5000');
                  String newType = 'POSTPAID';
                  int termDays = 30;
                  final ok = await showDialog<bool>(
                    context: ctx,
                    builder: (dCtx) => StatefulBuilder(
                      builder: (dCtx, setSub) => AlertDialog(
                        title: const Text('Nouveau Compte / Carte Client'),
                        content: SizedBox(
                          width: 390,
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    ChoiceChip(
                                      label: const Text('💳 Prépayé (Dépôt)'),
                                      selected: newType == 'PREPAID',
                                      onSelected: (_) =>
                                          setSub(() => newType = 'PREPAID'),
                                    ),
                                    ChoiceChip(
                                      label: const Text('📑 Post-Payé (كَرْنَ)'),
                                      selected: newType == 'POSTPAID',
                                      onSelected: (_) =>
                                          setSub(() => newType = 'POSTPAID'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: nameC,
                                  decoration: const InputDecoration(
                                      labelText: 'Nom complet / Société *'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: phoneC,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                      labelText: 'Téléphone'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: cardC,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Code Carte / Badge (Code-barres)',
                                    prefixIcon:
                                        Icon(Icons.qr_code_scanner_rounded),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (newType == 'PREPAID')
                                  TextField(
                                    controller: depositC,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Dépôt initial sur la carte (MRU)',
                                      suffixText: 'MRU',
                                    ),
                                  )
                                else ...[
                                  TextField(
                                    controller: limitC,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Plafond Crédit (MRU)',
                                      suffixText: 'MRU',
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      const Text('Échéance :',
                                          style: TextStyle(fontSize: 12)),
                                      ...[15, 30, 60, 90].map((d) => ChoiceChip(
                                            label: Text('$d j',
                                                style: const TextStyle(
                                                    fontSize: 11.5)),
                                            selected: termDays == d,
                                            onSelected: (_) =>
                                                setSub(() => termDays = d),
                                          )),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.of(dCtx).pop(false),
                              child: const Text('Annuler')),
                          FilledButton(
                              onPressed: () => Navigator.of(dCtx).pop(true),
                              child: const Text('Créer')),
                        ],
                      ),
                    ),
                  );
                  if (ok == true && nameC.text.trim().isNotEmpty) {
                    final created = store.addQuickKarniCustomer(
                      name: nameC.text.trim(),
                      phone: phoneC.text.trim(),
                      cardCode: cardC.text.trim(),
                      accountType: newType,
                      prepaidBalanceMru: newType == 'PREPAID'
                          ? (double.tryParse(depositC.text.trim()) ?? 0)
                          : 0,
                      paymentTermDays: termDays,
                      creditLimitMru:
                          double.tryParse(limitC.text.trim()) ?? 50000,
                    );
                    setD(() {
                      selectedId = created.id;
                      scanCtrl.clear();
                      err = null;
                    });
                  }
                  nameC.dispose();
                  phoneC.dispose();
                  cardC.dispose();
                  limitC.dispose();
                  depositC.dispose();
                },
              ),
              if (store.payrollEmployees.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.badge_rounded, size: 17),
                  label: const Text('👨‍💼 Compte Employé (421)'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _openEmployeeAccountCheckoutDialog(order);
                  },
                ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              Builder(
                builder: (_) {
                  final selVip = currentSel != null
                      ? store.privilegeCardForCustomer(currentSel)
                      : null;
                  final previewOrder = (selVip != null &&
                          selVip.discountPercent > 0 &&
                          order.discountAmount <= 0.001)
                      ? order.copyWith(
                          privilegeCardCode: selVip.cardCode,
                          discountPercent:
                              selVip.discountPercent.clamp(0.0, 50.0),
                          discountAmountFixedMru: 0,
                        )
                      : order;
                  final chargeTotal = previewOrder.netTotal;
                  return FilledButton.icon(
                    key: const Key('confirm_customer_transfer_btn'),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    onPressed: currentSel != null
                        ? () {
                            final checkErr =
                                store.validateCustomerAccountCharge(
                                    currentSel, chargeTotal);
                            if (checkErr != null) {
                              setD(() => err = checkErr);
                              return;
                            }
                            Navigator.of(ctx).pop(currentSel);
                          }
                        : null,
                    label: Text(
                      selVip != null && selVip.discountPercent > 0
                          ? 'Imputer (${chargeTotal.toStringAsFixed(0)} MRU · -${selVip.discountPercent.toStringAsFixed(0)}%)'
                          : 'Imputer sur Compte (${chargeTotal.toStringAsFixed(0)} MRU)',
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    scanCtrl.dispose();
    if (chosen == null) return;

    store.autoApplyPrivilegeForCustomer(chosen);
    final finalOrder = store.activeOrder ?? order;
    final closed = store.completeCheckout([
      PaymentEntry(
        method: PaymentMethod.karni,
        amountMru: finalOrder.netTotal,
        karniCustomerId: chosen.id,
      ),
    ]);
    if (closed != null) {
      await _handlePostCheckoutReceipt(closed);
      if (mounted) {
        final updated = store.karniCustomers
            .cast<KarniCustomer?>()
            .firstWhere((c) => c?.id == chosen.id, orElse: () => null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green.shade700,
            content: Text(
                '✅ Ticket ${closed.ticketNumber} (-${closed.netTotal.toStringAsFixed(0)} MRU) imputé sur ${chosen.name} · Nouveau solde : ${updated?.formattedSignedBalance ?? '0 MRU'}'),
          ),
        );
      }
    }
  }

  Future<void> _openEmployeeAccountCheckoutDialog(PosOrder order) async {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);
    if (store.payrollEmployees.isEmpty) return;

    String selectedEmpId = store.payrollEmployees.first.id;
    bool installmentMode = false;
    int installmentMonths = 2;
    final pinCtrl = TextEditingController();
    String? err;

    final result = await showDialog<
        ({PosOrder? order, PayrollTransaction? payrollTx, String? error})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final emp = store.payrollEmployees.firstWhere(
            (e) => e.id == selectedEmpId,
            orElse: () => store.payrollEmployees.first,
          );
          final empVip = store.privilegeCardForEmployee(emp);
          final curIsPrivilege = (order.privilegeCardCode ?? '').trim().isNotEmpty;
          final bool willApplyVip = empVip != null &&
              empVip.discountPercent > 0 &&
              (order.discountAmount <= 0.001 ||
                  curIsPrivilege ||
                  empVip.discountPercent > order.discountPercent);
          final previewOrder = willApplyVip
              ? order.copyWith(
                  privilegeCardCode: empVip.cardCode,
                  discountPercent: empVip.discountPercent.clamp(0.0, 100.0),
                  discountAmountFixedMru: 0,
                )
              : order;
          final previewTotal = previewOrder.netTotal;
          final exceedsMonth = !installmentMode &&
              previewTotal > emp.remainingMonthlyAvailableMru + 0.01;
          final monthlyEst =
              (previewTotal / installmentMonths).ceilToDouble();
          return AlertDialog(
            backgroundColor: p.surface,
            title: Row(
              children: [
                Icon(Icons.badge_rounded, color: p.primary, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '👨‍💼 Achat Employé sur Salaire (421 ↔ 411)',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: emp.id,
                      decoration: const InputDecoration(
                        labelText: 'Employé (Compte 421)',
                        isDense: true,
                      ),
                      items: store.payrollEmployees.map((e) {
                        final vip = store.privilegeCardForEmployee(e);
                        return DropdownMenuItem(
                          value: e.id,
                          child: Text(
                            '${e.accountRef} · ${e.name}${vip != null ? ' · ⭐ -${vip.discountPercent.toStringAsFixed(0)}%' : ''} (Dispo: ${e.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) setD(() => selectedEmpId = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Ticket : ${previewTotal.toStringAsFixed(0)} MRU',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                              Text(
                                'Dispo salaire : ${emp.remainingMonthlyAvailableMru.toStringAsFixed(0)} MRU',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: exceedsMonth ? p.danger : p.success,
                                ),
                              ),
                            ],
                          ),
                          if (willApplyVip) ...[
                            const SizedBox(height: 5),
                            Text(
                              '⭐ Remise Privilège -${empVip.discountPercent.toStringAsFixed(0)}% appliquée automatiquement (${order.subtotal.toStringAsFixed(0)} → ${previewTotal.toStringAsFixed(0)} MRU)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: p.warning,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                            value: false, label: Text('Retenue Mois en Cours')),
                        ButtonSegment(
                            value: true, label: Text('Échelonner (N mois)')),
                      ],
                      selected: {installmentMode},
                      onSelectionChanged: (s) =>
                          setD(() => installmentMode = s.first),
                    ),
                    if (installmentMode) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        initialValue: installmentMonths,
                        decoration: const InputDecoration(
                          labelText: 'Durée d\'échelonnement',
                          isDense: true,
                        ),
                        items: const [2, 3, 4, 6, 12]
                            .map((m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                      '$m mois (~${(previewTotal / m).ceil()} MRU/mois)'),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setD(() => installmentMonths = v);
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '📅 Mensualité déduite automatiquement chaque fin de mois : ${monthlyEst.toStringAsFixed(0)} MRU/mois',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.primary),
                      ),
                    ],
                    if (installmentMode || exceedsMonth) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: pinCtrl,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Code PIN Gérant (si caissier)',
                          hintText: 'Validation requise pour échelonnement / dépassement',
                          isDense: true,
                        ),
                      ),
                    ],
                    if (err != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        err!,
                        style: TextStyle(
                            color: p.danger,
                            fontWeight: FontWeight.w800,
                            fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Annuler'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.check_rounded, size: 17),
                label: Text(installmentMode
                    ? 'Valider ($installmentMonths mois)'
                    : 'Imputer sur Salaire'),
                onPressed: () {
                  final r = store.checkoutOrderOnEmployeeAccount(
                    employeeId: emp.id,
                    installmentMode: installmentMode,
                    installmentMonths: installmentMonths,
                    managerPin: pinCtrl.text.trim(),
                  );
                  if (r.error != null) {
                    setD(() => err = r.error);
                    return;
                  }
                  Navigator.of(ctx).pop(r);
                },
              ),
            ],
          );
        },
      ),
    );
    pinCtrl.dispose();
    if (result?.order != null) {
      await _handlePostCheckoutReceipt(result!.order!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green.shade700,
            content: Text(
                '✅ Ticket ${result.order!.ticketNumber} imputé sur Compte Employé (421) · 0 MRU d\'écart Cash.'),
          ),
        );
      }
    }
  }

  Widget _quickFuncTile({
    Key? key,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    final enabled = onTap != null;
    final effectiveColor = enabled ? color : Colors.grey;
    return SizedBox(
      width: 215,
      height: 76,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.45,
        child: Material(
          color: effectiveColor.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: effectiveColor.withValues(alpha: 0.28),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: effectiveColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: effectiveColor, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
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

  Widget _quickPayChip({
    required Key key,
    required String label,
    String? sublabel,
    required Color color,
    IconData? icon,
    String? badgeCode,
    Color? badgeAccent,
    required VoidCallback? onTap,
  }) {
    final active = onTap != null;
    final darkLip =
        Color.alphaBlend(Colors.black.withValues(alpha: 0.38), color);
    final topGloss =
        Color.alphaBlend(Colors.white.withValues(alpha: 0.16), color);
    return Expanded(
      child: SizedBox(
        height: 48,
        child: Material(
          color: _is3dCardsMode
              ? Colors.transparent
              : (active ? color : color.withValues(alpha: 0.35)),
          elevation: (!_is3dCardsMode && active) ? 1.5 : 0,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: _is3dCardsMode
                  ? BoxDecoration(
                      gradient: LinearGradient(
                        colors: active
                            ? [topGloss, color]
                            : [
                                topGloss.withValues(alpha: 0.42),
                                color.withValues(alpha: 0.38),
                              ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(11),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white
                              .withValues(alpha: active ? 0.38 : 0.15),
                          width: 1.3,
                        ),
                        left: BorderSide(
                            color: darkLip.withValues(alpha: active ? 0.5 : 0.25)),
                        right: BorderSide(
                            color: darkLip.withValues(alpha: active ? 0.5 : 0.25)),
                        bottom: BorderSide(
                          color: active ? darkLip : darkLip.withValues(alpha: 0.4),
                          width: 4.5,
                        ),
                      ),
                      boxShadow: active
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.30),
                                blurRadius: 7,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    )
                  : null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.20),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(icon, color: Colors.white, size: 16.5),
                    ),
                    const SizedBox(width: 6),
                  ] else if (badgeCode != null) ...[
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Center(
                        child: Text(
                          badgeCode,
                          style: TextStyle(
                            color: badgeAccent ?? color,
                            fontWeight: FontWeight.w900,
                            fontSize: badgeCode.length > 1 ? 10.5 : 13,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 11.8,
                            height: 1.1,
                          ),
                        ),
                        if (sublabel != null && sublabel.isNotEmpty)
                          Text(
                            sublabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.86),
                              fontWeight: FontWeight.w700,
                              fontSize: 9.8,
                              height: 1.15,
                            ),
                          ),
                      ],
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

  Widget _totalRow(String label, String val, PosPalette p,
      {Color? color, Key? key}) {
    return Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
          Text(val,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color ?? p.textPrimary)),
        ],
      ),
    );
  }
}
