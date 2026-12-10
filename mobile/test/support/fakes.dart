import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:snap_filter_app/config/app_config.dart';
import 'package:snap_filter_app/core/errors/app_exception.dart';
import 'package:snap_filter_app/features/auth/data/auth_repository.dart';
import 'package:snap_filter_app/features/localization/data/locale_store.dart';
import 'package:snap_filter_app/features/profile/data/profile_repository.dart';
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
}) => {
  'id': '11111111-1111-1111-1111-111111111111',
  'email': 'asha@example.com',
  'full_name': name,
  'language_code': lang,
  'referral_code': 'ABCD1234',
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
    profile = UserProfile.fromJson({
      ...profileJson(),
      'full_name': fullName ?? profile.fullName,
      'language_code': languageCode ?? profile.languageCode,
    });
    return profile;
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
