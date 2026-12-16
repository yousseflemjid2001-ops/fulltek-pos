import 'package:flutter/material.dart';
import '../services/export_helper.dart';
import '../services/menu_ai_design.dart';
import '../state/pos_store.dart';
import '../theme/fulltek_themes.dart';

/// Studio Design Menu IA (Niveau 1) — permet à chaque restaurant de créer son
/// propre design de Menu QR en ligne & Menu Papier PDF (A4 / A5) à l'aide de l'IA.
class MenuAiDesignStudioView extends StatefulWidget {
  final PosStore store;
  const MenuAiDesignStudioView({super.key, required this.store});

  @override
  State<MenuAiDesignStudioView> createState() => _MenuAiDesignStudioViewState();
}

class _MenuAiDesignStudioViewState extends State<MenuAiDesignStudioView> {
  late MenuAiDesignConfig _draft;
  late final TextEditingController _promptCtrl;
  late final TextEditingController _taglineFrCtrl;
  late final TextEditingController _taglineArCtrl;
  late final TextEditingController _badgeCtrl;
  bool _generating = false;
  bool _publishing = false;

  static const _primarySwatches = [
    '#10B981',
    '#D4AF37',
    '#F97316',
    '#C81E1E',
    '#0369A1',
    '#7C3AED',
    '#BE185D',
    '#78350F',
  ];

  static const _accentSwatches = [
    '#F59E0B',
    '#FDE68A',
    '#10B981',
    '#38BDF8',
    '#FB7185',
    '#A78BFA',
  ];

  @override
  void initState() {
    super.initState();
    _draft = widget.store.loadLocalQrAiDesign();
    _promptCtrl = TextEditingController(text: _draft.prompt);
    _taglineFrCtrl = TextEditingController(text: _draft.taglineFr);
    _taglineArCtrl = TextEditingController(text: _draft.taglineAr);
    _badgeCtrl = TextEditingController(text: _draft.badgeLabel);
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _taglineFrCtrl.dispose();
    _taglineArCtrl.dispose();
    _badgeCtrl.dispose();
    super.dispose();
  }

  void _syncControllersFromDraft() {
    _taglineFrCtrl.text = _draft.taglineFr;
    _taglineArCtrl.text = _draft.taglineAr;
    _badgeCtrl.text = _draft.badgeLabel;
  }

