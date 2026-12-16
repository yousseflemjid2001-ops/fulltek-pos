import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/pos_models.dart';
import '../widgets/qr_code_widget.dart';

/// Configuration de Design Menu générée par IA et personnalisable par chaque restaurant.
class MenuAiDesignConfig {
  final bool enabled;
  final String themeName;
  final String prompt;
  final bool isDark;
  final String bgHex;
  final String surfaceHex;
  final String primaryHex;
  final String accentHex;
  final String textHex;
  final String mutedHex;
  final String fontStyle; // 'modern' | 'editorial' | 'arabic_gold' | 'street'
  final String layoutStyle; // 'grid_photos' | 'classic_2col' | 'compact_list'
  final double cardRadius;
  final String taglineFr;
  final String taglineAr;
  final String badgeLabel;

  const MenuAiDesignConfig({
    this.enabled = false,
    this.themeName = 'Full·Tek Prestige',
    this.prompt = '',
    this.isDark = true,
    this.bgHex = '#070B14',
    this.surfaceHex = '#10182B',
    this.primaryHex = '#10B981',
    this.accentHex = '#F59E0B',
    this.textHex = '#F8FAFC',
    this.mutedHex = '#94A3B8',
    this.fontStyle = 'modern',
    this.layoutStyle = 'grid_photos',
    this.cardRadius = 16,
    this.taglineFr = 'Savourez le meilleur, préparé frais à la commande.',
    this.taglineAr = 'تذوقوا أشهى الأطباق المحضّرة طازجة عند الطلب.',
    this.badgeLabel = 'Fait Maison · Frais du Jour',
  });

  static Color parseHex(String hex, Color fallback) {
    try {
      final clean = hex.trim().replaceAll('#', '');
      if (clean.length == 6) {
        return Color(int.parse('FF$clean', radix: 16));
      }
      if (clean.length == 8) {
        return Color(int.parse(clean, radix: 16));
      }
    } catch (_) {}
    return fallback;
  }

  Color get bgColor => parseHex(bgHex, const Color(0xFF070B14));
  Color get surfaceColor => parseHex(surfaceHex, const Color(0xFF10182B));
  Color get primaryColor => parseHex(primaryHex, const Color(0xFF10B981));
  Color get accentColor => parseHex(accentHex, const Color(0xFFF59E0B));
  Color get textColor => parseHex(textHex, const Color(0xFFF8FAFC));
  Color get mutedColor => parseHex(mutedHex, const Color(0xFF94A3B8));

  MenuAiDesignConfig copyWith({
    bool? enabled,
    String? themeName,
    String? prompt,
    bool? isDark,
    String? bgHex,
    String? surfaceHex,
    String? primaryHex,
    String? accentHex,
    String? textHex,
    String? mutedHex,
    String? fontStyle,
    String? layoutStyle,
    double? cardRadius,
    String? taglineFr,
    String? taglineAr,
    String? badgeLabel,
  }) =>
      MenuAiDesignConfig(
        enabled: enabled ?? this.enabled,
        themeName: themeName ?? this.themeName,
        prompt: prompt ?? this.prompt,
        isDark: isDark ?? this.isDark,
        bgHex: bgHex ?? this.bgHex,
        surfaceHex: surfaceHex ?? this.surfaceHex,
        primaryHex: primaryHex ?? this.primaryHex,
        accentHex: accentHex ?? this.accentHex,
        textHex: textHex ?? this.textHex,
        mutedHex: mutedHex ?? this.mutedHex,
        fontStyle: fontStyle ?? this.fontStyle,
        layoutStyle: layoutStyle ?? this.layoutStyle,
        cardRadius: cardRadius ?? this.cardRadius,
        taglineFr: taglineFr ?? this.taglineFr,
        taglineAr: taglineAr ?? this.taglineAr,
        badgeLabel: badgeLabel ?? this.badgeLabel,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'themeName': themeName,
        'prompt': prompt,
        'isDark': isDark,
        'bgHex': bgHex,
        'surfaceHex': surfaceHex,
        'primaryHex': primaryHex,
        'accentHex': accentHex,
        'textHex': textHex,
        'mutedHex': mutedHex,
        'fontStyle': fontStyle,
        'layoutStyle': layoutStyle,
        'cardRadius': cardRadius,
        'taglineFr': taglineFr,
        'taglineAr': taglineAr,
        'badgeLabel': badgeLabel,
      };

