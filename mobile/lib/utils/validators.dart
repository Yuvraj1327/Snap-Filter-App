import '../l10n/generated/app_localizations.dart';

/// Why a form field is invalid. Kept language-neutral so the text comes from the
/// localization files; use [validationText] to display it.
enum ValidationError {
  emailRequired,
  emailInvalid,
  passwordRequired,
  passwordChoose,
  passwordShort,
  passwordComplexity,
  passwordMismatch,
  nameRequired,
  nameTooLong,
  referralRequired,
  phoneInvalid,
  emailSame,
}

/// Localized message for a [ValidationError] (null = valid).
String? validationText(AppLocalizations l10n, ValidationError? error) => switch (error) {
      null => null,
      ValidationError.emailRequired => l10n.validationEmailRequired,
      ValidationError.emailInvalid => l10n.validationEmailInvalid,
      ValidationError.passwordRequired => l10n.validationPasswordRequired,
      ValidationError.passwordChoose => l10n.validationPasswordChoose,
      ValidationError.passwordShort => l10n.validationPasswordShort,
      ValidationError.passwordComplexity => l10n.validationPasswordComplexity,
      ValidationError.passwordMismatch => l10n.validationPasswordMismatch,
      ValidationError.nameRequired => l10n.validationNameRequired,
      ValidationError.nameTooLong => l10n.validationNameTooLong,
      ValidationError.referralRequired => l10n.validationReferralRequired,
      ValidationError.phoneInvalid => l10n.validationPhoneInvalid,
      ValidationError.emailSame => l10n.validationEmailSame,
    };

/// Form validators. Each returns a [ValidationError] or null when valid.
///
/// The password rules mirror the Supabase Auth policy configured in
/// `supabase/config.jsonc` (min 8, lower + upper + digit). Supabase remains the
/// authority: a stricter live policy is reported through the `weak_password`
/// error.
abstract final class Validators {
  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static ValidationError? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return ValidationError.emailRequired;
    if (!_email.hasMatch(v)) return ValidationError.emailInvalid;
    return null;
  }

  static ValidationError? requiredPassword(String? value) =>
      (value == null || value.isEmpty) ? ValidationError.passwordRequired : null;

  static ValidationError? newPassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return ValidationError.passwordChoose;
    if (v.length < 8) return ValidationError.passwordShort;
    if (!RegExp('[a-z]').hasMatch(v) ||
        !RegExp('[A-Z]').hasMatch(v) ||
        !RegExp('[0-9]').hasMatch(v)) {
      return ValidationError.passwordComplexity;
    }
    return null;
  }

  static ValidationError? Function(String?) confirmPassword(String Function() original) =>
      (value) => (value ?? '') == original() ? null : ValidationError.passwordMismatch;

  static ValidationError? fullName(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return ValidationError.nameRequired;
    if (v.length > 100) return ValidationError.nameTooLong;
    return null;
  }

  /// Optional: empty is fine. Mirrors the backend (7 to 15 digits, only digits, space, + ( ) -).
  static ValidationError? optionalPhone(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return null;
    final digits = RegExp('[0-9]').allMatches(v).length;
    if (!RegExp(r'^\+?[0-9][0-9 ()-]{4,19}$').hasMatch(v) || digits < 7 || digits > 15) {
      return ValidationError.phoneInvalid;
    }
    return null;
  }

  /// A valid email that differs from [current].
  static ValidationError? Function(String?) newEmail(String? Function() current) => (value) {
        final invalid = email(value);
        if (invalid != null) return invalid;
        final now = current()?.trim().toLowerCase();
        return value!.trim().toLowerCase() == now ? ValidationError.emailSame : null;
      };

  static ValidationError? referralCode(String? value) =>
      (value?.trim().isEmpty ?? true) ? ValidationError.referralRequired : null;
}