  Future<void> _generateWithAi(String promptText) async {
    final clean = promptText.trim();
    if (clean.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Décrivez d’abord le style souhaité ou cliquez sur une inspiration.'),
        ),
      );
      return;
    }
    setState(() => _generating = true);
    try {
      final generated = await widget.store.generateAiMenuDesign(clean);
      if (!mounted) return;
      setState(() {
        _draft = generated.copyWith(enabled: true, prompt: clean);
        _syncControllersFromDraft();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✨ Design IA « ${_draft.themeName} » généré ! Cliquez sur Publier pour l’appliquer en ligne.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _publishDesign() async {
    setState(() => _publishing = true);
    try {
      final finalDesign = _draft.copyWith(
        enabled: true,
        prompt: _promptCtrl.text.trim(),
        taglineFr: _taglineFrCtrl.text.trim(),
        taglineAr: _taglineArCtrl.text.trim(),
        badgeLabel: _badgeCtrl.text.trim(),
      );
      final ok = await widget.store.saveQrMenuSettings(
        aiDesign: finalDesign,
        welcomeFr: finalDesign.taglineFr.isNotEmpty
            ? finalDesign.taglineFr
            : widget.store.qrWelcomeFr,
        welcomeAr: finalDesign.taglineAr.isNotEmpty
            ? finalDesign.taglineAr
            : widget.store.qrWelcomeAr,
      );
      if (!mounted) return;
      setState(() => _draft = finalDesign);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '✅ Design « ${finalDesign.themeName} » publié sur votre Menu QR en ligne !'
                : '⚠️ Enregistré localement (sera synchronisé dès le retour du Cloud).',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  void _printMenuPdf({required bool a5}) {
    final store = widget.store;
    final currentDesign = _draft.copyWith(
      taglineFr: _taglineFrCtrl.text.trim(),
      taglineAr: _taglineArCtrl.text.trim(),
      badgeLabel: _badgeCtrl.text.trim(),
    );
    final html = MenuAiDesignEngine.buildPrintableMenuHtml(
      design: currentDesign,
      restaurantName:
          store.tenantName.trim().isNotEmpty ? store.tenantName : 'Mon Restaurant',
      phone: store.storePhone,
      address: store.storeAddress,
      qrUrl: store.qrMenuUrl(),
      categories: store.categories,
      items: store.menuItems,
      a5: a5,
    );
    printReportA4Html(
      'Menu ${store.tenantName} (${a5 ? 'A5' : 'A4'} · ${currentDesign.themeName})',
      html,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FullTekThemes.paletteOf(context);
    final store = widget.store;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final controls = _buildControlsPanel(p, store);
        final preview = _buildLivePhonePreview(p, store);
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: SingleChildScrollView(child: controls)),
              const SizedBox(width: 16),
              SizedBox(width: 340, child: SingleChildScrollView(child: preview)),
            ],
          );
        }
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              controls,
              const SizedBox(height: 16),
              Center(child: SizedBox(width: 340, child: preview)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControlsPanel(PosPalette p, PosStore store) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Carte 1 : Prompt IA
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: const Color(0xFF8B5CF6).withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFF0EA5E9)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded,
                        color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Studio Design Menu IA — Créez votre identité unique',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'Décrivez l’ambiance de votre restaurant : l’IA crée vos couleurs, votre mise en page, vos slogans FR/AR et votre carte PDF.',
                          style: TextStyle(fontSize: 11.5, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _promptCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Décrivez le design souhaité (FR / عربي / EN)',
                  hintText:
                      'Ex: Restaurant grillades moderne noir & or avec ambiance luxe, ou Café mauritanien sable & émeraude...',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: MenuAiDesignEngine.quickPrompts.map((preset) {
                  return ActionChip(
                    label: Text(preset.label,
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700)),
                    onPressed: _generating
                        ? null
                        : () {
                            _promptCtrl.text = preset.prompt;
                            _generateWithAi(preset.prompt);
                          },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 12),
                  ),
                  onPressed: _generating
                      ? null
                      : () => _generateWithAi(_promptCtrl.text),
                  icon: _generating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(
                    _generating
                        ? 'Génération IA en cours...'
                        : '✨ Générer le design avec l’IA',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Carte 2 : Ajustements fins
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Personnalisation fine · ${_draft.themeName}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: p.textPrimary,
                    ),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                          value: true,
                          icon: Icon(Icons.dark_mode_rounded, size: 15),
                          label: Text('Sombre')),
                      ButtonSegment(
                          value: false,
                          icon: Icon(Icons.light_mode_rounded, size: 15),
                          label: Text('Clair')),
                    ],
                    selected: {_draft.isDark},
                    onSelectionChanged: (s) {
                      final dark = s.first;
                      setState(() {
                        _draft = _draft.copyWith(
                          isDark: dark,
                          bgHex: dark ? '#090D16' : '#F8FAFC',
                          surfaceHex: dark ? '#131B2E' : '#FFFFFF',
                          textHex: dark ? '#F8FAFC' : '#0F172A',
                          mutedHex: dark ? '#94A3B8' : '#64748B',
                        );
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('Couleur principale : ',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _primarySwatches.map((hex) {
                        final selected =
                            _draft.primaryHex.toUpperCase() == hex;
                        final col = MenuAiDesignConfig.parseHex(
                            hex, const Color(0xFF10B981));
                        return InkWell(
                          onTap: () => setState(
                              () => _draft = _draft.copyWith(primaryHex: hex)),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: col,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? p.textPrimary
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child: selected
                                ? const Icon(Icons.check,
                                    size: 14, color: Colors.white)
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Couleur accent / Or : ',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _accentSwatches.map((hex) {
                        final selected = _draft.accentHex.toUpperCase() == hex;
                        final col = MenuAiDesignConfig.parseHex(
                            hex, const Color(0xFFF59E0B));
                        return InkWell(
                          onTap: () => setState(
                              () => _draft = _draft.copyWith(accentHex: hex)),
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: col,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? p.textPrimary
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _draft.layoutStyle,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Mise en page',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'grid_photos',
                            child: Text('Grille Moderne')),
                        DropdownMenuItem(
                            value: 'classic_2col',
                            child: Text('Carte 2 Colonnes')),
                        DropdownMenuItem(
                            value: 'compact_list',
                            child: Text('Liste Compacte')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(
                              () => _draft = _draft.copyWith(layoutStyle: v));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _draft.fontStyle,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Typographie',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'modern', child: Text('Moderne (Jakarta)')),
                        DropdownMenuItem(
                            value: 'editorial',
                            child: Text('Gastronomique (Serif)')),
                        DropdownMenuItem(
                            value: 'arabic_gold',
                            child: Text('Orientale (Cairo)')),
                        DropdownMenuItem(
                            value: 'street', child: Text('Street / Bold')),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(
                              () => _draft = _draft.copyWith(fontStyle: v));
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _badgeCtrl,
                onChanged: (v) =>
                    setState(() => _draft = _draft.copyWith(badgeLabel: v)),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Badge d’en-tête (ex: Fait Maison · Grillé au Feu)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _taglineFrCtrl,
                      onChanged: (v) => setState(
                          () => _draft = _draft.copyWith(taglineFr: v)),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Slogan Français',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _taglineArCtrl,
                      textDirection: TextDirection.rtl,
                      onChanged: (v) => setState(
                          () => _draft = _draft.copyWith(taglineAr: v)),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'الشعار بالعربية',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                    ),
                    onPressed: _publishing ? null : _publishDesign,
                    icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                    label: Text(
                      _publishing
                          ? 'Publication...'
                          : '💾 Publier sur mon Menu QR en ligne',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _printMenuPdf(a5: false),
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                    label: const Text('🖨️ Menu Papier PDF A4'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _printMenuPdf(a5: true),
                    icon: const Icon(Icons.menu_book_rounded, size: 17),
                    label: const Text('🖨️ Menu Papier A5'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLivePhonePreview(PosPalette p, PosStore store) {
    final d = _draft;
    final sampleCats = store.categories.take(3).toList();
    final sampleItems = store.menuItems.where((i) => i.available).take(4).toList();
    final restName =
        store.tenantName.trim().isNotEmpty ? store.tenantName : 'Mon Restaurant';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: const Color(0xFF334155), width: 3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          color: d.bgColor,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Notch
              Center(
                child: Container(
                  width: 72,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: d.mutedColor.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              // Hero Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: d.surfaceColor,
                  borderRadius: BorderRadius.circular(d.cardRadius),
                  border: Border.all(
                      color: d.primaryColor.withValues(alpha: 0.55), width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: d.primaryColor,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        d.badgeLabel.isEmpty ? 'Menu QR' : d.badgeLabel,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          color: d.isDark
                              ? const Color(0xFF0B1120)
                              : Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      restName,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: d.textColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      d.taglineFr,
                      style: TextStyle(fontSize: 10.5, color: d.mutedColor),
                    ),
                    if (d.taglineAr.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          d.taglineAr,
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: d.accentColor,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Category Pills
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: d.primaryColor,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'Tous',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color:
                            d.isDark ? const Color(0xFF0B1120) : Colors.white,
                      ),
                    ),
                  ),
                  ...sampleCats.map((c) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: d.surfaceColor,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                              color: d.mutedColor.withValues(alpha: 0.25)),
                        ),
                        child: Text(
                          c.nameFr,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: d.textColor,
                          ),
                        ),
                      )),
                ],
              ),
              const SizedBox(height: 10),
              // Sample Dish Cards
              ...sampleItems.map((it) => Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: d.surfaceColor,
                      borderRadius: BorderRadius.circular(d.cardRadius * 0.8),
                      border: Border.all(
                          color: d.mutedColor.withValues(alpha: 0.18)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.nameFr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: d.textColor,
                                ),
                              ),
                              if (it.nameAr.trim().isNotEmpty)
                                Text(
                                  it.nameAr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: d.mutedColor,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: d.primaryColor,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '${it.priceMru.toStringAsFixed(0)} MRU',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              color: d.isDark
                                  ? const Color(0xFF0B1120)
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )),
              const SizedBox(height: 6),
              Center(
                child: Text(
                  'Aperçu en direct · ${d.themeName}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: d.accentColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
