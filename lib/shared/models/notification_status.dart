/// Receipt status for notification delivery and open events.
///
/// Wire value is [id]. Use with `Ulaq.receipt`, e.g.
/// `Ulaq.receipt(nid: nid, status: UlaqNotificationStatus.opened)`.
enum UlaqNotificationStatus {
  /// Device received the notification.
  delivered(1),

  /// User opened the notification.
  opened(2);

  /// Creates a notification status with its numeric wire [id].
  const UlaqNotificationStatus(this.id);

  /// Integer sent on the stats receipt payload.
  final int id;
}