  factory MenuAiDesignConfig.fromJson(Map<String, dynamic> j) =>
      MenuAiDesignConfig(
        enabled: j['enabled'] == true,
        themeName: '${j['themeName'] ?? 'Full·Tek Prestige'}',
        prompt: '${j['prompt'] ?? ''}',
        isDark: j['isDark'] != false,
        bgHex: '${j['bgHex'] ?? '#070B14'}',
        surfaceHex: '${j['surfaceHex'] ?? '#10182B'}',
        primaryHex: '${j['primaryHex'] ?? '#10B981'}',
        accentHex: '${j['accentHex'] ?? '#F59E0B'}',
        textHex: '${j['textHex'] ?? '#F8FAFC'}',
        mutedHex: '${j['mutedHex'] ?? '#94A3B8'}',
        fontStyle: '${j['fontStyle'] ?? 'modern'}',
        layoutStyle: '${j['layoutStyle'] ?? 'grid_photos'}',
        cardRadius: ((j['cardRadius'] ?? 16) as num).toDouble().clamp(6, 28),
        taglineFr:
            '${j['taglineFr'] ?? 'Savourez le meilleur, préparé frais à la commande.'}',
        taglineAr:
            '${j['taglineAr'] ?? 'تذوقوا أشهى الأطباق المحضّرة طازجة عند الطلب.'}',
        badgeLabel: '${j['badgeLabel'] ?? 'Fait Maison · Frais du Jour'}',
      );
}

/// Moteur IA sémantique + générateur de Menu Papier PDF (A4 / A5) avec le design du restaurant.
class MenuAiDesignEngine {
  static const List<({String label, String prompt})> quickPrompts = [
    (
      label: '✨ Luxe Noir & Or',
      prompt: 'Restaurant gastronomique luxe noir et or, carte élégante 2 colonnes, ambiance chic',
    ),
    (
      label: '🌴 Sahara & Émeraude',
      prompt: 'Restaurant mauritanien chaleureux sable et vert émeraude, authentique et premium',
    ),
    (
      label: '🍔 Burger & Grill Moderne',
      prompt: 'Fast-food burger grillades moderne sombre orange feu et charbon, grille photos dynamique',
    ),
    (
      label: '🍕 Pizzeria Italienne',
      prompt: 'Pizzeria trattoria italienne rouge tomate et crème clair, familial et gourmand',
    ),
    (
      label: '☕ Café & Salon de Thé',
      prompt: 'Café artisanal minimaliste beige crème et marron espresso, épuré et moderne',
    ),
    (
      label: '🐟 Poissons & Océan',
      prompt: 'Restaurant fruits de mer et poissons frais bleu océan et blanc lumineux',
    ),
    (
      label: '🧁 Pâtisserie Pastel Chic',
      prompt: 'Pâtisserie glacier chic rose poudré, doré et blanc crème, cartes arrondies',
    ),
  ];

