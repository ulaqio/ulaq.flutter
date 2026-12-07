import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:ulaq/features/inbox/models/models.dart';
import 'package:ulaq/shared/models/models.dart';

/// Official Flutter client for the Ulaq push notification SDK.
///
/// [init] persists credentials to native storage (`io.ulaq:ulaq-android` on
/// Android, `UlaqCore` on iOS), collects device metadata natively, posts `/hi`,
/// and attaches foreground / tap FCM listeners.
abstract final class Ulaq {
  /// Log tag / prefix. Filter: `adb logcat -s Ulaq`.
  static const logTag = 'Ulaq';

  /// Default send API host for [inbox].
  static const defaultSendBaseUrl = 'https://send.ulaq.io';

  static const _channel = MethodChannel('ulaq');

  static String? _clientId;
  static String? _projectId;
  static String? _statsKey;
  static String? _userId;
  static String _sendBaseUrl = defaultSendBaseUrl;
  static bool _isTestDevice = false;
  static bool _attached = false;
  static bool _initialized = false;

  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  static StreamSubscription<String>? _onTokenRefreshSub;

  /// Non-error diagnostics. Defaults to [kDebugMode]; set via [init].
  static bool _logsEnabled = kDebugMode;

  /// Optional platform override (`android` / `ios`) for unit tests.
  @visibleForTesting
  static String? platformOverride;

  /// Optional flag to skip attaching FirebaseMessaging listeners in unit tests.
  @visibleForTesting
  static bool skipFirebaseAttachForTesting = false;

  /// True after a successful [init] in this isolate.
  static bool get isInitialized => _initialized;

  /// True when this install is marked as a QA/test device.
  static bool get isTestDevice => _isTestDevice;

  /// Stable install id cached from native storage after [init].
  static String? get clientId => _clientId;

  /// Bound application user id cached in this isolate, or null when logged out.
  static String? get userId => _userId;

  /// Resets in-memory state and cancels stream subscriptions in unit tests.
  @visibleForTesting
  static Future<void> resetForTesting() async {
    await _onMessageSub?.cancel();
    await _onMessageOpenedSub?.cancel();
    await _onTokenRefreshSub?.cancel();
    _onMessageSub = null;
    _onMessageOpenedSub = null;
    _onTokenRefreshSub = null;
    _clientId = null;
    _projectId = null;
    _statsKey = null;
    _userId = null;
    _sendBaseUrl = defaultSendBaseUrl;
    _isTestDevice = false;
    _attached = false;
    _initialized = false;
    _logsEnabled = kDebugMode;
    platformOverride = null;
    skipFirebaseAttachForTesting = false;
  }

  /// Retrieves the stable install id from native storage.
  static Future<String?> getClientId() async {
    if (_clientId != null) {
      return _clientId;
    }

    if (_platform() == null) {
      return null;
    }

    try {
      final id = await _channel.invokeMethod<String>('clientId');
      return _clientId = id?.toLowerCase();
    } on Object catch (error) {
      _logError('getClientId error: $error');
      return null;
    }
  }

  /// Persists credentials into native storage, posts device hello, and
  /// attaches foreground / tap listeners.
  static Future<void> init({
    required String projectId,
    required String statsKey,
    bool isTestDevice = false,
    String? userId,
    bool? enableLogs,
    String? sendBaseUrl,
  }) async {
    _logsEnabled = enableLogs ?? kDebugMode;

    final pid = projectId.trim();
    final key = statsKey.trim();

    if (pid.isEmpty) {
      throw ArgumentError.value(projectId, 'projectId', 'required');
    }

    if (key.isEmpty) {
      throw ArgumentError.value(statsKey, 'statsKey', 'required');
    }

    final trimmedUserId = userId?.trim();
    if (trimmedUserId != null && trimmedUserId.length > 128) {
      throw ArgumentError.value(userId, 'userId', 'max 128 characters');
    }

    final sendUrl = (sendBaseUrl ?? defaultSendBaseUrl).trim().replaceAll(
          RegExp(r'/+$'),
          '',
        );
    if (sendUrl.isEmpty) {
      throw ArgumentError.value(sendBaseUrl, 'sendBaseUrl', 'required');
    }

    _projectId = pid;
    _statsKey = key;
    _sendBaseUrl = sendUrl;
    _isTestDevice = isTestDevice;
    if (trimmedUserId != null && trimmedUserId.isNotEmpty) {
      _userId = trimmedUserId;
    }

    if (_platform() == null) {
      _log('init skip: unsupported platform');
      return;
    }

    _log('init start projectId=$pid isTestDevice=$isTestDevice');

    final args = await _helloArgs(
      projectId: pid,
      statsKey: key,
      isTestDevice: isTestDevice,
      userId: trimmedUserId != null && trimmedUserId.isNotEmpty
          ? trimmedUserId
          : null,
    );
    args['enableLogs'] = _logsEnabled;

    final id = await _channel.invokeMethod<String>('init', args);
    _clientId = id?.toLowerCase();
    _initialized = true;
    _log('init ok clientId=$_clientId');
    if (!skipFirebaseAttachForTesting) {
      attach();
    }
  }

