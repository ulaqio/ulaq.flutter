import 'package:flutter/foundation.dart';

/// Cross-platform foreground notification presentation options.
///
/// Controls how Ulaq renders notifications received while the app is in the
/// foreground on both Android (native `UlaqNotifications`) and iOS
/// (`UNNotificationPresentationOptions` via `firebase_messaging`).
@immutable
class UlaqForegroundOptions {
  /// Creates foreground notification presentation options.
  const UlaqForegroundOptions({
    this.enabled = true,
    this.alert = true,
    this.sound = true,
    this.badge = true,
    this.channelId,
    this.channelName,
  });

  /// Master switch enabling or disabling automatic foreground notifications.
  final bool enabled;

  /// Show visual banner/list alert on iOS (ignored when [enabled] is false).
  final bool alert;

  /// Play notification sound on Android and iOS (ignored when [enabled] is false).
  final bool sound;

  /// Update app icon badge on iOS (ignored when [enabled] is false).
  final bool badge;

  /// Optional custom Android notification channel ID.
  final String? channelId;

  /// Optional custom Android notification channel display name.
  final String? channelName;

  /// Serializes options for the native platform channel.
  Map<String, Object?> toMap() => <String, Object?>{
        'enabled': enabled,
        'alert': alert,
        'sound': sound,
        'badge': badge,
        if (channelId != null) 'channelId': channelId,
        if (channelName != null) 'channelName': channelName,
      };

  /// Returns a copy with updated fields.
  UlaqForegroundOptions copyWith({
    bool? enabled,
    bool? alert,
    bool? sound,
    bool? badge,
    String? channelId,
    String? channelName,
  }) {
    return UlaqForegroundOptions(
      enabled: enabled ?? this.enabled,
      alert: alert ?? this.alert,
      sound: sound ?? this.sound,
      badge: badge ?? this.badge,
      channelId: channelId ?? this.channelId,
      channelName: channelName ?? this.channelName,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UlaqForegroundOptions &&
          runtimeType == other.runtimeType &&
          enabled == other.enabled &&
          alert == other.alert &&
          sound == other.sound &&
          badge == other.badge &&
          channelId == other.channelId &&
          channelName == other.channelName;

  @override
  int get hashCode =>
      Object.hash(enabled, alert, sound, badge, channelId, channelName);

  @override
  String toString() =>
      'UlaqForegroundOptions(enabled: $enabled, alert: $alert, sound: $sound, '
      'badge: $badge, channelId: $channelId, channelName: $channelName)';
}
