import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/l10n.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../application/theme_controller.dart';

/// Light, dark, or follow the device. The choice applies at once and is remembered.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  Future<void> _select(BuildContext context, WidgetRef ref, ThemeMode? mode) async {
    if (mode == null) return;
    final l10n = context.l10n;
    final result = await ref.read(themeControllerProvider.notifier).select(mode);
    if (result == ThemeChange.savedLocallyOnly && context.mounted) {
      AppMessages.error(context, l10n.appearanceSyncFailed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode = ref.watch(themeControllerProvider);

    Widget option(String key, ThemeMode value, IconData icon, String title, {String? subtitle}) =>
        RadioListTile<ThemeMode>(
          key: Key(key),
          value: value,
          secondary: Icon(icon),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.appearanceTitle)),
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          Card(
            child: RadioGroup<ThemeMode>(
              groupValue: mode,
              onChanged: (value) => _select(context, ref, value),
              child: Column(
                children: [
                  option('theme-light', ThemeMode.light, Icons.light_mode_outlined, l10n.appearanceLight),
                  option('theme-dark', ThemeMode.dark, Icons.dark_mode_outlined, l10n.appearanceDark),
                  option('theme-system', ThemeMode.system, Icons.brightness_auto_outlined,
                      l10n.appearanceSystem, subtitle: l10n.appearanceSystemHint),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
