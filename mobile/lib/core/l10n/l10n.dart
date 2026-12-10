import 'package:flutter/widgets.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../l10n/generated/app_localizations_en.dart';

export '../../l10n/generated/app_localizations.dart';

/// `context.l10n.someKey`: the localized strings for the current locale.
///
/// Falls back to English if no localization delegate is mounted above the
/// context (e.g. a bare widget under test), so a missing delegate can never
/// crash the UI.
extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ?? AppLocalizationsEn();
}
