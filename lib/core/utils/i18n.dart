import 'package:flutter/widgets.dart';

/// Tiny bilingual helper. Depends on the Localizations widget, so any widget using it
/// is rebuilt automatically when the language is switched.
String tr(BuildContext c, String en, String ar) =>
    Localizations.localeOf(c).languageCode == 'ar' ? ar : en;
