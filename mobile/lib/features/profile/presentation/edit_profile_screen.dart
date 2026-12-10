import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/providers/providers.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/form_scaffold.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/validators.dart';

/// Edits the user-editable profile fields. Only the full name is exposed here
/// (language has its own screen). Role and other protected fields can't be
/// changed: the backend rejects them.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(
    text: ref.read(authControllerProvider).profile?.fullName ?? '',
  );
  bool _busy = false;
  AppException? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final current = ref.read(authControllerProvider).profile?.fullName?.trim();
    final next = _name.text.trim();
    if (next == current) {
      context.pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).updateProfile(fullName: next);
      if (!mounted) return;
      AppMessages.success(context, context.l10n.profileUpdated);
      context.pop();
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FormScaffold(
      appBar: AppBar(title: Text(l10n.profileEdit)),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              MessageBanner(message: errorText(l10n, _error!)),
              const SizedBox(height: AppSpacing.md),
            ],
            AppTextField(
              controller: _name,
              label: l10n.profileFullName,
              prefixIcon: Icons.person_outline,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              validator: (v) => validationText(l10n, Validators.fullName(v)),
              onSubmitted: (_) => _save(),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(label: l10n.profileSaveChanges, loading: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}
