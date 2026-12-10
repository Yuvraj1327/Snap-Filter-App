/// Single error type surfaced by the data layer (services/repositories).
///
/// It mirrors the backend error envelope documented in docs/ARCHITECTURE.md:
///
/// ```json
/// {"error": {"code": "not_found", "message": "...", "details": null}}
/// ```
class AppException implements Exception {
  const AppException({
    required this.code,
    required this.message,
    this.statusCode,
    this.details,
  });

  /// Error used when the server could not be reached at all.
  const AppException.network()
      : code = 'network_error',
        message = 'Unable to reach the server. Check your connection.',
        statusCode = null,
        details = null;

  /// Error used when the server did not answer in time.
  const AppException.timeout()
      : code = 'timeout',
        message = 'The server took too long to respond. Please try again.',
        statusCode = null,
        details = null;

  /// Error used for anything that does not match the backend envelope.
  const AppException.unknown([this.statusCode])
      : code = 'unknown_error',
        message = 'Something went wrong. Please try again.',
        details = null;

  /// Parses the backend error envelope. Falls back to [AppException.unknown]
  /// when the body does not match the expected shape.
  factory AppException.fromResponseBody(Object? body, {int? statusCode}) {
    if (body is Map<String, dynamic>) {
      final error = body['error'];
      if (error is Map<String, dynamic> &&
          error['code'] is String &&
          error['message'] is String) {
        return AppException(
          code: error['code'] as String,
          message: error['message'] as String,
          statusCode: statusCode,
          details: error['details'],
        );
      }
    }
    return AppException.unknown(statusCode);
  }

  final String code;
  final String message;
  final int? statusCode;
  final Object? details;

  bool get isNetworkProblem => code == 'network_error' || code == 'timeout';

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => 'AppException($code, status: $statusCode): $message';
}
