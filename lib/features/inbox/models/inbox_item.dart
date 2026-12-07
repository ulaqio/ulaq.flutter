import 'package:flutter/foundation.dart';

Map<String, dynamic> _stringKeyedMap(Object? value) {
  if (value is! Map) {
    return const <String, dynamic>{};
  }
  return Map<String, dynamic>.unmodifiable(
    value.map((key, val) => MapEntry(key.toString(), val)),
  );
}

InboxNotification? _notificationFromJson(Object? value) {
  if (value is! Map) {
    return null;
  }
  return InboxNotification.fromJson(
    value.map((key, val) => MapEntry(key.toString(), val)),
  );
}

/// FCM `notification` block on an inbox row.
@immutable
class InboxNotification {
  /// Creates a notification payload.
  const InboxNotification({
    this.title,
    this.body,
    this.image,
  });

  /// Deserializes from a JSON map.
  factory InboxNotification.fromJson(Map<String, dynamic> json) {
    return InboxNotification(
      title: json['title'] as String?,
      body: json['body'] as String?,
      image: json['image'] as String?,
    );
  }

  /// Notification title.
  final String? title;

  /// Notification body.
  final String? body;

  /// Optional image URL.
  final String? image;

  /// Serializes this payload to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        if (title != null) 'title': title,
        if (body != null) 'body': body,
        if (image != null) 'image': image,
      };

  /// Returns a copy with updated fields.
  InboxNotification copyWith({
    String? title,
    String? body,
    String? image,
  }) {
    return InboxNotification(
      title: title ?? this.title,
      body: body ?? this.body,
      image: image ?? this.image,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InboxNotification &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          body == other.body &&
          image == other.image;

  @override
  int get hashCode => Object.hash(title, body, image);

  @override
  String toString() =>
      'InboxNotification(title: $title, body: $body, image: $image)';
}

/// One notification row returned by `Ulaq.inbox()`.
@immutable
class InboxItem {
  /// Creates an inbox item.
  const InboxItem({
    required this.nid,
    required this.sentAt,
    this.topic,
    this.notification,
    this.data = const <String, dynamic>{},
  });

  /// Deserializes from a JSON map.
  factory InboxItem.fromJson(Map<String, dynamic> json) {
    return InboxItem(
      nid: json['nid'] as String,
      sentAt: DateTime.parse(json['sentAt'] as String),
      topic: json['topic'] as String?,
      notification: _notificationFromJson(json['notification']),
      data: _stringKeyedMap(json['data']),
    );
  }

  /// Notification id.
  final String nid;

  /// When the notification was sent (UTC).
  final DateTime sentAt;

  /// Topic key when the send targeted a topic.
  final String? topic;

  /// Visible notification payload, when present.
  final InboxNotification? notification;

  /// Custom data map from the send.
  final Map<String, dynamic> data;

  /// Serializes this item to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'nid': nid,
        'sentAt': sentAt.toUtc().toIso8601String(),
        if (topic != null) 'topic': topic,
        if (notification != null) 'notification': notification!.toJson(),
        'data': data,
      };

  /// Returns a copy with updated fields.
  InboxItem copyWith({
    String? nid,
    DateTime? sentAt,
    String? topic,
    InboxNotification? notification,
    Map<String, dynamic>? data,
  }) {
    return InboxItem(
      nid: nid ?? this.nid,
      sentAt: sentAt ?? this.sentAt,
      topic: topic ?? this.topic,
      notification: notification ?? this.notification,
      data: data ?? this.data,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InboxItem &&
          runtimeType == other.runtimeType &&
          nid == other.nid &&
          sentAt == other.sentAt &&
          topic == other.topic &&
          notification == other.notification &&
          mapEquals(data, other.data);

  @override
  int get hashCode =>
      Object.hash(nid, sentAt, topic, notification, Object.hashAll(data.entries));

  @override
  String toString() =>
      'InboxItem(nid: $nid, sentAt: $sentAt, topic: $topic, notification: $notification, data: $data)';
}
