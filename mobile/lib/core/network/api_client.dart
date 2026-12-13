import 'package:dio/dio.dart';

import '../../config/app_config.dart';
import '../../constants/api_constants.dart';
import '../errors/app_exception.dart';
import 'access_token_provider.dart';

/// The one HTTP entry point to the FastAPI backend.
///
/// - Prepends `<API_BASE_URL>/api/v1`.
/// - Attaches the Supabase access token (never logged).
/// - On a 401 it refreshes the session once and retries; if that still fails
///   it calls [onSessionExpired] so the app can sign the user out.
/// - Converts every failure into an [AppException] (backend error envelope,
///   timeouts and connectivity problems), so callers never see Dio types.
class ApiClient {
  ApiClient({
    required AppConfig config,
    required AccessTokenProvider tokens,
    required this.onSessionExpired,
    Dio? dio,
  })  : _tokens = tokens,
        _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = '${config.apiBaseUrl}${ApiConstants.versionPrefix}'
      ..connectTimeout = ApiConstants.connectTimeout
      ..receiveTimeout = ApiConstants.receiveTimeout
      ..sendTimeout = ApiConstants.receiveTimeout
      ..headers['Accept'] = 'application/json'
      // We map non-2xx ourselves so the envelope is always parsed.
      ..validateStatus = (_) => true;
  }

  final Dio _dio;
  final AccessTokenProvider _tokens;

  /// Called when the server rejects the token even after a refresh.
  final void Function() onSessionExpired;

  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, dynamic>? query,
  }) =>
      _send('GET', path, query: query);

  /// GET for endpoints that answer with a JSON array (e.g. `/filters/featured`).
  Future<List<dynamic>> getJsonList(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final data = await _sendRaw('GET', path, query: query);
    if (data is List<dynamic>) return data;
    throw const AppException.unknown();
  }

  Future<Map<String, dynamic>> patchJson(
    String path, {
    required Map<String, dynamic> body,
  }) =>
      _send('PATCH', path, body: body);

  Future<Map<String, dynamic>> postJson(
    String path, {
    required Map<String, dynamic> body,
  }) =>
      _send('POST', path, body: body);

  Future<Map<String, dynamic>> putJson(
    String path, {
    required Map<String, dynamic> body,
  }) =>
      _send('PUT', path, body: body);

  /// POST whose success response has no body (204).
  Future<void> postEmpty(String path, {Map<String, dynamic>? body}) =>
      _send('POST', path, body: body, allowEmpty: true);

  /// DELETE that answers with a JSON body (e.g. the updated profile).
  Future<Map<String, dynamic>> deleteJson(String path) => _send('DELETE', path);

  /// DELETE whose success response has no body (204).
  Future<void> deleteEmpty(String path) => _send('DELETE', path, allowEmpty: true);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    bool allowEmpty = false,
  }) async {
    final data = await _sendRaw(method, path, body: body, query: query, allowEmpty: allowEmpty);
    if (data is Map<String, dynamic>) return data;
    if (allowEmpty && (data == null || data == '')) return const <String, dynamic>{};
    throw const AppException.unknown();
  }

  /// Sends the request (with the 401 -> refresh -> retry handling) and returns the decoded body of
  /// a 2xx response as is; non-2xx answers throw the mapped [AppException].
  Future<Object?> _sendRaw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    bool allowEmpty = false,
  }) async {
    var response = await _request(method, path, body, _tokens.accessToken, query);

    if (response.statusCode == 401) {
      final fresh = await _tokens.refresh();
      if (fresh != null) {
        response = await _request(method, path, body, fresh, query);
      }
      if (response.statusCode == 401) {
        onSessionExpired();
        throw AppException.fromResponseBody(response.data, statusCode: 401);
      }
    }

    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) {
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      if (data is List<dynamic>) return data;
      if (allowEmpty && (data == null || data == '')) return data;
      throw AppException.unknown(status);
    }
    throw AppException.fromResponseBody(response.data, statusCode: status);
  }

  Future<Response<dynamic>> _request(
    String method,
    String path,
    Map<String, dynamic>? body,
    String? token,
    Map<String, dynamic>? query,
  ) async {
    try {
      return await _dio.request<dynamic>(
        path,
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          headers: {
            if (token != null && token.isNotEmpty)
              ApiConstants.authorizationHeader:
                  '${ApiConstants.bearerPrefix}$token',
          },
        ),
      );
    } on DioException catch (e) {
      throw switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          const AppException.timeout(),
        DioExceptionType.connectionError => const AppException.network(),
        _ => e.error is AppException
            ? e.error! as AppException
            : const AppException.unknown(),
      };
    }
  }
}
