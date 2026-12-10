import 'package:flutter/material.dart';

/// Luxury 5-Star Hotel Modal Dialog Shell (Mews / OPERA Cloud style).
/// Guarantees:
/// - Generous breathing room, crisp header with close button,
/// - Smooth scrollable body that NEVER clips the last field,
/// - Consistent Deep Navy (#0E1A2F) & Champagne Gold (#D4AF37) design tokens.
class HotelDialogShell extends StatelessWidget {
  static const navySurface = Color(0xFF0E1A2F);
  static const navyField = Color(0xFF152540);
  static const navyBorder = Color(0xFF2B3F60);
  static const gold = Color(0xFFD4AF37);
  static const inkDark = Color(0xFF091326);

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final double maxWidth;
  final Widget child;
  final List<Widget> actions;

  const HotelDialogShell({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.maxWidth = 660,
    required this.child,
    required this.actions,
  });

  /// Shared ThemeData overlay for the entire Hotel workspace & its dialogs.
  static ThemeData hotelThemeFrom(ThemeData base) {
    final isDark = base.brightness == Brightness.dark;
    final surface = isDark ? navySurface : Colors.white;
    final fieldFill = isDark ? navyField : const Color(0xFFF8FAFC);
    final borderCol = isDark ? navyBorder : const Color(0xFFCBD5E1);
    final textCol = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final mutedCol = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamilyFallback: const ['NotoSansArabic'],
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamilyFallback: const ['NotoSansArabic'],
      ),
      colorScheme: base.colorScheme.copyWith(
        primary: gold,
        onPrimary: inkDark,
        secondary: const Color(0xFF0D9488),
        surface: surface,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: gold.withValues(alpha: isDark ? 0.30 : 0.45)),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fieldFill,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        labelStyle: TextStyle(
          color: mutedCol,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        floatingLabelStyle: TextStyle(
          color: isDark ? gold : const Color(0xFF9A7B1E),
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
        ),
        hintStyle: TextStyle(color: mutedCol.withValues(alpha: 0.75), fontSize: 12.5),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderCol, width: 1.1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: gold, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.3),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.redAccent, width: 1.6),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        selectedColor: gold.withValues(alpha: isDark ? 0.24 : 0.20),
        checkmarkColor: isDark ? gold : inkDark,
        side: BorderSide(color: borderCol),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        labelStyle: TextStyle(
          color: textCol,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: inkDark,
          textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textCol,
          side: BorderSide(color: borderCol),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? navySurface : Colors.white;
    final border = isDark ? navyBorder : const Color(0xFFE2E8F0);
    final accent = iconColor ?? gold;
    final maxH = MediaQuery.of(context).size.height * 0.88;

    return Dialog(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: gold.withValues(alpha: isDark ? 0.34 : 0.45)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(22, 18, 16, 16),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: border)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: accent.withValues(alpha: 0.4)),
                    ),
                    child: Icon(icon, color: accent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fermer',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),

            // Scrollable Content with guaranteed bottom breathing room
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                child: child,
              ),
            ),

            // Footer Actions Bar
            Container(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 16),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: border)),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Clean uppercase section divider inside Hotel forms.
class HotelFormSectionLabel extends StatelessWidget {
  final String text;
  const HotelFormSectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Row(
        children: [
          Text(
            text.toUpperCase(),
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
              color: HotelDialogShell.gold,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Divider(
              height: 1,
              color: HotelDialogShell.gold.withValues(alpha: 0.22),
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean card toggle replacing awkward multi-line CheckboxListTiles.
class HotelOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final IconData? icon;

  const HotelOptionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = value
        ? HotelDialogShell.gold.withValues(alpha: isDark ? 0.14 : 0.10)
        : (isDark ? HotelDialogShell.navyField : const Color(0xFFF8FAFC));
    final border = value
        ? HotelDialogShell.gold.withValues(alpha: 0.6)
        : (isDark ? HotelDialogShell.navyBorder : const Color(0xFFCBD5E1));

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon,
                  size: 18,
                  color: value ? HotelDialogShell.gold : Colors.blueGrey),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch(
              value: value,
              activeColor: HotelDialogShell.gold,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}