  /// Synthétise un design complet cohérent à partir d'une description libre (FR / AR / EN).
  static MenuAiDesignConfig generateFromPrompt({
    required String prompt,
    required String restaurantName,
  }) {
    final q = prompt.trim().toLowerCase();
    final has = (List<String> keys) => keys.any((k) => q.contains(k));

    // Base defaults
    String themeName = 'Design IA Sur-Mesure';
    bool isDark = true;
    String bgHex = '#0B1120';
    String surfaceHex = '#141E33';
    String primaryHex = '#10B981';
    String accentHex = '#F59E0B';
    String textHex = '#F8FAFC';
    String mutedHex = '#94A3B8';
    String fontStyle = 'modern';
    String layoutStyle = 'grid_photos';
    double cardRadius = 16;
    String taglineFr = 'Bienvenue chez $restaurantName — fraîcheur & goût à chaque plat.';
    String taglineAr = 'مرحباً بكم في $restaurantName — نكهة أصيلة وجودة يومية.';
    String badgeLabel = 'Sélection du Chef';

    if (has(['luxe', 'gastro', 'noir', 'or', 'gold', 'chic', 'prestige', 'فخم', 'ذهبي'])) {
      themeName = 'Luxe Noir & Or';
      isDark = true;
      bgHex = '#09090B';
      surfaceHex = '#16161A';
      primaryHex = '#D4AF37';
      accentHex = '#FDE68A';
      textHex = '#FAFAFA';
      mutedHex = '#A1A1AA';
      fontStyle = 'editorial';
      layoutStyle = 'classic_2col';
      cardRadius = 12;
      taglineFr = 'Une table d’exception signée $restaurantName.';
      taglineAr = 'تجربة طعام فاخرة من توقيع $restaurantName.';
      badgeLabel = 'Carte Signature · Haute Cuisine';
    } else if (has(['mauritan', 'sahara', 'tradition', 'orient', 'arabe', 'émeraude', 'emeraude', 'موريتان', 'تقليدي', 'أخضر'])) {
      themeName = 'Sahara & Émeraude';
      isDark = false;
      bgHex = '#FBF8F1';
      surfaceHex = '#FFFFFF';
      primaryHex = '#047857';
      accentHex = '#C59B27';
      textHex = '#1C1917';
      mutedHex = '#6B6257';
      fontStyle = 'arabic_gold';
      layoutStyle = 'classic_2col';
      cardRadius = 18;
      taglineFr = 'Saveurs authentiques & hospitalité signées $restaurantName.';
      taglineAr = 'أصالة الضيافة وأشهى النكهات لدى $restaurantName.';
      badgeLabel = 'Authentique · Spécialités Maison';
    } else if (has(['burger', 'grill', 'fast', 'tacos', 'shawarma', 'street', 'feu', 'برغر', 'مشاوي'])) {
      themeName = 'Grill & Street Fire';
      isDark = true;
      bgHex = '#111010';
      surfaceHex = '#1E1B1A';
      primaryHex = '#F97316';
      accentHex = '#FACC15';
      textHex = '#FFFBEB';
      mutedHex = '#A8A29E';
      fontStyle = 'street';
      layoutStyle = 'grid_photos';
      cardRadius = 16;
      taglineFr = 'Grillades fumées, burgers généreux & service express.';
      taglineAr = 'برغر ومشاوي طازجة على النار مع خدمة سريعة.';
      badgeLabel = '100% Frais · Grillé à la Flamme';
    } else if (has(['pizza', 'ital', 'trattoria', 'pasta', 'rouge', 'بيتزا', 'أحمر'])) {
      themeName = 'Trattoria Rouge & Crème';
      isDark = false;
      bgHex = '#FFFDF9';
      surfaceHex = '#FFFFFF';
      primaryHex = '#C81E1E';
      accentHex = '#15803D';
      textHex = '#1F1B18';
      mutedHex = '#6B5E57';
      fontStyle = 'editorial';
      layoutStyle = 'grid_photos';
      cardRadius = 14;
      taglineFr = 'Pâte fraîche, cuisson au feu & recettes généreuses.';
      taglineAr = 'عجينة طازجة وصفات إيطالية أصلية ومذاق لا يقاوم.';
      badgeLabel = 'Pâte Fraîche · Cuisson Artisanale';
    } else if (has(['café', 'cafe', 'coffee', 'thé', 'the', 'espresso', 'beige', 'marron', 'قهوة', 'مقهى'])) {
      themeName = 'Café Artisanal Crème';
      isDark = false;
      bgHex = '#F7F3EE';
      surfaceHex = '#FFFFFF';
      primaryHex = '#78350F';
      accentHex = '#D97706';
      textHex = '#291D16';
      mutedHex = '#78685E';
      fontStyle = 'editorial';
      layoutStyle = 'compact_list';
      cardRadius = 16;
      taglineFr = 'Torréfaction fine, pauses gourmandes & moments chaleureux.';
      taglineAr = 'قهوة مختصة وحلويات طازجة لأجمل أوقاتكم.';
      badgeLabel = 'Barista · Torréfaction Fraîche';
    } else if (has(['poisson', 'mer', 'ocean', 'océan', 'bleu', 'seafood', 'سمك', 'بحر', 'أزرق'])) {
      themeName = 'Océan & Fraîcheur Marine';
      isDark = false;
      bgHex = '#F0F7FF';
      surfaceHex = '#FFFFFF';
      primaryHex = '#0369A1';
      accentHex = '#0D9488';
      textHex = '#0F172A';
      mutedHex = '#475569';
      fontStyle = 'modern';
      layoutStyle = 'grid_photos';
      cardRadius = 18;
      taglineFr = 'Pêche du jour, grillades marines & fraîcheur de l’Atlantique.';
      taglineAr = 'صيد اليوم الطازج وأشهى المأكولات البحرية.';
      badgeLabel = 'Pêche du Jour · Atlantique';
    } else if (has(['pâtiss', 'patiss', 'glace', 'glacier', 'dessert', 'rose', 'pastel', 'حلويات', 'وردي'])) {
      themeName = 'Pâtisserie Pastel & Or';
      isDark = false;
      bgHex = '#FFF5F7';
      surfaceHex = '#FFFFFF';
      primaryHex = '#BE185D';
      accentHex = '#D97706';
      textHex = '#2D1622';
      mutedHex = '#835C6E';
      fontStyle = 'editorial';
      layoutStyle = 'grid_photos';
      cardRadius = 22;
      taglineFr = 'Douceurs artisanales, pâtisseries fines & glaces maison.';
      taglineAr = 'حلويات فاخرة ومثلجات منزلية محضّرة بكل شغف.';
      badgeLabel = 'Artisan Pâtissier · Fait Maison';
    }

    // Affinage dynamique selon les mots-clés de thème/mise en page dans le prompt
    if (has(['clair', 'blanc', 'light', 'lumineux', 'فاتح', 'أبيض'])) {
      isDark = false;
      bgHex = '#F8FAFC';
      surfaceHex = '#FFFFFF';
      textHex = '#0F172A';
      mutedHex = '#64748B';
    } else if (has(['sombre', 'dark', 'nuit', 'داكن', 'أسود'])) {
      isDark = true;
      bgHex = '#090D16';
      surfaceHex = '#131B2E';
      textHex = '#F8FAFC';
      mutedHex = '#94A3B8';
    }

    if (has(['vert', 'green', 'أخضر'])) primaryHex = '#10B981';
    if (has(['violet', 'purple', 'بنفسجي'])) primaryHex = '#7C3AED';
    if (has(['liste', 'compact', 'rapide'])) layoutStyle = 'compact_list';
    if (has(['2 colonnes', 'deux colonnes', 'carte'])) layoutStyle = 'classic_2col';
    if (has(['grille', 'photo'])) layoutStyle = 'grid_photos';

    return MenuAiDesignConfig(
      enabled: true,
      themeName: themeName,
      prompt: prompt.trim(),
      isDark: isDark,
      bgHex: bgHex,
      surfaceHex: surfaceHex,
      primaryHex: primaryHex,
      accentHex: accentHex,
      textHex: textHex,
      mutedHex: mutedHex,
      fontStyle: fontStyle,
      layoutStyle: layoutStyle,
      cardRadius: cardRadius,
      taglineFr: taglineFr,
      taglineAr: taglineAr,
      badgeLabel: badgeLabel,
    );
  }

