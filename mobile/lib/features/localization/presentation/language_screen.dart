import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../application/locale_controller.dart';
import '../supported_languages.dart';

/// Lists every language in [supportedLanguages] (each in its own script) plus
/// "System default". Choosing one applies at once, is remembered on the device,
/// and is saved to the account.
class LanguageScreen extends ConsumerWidget {
  const LanguageScreen({super.key});

  Future<void> _choose(BuildContext context, WidgetRef ref, String? code) async {
    final result = await ref.read(localeControllerProvider.notifier).select(code);
    if (!context.mounted) return;
    if (result == LanguageChange.savedLocallyOnly) {
      AppMessages.error(context, context.l10n.languageSyncFailed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final selected = ref.watch(localeControllerProvider)?.languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.languageTitle)),
      body: RadioGroup<String?>(
        groupValue: selected,
        onChanged: (code) => _choose(context, ref, code),
        child: ListView(
          padding: AppSpacing.screenPadding,
          children: [
            Card(
              child: Column(
                children: [
                  RadioListTile<String?>(
                    key: const Key('language-system'),
                    value: null,
                    title: Text(l10n.languageSystem),
                    subtitle: Text(l10n.languageSystemHint),
                  ),
                  for (final language in supportedLanguages)
                    RadioListTile<String?>(
                      key: Key('language-${language.code}'),
                      value: language.code,
                      title: Text(language.nativeName),
                      subtitle: language.nativeName == language.englishName
                          ? null
                          : Text(language.englishName),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
