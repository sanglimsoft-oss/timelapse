import 'package:flutter/widgets.dart';

/// Picks the English or Korean text for the current locale.
extension Strings on BuildContext {
  String t(String en, String ko) =>
      Localizations.localeOf(this).languageCode == 'ko' ? ko : en;
}

String clock(Duration d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

String size(int bytes) => bytes >= 1000000000
    ? '${(bytes / 1e9).toStringAsFixed(1)} GB'
    : '${(bytes / 1e6).round()} MB';
