import '../../../core/network/api_client.dart';
import 'notification_models.dart';

/// Device registration and the notification inbox, through FastAPI.
class NotificationRepository {
  NotificationRepository(this._api);

  final ApiClient _api;

  /// Registers (or re-assigns) this push token for the signed-in account. Returns the device id.
  Future<String> registerDevice({required String platform, required String pushToken}) async {
    final json = await _api.postJson('/devices', body: {'platform': platform, 'push_token': pushToken});
    return json['id'] as String;
  }

  Future<void> updateDeviceToken({required String deviceId, required String pushToken}) async {
    await _api.putJson('/devices/$deviceId', body: {'push_token': pushToken});
  }

  Future<void> removeDevice(String deviceId) => _api.deleteEmpty('/devices/$deviceId');

  Future<InboxPage> inbox({int pageSize = 50}) async =>
      InboxPage.fromJson(await _api.getJson('/notifications', query: {'page_size': pageSize}));

  Future<void> markRead(String notificationId) => _api.postEmpty('/notifications/$notificationId/read');
}
