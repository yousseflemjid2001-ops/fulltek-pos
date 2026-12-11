import 'dart:convert';
import 'package:flutter/material.dart';

/// Displays a real dish/product photograph (bundled asset, network URL, or local base64 data URL)
/// with automatic Google Images `imgurl=` unwrapping and graceful fallback.
class DishImage extends StatelessWidget {
  final String imageUrl;
  final String fallbackIcon;
  final BorderRadius borderRadius;
  final Color? backgroundColor;
  final double fallbackFontSize;

  const DishImage({
    super.key,
    required this.imageUrl,
    this.fallbackIcon = '🍽',
    this.borderRadius = BorderRadius.zero,
    this.backgroundColor,
    this.fallbackFontSize = 26,
  });

  @override
  Widget build(BuildContext context) {
    var trimmed = imageUrl.trim();
    if (trimmed.contains('google.') && trimmed.contains('imgurl=')) {
      final extracted = Uri.tryParse(trimmed)?.queryParameters['imgurl'];
      if (extracted != null && extracted.trim().isNotEmpty) {
        trimmed = extracted.trim();
      }
    }

    Widget fallback() => Container(
          color: backgroundColor ?? const Color(0xFF1E293B),
          alignment: Alignment.center,
          child: Text(
            fallbackIcon.isEmpty ? '🍽' : fallbackIcon,
            style: TextStyle(fontSize: fallbackFontSize),
          ),
        );

    Widget child;
    if (trimmed.isEmpty) {
      child = fallback();
    } else if (trimmed.startsWith('data:image/') &&
        trimmed.contains('base64,')) {
      try {
        final bytes = base64Decode(trimmed.split('base64,').last);
        child = Image.memory(
          bytes,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, _, _) => fallback(),
        );
      } catch (_) {
        child = fallback();
      }
    } else if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('data:')) {
      child = Image.network(
        trimmed,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => fallback(),
      );
    } else {
      child = Image.asset(
        trimmed,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => fallback(),
      );
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: child,
    );
  }
}