  /// Génère le HTML imprimable (PDF A4 ou A5) de la carte complète du restaurant avec son Design IA + QR Code.
  static String buildPrintableMenuHtml({
    required MenuAiDesignConfig design,
    required String restaurantName,
    required String phone,
    required String address,
    required String qrUrl,
    required List<MenuCategory> categories,
    required List<MenuItem> items,
    bool a5 = false,
  }) {
    const esc = HtmlEscape();
    final pageSize = a5 ? 'A5 portrait' : 'A4 portrait';
    final fontCss = switch (design.fontStyle) {
      'editorial' => "'Georgia', 'Cairo', serif",
      'arabic_gold' => "'Cairo', 'Segoe UI', sans-serif",
      'street' => "'Impact', 'Plus Jakarta Sans', 'Cairo', sans-serif",
      _ => "'Plus Jakarta Sans', 'Cairo', 'Segoe UI', sans-serif",
    };
    final qrSvg = QrCodeEncoder.encode(qrUrl).toSvg(pixelSize: a5 ? 72 : 92, quietZone: 3);
    final colsCss = design.layoutStyle == 'compact_list' ? '1fr' : '1fr 1fr';

    final sectionsHtml = StringBuffer();
    for (final cat in categories) {
      final catItems = items.where((i) => i.categoryId == cat.id && i.available).toList();
      if (catItems.isEmpty) continue;
      sectionsHtml.writeln('''
      <div class="cat-block">
        <div class="cat-title">
          <span>${esc.convert(cat.nameFr)}</span>
          ${cat.nameAr.trim().isNotEmpty ? '<span class="cat-ar">${esc.convert(cat.nameAr)}</span>' : ''}
        </div>
        <div class="items-grid">
          ${catItems.map((it) => '''
          <div class="item-card">
            <div class="item-head">
              <div class="item-name">${esc.convert(it.nameFr)}${it.nameAr.trim().isNotEmpty ? '<div class="item-ar">${esc.convert(it.nameAr)}</div>' : ''}</div>
              <div class="item-price">${it.priceMru.toStringAsFixed(0)} MRU</div>
            </div>
          </div>''').join('')}
        </div>
      </div>''');
    }

    return '''
<style>
  @page { size: $pageSize; margin: ${a5 ? '8mm' : '11mm'}; }
  body { margin: 0; font-family: $fontCss; background: ${design.bgHex}; color: ${design.textHex}; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  .menu-page { background: ${design.bgHex}; color: ${design.textHex}; padding: ${a5 ? '14px' : '22px'}; min-height: 100%; border-radius: ${design.cardRadius.round()}px; }
  .hero { display: flex; justify-content: space-between; align-items: center; gap: 14px; padding: ${a5 ? '14px' : '20px'}; background: ${design.surfaceHex}; border: 2px solid ${design.primaryHex}; border-radius: ${design.cardRadius.round()}px; margin-bottom: 18px; }
  .badge { display: inline-block; background: ${design.primaryHex}; color: ${design.isDark ? '#0B1120' : '#FFFFFF'}; font-size: 10px; font-weight: 900; padding: 3px 10px; border-radius: 99px; letter-spacing: 0.6px; text-transform: uppercase; margin-bottom: 6px; }
  .rest-title { font-size: ${a5 ? '20px' : '26px'}; font-weight: 900; letter-spacing: -0.3px; margin: 0; color: ${design.textHex}; }
  .tagline-fr { font-size: 12px; color: ${design.mutedHex}; margin-top: 4px; }
  .tagline-ar { font-size: 12px; color: ${design.accentHex}; margin-top: 2px; direction: rtl; font-weight: 700; }
  .qr-box { background: #FFFFFF; padding: 6px; border-radius: 10px; text-align: center; flex-shrink: 0; }
  .qr-cap { font-size: 9px; font-weight: 800; color: #0F172A; margin-top: 3px; }
  .cat-block { margin-bottom: 16px; page-break-inside: avoid; }
  .cat-title { display: flex; justify-content: space-between; align-items: baseline; font-size: ${a5 ? '14px' : '16px'}; font-weight: 900; color: ${design.primaryHex}; border-bottom: 2px solid ${design.accentHex}; padding-bottom: 4px; margin-bottom: 10px; text-transform: uppercase; letter-spacing: 0.4px; }
  .cat-ar { font-size: 13px; color: ${design.accentHex}; }
  .items-grid { display: grid; grid-template-columns: $colsCss; gap: 8px; }
  .item-card { background: ${design.surfaceHex}; border: 1px solid ${design.isDark ? 'rgba(255,255,255,0.10)' : 'rgba(15,23,42,0.10)'}; border-radius: ${(design.cardRadius * 0.75).round()}px; padding: 8px 11px; }
  .item-head { display: flex; justify-content: space-between; align-items: center; gap: 8px; }
  .item-name { font-size: ${a5 ? '11.5px' : '12.5px'}; font-weight: 800; color: ${design.textHex}; }
  .item-ar { font-size: 10.5px; color: ${design.mutedHex}; font-weight: 600; margin-top: 1px; }
  .item-price { background: ${design.primaryHex}; color: ${design.isDark ? '#0B1120' : '#FFFFFF'}; font-weight: 900; font-size: 11.5px; padding: 3px 9px; border-radius: 99px; white-space: nowrap; }
  .foot { margin-top: 16px; padding-top: 10px; border-top: 1px dashed ${design.mutedHex}; display: flex; justify-content: space-between; font-size: 10.5px; color: ${design.mutedHex}; }
</style>
<div class="menu-page">
  <div class="hero">
    <div>
      <div class="badge">${esc.convert(design.badgeLabel)}</div>
      <h1 class="rest-title">${esc.convert(restaurantName)}</h1>
      <div class="tagline-fr">${esc.convert(design.taglineFr)}</div>
      <div class="tagline-ar">${esc.convert(design.taglineAr)}</div>
    </div>
    <div class="qr-box">
      $qrSvg
      <div class="qr-cap">Menu QR Live</div>
    </div>
  </div>
  ${sectionsHtml.toString()}
  <div class="foot">
    <span>${esc.convert(restaurantName)}${phone.isNotEmpty ? ' · Tél: ${esc.convert(phone)}' : ''}${address.isNotEmpty ? ' · ${esc.convert(address)}' : ''}</span>
    <span>Design IA · ${esc.convert(design.themeName)}</span>
  </div>
</div>''';
  }
}
