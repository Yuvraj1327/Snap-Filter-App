// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get commonTryAgain => 'फिर से कोशिश करें';

  @override
  String get commonCancel => 'रद्द करें';

  @override
  String get commonClose => 'बंद करें';

  @override
  String get commonCopy => 'कॉपी करें';

  @override
  String get commonOpenSettings => 'सेटिंग्स खोलें';

  @override
  String get commonLoading => 'लोड हो रहा है…';

  @override
  String get commonNotSet => 'सेट नहीं है';

  @override
  String get commonComingSoon => 'जल्द आ रहा है';

  @override
  String get errorNetwork =>
      'सर्वर से संपर्क नहीं हो सका। अपना इंटरनेट कनेक्शन जाँचें।';

  @override
  String get errorTimeout =>
      'सर्वर ने जवाब देने में बहुत समय लिया। कृपया फिर से कोशिश करें।';

  @override
  String get errorUnknown => 'कुछ गड़बड़ हो गई। कृपया फिर से कोशिश करें।';

  @override
  String get errorInvalidCredentials => 'ईमेल या पासवर्ड गलत है।';

  @override
  String get errorEmailNotConfirmed =>
      'आपका ईमेल अभी सत्यापित नहीं हुआ है। सत्यापन लिंक के लिए अपना इनबॉक्स देखें।';

  @override
  String get errorUserExists =>
      'इस ईमेल से खाता पहले से मौजूद है। लॉग इन करके देखें।';

  @override
  String get errorWeakPassword =>
      'यह पासवर्ड बहुत कमज़ोर है। कम से कम 8 अक्षर रखें, जिनमें बड़े अक्षर, छोटे अक्षर और एक अंक हो।';

  @override
  String get errorSignupDisabled => 'अभी नए खाते बनाना बंद है।';

  @override
  String get errorRateLimited =>
      'बहुत ज़्यादा प्रयास हो गए। कृपया थोड़ा रुककर फिर कोशिश करें।';

  @override
  String get errorInvalidInput => 'कृपया दर्ज की गई जानकारी जाँचें।';

  @override
  String get errorAuthFailed => 'प्रमाणीकरण विफल रहा। कृपया फिर से कोशिश करें।';

  @override
  String get errorSessionExpired =>
      'आपका सत्र समाप्त हो गया है। कृपया फिर से लॉग इन करें।';

  @override
  String get errorAssetDownload => 'फ़िल्टर फ़ाइल डाउनलोड नहीं हो सकी।';

  @override
  String get errorInvalidReferral => 'यह रेफ़रल कोड मान्य नहीं है।';

  @override
  String get errorSelfReferral =>
      'आप अपना ही रेफ़रल कोड इस्तेमाल नहीं कर सकते।';

  @override
  String get errorReferralUsed =>
      'आप पहले ही एक रेफ़रल कोड इस्तेमाल कर चुके हैं।';

  @override
  String get errorPurchaseClaimed =>
      'यह खरीदारी पहले से किसी दूसरे खाते से जुड़ी है।';

  @override
  String get errorPurchaseOtherAccount =>
      'यह खरीदारी किसी दूसरे खाते से की गई थी।';

  @override
  String get errorPurchaseInvalid => 'स्टोर इस खरीदारी को पहचान नहीं सका।';

  @override
  String get errorPurchasePending => 'इस खरीदारी का भुगतान अभी लंबित है।';

  @override
  String get errorPurchaseUnknownProduct =>
      'यह उत्पाद प्लान के रूप में उपलब्ध नहीं है।';

  @override
  String get errorVerificationUnavailable =>
      'खरीदारी का सत्यापन अभी उपलब्ध नहीं है। कृपया बाद में फिर कोशिश करें।';

  @override
  String get validationEmailRequired => 'अपना ईमेल पता दर्ज करें।';

  @override
  String get validationEmailInvalid => 'मान्य ईमेल पता दर्ज करें।';

  @override
  String get validationPasswordRequired => 'अपना पासवर्ड दर्ज करें।';

  @override
  String get validationPasswordChoose => 'एक पासवर्ड चुनें।';

  @override
  String get validationPasswordShort => 'कम से कम 8 अक्षर रखें।';

  @override
  String get validationPasswordComplexity =>
      'एक बड़ा अक्षर, एक छोटा अक्षर और एक अंक शामिल करें।';

  @override
  String get validationPasswordMismatch => 'पासवर्ड मेल नहीं खाते।';

  @override
  String get validationNameRequired => 'अपना नाम दर्ज करें।';

  @override
  String get validationNameTooLong => '100 या उससे कम अक्षर रखें।';

  @override
  String get validationReferralRequired => 'रेफ़रल कोड दर्ज करें।';

  @override
  String get authWelcomeBack => 'वापसी पर स्वागत है';

  @override
  String authLoginSubtitle(String appName) {
    return '$appName जारी रखने के लिए लॉग इन करें';
  }

  @override
  String get authEmail => 'ईमेल';

  @override
  String get authPassword => 'पासवर्ड';

  @override
  String get authConfirmPassword => 'पासवर्ड की पुष्टि करें';

  @override
  String get authFullName => 'पूरा नाम';

  @override
  String get authLogIn => 'लॉग इन';

  @override
  String get authLogOut => 'लॉग आउट';

  @override
  String get authSignUp => 'साइन अप';

  @override
  String get authNoAccount => 'खाता नहीं है?';

  @override
  String get authOr => 'या इनसे जारी रखें';

  @override
  String get authContinueWithGoogle => 'Google से जारी रखें';

  @override
  String get authHaveAccount => 'पहले से खाता है?';

  @override
  String get authCreateAccount => 'अपना खाता बनाएँ';

  @override
  String get authResendVerification => 'सत्यापन ईमेल दोबारा भेजें';

  @override
  String get authVerifyTitle => 'अपना ईमेल सत्यापित करें';

  @override
  String authVerifyBodyEmail(String email) {
    return 'हमने $email पर एक सत्यापन लिंक भेजा है। खाता चालू करने के लिए उसे खोलें, फिर लॉग इन करें।';
  }

  @override
  String get authVerifyBody =>
      'हमने आपको एक सत्यापन लिंक भेजा है। खाता चालू करने के लिए उसे खोलें, फिर लॉग इन करें।';

  @override
  String get authVerifySpamHint => 'नहीं मिला? अपना स्पैम फ़ोल्डर देखें।';

  @override
  String get authVerifiedLogIn => 'मैंने सत्यापित कर लिया है, लॉग इन करें';

  @override
  String authResendCooldown(int seconds) {
    return 'ईमेल दोबारा भेजें ($seconds सेकंड)';
  }

  @override
  String get authVerificationSent => 'सत्यापन ईमेल भेज दिया गया।';

  @override
  String get authLogoutTitle => 'लॉग आउट करें?';

  @override
  String get authLogoutBody =>
      'ऐप इस्तेमाल करने के लिए आपको फिर से लॉग इन करना होगा।';

  @override
  String splashConfigMissing(String keys) {
    return 'ऐप कॉन्फ़िगरेशन अधूरा है: $keys। --dart-define-from-file=.env के साथ चलाएँ।';
  }

  @override
  String get splashServerUnreachable =>
      'हम सर्वर तक नहीं पहुँच सके। अपना कनेक्शन जाँचें।';

  @override
  String homeGreeting(String name) {
    return 'नमस्ते, $name!';
  }

  @override
  String get homeGreetingFallback => 'आप';

  @override
  String get homeBody => 'फ़िल्टर आज़माने और फ़ोटो लेने के लिए कैमरा खोलें।';

  @override
  String get homeOpenCamera => 'कैमरा खोलें';

  @override
  String get homeGallery => 'गैलरी';

  @override
  String get homeProfile => 'प्रोफ़ाइल';

  @override
  String get homeSettings => 'सेटिंग्स';

  @override
  String get profileTitle => 'प्रोफ़ाइल';

  @override
  String get profileLoadFailed => 'आपकी प्रोफ़ाइल लोड नहीं हो सकी।';

  @override
  String get profileEdit => 'प्रोफ़ाइल संपादित करें';

  @override
  String get profileSaveChanges => 'बदलाव सहेजें';

  @override
  String get profileUpdated => 'प्रोफ़ाइल अपडेट हो गई।';

  @override
  String get profileFullName => 'पूरा नाम';

  @override
  String get profileLanguage => 'भाषा';

  @override
  String get profileReferralCode => 'आपका रेफ़रल कोड';

  @override
  String get profileCopyCode => 'कोड कॉपी करें';

  @override
  String get profileMemberSince => 'सदस्यता की शुरुआत';

  @override
  String get settingsTitle => 'सेटिंग्स';

  @override
  String get settingsAccount => 'खाता';

  @override
  String get settingsProfile => 'प्रोफ़ाइल सेटिंग्स';

  @override
  String get settingsPreferences => 'पसंद';

  @override
  String get settingsMembership => 'सदस्यता';

  @override
  String get settingsHelpAbout => 'सहायता और जानकारी';

  @override
  String get settingsLanguage => 'भाषा';

  @override
  String get settingsSubscription => 'सब्सक्रिप्शन';

  @override
  String get settingsReferral => 'रेफ़र करें और आमंत्रित करें';

  @override
  String get settingsNotifications => 'सूचनाएँ';

  @override
  String get settingsHelp => 'सहायता और सपोर्ट';

  @override
  String get settingsAbout => 'ऐप के बारे में';

  @override
  String get settingsTerms => 'नियम और शर्तें';

  @override
  String get settingsPrivacy => 'गोपनीयता नीति';

  @override
  String get languageTitle => 'भाषा';

  @override
  String get languageSystem => 'सिस्टम की डिफ़ॉल्ट भाषा';

  @override
  String get languageSystemHint =>
      'समर्थित होने पर आपके डिवाइस की भाषा का पालन करता है।';

  @override
  String get languageSyncFailed =>
      'इस डिवाइस पर भाषा बदल गई। अभी इसे आपके खाते में सहेजा नहीं जा सका।';

  @override
  String get cameraAccessTitle => 'कैमरा एक्सेस ज़रूरी है';

  @override
  String get cameraRestrictedTitle => 'कैमरा प्रतिबंधित है';

  @override
  String get cameraAccessBody =>
      'खुद को देखने और फ़िल्टर इस्तेमाल करने के लिए कैमरा एक्सेस दें। फ़ोटो आपके डिवाइस पर ही रहती हैं।';

  @override
  String get cameraRestrictedBody => 'इस डिवाइस पर कैमरा एक्सेस प्रतिबंधित है।';

  @override
  String get cameraAllow => 'कैमरा अनुमति दें';

  @override
  String get cameraPromptHint =>
      'अगर अनुमति का संदेश न दिखे, तो सेटिंग्स में कैमरा चालू करें।';

  @override
  String get cameraUnavailableTitle => 'कैमरा उपलब्ध नहीं है';

  @override
  String get cameraNoneTitle => 'कोई कैमरा नहीं मिला';

  @override
  String get cameraNoneBody => 'इस डिवाइस पर कोई कैमरा नहीं मिला।';

  @override
  String get cameraStartFailed => 'कैमरा शुरू नहीं हो सका।';

  @override
  String get cameraClose => 'कैमरा बंद करें';

  @override
  String get cameraTrackingShow => 'ट्रैकिंग डीबग दिखाएँ';

  @override
  String get cameraTrackingHide => 'ट्रैकिंग डीबग छिपाएँ';

  @override
  String cameraFlashLabel(String mode) {
    return 'फ़्लैश: $mode';
  }

  @override
  String get cameraFlashOff => 'बंद';

  @override
  String get cameraFlashAuto => 'ऑटो';

  @override
  String get cameraFlashOn => 'चालू';

  @override
  String get cameraFilters => 'फ़िल्टर';

  @override
  String get cameraSwitch => 'कैमरा बदलें';

  @override
  String get cameraTakePhoto => 'फ़ोटो लें';

  @override
  String get cameraGallery => 'गैलरी';

  @override
  String get cameraFaceTracked => 'चेहरा ट्रैक हो रहा है';

  @override
  String get cameraFaceLost => 'चेहरा खो गया';

  @override
  String get cameraFaceSearching => 'चेहरा खोजा जा रहा है…';

  @override
  String get cameraSaved => 'आपकी फ़ोटो में सहेज दिया गया।';

  @override
  String get cameraNoticeFlash => 'इस कैमरे पर फ़्लैश उपलब्ध नहीं है।';

  @override
  String get cameraNoticeTracking =>
      'इस डिवाइस पर फ़ेस ट्रैकिंग उपलब्ध नहीं है।';

  @override
  String get cameraNoticeSnapUnavailable =>
      'Snap और 3D फ़िल्टर इस डिवाइस पर उपलब्ध नहीं हैं।';

  @override
  String get cameraSource2d => '2D फ़िल्टर';

  @override
  String get cameraSourceSnap => 'Snap AR';

  @override
  String get exploreSearchHint => 'फ़िल्टर खोजें';

  @override
  String get exploreChipHairstyles => 'हेयरस्टाइल';

  @override
  String get exploreChipBeards => 'दाढ़ी';

  @override
  String get exploreChipSnap => 'Snap लेंस';

  @override
  String get exploreTryOn => 'ट्राई ऑन';

  @override
  String get exploreNoResults => 'आपकी खोज से कोई फ़िल्टर नहीं मिला।';

  @override
  String get exploreClearSearch => 'खोज हटाएँ';

  @override
  String get cameraNoticeEngine =>
      'फ़िल्टर अभी उपलब्ध नहीं हैं: AR इंजन सेट नहीं है।';

  @override
  String cameraNoticeFilterGone(String name) {
    return '\"$name\" अब उपलब्ध नहीं है।';
  }

  @override
  String cameraNoticeFilterOffline(String name) {
    return '\"$name\" डाउनलोड नहीं हो सका। अपना कनेक्शन जाँचकर फिर कोशिश करें।';
  }

  @override
  String cameraNoticeFilterLoad(String name) {
    return '\"$name\" लोड नहीं हो सका। कृपया फिर कोशिश करें।';
  }

  @override
  String cameraNoticeFilterApply(String name) {
    return '\"$name\" लागू नहीं हो सका।';
  }

  @override
  String get captureFailed => 'फ़ोटो नहीं ली जा सकी।';

  @override
  String get captureFilterUnsupported =>
      'फ़िल्टर अभी फ़ोटो पर लागू नहीं किए जा सकते, इसलिए कुछ भी सहेजा नहीं गया।';

  @override
  String get captureFilterNotApplied =>
      'फ़िल्टर फ़ोटो पर लागू नहीं हो सका, इसलिए कुछ भी सहेजा नहीं गया।';

  @override
  String get photoAccessSave =>
      'फ़ोटो गैलरी में सहेजने के लिए सेटिंग्स में फ़ोटो एक्सेस की अनुमति दें।';

  @override
  String get photoAccessPick =>
      'गैलरी से फ़ोटो चुनने के लिए सेटिंग्स में फ़ोटो एक्सेस की अनुमति दें।';

  @override
  String get photoStorageFull =>
      'फ़ोटो सहेजने के लिए पर्याप्त खाली स्टोरेज नहीं है।';

  @override
  String get photoInvalid => 'फ़ोटो पढ़ी नहीं जा सकी।';

  @override
  String get photoUnsupportedSave => 'यह फ़ोटो फ़ॉर्मेट सहेजा नहीं जा सकता।';

  @override
  String get photoUnsupportedPick =>
      'यह फ़ाइल प्रकार समर्थित नहीं है। JPEG, PNG, WebP या GIF फ़ोटो चुनें।';

  @override
  String get photoSaveFailed => 'फ़ोटो सहेजी नहीं जा सकी।';

  @override
  String get photoGalleryOpenFailed => 'गैलरी नहीं खोली जा सकी।';

  @override
  String get filtersEngineNotice =>
      'AR फ़िल्टर इंजन अभी सेट नहीं है, इसलिए फ़िल्टर लागू नहीं किए जा सकते।';

  @override
  String get filtersLoadFailed => 'फ़िल्टर लोड नहीं हो सके।';

  @override
  String get filtersEmpty => 'अभी कोई फ़िल्टर उपलब्ध नहीं है।';

  @override
  String get filtersNone => 'कोई नहीं';

  @override
  String get filtersAll => 'सभी';

  @override
  String get galleryTitle => 'गैलरी';

  @override
  String get galleryNoPhoto => 'कोई फ़ोटो नहीं चुनी गई';

  @override
  String galleryNoPhotoBody(String album) {
    return 'अपनी गैलरी से एक फ़ोटो चुनें। इस ऐप से ली गई फ़ोटो \"$album\" एल्बम में सहेजी जाती हैं।';
  }

  @override
  String get galleryChoose => 'गैलरी से चुनें';

  @override
  String get galleryOpenPhotos => 'फ़ोटो ऐप खोलें';

  @override
  String get galleryAccessOff => 'फ़ोटो एक्सेस बंद है';

  @override
  String get galleryUnsupported => 'असमर्थित फ़ाइल';

  @override
  String get gallerySomethingWrong => 'कुछ गड़बड़ हो गई';

  @override
  String get galleryCannotShow => 'यह फ़ोटो दिखाई नहीं जा सकती';

  @override
  String get galleryTryDifferent => 'कोई दूसरी फ़ोटो चुनकर देखें।';

  @override
  String get galleryPhotosAppFailed => 'फ़ोटो ऐप नहीं खोला जा सका।';

  @override
  String get referralTitle => 'रेफ़र करें और आमंत्रित करें';

  @override
  String get referralYourCode => 'आपका रेफ़रल कोड';

  @override
  String get referralCopyCode => 'कोड कॉपी करें';

  @override
  String get referralCopied => 'रेफ़रल कोड कॉपी हो गया।';

  @override
  String get referralShare => 'आमंत्रण साझा करें';

  @override
  String referralShareText(String appName, String code) {
    return '$appName पर मेरे साथ जुड़ें! साइन अप करते समय मेरा रेफ़रल कोड $code इस्तेमाल करें।';
  }

  @override
  String referralShareTextLink(String appName, String code, String link) {
    return '$appName पर मेरे साथ जुड़ें! साइन अप करते समय मेरा रेफ़रल कोड $code इस्तेमाल करें। $link';
  }

  @override
  String referralTotal(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count दोस्त जुड़े हैं',
      one: '1 दोस्त जुड़ा है',
      zero: 'अभी तक कोई दोस्त नहीं जुड़ा',
    );
    return '$_temp0';
  }

  @override
  String get referralApplyTitle => 'क्या आपके पास रेफ़रल कोड है?';

  @override
  String get referralApplyHint =>
      'किसी दोस्त का कोड दर्ज करें। आप यह केवल एक बार कर सकते हैं।';

  @override
  String get referralApplyField => 'रेफ़रल कोड';

  @override
  String get referralApplyButton => 'कोड लागू करें';

  @override
  String get referralApplied => 'रेफ़रल कोड लागू हो गया।';

  @override
  String get referralAlreadyApplied => 'आप रेफ़रल कोड से जुड़े थे।';

  @override
  String get referralHistory => 'रेफ़रल इतिहास';

  @override
  String get referralHistoryEmpty =>
      'जब दोस्त आपके कोड से जुड़ेंगे, वे यहाँ दिखेंगे।';

  @override
  String get referralStatusJoined => 'जुड़ गए';

  @override
  String referralJoinedOn(String date) {
    return '$date को जुड़े';
  }

  @override
  String referralFriend(int number) {
    return 'दोस्त $number';
  }

  @override
  String get referralLoadFailed => 'आपका रेफ़रल विवरण लोड नहीं हो सका।';

  @override
  String get referralPrivacyNote =>
      'गोपनीयता के लिए दोस्तों को बिना नाम के दिखाया जाता है।';

  @override
  String get subTitle => 'सब्सक्रिप्शन';

  @override
  String get subCurrent => 'वर्तमान सब्सक्रिप्शन';

  @override
  String get subNone => 'आपके पास कोई सक्रिय सब्सक्रिप्शन नहीं है।';

  @override
  String subActiveUntil(String plan, String date) {
    return '$plan · $date तक मान्य';
  }

  @override
  String subCancelledUntil(String plan, String date) {
    return '$plan · रद्द, $date तक उपयोग कर सकते हैं';
  }

  @override
  String get subStatusActive => 'सक्रिय';

  @override
  String get subStatusCancelled => 'रद्द';

  @override
  String get subStatusExpired => 'समाप्त';

  @override
  String get subExpiredNotice =>
      'आपका सब्सक्रिप्शन समाप्त हो गया है। दोबारा लेने के लिए कोई प्लान चुनें।';

  @override
  String get subPlans => 'प्लान';

  @override
  String get subPlansEmpty => 'अभी कोई प्लान उपलब्ध नहीं है।';

  @override
  String get subPlansLoadFailed => 'प्लान लोड नहीं हो सके।';

  @override
  String subDurationDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days दिन',
      one: '1 दिन',
    );
    return '$_temp0';
  }

  @override
  String subPriceFor(String price, String duration) {
    return '$duration के लिए $price';
  }

  @override
  String get subSubscribe => 'सब्सक्राइब करें';

  @override
  String get subCurrentPlanBadge => 'आपका प्लान';

  @override
  String get subNotInStore => 'इस डिवाइस पर उपलब्ध नहीं';

  @override
  String get subStoreUnavailable =>
      'स्टोर उपलब्ध नहीं है। जाँचें कि आप Google Play या App Store में साइन इन हैं, फिर कोशिश करें।';

  @override
  String get subRestore => 'खरीदारी बहाल करें';

  @override
  String get subRestoring => 'आपकी खरीदारी जाँची जा रही है…';

  @override
  String get subRestoreNone => 'बहाल करने के लिए कोई खरीदारी नहीं है।';

  @override
  String get subRestoreDone => 'आपकी खरीदारी जाँच ली गई।';

  @override
  String get subVerifying => 'स्टोर से आपकी खरीदारी की पुष्टि हो रही है…';

  @override
  String get subSuccess => 'धन्यवाद! आपका सब्सक्रिप्शन सक्रिय है।';

  @override
  String get subPending =>
      'आपकी खरीदारी लंबित है। स्टोर से भुगतान की पुष्टि होते ही हम इसे चालू कर देंगे।';

  @override
  String get subCancelled => 'खरीदारी रद्द कर दी गई।';

  @override
  String get subFailed => 'खरीदारी पूरी नहीं हो सकी।';

  @override
  String get subVerifyFailed =>
      'हम अभी आपकी खरीदारी की पुष्टि नहीं कर सके। अगर पैसे कटे हैं, तो \'खरीदारी बहाल करें\' दबाएँ या बाद में फिर कोशिश करें।';

  @override
  String get subHistory => 'सब्सक्रिप्शन इतिहास';

  @override
  String get subHistoryEmpty => 'अभी तक कोई सब्सक्रिप्शन नहीं।';

  @override
  String subHistoryRange(String start, String end) {
    return '$start – $end';
  }

  @override
  String get subManage => 'स्टोर में प्रबंधित करें';

  @override
  String get subManageHint =>
      'सब्सक्रिप्शन रद्द करने या बदलने के लिए अपनी Google Play या App Store सब्सक्रिप्शन सेटिंग्स का उपयोग करें।';

  @override
  String get subStoreLoadingPrices =>
      'कीमतें स्टोर से आती हैं और देश के अनुसार अलग हो सकती हैं।';

  @override
  String get notifTitle => 'सूचनाएँ';

  @override
  String get notifEmpty => 'अभी कोई सूचना नहीं।';

  @override
  String get notifLoadFailed => 'सूचनाएँ लोड नहीं हो सकीं।';

  @override
  String notifUnread(int count) {
    return '$count अपठित';
  }

  @override
  String get notifPushTitle => 'पुश नोटिफ़िकेशन';

  @override
  String get notifPushOn => 'इस डिवाइस के लिए सूचनाएँ चालू हैं।';

  @override
  String get notifPushOff =>
      'नए फ़िल्टर और ऑफ़र की जानकारी पाने के लिए सूचनाएँ चालू करें।';

  @override
  String get notifPushDenied =>
      'इस ऐप के लिए सूचनाएँ बंद हैं। उन्हें सेटिंग्स में चालू करें।';

  @override
  String get notifPushNotConfigured =>
      'इस बिल्ड में पुश नोटिफ़िकेशन सेट नहीं हैं।';

  @override
  String get notifPushFailed =>
      'इस डिवाइस को सूचनाओं के लिए पंजीकृत नहीं किया जा सका। कृपया फिर कोशिश करें।';

  @override
  String get notifEnable => 'सूचनाएँ चालू करें';

  @override
  String get supportTitle => 'सहायता और सपोर्ट';

  @override
  String get supportIntro =>
      'मदद चाहिए? हमसे संपर्क करें, हम आपसे संपर्क करेंगे।';

  @override
  String get supportEmailUs => 'हमें ईमेल करें';

  @override
  String get supportVisitSite => 'हमारी सपोर्ट वेबसाइट देखें';

  @override
  String get supportContactInfo => 'संपर्क जानकारी';

  @override
  String get supportNotProvided => 'संपर्क विवरण अभी उपलब्ध नहीं कराए गए हैं।';

  @override
  String get supportCopyEmail => 'ईमेल पता कॉपी करें';

  @override
  String get supportEmailCopied => 'ईमेल पता कॉपी हो गया।';

  @override
  String supportNoEmailApp(String email) {
    return 'कोई ईमेल ऐप उपलब्ध नहीं है। आप हमें $email पर लिख सकते हैं।';
  }

  @override
  String supportEmailSubject(String appName) {
    return '$appName सपोर्ट';
  }

  @override
  String get linkOpenFailed => 'लिंक नहीं खोला जा सका।';

  @override
  String get aboutTitle => 'ऐप के बारे में';

  @override
  String get aboutTagline =>
      'आपकी फ़ोटो के लिए स्नैपचैट-शैली के कैमरा फ़िल्टर।';

  @override
  String aboutVersion(String version) {
    return 'संस्करण $version';
  }

  @override
  String aboutCompany(String company) {
    return '$company द्वारा विकसित';
  }

  @override
  String get aboutEmailUs => 'हमें ईमेल करें';

  @override
  String get aboutVisitWebsite => 'हमारी वेबसाइट देखें';

  @override
  String get aboutFollowInstagram => 'हमें इंस्टाग्राम पर फ़ॉलो करें';

  @override
  String get legalTermsTitle => 'नियम और शर्तें';

  @override
  String get legalPrivacyTitle => 'गोपनीयता नीति';

  @override
  String legalPlaceholder(String document) {
    return 'अंतिम स्वीकृत संस्करण मिलने पर $document का पाठ यहाँ प्रकाशित किया जाएगा।';
  }

  @override
  String get legalReadOnline => 'ऑनलाइन पढ़ें';

  @override
  String get legalDocTerms => 'नियम और शर्तें';

  @override
  String get legalDocPrivacy => 'गोपनीयता नीति';

  @override
  String get notifView => 'देखें';

  @override
  String get settingsMyProfile => 'मेरी प्रोफ़ाइल';

  @override
  String get settingsSecurity => 'खाता सुरक्षा';

  @override
  String get settingsAppearance => 'दिखावट';

  @override
  String get settingsPrivacyAccount => 'गोपनीयता और खाता';

  @override
  String get settingsAboutApp => 'ऐप के बारे में';

  @override
  String get settingsNotificationSettings => 'सूचना सेटिंग';

  @override
  String get commonRemove => 'हटाएँ';

  @override
  String get commonSave => 'सहेजें';

  @override
  String get profileEmail => 'ईमेल';

  @override
  String get profilePhone => 'फ़ोन नंबर';

  @override
  String get profilePhoneHint => 'वैकल्पिक, जैसे +91 98765 43210';

  @override
  String get profileDob => 'जन्मतिथि';

  @override
  String get profileDobHint => 'वैकल्पिक';

  @override
  String get profileDobPick => 'तारीख़ चुनें';

  @override
  String get profileDobClear => 'तारीख़ हटाएँ';

  @override
  String get profileChangeEmail => 'ईमेल बदलें';

  @override
  String get profilePersonalDetails => 'व्यक्तिगत विवरण';

  @override
  String get profilePhotoAdd => 'फ़ोटो जोड़ें';

  @override
  String get profilePhotoChange => 'फ़ोटो बदलें';

  @override
  String get profilePhotoRemove => 'फ़ोटो हटाएँ';

  @override
  String get profilePhotoGallery => 'गैलरी से चुनें';

  @override
  String get profilePhotoCamera => 'फ़ोटो लें';

  @override
  String get profilePhotoUpdated => 'प्रोफ़ाइल फ़ोटो अपडेट हो गई।';

  @override
  String get profilePhotoRemoved => 'प्रोफ़ाइल फ़ोटो हटा दी गई।';

  @override
  String get profilePhotoRemoveTitle => 'अपनी प्रोफ़ाइल फ़ोटो हटाएँ?';

  @override
  String get profilePhotoAccess =>
      'तस्वीर चुनने के लिए सेटिंग में कैमरा या फ़ोटो की अनुमति दें।';

  @override
  String get validationPhoneInvalid => 'मान्य फ़ोन नंबर दर्ज करें।';

  @override
  String get securityTitle => 'खाता सुरक्षा';

  @override
  String get securityChangePassword => 'पासवर्ड बदलें';

  @override
  String get securityChangePasswordSub => 'अपने खाते के लिए नया पासवर्ड चुनें।';

  @override
  String get securityChangeEmail => 'ईमेल बदलें';

  @override
  String securityChangeEmailSub(String email) {
    return 'आपका वर्तमान ईमेल: $email';
  }

  @override
  String get securityCurrentPassword => 'वर्तमान पासवर्ड';

  @override
  String get securityNewPassword => 'नया पासवर्ड';

  @override
  String get securityConfirmNewPassword => 'नया पासवर्ड दोबारा लिखें';

  @override
  String get securityUpdatePassword => 'पासवर्ड अपडेट करें';

  @override
  String get securityPasswordChanged => 'आपका पासवर्ड बदल दिया गया है।';

  @override
  String get securityCurrentPasswordWrong => 'वर्तमान पासवर्ड सही नहीं है।';

  @override
  String get securityNewEmail => 'नया ईमेल पता';

  @override
  String get securityEmailInfo =>
      'हम नए पते पर और आपके वर्तमान पते पर पुष्टि लिंक भेजते हैं। लिंक खोलने के बाद ही आपका ईमेल बदलता है।';

  @override
  String get securityConfirmItsYou => 'पुष्टि के लिए अपना पासवर्ड दर्ज करें।';

  @override
  String get securitySendLink => 'पुष्टि लिंक भेजें';

  @override
  String securityEmailRequested(String email) {
    return 'अपना इनबॉक्स देखें: हमने $email पर पुष्टि लिंक भेजा है। पुष्टि करने के बाद आपका ईमेल बदल जाएगा।';
  }

  @override
  String get validationEmailSame => 'यही आपका वर्तमान ईमेल पता है।';

  @override
  String get appearanceTitle => 'दिखावट';

  @override
  String get appearanceLight => 'लाइट';

  @override
  String get appearanceDark => 'डार्क';

  @override
  String get appearanceSystem => 'सिस्टम डिफ़ॉल्ट';

  @override
  String get appearanceSystemHint =>
      'आपके डिवाइस की लाइट या डार्क सेटिंग का पालन करता है।';

  @override
  String get appearanceSyncFailed =>
      'इस डिवाइस पर दिखावट बदल गई। इसे आपके खाते में सहेजा नहीं जा सका।';

  @override
  String get notifSettingsPush => 'पुश सूचनाएँ';

  @override
  String get notifSettingsPushSub =>
      'नए फ़िल्टर और ऑफ़र की जानकारी अपने फ़ोन पर पाएँ।';

  @override
  String get notifSettingsPushOffHint =>
      'इसे बंद करने पर भी संदेश आपके सूचना इनबॉक्स में दिखते रहेंगे।';

  @override
  String get notifSettingsThisDevice => 'यह डिवाइस';

  @override
  String get notifSettingsInbox => 'सूचना इनबॉक्स';

  @override
  String get notifSettingsLoadFailed => 'आपकी सूचना सेटिंग लोड नहीं हो सकीं।';

  @override
  String get privacyTitle => 'गोपनीयता और खाता';

  @override
  String get privacyDataHeading => 'आपकी जानकारी';

  @override
  String privacyDataBody(String appName) {
    return '$appName आपके खाते का विवरण (नाम, ईमेल, वैकल्पिक फ़ोन नंबर और जन्मतिथि, प्रोफ़ाइल फ़ोटो), आपकी भाषा और दिखावट की पसंद, सब्सक्रिप्शन और रेफ़रल सहेजता है। फ़िल्टर से ली गई फ़ोटो आपके डिवाइस पर ही रहती हैं।';
  }

  @override
  String get privacyAdChoices => 'विज्ञापन गोपनीयता विकल्प';

  @override
  String get privacyAdChoicesSub =>
      'देखें कि आपके लिए विज्ञापन कैसे वैयक्तिकृत किए जाते हैं।';

  @override
  String get privacyDeleteAccount => 'खाता हटाएँ';

  @override
  String get privacyDeleteAccountSub =>
      'अपना खाता और उसका डेटा स्थायी रूप से हटाएँ।';

  @override
  String get deleteWarnTitle => 'इसे वापस नहीं किया जा सकता';

  @override
  String deleteWarnBody(String appName) {
    return 'खाता हटाने पर आपकी प्रोफ़ाइल, फ़ोटो, पसंद, रेफ़रल, सब्सक्रिप्शन रिकॉर्ड और सूचनाएँ $appName से स्थायी रूप से हट जाती हैं।';
  }

  @override
  String get deleteSubscriptionWarning =>
      'आपका एक सक्रिय सब्सक्रिप्शन है। खाता हटाने से बिलिंग रद्द नहीं होती। पहले उसे Google Play या App Store में रद्द करें, वरना शुल्क लग सकता है।';

  @override
  String get deleteEnterPassword => 'पुष्टि के लिए अपना पासवर्ड दर्ज करें';

  @override
  String get deleteUnderstand =>
      'मैं समझता/समझती हूँ कि मेरा खाता स्थायी रूप से हट जाएगा।';

  @override
  String get deleteButton => 'मेरा खाता स्थायी रूप से हटाएँ';

  @override
  String get deleteConfirmTitle => 'अपना खाता हटाएँ?';

  @override
  String get deleteConfirmBody => 'रद्द करने का यह आख़िरी मौक़ा है।';

  @override
  String get noticeAccountDeleted => 'आपका खाता हटा दिया गया है।';

  @override
  String get errorSamePassword => 'अपने वर्तमान पासवर्ड से अलग पासवर्ड चुनें।';

  @override
  String get errorReauthNeeded =>
      'यह बदलाव करने के लिए कृपया दोबारा लॉग इन करें।';

  @override
  String get errorWrongPassword => 'वह पासवर्ड सही नहीं है।';

  @override
  String get errorAdminCannotDelete =>
      'एडमिन खाते यहाँ से नहीं हटाए जा सकते। पहले किसी दूसरे एडमिन से अपनी भूमिका बदलवाएँ।';

  @override
  String get errorPhotoUpload =>
      'फ़ोटो अपलोड नहीं हो सकी। कृपया फिर कोशिश करें।';

  @override
  String get onboardingSkip => 'छोड़ें';

  @override
  String get onboardingBack => 'वापस';

  @override
  String get onboardingNext => 'आगे';

  @override
  String get onboardingGetStarted => 'शुरू करें';

  @override
  String get onboardingStartExploring => 'एक्सप्लोर करना शुरू करें';

  @override
  String onboardingPageOf(int current, int total) {
    return 'पेज $current / $total';
  }

  @override
  String get onboardingTitle1 => 'अपना *नया लुक* खोजें';

  @override
  String get onboardingSubtitle1 =>
      'AI फ़िल्टर के साथ शानदार हेयरस्टाइल और बीयर्ड स्टाइल आज़माएँ।';

  @override
  String get onboardingTitle2 => 'आपके बाल।\n*आपका स्टाइल।*';

  @override
  String get onboardingSubtitle2 =>
      'क्लासिक कट से लेकर मॉडर्न ट्रेंड तक, 100+ हेयरस्टाइल विकल्प देखें।';

  @override
  String get onboardingTitle3 => 'अपना *लुक* पूरा करें।';

  @override
  String get onboardingSubtitle3 =>
      'अलग-अलग बीयर्ड स्टाइल आज़माएँ और अपने चेहरे के लिए सबसे सही चुनें।';

  @override
  String get onboardingTitle4 => 'देखें। *आज़माएँ।* पसंद करें।';

  @override
  String get onboardingSubtitle4 =>
      'अपने कैमरे से हेयरस्टाइल और बीयर्ड लुक को रीयल टाइम में देखें।';

  @override
  String get authTagline => 'अपना नया लुक खोजें';

  @override
  String get authSignUpSubtitle => 'शुरू करें और नए स्टाइल एक्सप्लोर करें';

  @override
  String get settingsSecuritySubtitle => 'पासवर्ड और ईमेल';

  @override
  String get settingsNotificationsSubtitle => 'अलर्ट और अपडेट प्रबंधित करें';

  @override
  String get settingsSubscriptionSubtitle => 'अपना प्लान प्रबंधित करें';

  @override
  String get settingsReferralSubtitle =>
      'दोस्तों को आमंत्रित करें और रिवॉर्ड पाएँ';

  @override
  String get settingsPrivacySubtitle => 'डेटा, गोपनीयता और खाता नियंत्रण';

  @override
  String get settingsHelpSubtitle => 'सहायता पाएँ या हमसे संपर्क करें';

  @override
  String get settingsAboutSubtitle => 'ऐप संस्करण, शर्तें और अधिक';

  @override
  String get homeNavHome => 'होम';

  @override
  String get homeNavExplore => 'एक्सप्लोर';

  @override
  String get homeHairStyles => 'हेयर स्टाइल';

  @override
  String get homeBeardStyles => 'बीयर्ड स्टाइल';

  @override
  String get homeFaceFilters => 'फ़ेस फ़िल्टर';

  @override
  String get homeCategories => 'श्रेणियाँ';

  @override
  String get homeExploreFilters => 'फ़िल्टर एक्सप्लोर करें';

  @override
  String get homeTrending => 'ट्रेंडिंग लुक';

  @override
  String get homePopular => 'लोकप्रिय कलेक्शन';

  @override
  String get homeSeeAll => 'सभी देखें';

  @override
  String homeLooksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count लुक',
      one: '1 लुक',
    );
    return '$_temp0';
  }

  @override
  String get homeTryNow => 'अपना लुक अभी आज़माएँ';

  @override
  String get homeAddFavourite => 'पसंदीदा में जोड़ें';

  @override
  String get homeRemoveFavourite => 'पसंदीदा से हटाएँ';

  @override
  String get homeSectionLoadFailed => 'अभी लुक लोड नहीं हो सके।';

  @override
  String get homeNoLooks => 'अभी कोई लुक उपलब्ध नहीं है।';

  @override
  String get exploreTitle => 'एक्सप्लोर';

  @override
  String get exploreChip3dAr => '3D AR';

  @override
  String get exploreChipLegacy2d => 'पुराने 2D फ़िल्टर';

  @override
  String get cameraNoticeCustomUnavailable =>
      '3D हेयरस्टाइल और दाढ़ी इस डिवाइस पर उपलब्ध नहीं हैं।';

  @override
  String get settingsCustomModelsTitle => '3D फ़िल्टर स्टोरेज';

  @override
  String settingsCustomModelsSubtitle(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count फ़िल्टर सहेजे गए, $size',
      one: '1 फ़िल्टर सहेजा गया, $size',
      zero: 'अभी कुछ सहेजा नहीं गया',
    );
    return '$_temp0';
  }

  @override
  String get settingsCustomModelsClear => 'सहेजे गए 3D फ़िल्टर हटाएँ';

  @override
  String get settingsCustomModelsClearBody =>
      'इससे उनकी जगह खाली होगी। ज़रूरत पड़ने पर वे अपने-आप फिर सहेजे जाएँगे। आपकी फ़ोटो, खाता और सेटिंग्स को कुछ नहीं होता।';

  @override
  String get settingsCustomModelsCleared => 'सहेजे गए 3D फ़िल्टर हटा दिए गए।';

  @override
  String get customFilterBundled => 'शामिल';

  @override
  String get connTitle => 'इंटरनेट कनेक्शन नहीं है';

  @override
  String get connBodyStart =>
      'New Looks को चलने के लिए सक्रिय इंटरनेट कनेक्शन चाहिए। अपना Wi-Fi या मोबाइल डेटा जाँचें, फिर दोबारा कोशिश करें।';

  @override
  String get connBodyUnreachable =>
      'हम New Looks तक नहीं पहुँच पाए। जाँचें कि आपका Wi-Fi या मोबाइल डेटा काम कर रहा है, फिर दोबारा कोशिश करें।';

  @override
  String get connTitleLost => 'कनेक्शन टूट गया';

  @override
  String get connBodyLost =>
      'आपका कनेक्शन टूट गया। आपका सत्र और ऐप में आपकी जगह सुरक्षित हैं: ऑनलाइन होते ही New Looks अपने-आप आगे बढ़ेगा।';

  @override
  String get connRetry => 'दोबारा कोशिश करें';

  @override
  String get connChecking => 'कनेक्शन जाँचा जा रहा है…';

  @override
  String get connAutoNote => 'हम बैकग्राउंड में जाँचते रहते हैं।';

  @override
  String get settingsCustomModelsExplain =>
      'ऑनलाइन रहते हुए 3D हेयरस्टाइल और दाढ़ी अपने-आप यहाँ सहेजे जाते हैं, ताकि वे जल्दी खुलें। New Looks को हमेशा इंटरनेट कनेक्शन चाहिए: सहेजे गए फ़िल्टर ऑफ़लाइन काम नहीं करते।';

  @override
  String get lookPreviewButton => 'पूरा लुक प्रीव्यू करें';

  @override
  String get lookTitle => 'पूरा लुक';

  @override
  String get lookIntro =>
      'एक हेयरस्टाइल, एक दाढ़ी और एक मूँछ चुनें। वे आपके चेहरे पर एक साथ दिखते हैं।';

  @override
  String get lookIntroPhoto =>
      'एक हेयरस्टाइल, एक दाढ़ी और एक मूँछ चुनें। वे इस फ़ोटो पर एक साथ दिखते हैं।';

  @override
  String get lookSlotHair => 'हेयरस्टाइल';

  @override
  String get lookSlotBeard => 'दाढ़ी';

  @override
  String get lookSlotMoustache => 'मूँछ';

  @override
  String get lookNone => 'कोई नहीं';

  @override
  String get lookEmptySlot => 'कुछ चुना नहीं गया';

  @override
  String lookRemove(String name) {
    return '$name हटाएँ';
  }

  @override
  String get lookResetAll => 'सब रीसेट करें';

  @override
  String get lookClose => 'हो गया';

  @override
  String lookIncludedIn(String name) {
    return '$name में पहले से शामिल है';
  }

  @override
  String get lookNoStyles => 'अभी कोई स्टाइल उपलब्ध नहीं है।';

  @override
  String lookMoustacheReplaced(String beard, String moustache) {
    return '$beard में पहले से मूँछ है, इसलिए $moustache हटा दी गई।';
  }

  @override
  String lookBeardHasMoustache(String beard, String moustache) {
    return '$beard में पहले से मूँछ है। $moustache जोड़ने के लिए उसे हटाएँ या सिर्फ़ ठोड़ी वाली दाढ़ी चुनें।';
  }

  @override
  String get chipMoustaches => 'मूँछें';

  @override
  String get galleryTryTitle => 'इस फ़ोटो पर लुक आज़माएँ';

  @override
  String get galleryTryIntro =>
      'अपनी गैलरी से फ़ोटो चुनें, फिर उस पर हेयरस्टाइल, दाढ़ी और मूँछ आज़माएँ। आपकी मूल फ़ोटो कभी नहीं बदलती।';

  @override
  String get galleryTryButton => 'हेयरस्टाइल और दाढ़ी आज़माएँ';

  @override
  String get galleryTryNote =>
      'यह स्थिर फ़ोटो का प्रीव्यू है: New Looks आपकी फ़ोटो में चेहरा एक बार ढूँढता है और 3D स्टाइल उस पर फ़िट करता है। लाइव कैमरे की तरह यह हलचल का पीछा नहीं करता।';

  @override
  String get galleryTryCapturedNote =>
      'New Looks से ली गई फ़ोटो आपके \"New Looks\" एल्बम में रहती हैं। उन्हें देखने के लिए फ़ोटो खोलें।';

  @override
  String get galleryTryUnavailable =>
      'इस डिवाइस पर फ़ोटो पर लुक आज़माना अभी उपलब्ध नहीं है। आप फ़ोटो चुनकर देख सकते हैं और लाइव कैमरा इस्तेमाल कर सकते हैं।';

  @override
  String get galleryTryNoFace =>
      'इस फ़ोटो में साफ़ चेहरा नहीं मिला। ऐसी फ़ोटो आज़माएँ जिसमें चेहरा सामने से और अच्छी रोशनी में हो।';

  @override
  String get galleryTryFailed =>
      'यह फ़ोटो तैयार नहीं हो सकी। कोई दूसरी फ़ोटो आज़माएँ।';

  @override
  String get galleryTryFinding => 'चेहरा ढूँढा जा रहा है…';

  @override
  String get galleryTrySave => 'प्रीव्यू सहेजें';

  @override
  String get galleryTryChange => 'फ़ोटो बदलें';

  @override
  String get galleryTrySaved => 'प्रीव्यू आपकी फ़ोटो में सहेजा गया।';

  @override
  String get galleryTrySaveFailed => 'प्रीव्यू सहेजा नहीं जा सका।';

  @override
  String get galleryTryStillBadge => 'स्थिर फ़ोटो';
}
