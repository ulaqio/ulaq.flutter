import 'package:flutter/foundation.dart';

Map<String, dynamic> _stringKeyedMap(Object? value) {
  if (value is! Map) {
    return const <String, dynamic>{};
  }
  return Map<String, dynamic>.unmodifiable(
    value.map((key, val) => MapEntry(key.toString(), val)),
  );
}

UlaqInboxNotification? _notificationFromJson(Object? value) {
  if (value is! Map) {
    return null;
  }
  return UlaqInboxNotification.fromJson(
    value.map((key, val) => MapEntry(key.toString(), val)),
  );
}

/// FCM `notification` block on an Ulaq inbox row.
@immutable
class UlaqInboxNotification {
  /// Creates a notification payload.
  const UlaqInboxNotification({
    this.title,
    this.body,
    this.image,
  });

  /// Deserializes from a JSON map.
  factory UlaqInboxNotification.fromJson(Map<String, dynamic> json) {
    return UlaqInboxNotification(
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
  UlaqInboxNotification copyWith({
    String? title,
    String? body,
    String? image,
  }) {
    return UlaqInboxNotification(
      title: title ?? this.title,
      body: body ?? this.body,
      image: image ?? this.image,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UlaqInboxNotification &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          body == other.body &&
          image == other.image;

  @override
  int get hashCode => Object.hash(title, body, image);

  @override
  String toString() =>
      'UlaqInboxNotification(title: $title, body: $body, image: $image)';
}

/// One notification row returned by `Ulaq.inbox()`.
@immutable
class UlaqInboxItem {
  /// Creates an inbox item.
  const UlaqInboxItem({
    required this.nid,
    required this.sentAt,
    this.topic,
    this.notification,
    this.data = const <String, dynamic>{},
  });

  /// Deserializes from a JSON map.
  factory UlaqInboxItem.fromJson(Map<String, dynamic> json) {
    return UlaqInboxItem(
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
  final UlaqInboxNotification? notification;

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
  UlaqInboxItem copyWith({
    String? nid,
    DateTime? sentAt,
    String? topic,
    UlaqInboxNotification? notification,
    Map<String, dynamic>? data,
  }) {
    return UlaqInboxItem(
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
      other is UlaqInboxItem &&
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
      'UlaqInboxItem(nid: $nid, sentAt: $sentAt, topic: $topic, notification: $notification, data: $data)';
}
