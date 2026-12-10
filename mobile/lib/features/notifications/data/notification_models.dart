/// One entry of the customer's notification inbox (`GET /notifications`).
class InboxItem {
  const InboxItem({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.readAt,
  });

  factory InboxItem.fromJson(Map<String, dynamic> json) => InboxItem(
        id: json['id'] as String,
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
        readAt: DateTime.tryParse(json['read_at'] as String? ?? ''),
      );

  final String id;
  final String title;
  final String body;
  final DateTime? createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  InboxItem asRead() =>
      InboxItem(id: id, title: title, body: body, createdAt: createdAt, readAt: readAt ?? DateTime.now());
}

class InboxPage {
  const InboxPage({required this.items, required this.unreadCount, required this.total});

  factory InboxPage.fromJson(Map<String, dynamic> json) => InboxPage(
        items: [
          for (final i in json['items'] as List<dynamic>? ?? const [])
            InboxItem.fromJson(i as Map<String, dynamic>),
        ],
        unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
      );

  final List<InboxItem> items;
  final int unreadCount;
  final int total;
}
