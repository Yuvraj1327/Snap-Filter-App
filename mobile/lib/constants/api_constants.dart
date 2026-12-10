/// Constants describing the contract with the FastAPI backend.
abstract final class ApiConstants {
  /// Version prefix appended to `AppConfig.apiBaseUrl`.
  static const String versionPrefix = '/api/v1';

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 30);

  static const String authorizationHeader = 'Authorization';
  static const String bearerPrefix = 'Bearer ';
}
