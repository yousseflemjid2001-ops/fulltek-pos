import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../services/stock_families_store.dart';
import '../services/web_file_picker.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';
import '../widgets/dish_image.dart';
import '../widgets/pricing_assistants.dart';
import '../widgets/touch_numpad.dart';

class MenuStockView extends StatefulWidget {
  final PosStore store;
  const MenuStockView({super.key, required this.store});

  @override
  State<MenuStockView> createState() => _MenuStockViewState();
}

class _MenuStockViewState extends State<MenuStockView> {
  int _subTab = 0; // 0 = Menu & Prix, 1 = Stock & Ingrédients
  String _query = '';
  String _stockFamilyFilter = 'ALL'; // ALL | NONE | <familyCode>
  bool _elevatedByPin = false;

  bool get _canEdit =>
      widget.store.canCurrent(PosPermission.voidOrComp) || _elevatedByPin;

  Future<bool> _confirmDelete({
    required String title,
    required String message,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
            const SizedBox(width: 8),
            Expanded(child: Text(title)),
          ],
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(widget.store.i18n.t('cancel')),
          ),
          ElevatedButton(
            key: const Key('confirm_delete_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _requestManagerElevation() async {
    final ctrl = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Autorisation Gérant / Propriétaire'),
          content: TextField(
            controller: ctrl,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Code PIN Manager',
              errorText: err,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(widget.store.i18n.t('cancel')),
            ),
            ElevatedButton(
              onPressed: () {
                final mgr = widget.store.verifyManagerPin(ctrl.text);
                if (mgr == null) {
                  setD(() => err = 'PIN Manager invalide.');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: Text(widget.store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (ok == true && mounted) {
      setState(() => _elevatedByPin = true);
    }
  }

  Future<void> _openCategoryDialog({MenuCategory? existing}) async {
    final store = widget.store;
    final frCtrl = TextEditingController(text: existing?.nameFr ?? '');
    final arCtrl = TextEditingController(text: existing?.nameAr ?? '');
    final iconCtrl = TextEditingController(text: existing?.icon ?? '🍽');
    final imgCtrl = TextEditingController(text: existing?.imageUrl ?? '');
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
    String? err;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Nouvelle famille / catégorie'
              : 'Modifier la famille & son image'),
          content: SizedBox(
            width: 410,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isSaving) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                  ],
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(err!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  Row(
                    children: [
                      SizedBox(
                        width: 68,
                        child: TextField(
                          controller: iconCtrl,
                          textAlign: TextAlign.center,
                          decoration: const InputDecoration(labelText: 'Icône'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('category_name_fr_input'),
                          controller: frCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                              labelText: 'Nom (Français) *'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('category_name_ar_input'),
                    controller: arCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Nom (Arabe / عربي)'),
                  ),
                  const SizedBox(height: 12),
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
                          key: const Key('category_image_input'),
                          controller: imgCtrl,
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: 'Image (URL, PC ou Galerie)',
                            prefixIcon:
                                const Icon(Icons.image_outlined, size: 18),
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
                  const Text(
                    'Galerie d\'images rapides :',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presetImages.entries.map((e) {
                      final selected = imgCtrl.text.trim() == e.value;
                      return ChoiceChip(
                        label:
                            Text(e.key, style: const TextStyle(fontSize: 11)),
                        selected: selected,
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
              child: Text(store.i18n.t('cancel')),
            ),
            ElevatedButton(
              key: const Key('save_category_btn'),
              onPressed: isSaving
                  ? null
                  : () async {
                      if (frCtrl.text.trim().isEmpty) {
                        setD(() => err = 'Veuillez saisir un nom de famille.');
                        return;
                      }
                      setD(() {
                        isSaving = true;
                        err = null;
                      });
                      final res = await store.saveCategory(
                        existingId: existing?.id,
                        nameFr: frCtrl.text.trim(),
                        nameAr: arCtrl.text.trim(),
                        icon: iconCtrl.text.trim().isEmpty
                            ? '🍽'
                            : iconCtrl.text.trim(),
                        imageUrl: imgCtrl.text.trim(),
                      );
                      if (res != null) {
                        if (ctx.mounted) {
                          setD(() {
                            isSaving = false;
                            err = res;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(store.i18n.t('confirm')),
            ),
          ],
        ),
      ),
    );
    frCtrl.dispose();
    arCtrl.dispose();
    iconCtrl.dispose();
    imgCtrl.dispose();
  }

  Future<void> _openFamiliesManagerDialog() async {
    final store = widget.store;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Familles / Catégories'),
          content: SizedBox(
            width: 420,
            height: 360,
            child: ListView.separated(
              itemCount: store.categories.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (_, idx) {
                final c = store.categories[idx];
                final isDefault = c.id == 'sans-famille';
                final count = store.menuItems
                    .where((m) => m.categoryId == c.id)
                    .length;
                return ListTile(
                  dense: true,
                  leading: Text(c.icon, style: const TextStyle(fontSize: 20)),
                  title: Text(c.label(store.lang)),
                  subtitle: Text('$count article(s)'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Renommer',
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () async {
                          await _openCategoryDialog(existing: c);
                          setD(() {});
                        },
                      ),
                      if (!isDefault)
                        IconButton(
                          tooltip: 'Supprimer',
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 18),
                          onPressed: () async {
                            final confirmed = await _confirmDelete(
                              title: 'Supprimer la famille',
                              message:
                                  'Voulez-vous vraiment supprimer la famille « ${c.nameFr} » ?\nLes plats associés seront déplacés dans « Sans famille ».',
                            );
                            if (!confirmed) return;
                            final err = await store.deleteCategory(c.id);
                            if (err != null && mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: Colors.redAccent,
                                  content: Text(err),
                                ),
                              );
                            }
                            setD(() {});
                          },
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await _openCategoryDialog();
                setD(() {});
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Nouvelle famille'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fermer'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPortionCounterDialog(MenuItem item) async {
    final ctrl = TextEditingController(
      text: item.remainingPortions != null ? '${item.remainingPortions}' : '',
    );
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Mode 86 · Portions (${item.nameFr})'),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Définissez le nombre de portions disponibles aujourd\'hui. L\'article passera automatiquement en ÉPUISÉ (86) dès que le compteur atteint 0.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Portions restantes (vide = illimité)',
                  hintText: 'Ex: 20',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in [0, 5, 10, 20, 30])
                    ActionChip(
                      label: Text(preset == 0 ? '0 (Épuisé 86)' : '$preset'),
                      onPressed: () => ctrl.text = '$preset',
                    ),
                  ActionChip(
                    label: const Text('∞ Illimité'),
                    onPressed: () => ctrl.clear(),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () {
              final raw = ctrl.text.trim();
              final val = raw.isEmpty ? null : int.tryParse(raw);
              widget.store.setMenuItemPortionCounter(item.id, val);
              Navigator.of(ctx).pop();
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _openDishDialog({
    MenuItem? existing,
    bool initialCombo = false,
  }) async {
    final store = widget.store;
    final frCtrl = TextEditingController(text: existing?.nameFr ?? '');
    final arCtrl = TextEditingController(text: existing?.nameAr ?? '');
    final priceCtrl = TextEditingController(
        text: existing != null ? existing.priceMru.toStringAsFixed(0) : '');
    final takeawayPriceCtrl = TextEditingController(
        text: existing?.takeawayPriceMru != null
            ? existing!.takeawayPriceMru!.toStringAsFixed(0)
            : '');
    final deliveryPriceCtrl = TextEditingController(
        text: existing?.deliveryPriceMru != null
            ? existing!.deliveryPriceMru!.toStringAsFixed(0)
            : '');
    final vipPriceCtrl = TextEditingController(
        text: existing?.vipPriceMru != null
            ? existing!.vipPriceMru!.toStringAsFixed(0)
            : '');
    final portionsCtrl = TextEditingController(
        text: existing?.remainingPortions != null
            ? '${existing!.remainingPortions}'
            : '');
    final iconCtrl = TextEditingController(
        text: existing?.icon ?? (initialCombo ? '🍱' : '🍽'));
    final imageCtrl = TextEditingController(text: existing?.imageUrl ?? '');
    const presetPhotos = <String, String>{
      'Thiéboudienne': 'assets/images/menu/resto_thieb.jpg',
      'Méchoui': 'assets/images/menu/resto_mechoui.jpg',
      'Mix Grill': 'assets/images/menu/mix_grill.jpg',
      'Brochettes': 'assets/images/menu/resto_brochettes.jpg',
      'Chawarma': 'assets/images/menu/chawarma.jpg',
      'Poisson': 'assets/images/menu/poisson_braise.jpg',
      'Salade': 'assets/images/menu/salade_fattouch.jpg',
      'Atay': 'assets/images/menu/resto_atay.jpg',
      'Jus Bissap': 'assets/images/menu/jus_bissap.jpg',
      'Dattes': 'assets/images/menu/resto_dattes.jpg',
    };
    String catId = existing?.categoryId ??
        (store.categories.isNotEmpty
            ? store.categories.first.id
            : 'sans-famille');
    final stationItems = store.availableKitchenStations
        .map((s) => DropdownMenuItem<String>(
              value: s.key,
              child: Text(s.label, overflow: TextOverflow.ellipsis),
            ))
        .toList();
    String station = (existing?.kitchenStation ?? 'KITCHEN').toUpperCase();
    if (!stationItems.any((e) => e.value == station)) {
      station = 'KITCHEN';
    }
    bool isTop = existing?.isTop ?? false;
    bool available = existing?.available ?? true;
    bool manualPrice = existing?.manualPrice ?? false;
    bool isCombo = existing?.isCombo ?? initialCombo;
    final modGroups = List<ModifierGroup>.from(existing?.modifiers ?? const []);
    final modNameCtrl = TextEditingController();
    final modPriceCtrl = TextEditingController(text: '0');
    String modGroupLabel =
        isCombo ? 'Étape 1 · Plat Principal' : 'Suppléments';
    bool modRequired = isCombo;
    String modLinkedItemId = '';
    String modStation = '';
    String? err;
    bool isTranslating = false;
    final frFocus = FocusNode();
    final arFocus = FocusNode();
    String lastAutoTranslatedFr = frCtrl.text.trim();
    String lastAutoTranslatedAr = arCtrl.text.trim();

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> runTranslate({
            required String from,
            required String to,
            required bool force,
          }) async {
            if (isTranslating) return;
            final srcText =
                (from == 'fr' ? frCtrl.text : arCtrl.text).trim();
            final dstCtrl = to == 'ar' ? arCtrl : frCtrl;
            if (srcText.isEmpty) return;
            if (!force && dstCtrl.text.trim().isNotEmpty) return;
            if (from == 'fr' && !force && srcText == lastAutoTranslatedFr) {
              return;
            }
            if (from == 'ar' && !force && srcText == lastAutoTranslatedAr) {
              return;
            }
            setD(() => isTranslating = true);
            final translated = await store.translateMenuText(
              srcText,
              sourceLang: from,
              targetLang: to,
            );
            if (!ctx.mounted) return;
            setD(() {
              isTranslating = false;
              if (translated != null && translated.trim().isNotEmpty) {
                dstCtrl.text = translated.trim();
                if (from == 'fr') {
                  lastAutoTranslatedFr = srcText;
                  lastAutoTranslatedAr = translated.trim();
                } else {
                  lastAutoTranslatedAr = srcText;
                  lastAutoTranslatedFr = translated.trim();
                }
              }
            });
          }

          return AlertDialog(
          title: Row(
            children: [
              Expanded(
                child: Text(existing == null
                    ? (isCombo ? 'Nouvelle Formule / Menu Combo' : 'Nouvel article')
                    : (isCombo ? 'Modifier la Formule Combo' : 'Modifier l’article')),
              ),
              if (isTranslating)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(err!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ),
                  Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: TextField(
                          controller: iconCtrl,
                          textAlign: TextAlign.center,
                          decoration: const InputDecoration(labelText: 'Icône'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Focus(
                          onFocusChange: (hasFocus) {
                            if (!hasFocus &&
                                frCtrl.text.trim().isNotEmpty &&
                                arCtrl.text.trim().isEmpty) {
                              runTranslate(from: 'fr', to: 'ar', force: false);
                            }
                          },
                          child: TextField(
                            key: const Key('dish_name_fr_input'),
                            controller: frCtrl,
                            focusNode: frFocus,
                            textInputAction: TextInputAction.next,
                            onSubmitted: (_) {
                              runTranslate(from: 'fr', to: 'ar', force: false);
                              arFocus.requestFocus();
                            },
                            decoration: InputDecoration(
                              labelText: 'Nom (Français) *',
                              suffixIcon: Tooltip(
                                message: 'Traduire IA → Arabe',
                                child: IconButton(
                                  icon: const Icon(Icons.auto_awesome_rounded,
                                      size: 18),
                                  onPressed: isTranslating
                                      ? null
                                      : () => runTranslate(
                                          from: 'fr', to: 'ar', force: true),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Focus(
                    onFocusChange: (hasFocus) {
                      if (!hasFocus &&
                          arCtrl.text.trim().isNotEmpty &&
                          frCtrl.text.trim().isEmpty) {
                        runTranslate(from: 'ar', to: 'fr', force: false);
                      }
                    },
                    child: TextField(
                      key: const Key('dish_name_ar_input'),
                      controller: arCtrl,
                      focusNode: arFocus,
                      textDirection: TextDirection.rtl,
                      textInputAction: TextInputAction.next,
                      onSubmitted: (_) {
                        runTranslate(from: 'ar', to: 'fr', force: false);
                      },
                      decoration: InputDecoration(
                        labelText: 'Nom (Arabe / عربي) — Auto-traduction IA',
                        suffixIcon: Tooltip(
                          message: 'Traduire IA → Français',
                          child: IconButton(
                            icon: const Icon(Icons.translate_rounded, size: 18),
                            onPressed: isTranslating
                                ? null
                                : () => runTranslate(
                                    from: 'ar', to: 'fr', force: true),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('dish_price_input'),
                          controller: priceCtrl,
                          keyboardType: TextInputType.number,
                          onTap: () => showTouchNumpad(
                            context: ctx,
                            controller: priceCtrl,
                            title: 'Prix de l’article (MRU)',
                            showQuickBills: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Prix (MRU) *',
                            suffixText: 'MRU',
                            suffixIcon: Icon(Icons.dialpad_rounded, size: 19),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const Key('dish_station_dropdown'),
                          initialValue: station,
                          decoration: const InputDecoration(
                              labelText: 'Imprimante / Poste de préparation'),
                          items: stationItems,
                          onChanged: (v) {
                            if (v != null) setD(() => station = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('dish_selling_price_assistant_btn'),
                      icon: const Icon(Icons.price_check_rounded, size: 17),
                      label: const Text(
                        '💰 Aide Calcul Prix de Vente & Marge (Food Cost / TVA / Multi-Tarifs)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () async {
                        final bomCost = existing != null
                            ? store.computeDishFoodCostMru(existing)
                            : 0.0;
                        final res = await showSellingPriceAssistantDialog(
                          context: ctx,
                          palette: PosPalette.of(ctx),
                          articleName: frCtrl.text.trim().isNotEmpty
                              ? frCtrl.text.trim()
                              : (existing?.nameFr ?? ''),
                          baseCostMru: bomCost > 0
                              ? bomCost
                              : ((double.tryParse(priceCtrl.text.trim()) ?? 0) *
                                  0.30),
                          defaultTvaPercent:
                              store.tvaEnabled ? store.tvaRatePercent : 0.0,
                          isRestoDish: true,
                          allowVipApply: true,
                        );
                        if (res != null) {
                          setD(() {
                            priceCtrl.text =
                                res.retailPriceTtc.toStringAsFixed(0);
                            if (res.applyVip && res.vipPriceTtc != null) {
                              vipPriceCtrl.text =
                                  res.vipPriceTtc!.toStringAsFixed(0);
                            }
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (store.categories.isNotEmpty)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: const Key('dish_category_dropdown'),
                            initialValue:
                                store.categories.any((c) => c.id == catId)
                                    ? catId
                                    : (store.categories.isNotEmpty
                                        ? store.categories.first.id
                                        : null),
                            decoration: const InputDecoration(
                                labelText: 'Famille / Catégorie'),
                            items: store.categories
                                .map((c) => DropdownMenuItem(
                                      value: c.id,
                                      child: Text(
                                          '${c.icon} ${c.label(store.lang)}'),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setD(() => catId = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Ajouter / Renommer des familles',
                          child: OutlinedButton(
                            key: const Key('manage_families_inline_btn'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(44, 48),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            onPressed: () async {
                              final prevIds =
                                  store.categories.map((c) => c.id).toSet();
                              await _openFamiliesManagerDialog();
                              setD(() {
                                final added = store.categories
                                    .where((c) => !prevIds.contains(c.id))
                                    .toList();
                                if (added.isNotEmpty) {
                                  catId = added.last.id;
                                } else if (!store.categories
                                        .any((c) => c.id == catId) &&
                                    store.categories.isNotEmpty) {
                                  catId = store.categories.first.id;
                                }
                              });
                            },
                            child: const Text('...'),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      SizedBox(
                        width: 54,
                        height: 54,
                        child: DishImage(
                          imageUrl: imageCtrl.text.trim(),
                          fallbackIcon: iconCtrl.text.trim(),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: imageCtrl,
                          onChanged: (_) => setD(() {}),
                          decoration: InputDecoration(
                            labelText: 'Photo de l’article (URL, PC ou asset)',
                            hintText: 'https://... ou Parcourir PC',
                            suffixIcon: imageCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 16),
                                    onPressed: () =>
                                        setD(() => imageCtrl.clear()),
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
                            setD(() => imageCtrl.text = picked);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: presetPhotos.entries.map((e) {
                        final selected = imageCtrl.text.trim() == e.value;
                        return ChoiceChip(
                          label: Text(e.key, style: const TextStyle(fontSize: 11)),
                          selected: selected,
                          onSelected: (_) =>
                              setD(() => imageCtrl.text = e.value),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('🍱 Formule / Menu Combo (Multi-étapes)'),
                    subtitle: const Text(
                        'Routage multi-imprimantes Cuisine/Bar & déstockage par choix'),
                    value: isCombo,
                    onChanged: (v) => setD(() {
                      isCombo = v;
                      if (v && iconCtrl.text.trim() == '🍽') {
                        iconCtrl.text = '🍱';
                      }
                    }),
                  ),
                  SwitchListTile(
                    key: const Key('dish_manual_price_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Saisie prix manuel en caisse (MRU)'),
                    subtitle: const Text(
                        'Demande le montant au caissier à chaque ajout'),
                    value: manualPrice,
                    onChanged: (v) => setD(() => manualPrice = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Article vedette (Badge TOP)'),
                    value: isTop,
                    onChanged: (v) => setD(() => isTop = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Disponible en caisse'),
                    value: available,
                    onChanged: (v) => setD(() => available = v),
                  ),
                  const SizedBox(height: 8),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Multi-Prix par Canal & Mode 86 (optionnel)',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: takeawayPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Emporter',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: deliveryPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Livraison',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: vipPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'VIP / Khaima',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: portionsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Portions 86',
                            hintText: '∞',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      isCombo
                          ? 'Étapes du Menu Combo (Plat → Accompagnement → Boisson)'
                          : 'Suppléments & Options (ex: +Fromage, Taille, Sauce)',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          initialValue: modGroupLabel,
                          isDense: true,
                          decoration:
                              const InputDecoration(labelText: 'Étape / Groupe'),
                          items: const [
                            DropdownMenuItem(
                                value: 'Étape 1 · Plat Principal',
                                child: Text('Étape 1 · Plat Principal (Requis)')),
                            DropdownMenuItem(
                                value: 'Étape 2 · Accompagnement',
                                child: Text('Étape 2 · Accompagnement (Requis)')),
                            DropdownMenuItem(
                                value: 'Étape 3 · Boisson',
                                child: Text('Étape 3 · Boisson (Requis)')),
                            DropdownMenuItem(
                                value: 'Étape 4 · Dessert Upsell',
                                child: Text('Étape 4 · Dessert (Optionnel)')),
                            DropdownMenuItem(
                                value: 'Suppléments',
                                child: Text('Suppléments (Multiple)')),
                            DropdownMenuItem(
                                value: 'Taille',
                                child: Text('Taille (Choix unique)')),
                            DropdownMenuItem(
                                value: 'Sauces',
                                child: Text('Sauces (Multiple)')),
                            DropdownMenuItem(
                                value: 'Cuisson',
                                child: Text('Cuisson (Choix unique)')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setD(() {
                              modGroupLabel = v;
                              modRequired = v == 'Taille' ||
                                  v == 'Cuisson' ||
                                  v.startsWith('Étape 1') ||
                                  v.startsWith('Étape 2') ||
                                  v.startsWith('Étape 3');
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  if (isCombo) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: modLinkedItemId,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Lier un article du menu (Stock & Poste)',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('— Saisie libre —'),
                              ),
                              ...store.menuItems
                                  .where((x) => x.id != existing?.id && !x.isCombo)
                                  .map(
                                    (x) => DropdownMenuItem(
                                      value: x.id,
                                      child: Text(
                                        '${x.nameFr} (${x.kitchenStation})',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              setD(() {
                                modLinkedItemId = v;
                                if (v.isNotEmpty) {
                                  final picked = store.menuItems
                                      .where((x) => x.id == v)
                                      .firstOrNull;
                                  if (picked != null) {
                                    modNameCtrl.text = picked.nameFr;
                                    modStation = picked.kitchenStation;
                                  }
                                }
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: modStation,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Imprimante',
                            ),
                            items: [
                              const DropdownMenuItem(
                                  value: '', child: Text('Par défaut')),
                              ...stationItems,
                            ],
                            onChanged: (v) {
                              if (v != null) setD(() => modStation = v);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: const Key('dish_mod_name_input'),
                          controller: modNameCtrl,
                          decoration: InputDecoration(
                            labelText: isCombo
                                ? 'Choix (ex: Shawarma Viande, Coca)'
                                : 'Option (ex: +Mozzarella)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          key: const Key('dish_mod_price_input'),
                          controller: modPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '+ MRU',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        key: const Key('dish_mod_add_btn'),
                        tooltip: 'Ajouter',
                        icon: const Icon(Icons.add_rounded),
                        onPressed: () {
                          final optName = modNameCtrl.text.trim();
                          if (optName.isEmpty) return;
                          final extra =
                              double.tryParse(modPriceCtrl.text.trim()) ?? 0;
                          final isMulti = modGroupLabel == 'Suppléments' ||
                              modGroupLabel == 'Sauces';
                          final groupId =
                              'grp-${modGroupLabel.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}';
                          final newOpt = ModifierOption(
                            id: 'opt-${DateTime.now().millisecondsSinceEpoch % 100000}',
                            nameFr: optName,
                            nameAr: optName,
                            nameEn: optName,
                            extraPriceMru: extra < 0 ? 0 : extra,
                            linkedMenuItemId: modLinkedItemId,
                            kitchenStation: modStation,
                          );
                          setD(() {
                            final gIdx =
                                modGroups.indexWhere((g) => g.id == groupId);
                            if (gIdx != -1) {
                              final g = modGroups[gIdx];
                              modGroups[gIdx] = ModifierGroup(
                                id: g.id,
                                nameFr: g.nameFr,
                                nameAr: g.nameAr,
                                nameEn: g.nameEn,
                                required: g.required,
                                multiSelect: g.multiSelect,
                                options: [...g.options, newOpt],
                              );
                            } else {
                              modGroups.add(
                                ModifierGroup(
                                  id: groupId,
                                  nameFr: modGroupLabel,
                                  nameAr: modGroupLabel,
                                  nameEn: modGroupLabel,
                                  required: modRequired,
                                  multiSelect: isMulti,
                                  options: [newOpt],
                                ),
                              );
                            }
                            modNameCtrl.clear();
                            modPriceCtrl.text = '0';
                            modLinkedItemId = '';
                            modStation = '';
                          });
                        },
                      ),
                    ],
                  ),
                  if (modGroups.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (int gi = 0; gi < modGroups.length; gi++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${modGroups[gi].nameFr} (${modGroups[gi].multiSelect ? 'multiple' : 'unique'})',
                              style: const TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: modGroups[gi].options.map((opt) {
                                final pStr = opt.extraPriceMru > 0
                                    ? ' (+${opt.extraPriceMru.toStringAsFixed(0)} MRU)'
                                    : '';
                                return InputChip(
                                  label: Text('${opt.nameFr}$pStr',
                                      style: const TextStyle(fontSize: 11.5)),
                                  onDeleted: () {
                                    setD(() {
                                      final g = modGroups[gi];
                                      final nextOpts = g.options
                                          .where((o) => o.id != opt.id)
                                          .toList();
                                      if (nextOpts.isEmpty) {
                                        modGroups.removeAt(gi);
                                      } else {
                                        modGroups[gi] = ModifierGroup(
                                          id: g.id,
                                          nameFr: g.nameFr,
                                          nameAr: g.nameAr,
                                          nameEn: g.nameEn,
                                          required: g.required,
                                          multiSelect: g.multiSelect,
                                          options: nextOpts,
                                        );
                                      }
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                          ],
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
            ElevatedButton(
              key: const Key('save_dish_btn'),
              onPressed: () async {
                final price = double.tryParse(priceCtrl.text.trim());
                if (frCtrl.text.trim().isEmpty || price == null || price < 0) {
                  setD(() => err = 'Veuillez saisir un nom et un prix valide.');
                  return;
                }
                final tkPrice = double.tryParse(takeawayPriceCtrl.text.trim());
                final dlPrice = double.tryParse(deliveryPriceCtrl.text.trim());
                final vpPrice = double.tryParse(vipPriceCtrl.text.trim());
                final portVal = portionsCtrl.text.trim().isEmpty
                    ? null
                    : int.tryParse(portionsCtrl.text.trim());
                final res = await store.saveMenuItem(
                  existingId: existing?.id,
                  nameFr: frCtrl.text.trim(),
                  nameAr: arCtrl.text.trim(),
                  categoryId: catId,
                  priceMru: price,
                  kitchenStation: station,
                  iconEmoji: iconCtrl.text.trim().isEmpty
                      ? (isCombo ? '🍱' : '🍽')
                      : iconCtrl.text.trim(),
                  imageUrl: imageCtrl.text.trim(),
                  isTop: isTop,
                  available: available,
                  manualPrice: manualPrice,
                  modifiers: modGroups,
                  isCombo: isCombo,
                  remainingPortions: portVal,
                  clearRemainingPortions: portionsCtrl.text.trim().isEmpty,
                  takeawayPriceMru: tkPrice,
                  clearTakeawayPrice: takeawayPriceCtrl.text.trim().isEmpty,
                  deliveryPriceMru: dlPrice,
                  clearDeliveryPrice: deliveryPriceCtrl.text.trim().isEmpty,
                  vipPriceMru: vpPrice,
                  clearVipPrice: vipPriceCtrl.text.trim().isEmpty,
                );
                if (res != null) {
                  setD(() => err = res);
                  return;
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(store.i18n.t('confirm')),
            ),
          ],
        );
        },
      ),
    );
    frFocus.dispose();
    arFocus.dispose();
    frCtrl.dispose();
    arCtrl.dispose();
    priceCtrl.dispose();
    takeawayPriceCtrl.dispose();
    deliveryPriceCtrl.dispose();
    vipPriceCtrl.dispose();
    portionsCtrl.dispose();
    iconCtrl.dispose();
    imageCtrl.dispose();
    modNameCtrl.dispose();
    modPriceCtrl.dispose();
  }

  Future<void> _openNewIngredientDialog() async {
    final store = widget.store;
    final frCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'kg');
    final stockCtrl = TextEditingController(text: '10');
    final minCtrl = TextEditingController(text: '3');
    final costCtrl = TextEditingController(text: '200');
    String selectedFamilyCode = '';
    String? err;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final stockFamilies =
              StockFamiliesStore.loadFamilies(store.tenantCode);
          if (selectedFamilyCode.isNotEmpty &&
              !stockFamilies.any((f) => f.code == selectedFamilyCode)) {
            selectedFamilyCode = '';
          }
          return AlertDialog(
            title: const Text('Nouvel ingrédient / Marchandise (Stock)'),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 420,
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
                      key: const Key('ing_name_input'),
                      controller: frCtrl,
                      decoration: const InputDecoration(
                          labelText: 'Nom marchandise / ingrédient *'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: selectedFamilyCode,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Famille Marchandise (Code · Désignation)',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem(
                                  value: '', child: Text('— Sans famille —')),
                              for (final f in stockFamilies)
                                DropdownMenuItem(
                                    value: f.code, child: Text(f.displayLabel)),
                            ],
                            onChanged: (v) =>
                                setD(() => selectedFamilyCode = v ?? ''),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Gérer / Créer Familles Marchandises',
                          onPressed: () async {
                            await showStockFamiliesManagerDialog(
                              ctx,
                              store,
                              onChanged: () => setD(() {}),
                            );
                            setD(() {});
                          },
                          icon: const Icon(Icons.add_circle_outline_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: unitCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Unité (kg, L, pièce)'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: costCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Coût achat (MRU)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('ing_purchase_price_assistant_btn'),
                      icon: const Icon(Icons.calculate_rounded, size: 16),
                      label: const Text(
                        '🧮 Aide Calcul Prix d\'Achat (Import / Devises)',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () async {
                        final computed = await showPurchasePriceAssistantDialog(
                          context: ctx,
                          palette: PosPalette.of(ctx),
                          articleName: frCtrl.text.trim(),
                          unitLabel: unitCtrl.text.trim().isEmpty
                              ? 'unité'
                              : unitCtrl.text.trim(),
                          initialUnitCostMru:
                              double.tryParse(costCtrl.text.trim()) ?? 0,
                        );
                        if (computed != null) {
                          setD(() =>
                              costCtrl.text = computed.toStringAsFixed(2));
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: stockCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Stock initial'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: minCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Seuil alerte'),
                        ),
                      ),
                    ],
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
            ElevatedButton(
              key: const Key('save_ing_btn'),
              onPressed: () async {
                final res = await store.addIngredient(
                  nameFr: frCtrl.text.trim(),
                  unit: unitCtrl.text.trim(),
                  currentStock: double.tryParse(stockCtrl.text.trim()) ?? 0,
                  minThreshold: double.tryParse(minCtrl.text.trim()) ?? 0,
                  pmpCostMru: double.tryParse(costCtrl.text.trim()) ?? 0,
                );
                if (res != null) {
                  setD(() => err = res);
                  return;
                }
                if (selectedFamilyCode.isNotEmpty) {
                  final match = store.ingredients.where((ing) =>
                      ing.nameFr.trim().toLowerCase() ==
                      frCtrl.text.trim().toLowerCase());
                  if (match.isNotEmpty) {
                    final created = match.last;
                    StockFamiliesStore.assignIngredient(
                      store.tenantCode,
                      ingredientId: created.id,
                      sku: created.sku,
                      familyCode: selectedFamilyCode,
                    );
                  }
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(store.i18n.t('confirm')),
            ),
          ],
        );
        },
      ),
    );
    frCtrl.dispose();
    unitCtrl.dispose();
    stockCtrl.dispose();
    minCtrl.dispose();
    costCtrl.dispose();
  }

  Future<void> _openRestockDialog(Ingredient ing, {bool adjustMode = false}) async {
    final store = widget.store;
    final qtyCtrl = TextEditingController(
      text: adjustMode ? ing.currentStock.toStringAsFixed(1) : '10',
    );
    final costCtrl = TextEditingController(
      text: ing.pmpCostMru.toStringAsFixed(0),
    );
    final minCtrl = TextEditingController(
      text: ing.minStock.toStringAsFixed(1),
    );

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(adjustMode
            ? 'Ajuster inventaire · ${ing.nameFr}'
            : 'Entrée de stock · ${ing.nameFr}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Stock actuel : ${ing.currentStock.toStringAsFixed(2)} ${ing.unit}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('restock_qty_input'),
              controller: qtyCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: adjustMode
                    ? 'Nouveau stock exact (${ing.unit})'
                    : 'Quantité ajoutée (${ing.unit})',
              ),
            ),
            if (!adjustMode) ...[
              const SizedBox(height: 10),
              TextField(
                controller: costCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Prix d\'achat unitaire (MRU)',
                  helperText: 'Recalcule automatiquement le coût PMP',
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: minCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Seuil d\'alerte minimum (${ing.unit})',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(store.i18n.t('cancel')),
          ),
          ElevatedButton(
            key: const Key('confirm_restock_btn'),
            onPressed: () async {
              final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
              final cost = double.tryParse(costCtrl.text.trim());
              final minT = double.tryParse(minCtrl.text.trim());
              await store.restockIngredient(
                ingredientId: ing.id,
                deltaQty: adjustMode ? null : qty,
                newStock: adjustMode ? qty : null,
                unitCostMru: adjustMode ? null : cost,
                minThreshold: minT,
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: Text(store.i18n.t('confirm')),
          ),
        ],
      ),
    );
    qtyCtrl.dispose();
    costCtrl.dispose();
    minCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final p = FullTekThemes.paletteOf(context);

    if (!_canEdit) {
      return Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_person_rounded, size: 48, color: p.warning),
              const SizedBox(height: 12),
              Text(
                'Gestion Menu & Stock réservée au Gérant / Propriétaire',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: p.textPrimary),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                key: const Key('unlock_menu_stock_btn'),
                onPressed: _requestManagerElevation,
                icon: const Icon(Icons.key_rounded),
                label: const Text('Déverrouiller avec PIN Gérant'),
              ),
            ],
          ),
        ),
      );
    }

    final q = _query.trim().toLowerCase();
    final filteredMenu = store.menuItems.where((m) {
      if (q.isEmpty) return true;
      return m.nameFr.toLowerCase().contains(q) ||
          m.nameAr.contains(q) ||
          m.sku.toLowerCase().contains(q);
    }).toList();

    final stockFamilies = StockFamiliesStore.loadFamilies(store.tenantCode);
    final stockFamMap = StockFamiliesStore.loadAssignments(store.tenantCode);
    final validStockFamCodes = stockFamilies.map((f) => f.code).toSet();
    final effectiveStockFamFilter = (_stockFamilyFilter == 'ALL' ||
            _stockFamilyFilter == 'NONE' ||
            validStockFamCodes.contains(_stockFamilyFilter))
        ? _stockFamilyFilter
        : 'ALL';

    final filteredIngredients = store.ingredients.where((i) {
      final fam = StockFamiliesStore.familyFor(
        store.tenantCode,
        ingredientId: i.id,
        sku: i.sku,
        cachedFamilies: stockFamilies,
        cachedMap: stockFamMap,
      );
      if (effectiveStockFamFilter == 'NONE' && fam != null) return false;
      if (effectiveStockFamFilter != 'ALL' &&
          effectiveStockFamFilter != 'NONE' &&
          fam?.code != effectiveStockFamFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return i.nameFr.toLowerCase().contains(q) ||
          i.nameAr.contains(q) ||
          i.sku.toLowerCase().contains(q) ||
          i.barcode.toLowerCase().contains(q) ||
          (fam != null &&
              (fam.code.toLowerCase().contains(q) ||
                  fam.name.toLowerCase().contains(q)));
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(
                    value: 0,
                    icon: const Icon(Icons.restaurant_menu_rounded, size: 17),
                    label: Text('Menu & Prix (${store.menuItems.length})'),
                  ),
                  ButtonSegment(
                    value: 1,
                    icon: const Icon(Icons.inventory_2_rounded, size: 17),
                    label: Text(
                      'Stock & Achats (${store.ingredients.length})',
                    ),
                  ),
                  ButtonSegment(
                    value: 2,
                    icon: const Icon(Icons.category_rounded, size: 17),
                    label: Text('Familles (${store.categories.length})'),
                  ),
                ],
                selected: {_subTab},
                onSelectionChanged: (s) => setState(() => _subTab = s.first),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: TextField(
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: _subTab == 1
                            ? 'Article, SKU, Code-barres...'
                            : 'Rechercher...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                      ),
                    ),
                  ),
                  if (_subTab == 1) ...[
                    DropdownButton<String>(
                      value: effectiveStockFamFilter,
                      underline: const SizedBox.shrink(),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('🏷️ Toutes familles')),
                        for (final f in stockFamilies)
                          DropdownMenuItem(
                              value: f.code,
                              child: Text('🏷️ ${f.displayLabel}')),
                        const DropdownMenuItem(
                            value: 'NONE', child: Text('— Sans famille')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _stockFamilyFilter = v);
                        }
                      },
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showStockFamiliesManagerDialog(
                        context,
                        store,
                        onChanged: () => setState(() {}),
                      ),
                      icon: const Icon(Icons.category_outlined, size: 16),
                      label: Text(
                          'Familles Marchandises (${stockFamilies.length})'),
                    ),
                  ],
                  OutlinedButton.icon(
                    key: const Key('reset_all_stock_zero_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.warning,
                      side: BorderSide(color: p.warning),
                    ),
                    onPressed: () async {
                      final ok = await _confirmDelete(
                        title: 'Mise à zéro de tout le stock',
                        message:
                            'Voulez-vous remettre à 0 la quantité en stock de tous les ingrédients (${store.ingredients.length} articles) ?\nVos fiches ingrédients et votre menu seront conservés.',
                      );
                      if (!ok) return;
                      store.resetAllStockToZero();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                                '✅ Toutes les quantités en stock ont été remises à zéro (0).'),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.exposure_zero_rounded, size: 17),
                    label: const Text('Mise à zéro Stock'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('open_purge_db_dialog_btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: p.danger,
                      side: BorderSide(color: p.danger),
                    ),
                    onPressed: () => showPurgeDatabaseDialog(context, store),
                    icon: const Icon(Icons.delete_forever_rounded, size: 17),
                    label: const Text('Purge Totale / Options'),
                  ),
                  if (_subTab == 0)
                    OutlinedButton.icon(
                      key: const Key('add_combo_btn'),
                      onPressed: () => _openDishDialog(initialCombo: true),
                      icon: const Icon(Icons.layers_rounded, size: 17),
                      label: const Text('Nouvelle Formule / Combo'),
                    ),
                  ElevatedButton.icon(
                    key: Key(_subTab == 0
                        ? 'add_dish_btn'
                        : _subTab == 1
                            ? 'add_ing_btn'
                            : 'add_family_btn'),
                    onPressed: _subTab == 0
                        ? () => _openDishDialog()
                        : _subTab == 1
                            ? _openNewIngredientDialog
                            : () => _openCategoryDialog(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(_subTab == 0
                        ? 'Nouvel article'
                        : _subTab == 1
                            ? 'Nouvel ingrédient'
                            : 'Nouvelle famille'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _subTab == 0
                ? _buildMenuList(filteredMenu, store, p)
                : _subTab == 1
                    ? _buildIngredientsList(filteredIngredients, store, p)
                    : _buildCategoriesList(store, p),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoriesList(PosStore store, PosPalette p) {
    final q = _query.trim().toLowerCase();
    final cats = store.categories.where((c) {
      if (q.isEmpty) return true;
      return c.nameFr.toLowerCase().contains(q) || c.nameAr.contains(q);
    }).toList();
    return ListView.separated(
      itemCount: cats.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final c = cats[idx];
        final isDefault = c.id == 'sans-famille';
        final count = store.menuItems.where((m) => m.categoryId == c.id).length;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Text(c.icon, style: const TextStyle(fontSize: 24)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.label(store.lang),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    Text(
                      '$count article(s)${isDefault ? ' • Famille par défaut' : ''}',
                      style: TextStyle(color: p.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Monter la famille',
                onPressed: idx == 0
                    ? null
                    : () => store.moveCategoryOrder(c.id, -1),
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
              ),
              IconButton(
                tooltip: 'Descendre la famille',
                onPressed: idx >= cats.length - 1
                    ? null
                    : () => store.moveCategoryOrder(c.id, 1),
                icon: const Icon(Icons.arrow_downward_rounded, size: 18),
              ),
              IconButton(
                key: Key('edit_family_${c.id}'),
                tooltip: 'Renommer',
                onPressed: () => _openCategoryDialog(existing: c),
                icon: const Icon(Icons.edit_outlined),
              ),
              if (!isDefault)
                IconButton(
                  key: Key('delete_family_${c.id}'),
                  tooltip: 'Supprimer',
                  onPressed: () async {
                    final confirmed = await _confirmDelete(
                      title: 'Supprimer la famille',
                      message:
                          'Voulez-vous vraiment supprimer la famille « ${c.nameFr} » ?\nLes plats associés seront déplacés dans « Sans famille ».',
                    );
                    if (!confirmed) return;
                    final err = await store.deleteCategory(c.id);
                    if (err != null && mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: Colors.redAccent,
                          content: Text(err),
                        ),
                      );
                    }
                  },
                  icon: Icon(Icons.delete_outline_rounded, color: p.danger),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMenuList(List<MenuItem> items, PosStore store, PosPalette p) {
    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final m = items[idx];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: m.available ? p.border : p.danger),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: DishImage(
                  imageUrl: m.imageUrl,
                  fallbackIcon: m.icon,
                  borderRadius: BorderRadius.circular(10),
                  backgroundColor: p.surfaceAlt,
                  fallbackFontSize: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${m.nameFr}  ·  ${m.nameAr}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: p.textPrimary,
                          ),
                        ),
                        if (m.isCombo)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '🍱 COMBO (${m.modifiers.length} étapes)',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: p.accent,
                              ),
                            ),
                          ),
                        if (m.remainingPortions != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (m.remainingPortions! <= 3
                                      ? p.danger
                                      : p.warning)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              m.remainingPortions! <= 0
                                  ? '🚫 86 ÉPUISÉ'
                                  : '🔢 ${m.remainingPortions} rest.',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: m.remainingPortions! <= 3
                                    ? p.danger
                                    : p.warning,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      '${m.kitchenStation} · SKU: ${m.sku}${m.hasChannelPricing ? ' · Multi-Prix' : ''}',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              Text(
                '${m.priceMru.toStringAsFixed(0)} MRU',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: p.primary,
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Mettre tout en haut (Favori)',
                onPressed: () => store.moveMenuItemOrder(m.id, toTop: true),
                icon: Icon(Icons.vertical_align_top_rounded,
                    color: p.accent, size: 18),
              ),
              IconButton(
                tooltip: 'Monter dans la famille',
                onPressed: () => store.moveMenuItemOrder(m.id, delta: -1),
                icon: Icon(Icons.arrow_upward_rounded,
                    color: p.textMuted, size: 18),
              ),
              IconButton(
                tooltip: 'Descendre dans la famille',
                onPressed: () => store.moveMenuItemOrder(m.id, delta: 1),
                icon: Icon(Icons.arrow_downward_rounded,
                    color: p.textMuted, size: 18),
              ),
              IconButton(
                key: Key('portion86_dish_${m.id}'),
                tooltip: 'Mode 86 · Compteur de portions',
                onPressed: () => _openPortionCounterDialog(m),
                icon: Icon(
                  Icons.pin_outlined,
                  color: m.remainingPortions != null ? p.warning : p.textMuted,
                  size: 19,
                ),
              ),
              Switch(
                value: m.available && !m.isOutOfStock,
                onChanged: (v) =>
                    store.toggleItemAvailability(m.id, available: v),
              ),
              IconButton(
                key: Key('edit_dish_${m.id}'),
                tooltip: 'Modifier',
                onPressed: () => _openDishDialog(existing: m),
                icon: Icon(Icons.edit_rounded, color: p.textPrimary, size: 19),
              ),
              IconButton(
                key: Key('delete_dish_${m.id}'),
                tooltip: 'Supprimer',
                onPressed: () async {
                  final confirmed = await _confirmDelete(
                    title: 'Supprimer l\'article',
                    message:
                        'Voulez-vous vraiment supprimer « ${m.nameFr} » (${m.priceMru.toStringAsFixed(0)} MRU) ?\nCette action est irréversible.',
                  );
                  if (!confirmed) return;
                  final ok = await store.deleteMenuItem(m.id);
                  if (!ok && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: Colors.redAccent,
                        content: Text(
                          store.lastDeleteError ??
                              'Suppression refusée : article déjà mouvementé.',
                        ),
                      ),
                    );
                  }
                },
                icon: Icon(Icons.delete_outline_rounded,
                    color: p.danger, size: 19),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildIngredientsList(
      List<Ingredient> list, PosStore store, PosPalette p) {
    final stockFamilies = StockFamiliesStore.loadFamilies(store.tenantCode);
    final stockFamMap = StockFamiliesStore.loadAssignments(store.tenantCode);
    return ListView.separated(
      itemCount: list.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, idx) {
        final ing = list[idx];
        final low = ing.isLowStock;
        final fam = StockFamiliesStore.familyFor(
          store.tenantCode,
          ingredientId: ing.id,
          sku: ing.sku,
          cachedFamilies: stockFamilies,
          cachedMap: stockFamMap,
        );
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: low ? p.danger : p.border),
          ),
          child: Row(
            children: [
              Icon(
                low ? Icons.warning_amber_rounded : Icons.inventory_2_rounded,
                color: low ? p.danger : p.success,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${ing.nameFr}  ·  ${ing.nameAr}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: p.textPrimary,
                          ),
                        ),
                        if (fam != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.indigo.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                  color: Colors.indigo.withValues(alpha: 0.35)),
                            ),
                            child: Text(
                              fam.displayLabel,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.indigo,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      'SKU: ${ing.sku}${ing.barcode.isNotEmpty ? ' · CB: ${ing.barcode}' : ''} · Seuil min: ${ing.minStock.toStringAsFixed(1)} ${ing.unit} · Coût PMP: ${ing.pmpCostMru.toStringAsFixed(0)} MRU/${ing.unit}',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (low ? p.danger : p.success).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${ing.currentStock.toStringAsFixed(2)} ${ing.unit}',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    color: low ? p.danger : p.success,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                key: Key('restock_ing_${ing.id}'),
                onPressed: () => _openRestockDialog(ing, adjustMode: false),
                icon: const Icon(Icons.add_box_rounded, size: 16),
                label: const Text('+ Entrée'),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                key: Key('adjust_ing_${ing.id}'),
                onPressed: () => _openRestockDialog(ing, adjustMode: true),
                child: const Text('Ajuster'),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showPurgeDatabaseDialog(
    BuildContext context, PosStore store) async {
  final p = FullTekThemes.paletteOf(context);
  bool purgeSales = true;
  bool zeroStock = true;
  bool purgePurchasesExpenses = false;
  bool purgeTreasury = true;
  bool purgePayroll = false;
  bool purgeEmployees = false;
  bool purgeAccounting = false;
  bool purgeParkingKids = false;
  bool purgeClients = false;
  bool purgeSuppliers = false;
  bool purgeCatalog = false;
  final pinCtrl = TextEditingController();
  String? err;
  bool busy = false;

  await showDialog<void>(
    context: context,
      barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        backgroundColor: p.surface,
        title: Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: p.danger, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                store.lang == 'ar'
                    ? 'تنظيف قاعدة البيانات (كلي أو حسب الاختيار)'
                    : 'Purge Base de Données (Totale ou avec Options)',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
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
                  store.lang == 'ar'
                      ? 'اختر العناصر المراد تصفيرها، واترك غير المحددة للاحتفاظ بها (مثل المواد والزبناء والموردين):'
                      : 'Cochez les éléments à vider / remettre à zéro. Décochez ce que vous souhaitez conserver (ex: garder le catalogue d\'articles, les clients ou les fournisseurs) :',
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      key: const Key('purge_preset_sales_stock_btn'),
                      label: Text(
                        store.lang == 'ar'
                            ? '🧹 المبيعات + المخزون (الاحتفاظ بالمواد والزبناء والموردين)'
                            : '🧹 Ventes + Stock (Garder Articles, Clients & Fournisseurs)',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () => setD(() {
                        purgeSales = true;
                        zeroStock = true;
                        purgePurchasesExpenses = false;
                        purgeTreasury = true;
                        purgePayroll = false;
                        purgeEmployees = false;
                        purgeAccounting = false;
                        purgeParkingKids = true;
                        purgeClients = false;
                        purgeSuppliers = false;
                        purgeCatalog = false;
                      }),
                    ),
                    ActionChip(
                      key: const Key('purge_preset_total_btn'),
                      backgroundColor: p.danger.withValues(alpha: 0.14),
                      side: BorderSide(color: p.danger),
                      label: Text(
                        store.lang == 'ar'
                            ? '⚠️ تحديد الكل (مسح كلي)'
                            : '⚠️ Tout cocher (Purge Totale)',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: p.danger),
                      ),
                      onPressed: () => setD(() {
                        purgeSales = true;
                        zeroStock = true;
                        purgePurchasesExpenses = true;
                        purgeTreasury = true;
                        purgePayroll = true;
                        purgeEmployees = true;
                        purgeAccounting = true;
                        purgeParkingKids = true;
                        purgeClients = true;
                        purgeSuppliers = true;
                        purgeCatalog = true;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('purge_opt_sales'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeSales,
                  onChanged: (v) => setD(() => purgeSales = v ?? false),
                  title: const Text(
                    'Ventes, Tickets, Clôtures Z, Offerts & Journal d\'Audit',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_zero_stock'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: zeroStock,
                  onChanged: (v) => setD(() => zeroStock = v ?? false),
                  title: const Text(
                    'Mise à zéro des quantités en Stock (conserve les fiches ingrédients)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_purchases'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgePurchasesExpenses,
                  onChanged: (v) =>
                      setD(() => purgePurchasesExpenses = v ?? false),
                  title: const Text(
                    'Achats, Charges, Factures B2B & Pertes Stock',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_treasury'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeTreasury,
                  onChanged: (v) => setD(() => purgeTreasury = v ?? false),
                  title: const Text(
                    'Trésorerie, Portefeuilles & Règlements Tiers (411 / 401)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_payroll'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgePayroll,
                  onChanged: (v) => setD(() => purgePayroll = v ?? false),
                  title: Text(
                    store.lang == 'ar'
                        ? 'الأجور والسلفات والقروض (421) — الاحتفاظ ببطاقات الموظفين'
                        : 'Paie, Avances & Prêts Employés (421) — conserve les fiches employés',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_employees'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeEmployees,
                  onChanged: (v) => setD(() => purgeEmployees = v ?? false),
                  title: Text(
                    store.lang == 'ar'
                        ? 'بطاقات وحسابات الموظفين 421 (إلغاء التحديد = الاحتفاظ بالموظفين)'
                        : 'Fiches Employés & Comptes Salariés 421 (décoché = garder les employés)',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: purgeEmployees ? p.danger : p.textPrimary),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_accounting'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeAccounting,
                  onChanged: (v) => setD(() => purgeAccounting = v ?? false),
                  title: Text(
                    store.lang == 'ar'
                        ? 'المحاسبة (رأس المال، الأصول والإهلاك، ومرتجعات الموردين)'
                        : 'Comptabilité (Capital, Immobilisations/Amortissements & Retours)',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_parking_kids'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeParkingKids,
                  onChanged: (v) => setD(() => purgeParkingKids = v ?? false),
                  title: Text(
                    store.lang == 'ar'
                        ? 'موقف السيارات والألعاب (التذاكر والجلسات)'
                        : 'Parking & Parc d’Attractions (Tickets & Sessions)',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_clients'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeClients,
                  onChanged: (v) => setD(() => purgeClients = v ?? false),
                  title: const Text(
                    'Clients Karni & Cartes Privilège (décoché = garder les clients)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_suppliers'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeSuppliers,
                  onChanged: (v) => setD(() => purgeSuppliers = v ?? false),
                  title: const Text(
                    'Fournisseurs (décoché = garder les fournisseurs)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
                CheckboxListTile(
                  key: const Key('purge_opt_catalog'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: purgeCatalog,
                  onChanged: (v) => setD(() => purgeCatalog = v ?? false),
                  title: Text(
                    'Catalogue Articles & Familles (décoché = garder votre menu)',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: purgeCatalog ? p.danger : p.textPrimary),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('purge_manager_pin_input'),
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Code PIN Gérant / Propriétaire *',
                    prefixIcon: const Icon(Icons.vpn_key_outlined),
                    errorText: err,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(ctx).pop(),
            child: Text(store.i18n.t('cancel')),
          ),
          ElevatedButton.icon(
            key: const Key('confirm_purge_db_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: p.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: busy
                ? null
                : () async {
                    final mgr = store.verifyManagerPin(pinCtrl.text.trim());
                    if (mgr == null &&
                        store.currentStaff?.role != PosRole.owner) {
                      setD(() => err = 'Code PIN Gérant/Propriétaire requis.');
                      return;
                    }
                    setD(() {
                      busy = true;
                      err = null;
                    });
                    await store.purgeDatabaseWithOptions(
                      purgeSales: purgeSales,
                      zeroStock: zeroStock,
                      purgePurchasesExpenses: purgePurchasesExpenses,
                      purgeTreasury: purgeTreasury,
                      purgePayroll: purgePayroll,
                      purgeEmployees: purgeEmployees,
                      purgeAccounting: purgeAccounting,
                      purgeParkingKids: purgeParkingKids,
                      purgeClients: purgeClients,
                      purgeSuppliers: purgeSuppliers,
                      purgeCatalog: purgeCatalog,
                    );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              '✅ Purge exécutée avec succès selon les options choisies.'),
                        ),
                      );
                    }
                  },
            icon: const Icon(Icons.delete_forever_rounded, size: 18),
            label: Text(busy ? 'Purge en cours...' : 'Exécuter la Purge'),
          ),
        ],
      ),
    ),
  );
  pinCtrl.dispose();
}
