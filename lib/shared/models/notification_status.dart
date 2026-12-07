/// Receipt status for notification delivery and open events.
///
/// Wire value is [id]. Use with `Ulaq.receipt`, e.g.
/// `Ulaq.receipt(nid: nid, status: NotificationStatus.opened)`.
enum NotificationStatus {
  /// Device received the notification.
  delivered(1),

  /// User opened the notification.
  opened(2);

  /// Creates a notification status with its numeric wire [id].
  const NotificationStatus(this.id);

  /// Integer sent on the stats receipt payload.
  final int id;
}

/// Alias for [NotificationStatus].
typedef UlaqNotificationStatus = NotificationStatus;
