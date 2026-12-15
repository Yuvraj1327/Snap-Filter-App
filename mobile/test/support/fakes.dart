import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/auth/data/auth_repository.dart';
import 'package:snap_filter_app/features/localization/data/locale_store.dart';
import 'package:snap_filter_app/features/profile/data/profile_repository.dart' show ProfileRepository, formatDate;
import 'package:snap_filter_app/models/user_profile.dart';

const testConfig = AppConfig(
  environment: AppEnvironment.dev,
  apiBaseUrl: 'http://api.test',
  supabaseUrl: 'https://project.supabase.test',
  supabaseAnonKey: 'anon-key',
  supportEmail: '',
  websiteUrl: '',
  instagramUrl: '',
);

Map<String, dynamic> profileJson({
  String? name = 'Asha Rao',
  String lang = 'en',
  String? phone,
  String? dateOfBirth,
  String? photoUrl,
}) => {
  'id': '11111111-1111-1111-1111-111111111111',
  'email': 'asha@example.com',
  'full_name': name,
  'language_code': lang,
  'referral_code': 'ABCD1234',
  'phone_number': phone,
  'date_of_birth': dateOfBirth,
  'photo_url': photoUrl,
  'created_at': '2026-12-01T10:00:00Z',
  'updated_at': '2026-12-01T10:00:00Z',
};

UserProfile testProfile({String? name = 'Asha Rao'}) =>
    UserProfile.fromJson(profileJson(name: name));

/// In-memory Supabase Auth stand-in.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.hasSession = false, this.token = 'token-1'});

  @override
  bool hasSession;
  String? token;
  String? refreshedToken = 'token-2';

  AppException? signInError;
  AppException? signUpError;
  AppException? resendError;
  bool signUpReturnsSession = false;

  final calls = <String>[];
  final _events = StreamController<AuthSessionEvent>.broadcast();

  @override
  Stream<AuthSessionEvent> get events => _events.stream;

  void emit(AuthSessionEvent e) => _events.add(e);

  @override
  String? get accessToken => hasSession ? token : null;

  @override
  Future<String?> refresh() async {
    calls.add('refresh');
    if (refreshedToken == null) {
      hasSession = false;
      return null;
    }
    token = refreshedToken;
    return token;
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    calls.add('signIn:$email');
    if (signInError != null) throw signInError!;
    hasSession = true;
  }

  @override
  Future<SignUpResult> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    calls.add('signUp:$email:$fullName');
    if (signUpError != null) throw signUpError!;
    hasSession = signUpReturnsSession;
    return SignUpResult(hasSession: signUpReturnsSession);
  }

  AppException? googleError;

  /// Like the real one: only launches the browser. The session comes later, via [finishGoogle].
  @override
  Future<void> signInWithGoogle() async {
    calls.add('google');
    if (googleError != null) throw googleError!;
  }

  /// The user came back from the browser with a Google session.
  void finishGoogle() {
    hasSession = true;
    _events.add(AuthSessionEvent.signedIn);
  }

  @override
  Future<void> resendVerification(String email) async {
    calls.add('resend:$email');
    if (resendError != null) throw resendError!;
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    hasSession = false;
  }

  AppException? verifyPasswordError;
  AppException? changePasswordError;
  AppException? changeEmailError;

  /// The password the fake account accepts; anything else is `invalid_credentials`.
  String accountPassword = 'Correct-Horse-1';

  @override
  Future<void> verifyPassword({required String email, required String password}) async {
    calls.add('verifyPassword:$email');
    if (verifyPasswordError != null) throw verifyPasswordError!;
    if (password != accountPassword) {
      throw const AppException(code: 'invalid_credentials', message: 'Incorrect email or password.');
    }
  }

  @override
  Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    calls.add('changePassword:$currentPassword>$newPassword');
    if (changePasswordError != null) throw changePasswordError!;
    accountPassword = newPassword;
  }

  @override
  Future<void> changeEmail(String newEmail) async {
    calls.add('changeEmail:$newEmail');
    if (changeEmailError != null) throw changeEmailError!;
  }
}

/// Profile repository stand-in with scriptable results.
class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository({UserProfile? profile})
    : profile = profile ?? testProfile();

  UserProfile profile;
  Object? fetchError;
  Object? updateError;
  final updates = <Map<String, String?>>[];
  int fetchCount = 0;

  @override
  Future<UserProfile> fetchProfile() async {
    fetchCount++;
    if (fetchError != null) throw fetchError!;
    return profile;
  }

  @override
  Future<UserProfile> updateProfile({
    String? fullName,
    String? languageCode,
  }) async {
    updates.add({'full_name': fullName, 'language_code': languageCode});
    if (updateError != null) throw updateError!;
    profile = _with(
      fullName: fullName ?? profile.fullName,
      languageCode: languageCode ?? profile.languageCode,
    );
    return profile;
  }

  /// A copy of [profile] with some fields replaced (explicit nulls clear phone/date/photo).
  UserProfile _with({
    String? fullName,
    String? languageCode,
    String? phone,
    DateTime? dateOfBirth,
    String? photoUrl,
  }) =>
      UserProfile.fromJson({
        ...profileJson(
          name: fullName ?? profile.fullName,
          lang: languageCode ?? profile.languageCode,
          phone: phone,
          dateOfBirth: dateOfBirth == null ? null : formatDate(dateOfBirth),
          photoUrl: photoUrl,
        ),
      });

  final detailSaves = <Map<String, Object?>>[];
  final uploadedPhotos = <Uint8List>[];
  int photoRemovals = 0;
  final deletions = <String>[];
  Object? photoError;
  Object? deleteError;

  @override
  Future<UserProfile> updateDetails({
    required String fullName,
    required String? phoneNumber,
    required DateTime? dateOfBirth,
  }) async {
    detailSaves.add({'full_name': fullName, 'phone': phoneNumber, 'dob': dateOfBirth});
    if (updateError != null) throw updateError!;
    profile = _with(
      fullName: fullName,
      phone: phoneNumber,
      dateOfBirth: dateOfBirth,
      photoUrl: profile.photoUrl,
    );
    return profile;
  }

  @override
  Future<UserProfile> uploadPhoto(Uint8List jpegBytes) async {
    if (photoError != null) throw photoError!;
    uploadedPhotos.add(jpegBytes);
    profile = _with(
      phone: profile.phoneNumber,
      dateOfBirth: profile.dateOfBirth,
      photoUrl: 'https://photos.test/me.jpg',
    );
    return profile;
  }

  @override
  Future<UserProfile> removePhoto() async {
    if (photoError != null) throw photoError!;
    photoRemovals++;
    profile = _with(phone: profile.phoneNumber, dateOfBirth: profile.dateOfBirth);
    return profile;
  }

  @override
  Future<void> deleteAccount({required String password}) async {
    if (deleteError != null) throw deleteError!;
    deletions.add(password);
  }
}

typedef Handler = FutureOr<ResponseBody> Function(RequestOptions options);

/// Dio adapter that answers requests from a function, no network involved.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  Handler handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

Map<String, dynamic> errorBody(String code, String message) => {
  'error': {'code': code, 'message': message, 'details': null},
};

/// In-memory stand-in for the saved-language store.
class FakeLocaleStore implements LocaleStore {
  FakeLocaleStore([this.saved]);

  String? saved;
  int writes = 0;

  @override
  String? read() => saved;

  @override
  Future<void> write(String? code) async {
    writes++;
    saved = code;
  }
}
