import '../../l10n/generated/app_localizations.dart';
import 'app_exception.dart';

/// User-facing text for an [AppException] in the current language.
///
/// Known error codes (client-side and the backend's documented ones) are
/// translated. Anything else falls back to the server's own message, which is
/// English-only, so new backend codes should be added here.
String errorText(AppLocalizations l10n, AppException e) {
  switch (e.code) {
    case 'network_error':
      return l10n.errorNetwork;
    case 'timeout':
      return l10n.errorTimeout;
    case 'unknown_error':
      return l10n.errorUnknown;
    case 'invalid_credentials':
      return l10n.errorInvalidCredentials;
    case 'email_not_confirmed':
      return l10n.errorEmailNotConfirmed;
    case 'user_already_exists':
      return l10n.errorUserExists;
    case 'weak_password':
      return l10n.errorWeakPassword;
    case 'signup_disabled':
      return l10n.errorSignupDisabled;
    case 'rate_limited':
      return l10n.errorRateLimited;
    case 'invalid_input':
      return l10n.errorInvalidInput;
    case 'auth_error':
      return l10n.errorAuthFailed;
    case 'session_expired':
      return l10n.errorSessionExpired;
    case 'same_password':
      return l10n.errorSamePassword;
    case 'reauthentication_needed':
      return l10n.errorReauthNeeded;
    case 'invalid_password':
      return l10n.errorWrongPassword;
    case 'admin_account_cannot_be_deleted':
      return l10n.errorAdminCannotDelete;
    case 'upload_failed':
      return l10n.errorPhotoUpload;
    case 'account_deleted':
      return l10n.noticeAccountDeleted;
    case 'asset_download_failed':
      return l10n.errorAssetDownload;
    case 'invalid_referral_code':
      return l10n.errorInvalidReferral;
    case 'self_referral':
      return l10n.errorSelfReferral;
    case 'referral_already_applied':
      return l10n.errorReferralUsed;
    case 'purchase_already_claimed':
      return l10n.errorPurchaseClaimed;
    case 'purchase_belongs_to_another_account':
      return l10n.errorPurchaseOtherAccount;
    case 'invalid_purchase':
      return l10n.errorPurchaseInvalid;
    case 'purchase_pending':
      return l10n.errorPurchasePending;
    case 'unknown_product':
      return l10n.errorPurchaseUnknownProduct;
    case 'purchase_verification_not_configured':
    case 'purchase_verifier_misconfigured':
    case 'store_unreachable':
    case 'store_error':
      return l10n.errorVerificationUnavailable;
  }
  return e.message;
}
