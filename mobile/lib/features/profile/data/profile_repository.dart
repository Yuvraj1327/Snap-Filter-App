import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../models/user_profile.dart';

/// Profile access through FastAPI (`/api/v1/users/me/...`). The backend is the
/// only writer; the app never talks to the profiles table directly.
class ProfileRepository {
  /// [storageHttp] is the HTTP client used for the one-time signed upload URL; it
  /// carries no Authorization header (the URL's own token authorises the upload).
  ProfileRepository(this._api, {Dio? storageHttp}) : _storageHttp = storageHttp ?? Dio();

  final ApiClient _api;
  final Dio _storageHttp;

  /// Also serves as the "verify my token against FastAPI" call after login.
  Future<UserProfile> fetchProfile() async =>
      UserProfile.fromJson(await _api.getJson('/users/me/profile'));

  /// Sends only the fields the backend allows users to edit (`full_name`,
  /// `language_code`); role and other fields are rejected server-side.
  Future<UserProfile> updateProfile({String? fullName, String? languageCode}) async {
    final body = <String, dynamic>{
      'full_name': ?fullName,
      'language_code': ?languageCode,
    };
    return UserProfile.fromJson(
      await _api.patchJson('/users/me/profile', body: body),
    );
  }

  /// Saves the name and the optional details together. A null phone number or date of
  /// birth clears it on the account.
  Future<UserProfile> updateDetails({
    required String fullName,
    required String? phoneNumber,
    required DateTime? dateOfBirth,
  }) async {
    return UserProfile.fromJson(
      await _api.patchJson('/users/me/profile', body: {
        'full_name': fullName,
        'phone_number': phoneNumber,
        'date_of_birth': dateOfBirth == null ? null : formatDate(dateOfBirth),
      }),
    );
  }

  /// Uploads [jpegBytes] as the profile photo: signed URL from the backend, direct upload
  /// to storage, then the backend confirms the file and returns the updated profile.
  Future<UserProfile> uploadPhoto(Uint8List jpegBytes) async {
    final signed = await _api.postJson('/users/me/photo/upload-url', body: {'filename': 'photo.jpg'});
    final url = signed['upload_url'] as String?;
    final path = signed['path'] as String?;
    if (url == null || path == null) throw const AppException.unknown();
    await _putToStorage(url, jpegBytes);
    return UserProfile.fromJson(await _api.patchJson('/users/me/photo', body: {'photo_path': path}));
  }

  Future<UserProfile> removePhoto() async =>
      UserProfile.fromJson(await _api.deleteJson('/users/me/photo'));

  /// Permanently deletes the account (needs the current password).
  Future<void> deleteAccount({required String password}) =>
      _api.postEmpty('/users/me/account-deletion', body: {'password': password, 'confirm': true});

  Future<void> _putToStorage(String url, Uint8List bytes) async {
    final Response<dynamic> response;
    try {
      response = await _storageHttp.put<dynamic>(
        url,
        data: FormData.fromMap({
          'cacheControl': '3600',
          'file': MultipartFile.fromBytes(bytes, filename: 'photo.jpg', contentType: DioMediaType('image', 'jpeg')),
        }),
        options: Options(headers: {'x-upsert': 'false'}, validateStatus: (_) => true),
      );
    } on DioException catch (e) {
      throw switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          const AppException.timeout(),
        DioExceptionType.connectionError => const AppException.network(),
        _ => const AppException.unknown(),
      };
    }
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw AppException(
        code: 'upload_failed',
        message: 'The photo could not be uploaded. Please try again.',
        statusCode: status,
      );
    }
  }
}

/// `yyyy-MM-dd`, the date format the API uses.
String formatDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