  /// Associates this install with [userId] (call after sign-in) and immediately
  /// syncs `/hi` so `userId`-targeted notifications reach all of this user's
  /// devices.
  static Future<void> identify(String userId) async {
    final trimmed = userId.trim();
    if (trimmed.isEmpty || trimmed.length > 128) {
      throw ArgumentError.value(userId, 'userId', 'must be 1..128 characters');
    }

    _userId = trimmed;
    if (_platform() == null) {
      _log('identify skip: unsupported platform');
      return;
    }

    _log('identify userId=$trimmed');
    await _channel.invokeMethod<void>('identify', {'userId': trimmed});
  }

  /// Unlinks the bound [userId] from this device (call on sign-out) and
  /// immediately syncs `/hi` so personal `userId` pushes stop reaching it.
  static Future<void> logout() async {
    _userId = null;
    if (_platform() == null) {
      _log('logout skip: unsupported platform');
      return;
    }

    _log('logout');
    await _channel.invokeMethod<void>('logout');
  }

  /// Retrieves the persisted [userId] from native storage, or null.
  static Future<String?> getUserId() async {
    if (_userId != null) {
      return _userId;
    }
    if (_platform() == null) {
      return null;
    }
    try {
      final id = await _channel.invokeMethod<String>('userId');
      final trimmed = id?.trim();
      return _userId = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
    } on Object catch (error) {
      _logError('getUserId error: $error');
      return null;
    }
  }

  /// Updates the QA/test device flag at runtime and immediately syncs `/hi`.
  static Future<void> setTestDevice({required bool enabled}) async {
    _isTestDevice = enabled;

    if (_platform() == null) {
      _log('setTestDevice skip: unsupported platform');
      return;
    }

    _log('setTestDevice enabled=$enabled');
    await _channel.invokeMethod<void>('setTestDevice', {
      'isTestDevice': enabled,
    });
  }

