import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_text.dart';
import '../../../core/errors/photo_text.dart';
import '../../../core/l10n/l10n.dart';
import '../../../core/providers/providers.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/form_scaffold.dart';
import '../../../shared/widgets/messages.dart';
import '../../../theme/app_spacing.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/validators.dart';
import '../../gallery/domain/photo_models.dart';
import '../application/profile_providers.dart';
import '../data/profile_photo_picker.dart';
import 'profile_avatar.dart';

/// Edits the name and the optional personal details, and manages the profile photo. Role and
/// other protected fields can't be changed: the backend rejects them. Email and password have
/// their own screens (Account security).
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
  late final TextEditingController _phone = TextEditingController(
    text: ref.read(authControllerProvider).profile?.phoneNumber ?? '',
  );
  late DateTime? _dob = ref.read(authControllerProvider).profile?.dateOfBirth;
  bool _busy = false;
  bool _photoBusy = false;
  AppException? _error;
  String? _photoError;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final profile = ref.read(authControllerProvider).profile;
    final name = _name.text.trim();
    final phone = _phone.text.trim().isEmpty ? null : _phone.text.trim();
    if (name == profile?.fullName?.trim() && phone == profile?.phoneNumber && _dob == profile?.dateOfBirth) {
      context.pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authControllerProvider.notifier)
          .saveDetails(fullName: name, phoneNumber: phone, dateOfBirth: _dob);
      if (!mounted) return;
      AppMessages.success(context, context.l10n.profileUpdated);
      context.pop();
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null && mounted) setState(() => _dob = DateTime(picked.year, picked.month, picked.day));
  }

  // ------------------------------------------------------------ photo
  Future<void> _photoMenu() async {
    final l10n = context.l10n;
    final hasPhoto = ref.read(authControllerProvider).profile?.photoUrl != null;
    final choice = await showModalBottomSheet<_PhotoAction>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('photo-gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l10n.profilePhotoGallery),
              onTap: () => Navigator.pop(ctx, _PhotoAction.gallery),
            ),
            ListTile(
              key: const Key('photo-camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(l10n.profilePhotoCamera),
              onTap: () => Navigator.pop(ctx, _PhotoAction.camera),
            ),
            if (hasPhoto)
              ListTile(
                key: const Key('photo-remove'),
                leading: Icon(Icons.delete_outline, color: Theme.of(ctx).colorScheme.error),
                title: Text(l10n.profilePhotoRemove),
                onTap: () => Navigator.pop(ctx, _PhotoAction.remove),
              ),
          ],
        ),
      ),
    );
    switch (choice) {
      case _PhotoAction.gallery:
        await _choosePhoto(ProfilePhotoSource.gallery);
      case _PhotoAction.camera:
        await _choosePhoto(ProfilePhotoSource.camera);
      case _PhotoAction.remove:
        await _removePhoto();
      case null:
        break;
    }
  }

  Future<void> _choosePhoto(ProfilePhotoSource source) async {
    final l10n = context.l10n;
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      final bytes = await ref.read(profilePhotoPickerProvider).pick(source);
      if (bytes == null) return; // dismissed
      await ref.read(authControllerProvider.notifier).changePhoto(bytes);
      if (mounted) AppMessages.success(context, l10n.profilePhotoUpdated);
    } on PhotoFailure catch (e) {
      if (mounted) {
        setState(() => _photoError = e.kind == PhotoFailureKind.permissionDenied
            ? l10n.profilePhotoAccess
            : photoFailureText(l10n, e, PhotoOperation.pick));
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _photoError = errorText(l10n, e));
    } on Object catch (e, st) {
      AppLogger.error('Changing the profile photo failed', e, st);
      if (mounted) setState(() => _photoError = l10n.errorUnknown);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.profilePhotoRemoveTitle),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.commonCancel)),
          FilledButton(
            key: const Key('photo-remove-confirm'),
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.commonRemove),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).removePhoto();
      if (mounted) AppMessages.success(context, l10n.profilePhotoRemoved);
    } on AppException catch (e) {
      if (mounted) setState(() => _photoError = errorText(l10n, e));
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final hasPhoto = profile?.photoUrl != null;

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
            Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ProfileAvatar(profile: profile, radius: 52),
                  if (_photoBusy)
                    const Positioned.fill(child: CircularProgressIndicator(key: Key('photo-busy'))),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Center(
              child: TextButton.icon(
                key: const Key('photo-change'),
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(hasPhoto ? l10n.profilePhotoChange : l10n.profilePhotoAdd),
                onPressed: (_photoBusy || _busy) ? null : _photoMenu,
              ),
            ),
            if (_photoError != null) ...[
              MessageBanner(key: const Key('photo-error'), message: _photoError!),
              const SizedBox(height: AppSpacing.md),
            ],
            const SizedBox(height: AppSpacing.sm),
            AppTextField(
              controller: _name,
              label: l10n.profileFullName,
              prefixIcon: Icons.person_outline,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              validator: (v) => validationText(l10n, Validators.fullName(v)),
              enabled: !_busy,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _phone,
              label: l10n.profilePhone,
              prefixIcon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumber],
              textInputAction: TextInputAction.done,
              validator: (v) => validationText(l10n, Validators.optionalPhone(v)),
              onSubmitted: (_) => _save(),
              enabled: !_busy,
            ),
            Padding(
              padding: const EdgeInsets.only(left: AppSpacing.sm, top: AppSpacing.xs),
              child: Text(l10n.profilePhoneHint, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(height: AppSpacing.md),
            InkWell(
              key: const Key('profile-dob-field'),
              borderRadius: BorderRadius.circular(AppSpacing.radius),
              onTap: _busy ? null : _pickDate,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.profileDob,
                  prefixIcon: const Icon(Icons.cake_outlined),
                  suffixIcon: _dob == null
                      ? const Icon(Icons.calendar_today_outlined)
                      : IconButton(
                          key: const Key('profile-dob-clear'),
                          tooltip: l10n.profileDobClear,
                          icon: const Icon(Icons.clear),
                          onPressed: _busy ? null : () => setState(() => _dob = null),
                        ),
                ),
                child: Text(_dob == null
                    ? l10n.profileDobHint
                    : MaterialLocalizations.of(context).formatShortDate(_dob!)),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(label: l10n.profileSaveChanges, loading: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

enum _PhotoAction { gallery, camera, remove }