  /// Fetches this install's receipt inbox for the last 7 days.
  static Future<List<InboxItem>> inbox() async {
    final projectId = _projectId;
    final statsKey = _statsKey;
    if (projectId == null || statsKey == null) {
      throw StateError('Call Ulaq.init before inbox');
    }

    final id = await getClientId();
    if (id == null || id.isEmpty) {
      throw StateError('clientId unavailable');
    }

    final pathAndQuery =
        '/$projectId/notifications/inbox/${Uri.encodeComponent(id)}';
    final unix = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final canonical = ['GET', pathAndQuery, '$unix', ''].join('\n');
    final digest = Hmac(
      sha256,
      utf8.encode(statsKey),
    ).convert(utf8.encode(canonical));
    final signature = base64Encode(digest.bytes);

    final uri = Uri.parse('$_sendBaseUrl/v1$pathAndQuery');
    _log('inbox request GET $uri');
    const timeout = Duration(seconds: 15);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set('x-timestamp', '$unix');
      request.headers.set('x-signature', signature);
      final response = await request.close().timeout(timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(timeout);
      _log('inbox response ${response.statusCode} $body');
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'inbox HTTP ${response.statusCode}: $body',
          uri: uri,
        );
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const FormatException('inbox: expected object');
      }
      if (decoded['status'] != true) {
        throw StateError('inbox failed: ${decoded['message'] ?? body}');
      }
      final rows = _inboxRows(decoded['data']);
      return [
        for (final item in rows)
          if (item is Map)
            InboxItem.fromJson(Map<String, dynamic>.from(item)),
      ];
    } finally {
      client.close(force: true);
    }
  }

  static List<dynamic> _inboxRows(Object? data) {
    if (data is List) {
      return data;
    }
    if (data is Map) {
      final items = data['items'];
      if (items is List) {
        return items;
      }
    }
    return const [];
  }

  /// Attaches foreground delivered and notification-open listeners.
  static void attach() {
    if (!_initialized) {
      throw StateError('Call Ulaq.init before attach');
    }

    if (_attached) {
      _log('attach skip: already attached');
      return;
    }

    _attached = true;
    _log('attach listeners');

    if (_platform() != 'android') {
      _onMessageSub = FirebaseMessaging.onMessage.listen(
        (message) {
          _log('onMessage data=${message.data}');
          unawaited(
            _receiptFromMessage(message, UlaqNotificationStatus.delivered),
          );
        },
        onError: (Object error) => _logError('onMessage error: $error'),
      );
    }

    _onMessageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) {
        _log('onMessageOpenedApp data=${message.data}');
        unawaited(_receiptFromMessage(message, UlaqNotificationStatus.opened));
      },
      onError: (Object error) => _logError('onMessageOpenedApp error: $error'),
    );

    // Keep using onTokenRefresh for firebase_messaging 15–17 compatibility.
    // ignore: deprecated_member_use
    _onTokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
      (token) {
        _log('onTokenRefresh');
        unawaited(syncToken(token: token));
      },
      onError: (Object error) => _logError('onTokenRefresh error: $error'),
    );

    unawaited(_openFromTerminated());
  }

  static Future<void> _openFromTerminated() async {
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        _log('getInitialMessage data=${initial.data}');
        await _receiptFromMessage(initial, UlaqNotificationStatus.opened);
      } else {
        _log('getInitialMessage null');
      }
    } on Object catch (error) {
      _logError('getInitialMessage error: $error');
    }
  }

  /// Optional Dart fallback for delivered receipts inside
  /// `FirebaseMessaging.onBackgroundMessage`.
  static Future<void> onBackgroundMessage(RemoteMessage message) async {
    _log('onBackgroundMessage data=${message.data}');
    await _receiptFromMessage(message, UlaqNotificationStatus.delivered);
  }

  /// Posts device hello via native HTTP.
  static Future<void> hello({String? token}) async {
    if (_platform() == null) {
      _log('hello skip: unsupported platform');
      return;
    }

    final args = await _helloArgs(token: token, isTestDevice: _isTestDevice);
    _log('hello invoke token=${args['token'] != null}');
    await _channel.invokeMethod<void>('hello', args);
  }

  /// Syncs the FCM registration token via [hello].
  static Future<void> syncToken({String? token}) async {
    final trimmed = token?.trim();
    final value = (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : await _fcmToken();

    if (value == null || value.isEmpty) {
      _log('syncToken skip: empty token');
      return;
    }

    _log('syncToken');
    await hello(token: value);
  }

  /// Posts one delivery or open receipt via native HTTP.
  static Future<void> receipt({
    required String nid,
    required UlaqNotificationStatus status,
  }) async {
    final trimmed = nid.trim();

    if (trimmed.isEmpty) {
      _log('receipt skip: empty nid');
      return;
    }

    if (_platform() == null) {
      _log('receipt skip: unsupported platform');
      return;
    }

    _log('receipt invoke nid=$trimmed status=${status.id}');
    await _channel.invokeMethod<void>('receipt', {
      'nid': trimmed,
      'status': status.id,
    });
  }

  static Future<void> _receiptFromMessage(
    RemoteMessage message,
    UlaqNotificationStatus status,
  ) async {
    try {
      final nid = message.data['nid']?.toString().trim();
      if (nid == null || nid.isEmpty) {
        _log('receiptFromMessage skip: no nid keys=${message.data.keys}');
        return;
      }
      await receipt(nid: nid, status: status);
    } on Object catch (error) {
      _logError('receiptFromMessage error: $error');
    }
  }

  static Future<Map<String, Object?>> _helloArgs({
    String? projectId,
    String? statsKey,
    String? token,
    bool? isTestDevice,
    String? userId,
  }) async {
    final resolvedToken = token ?? await _fcmToken();

    _log(
      'helloArgs token=${resolvedToken != null} isTestDevice=$isTestDevice',
    );

    return <String, Object?>{
      if (projectId != null) 'projectId': projectId,
      if (statsKey != null) 'statsKey': statsKey,
      'locale': Platform.localeName,
      'debugMode': kDebugMode,
      if (isTestDevice != null) 'isTestDevice': isTestDevice,
      if (userId != null) 'userId': userId,
      if (resolvedToken != null) 'token': resolvedToken,
    };
  }

  static Future<String?> _fcmToken() async {
    try {
      if (!await FirebaseMessaging.instance.isSupported()) {
        _log('fcmToken skip: unsupported');
        return null;
      }

      // Keep using getToken for firebase_messaging 15–17 compatibility.
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.trim().isEmpty) {
        _log('fcmToken skip: empty');
        return null;
      }
      return token.trim();
    } on Object catch (error) {
      _logError('fcmToken error: $error');
      return null;
    }
  }

  static String? _platform() {
    if (platformOverride != null) {
      return platformOverride;
    }
    if (kIsWeb) {
      return null;
    }
    if (Platform.isAndroid) {
      return 'android';
    }
    if (Platform.isIOS) {
      return 'ios';
    }
    return null;
  }

  static void _log(String message) {
    if (!_logsEnabled) {
      return;
    }
    debugPrint('$logTag $message');
  }

  static void _logError(String message) {
    debugPrint('$logTag $message');
  }
}
