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

  /// Official Firebase Installations Service (FIS) FID shape: 22-character
  /// unpadded URL-safe Base64 starting with `c`, `d`, `e`, or `f`, or legacy
  /// 11-character unpadded URL-safe Base64 migrated from Android Instance ID.
  static final RegExp fidPattern = RegExp(
    r'^(?:[A-Za-z0-9_-]{11}|[cdef][A-Za-z0-9_-]{21})$',
  );

  /// Valid notification identifier (`nid`) pattern aligned with Ulaq backend.
  static final RegExp nidPattern = RegExp(r'^[A-Za-z0-9._:-]{1,128}$');

  static const _channel = MethodChannel('ulaq');

  static String? _clientId;
  static String? _projectId;
  static String? _statsKey;
  static String? _userId;
  static String? _fid;
  static String? _registrationId;
  static String _sendBaseUrl = defaultSendBaseUrl;
  static bool _isTestDevice = false;
  static UlaqForegroundOptions _foregroundOptions =
      const UlaqForegroundOptions();
  static bool _fidEnabled = false;
  static bool _attached = false;
  static bool _initialized = false;

  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  static StreamSubscription<String>? _onRegisteredSub;
  static StreamSubscription<String>? _onUnregisteredSub;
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

  /// True when incoming notification pushes are automatically displayed while
  /// the app is in the foreground on both Android and iOS (default: `true`).
  static bool get showForegroundNotifications => _foregroundOptions.enabled;

  /// Currently configured foreground notification presentation options.
  static UlaqForegroundOptions get foregroundOptions => _foregroundOptions;

  /// True when Firebase Installation ID (FID) registration mode is active.
  static bool get isFidEnabled => _fidEnabled;

  /// Stable install id cached from native storage after [init].
  static String? get clientId => _clientId;

  /// Bound application user id cached in this isolate, or null when logged out.
  static String? get userId => _userId;

  /// Latest Firebase Installation ID (FID) synced in this isolate, or null.
  static String? get fid => _fid;

  /// Latest active push registration identifier (FID or legacy FCM token)
  /// synced in this isolate, or null.
  static String? get registrationId => _registrationId;

  /// True when [value] matches the Firebase Installation ID (FID) format.
  static bool isFid(String value) => fidPattern.hasMatch(value.trim());

  /// Resets in-memory state and cancels stream subscriptions in unit tests.
  @visibleForTesting
  static Future<void> resetForTesting() async {
    await _onMessageSub?.cancel();
    await _onMessageOpenedSub?.cancel();
    await _onRegisteredSub?.cancel();
    await _onUnregisteredSub?.cancel();
    await _onTokenRefreshSub?.cancel();
    _onMessageSub = null;
    _onMessageOpenedSub = null;
    _onRegisteredSub = null;
    _onUnregisteredSub = null;
    _onTokenRefreshSub = null;
    _clientId = null;
    _projectId = null;
    _statsKey = null;
    _userId = null;
    _fid = null;
    _registrationId = null;
    _sendBaseUrl = defaultSendBaseUrl;
    _isTestDevice = false;
    _foregroundOptions = const UlaqForegroundOptions();
    _fidEnabled = false;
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
  /// attaches foreground / tap / registration listeners.
  ///
  /// When [useFid] is omitted, Ulaq automatically detects whether Firebase
  /// Installation ID (FID) registration is enabled in `AndroidManifest.xml`
  /// (`firebase_messaging_installation_id_enabled`) or `Info.plist`
  /// (`FirebaseMessagingInstallationIdEnabled`).
  ///
  /// - In **FID mode**, Ulaq subscribes to `onRegistered` / `onUnregistered`
  ///   and invokes `FirebaseMessaging.instance.register()`.
  /// - In **legacy mode**, Ulaq continues using `getToken()` and
  ///   `onTokenRefresh` during Google's migration window.
  static Future<void> init({
    required String projectId,
    required String statsKey,
    bool isTestDevice = false,
    String? userId,
    bool? enableLogs,
    String? sendBaseUrl,
    bool? useFid,
    bool showForegroundNotifications = true,
    UlaqForegroundOptions? foregroundOptions,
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

    final effectiveForeground = foregroundOptions ??
        UlaqForegroundOptions(enabled: showForegroundNotifications);

    _projectId = pid;
    _statsKey = key;
    _sendBaseUrl = sendUrl;
    _isTestDevice = isTestDevice;
    _foregroundOptions = effectiveForeground;
    if (trimmedUserId != null && trimmedUserId.isNotEmpty) {
      _userId = trimmedUserId;
    }

    if (_platform() == null) {
      _log('init skip: unsupported platform');
      return;
    }

    _fidEnabled = useFid ?? await _detectNativeFidEnabled();
    if (useFid == null && !_fidEnabled && _platform() == 'ios') {
      _log(
        'FID mode is not enabled in ios/Runner/Info.plist '
        '(add FirebaseMessagingInstallationIdEnabled=true). '
        'Falling back to legacy FCM token mode.',
      );
    }
    _log(
      'init start projectId=$pid isTestDevice=$isTestDevice '
      'fidMode=$_fidEnabled',
    );

    final args = await _helloArgs(
      projectId: pid,
      statsKey: key,
      isTestDevice: isTestDevice,
      userId: trimmedUserId != null && trimmedUserId.isNotEmpty
          ? trimmedUserId
          : null,
      resolveLegacyToken: !_fidEnabled && !skipFirebaseAttachForTesting,
    );
    args['enableLogs'] = _logsEnabled;
    args['showForegroundNotifications'] = effectiveForeground.enabled;
    args['foregroundOptions'] = effectiveForeground.toMap();

    final id = await _channel.invokeMethod<String>('init', args);
    _clientId = id?.toLowerCase();
    _initialized = true;
    _log('init ok clientId=$_clientId');
    if (!skipFirebaseAttachForTesting) {
      if (_platform() == 'ios') {
        unawaited(_applyIosForegroundPresentation(effectiveForeground));
      }
      attach();
      if (_fidEnabled) {
        unawaited(_registerFid());
      }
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

  /// Enables or disables automatic foreground notification display across both
  /// Android (native Ulaq foreground renderer) and iOS (APNs presentation
  /// options). Defaults to `true`.
  static Future<void> setShowForegroundNotifications({
    required bool enabled,
  }) async {
    _foregroundOptions = _foregroundOptions.copyWith(enabled: enabled);

    if (_platform() == null) {
      _log('setShowForegroundNotifications skip: unsupported platform');
      return;
    }

    _log('setShowForegroundNotifications enabled=$enabled');
    await _channel.invokeMethod<void>('setShowForegroundNotifications', {
      'enabled': enabled,
    });

    if (_platform() == 'ios' && !skipFirebaseAttachForTesting) {
      await _applyIosForegroundPresentation(_foregroundOptions);
    }
  }

  /// Configures granular foreground notification presentation options across
  /// Android and iOS.
  static Future<void> setForegroundOptions(
    UlaqForegroundOptions options,
  ) async {
    _foregroundOptions = options;

    if (_platform() == null) {
      _log('setForegroundOptions skip: unsupported platform');
      return;
    }

    _log('setForegroundOptions $options');
    await _channel.invokeMethod<void>('setForegroundOptions', options.toMap());

    if (_platform() == 'ios' && !skipFirebaseAttachForTesting) {
      await _applyIosForegroundPresentation(options);
    }
  }

  /// Cancels an active notification from the device tray (Android) or
  /// Notification Center (iOS) by [tag] and/or [nid].
  static Future<void> cancelNotification({String? tag, String? nid}) async {
    final cleanTag = _trimmedNonEmpty(tag);
    final cleanNid = _trimmedNonEmpty(nid);
    if (cleanTag == null && cleanNid == null) {
      return;
    }
    if (_platform() == null) {
      _log('cancelNotification skip: unsupported platform');
      return;
    }

    _log('cancelNotification tag=$cleanTag nid=$cleanNid');
    await _channel.invokeMethod<void>('cancelNotification', {
      if (cleanTag != null) 'tag': cleanTag,
      if (cleanNid != null) 'nid': cleanNid,
    });
  }

  /// True when [message] carries an Ulaq silent recall (`ulaq_action = "cancel"`)
  /// command. Host apps listening to `FirebaseMessaging.onMessage` can check
  /// this to avoid displaying or processing recall control messages.
  static bool isRecallMessage(RemoteMessage message) {
    final action = message.data['ulaq_action']?.toString().trim().toLowerCase();
    return action == 'cancel';
  }

  /// Fetches this install's receipt inbox for the last 7 days.
  static Future<List<UlaqInboxItem>> inbox() async {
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
        '/${Uri.encodeComponent(projectId)}/notifications/inbox/${Uri.encodeComponent(id)}';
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
            UlaqInboxItem.fromJson(Map<String, dynamic>.from(item)),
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

  /// Attaches foreground delivered, warm-start open, and registration
  /// listeners (`onRegistered` / `onUnregistered`, plus `onTokenRefresh` when
  /// running in legacy token mode).
  ///
  /// Cold-start opens and local notification taps are intercepted natively
  /// (`UlaqInitProvider` / `ActivityAware` on Android; `FlutterPlugin`
  /// application & notification-center lifecycle hooks on iOS) without calling
  /// `FirebaseMessaging.instance.getInitialMessage()`, so host apps keep full
  /// control of initial deep-link navigation regardless of call order. Native
  /// `UlaqClient` deduplicates receipts across all hooks within a 48h window.
  static void attach() {
    if (!_initialized) {
      throw StateError('Call Ulaq.init before attach');
    }

    if (_attached) {
      _log('attach skip: already attached');
      return;
    }

    _attached = true;
    _log('attach listeners fidMode=$_fidEnabled');

    if (_platform() != 'android') {
      _onMessageSub = FirebaseMessaging.onMessage.listen(
        (message) {
          _log('onMessage data=${message.data}');
          if (isRecallMessage(message)) {
            unawaited(_handleRecallMessage(message));
            return;
          }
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

    _onRegisteredSub = FirebaseMessaging.instance.onRegistered.listen(
      (installationId) {
        _log('onRegistered');
        unawaited(syncFid(fid: installationId));
      },
      onError: (Object error) => _logError('onRegistered error: $error'),
    );

    _onUnregisteredSub = FirebaseMessaging.instance.onUnregistered.listen(
      (installationId) {
        final trimmed = installationId.trim();
        _log('onUnregistered');
        if (_fid == trimmed) {
          _fid = null;
        }
        if (_registrationId == trimmed) {
          _registrationId = null;
        }
      },
      onError: (Object error) => _logError('onUnregistered error: $error'),
    );

    if (!_fidEnabled) {
      // Legacy FCM token migration support while FID mode is disabled.
      // ignore: deprecated_member_use
      _onTokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen(
        (token) {
          _log('onTokenRefresh');
          unawaited(syncRegistration(token: token));
        },
        onError: (Object error) => _logError('onTokenRefresh error: $error'),
      );
    }
  }

  /// Optional Dart handler for `FirebaseMessaging.onBackgroundMessage`:
  /// handles silent recall commands (`ulaq_action = "cancel"`, especially on
  /// iOS where `firebase_messaging` may intercept background pushes first) and
  /// posts delivered receipts for normal messages.
  ///
  /// **Android note:** `io.ulaq:ulaq-android`'s native `UlaqMessagingReceiver`
  /// already handles both background delivered receipts and silent recalls
  /// without booting a background FlutterEngine. Only register
  /// `FirebaseMessaging.onBackgroundMessage` on iOS (e.g.
  /// `if (!Platform.isAndroid)`), or if your app runs its own Dart background
  /// logic; otherwise consider adding
  /// `firebase_messaging_background_handler_enabled = false` in
  /// `AndroidManifest.xml` to prevent unnecessary background engine startups.
  static Future<void> onBackgroundMessage(RemoteMessage message) async {
    _log('onBackgroundMessage data=${message.data}');
    if (isRecallMessage(message)) {
      await _handleRecallMessage(message);
      return;
    }
    await _receiptFromMessage(message, UlaqNotificationStatus.delivered);
  }

  /// Posts device hello via native HTTP.
  ///
  /// Pass [fid] (recommended) or legacy [token] to update the device's FCM
  /// direct-send registration on Ulaq.
  static Future<void> hello({
    String? fid,
    @Deprecated(
      'Use fid instead when Firebase Installation ID (FID) mode is enabled.',
    )
    String? token,
  }) async {
    if (_platform() == null) {
      _log('hello skip: unsupported platform');
      return;
    }

    final explicit = _trimmedNonEmpty(fid) ?? _trimmedNonEmpty(token);
    if (explicit != null) {
      _rememberRegistration(explicit, forceFid: fid != null);
    }

    final args = await _helloArgs(
      registration: explicit ?? _registrationId,
      isTestDevice: _isTestDevice,
      resolveLegacyToken:
          explicit == null && !_fidEnabled && !skipFirebaseAttachForTesting,
    );
    _log('hello invoke registration=${args['token'] != null}');
    await _channel.invokeMethod<void>('hello', args);
  }

  /// Syncs the device's Firebase registration identifier (FID or legacy FCM
  /// token) with Ulaq.
  ///
  /// - Pass [fid] to sync a Firebase Installation ID directly.
  /// - Pass [token] (legacy) to sync a classic FCM registration token directly.
  /// - Omit both to auto-resolve based on the active Firebase mode: invokes
  ///   `FirebaseMessaging.instance.register()` in FID mode (delivering the FID
  ///   via `onRegistered`), or fetches the legacy FCM token when FID mode is
  ///   not enabled.
  static Future<void> syncRegistration({
    String? fid,
    @Deprecated(
      'Use fid or omit arguments to auto-resolve via FID mode.',
    )
    String? token,
  }) async {
    final explicitFid = _trimmedNonEmpty(fid);
    if (explicitFid != null) {
      _log('syncRegistration (fid)');
      await hello(fid: explicitFid);
      return;
    }

    final explicitToken = _trimmedNonEmpty(token);
    if (explicitToken != null) {
      _log('syncRegistration (explicit)');
      if (isFid(explicitToken)) {
        await hello(fid: explicitToken);
      } else {
        // ignore: deprecated_member_use_from_same_package
        await hello(token: explicitToken);
      }
      return;
    }

    if (_fidEnabled) {
      _log('syncRegistration -> register()');
      await _registerFid();
      return;
    }

    final legacyToken = await _fcmToken();
    if (legacyToken == null || legacyToken.isEmpty) {
      _log('syncRegistration skip: empty token');
      return;
    }

    _log('syncRegistration (legacy token)');
    // ignore: deprecated_member_use_from_same_package
    await hello(token: legacyToken);
  }

  /// Syncs a Firebase Installation ID (FID) with Ulaq.
  ///
  /// When [fid] is omitted, triggers `FirebaseMessaging.instance.register()`
  /// so Firebase emits the active FID on `onRegistered`.
  static Future<void> syncFid({String? fid}) async {
    final trimmed = _trimmedNonEmpty(fid);
    if (trimmed != null) {
      await hello(fid: trimmed);
      return;
    }
    await _registerFid();
  }

  /// Unregisters this app instance from Firebase Cloud Messaging (FID mode)
  /// and clears cached registration state in this isolate.
  static Future<void> unregister() async {
    _fid = null;
    _registrationId = null;
    if (skipFirebaseAttachForTesting) {
      return;
    }
    try {
      if (!await FirebaseMessaging.instance.isSupported()) {
        _log('unregister skip: unsupported');
        return;
      }
      await FirebaseMessaging.instance.unregister();
    } on Object catch (error) {
      _logError('unregister error: $error');
    }
  }

  /// Syncs the FCM registration token via [hello].
  ///
  /// Deprecated: Firebase Messaging 17 replaced registration tokens with
  /// Firebase Installation IDs (FIDs). Use [syncRegistration] or [syncFid]
  /// instead. Kept for migration compatibility during Google's transition
  /// window (accepts both legacy FCM tokens and FIDs).
  @Deprecated(
    'Use syncRegistration() or syncFid() instead. '
    'Kept for legacy FCM token migration compatibility.',
  )
  static Future<void> syncToken({String? token}) {
    // ignore: deprecated_member_use_from_same_package
    return syncRegistration(token: token);
  }

  /// Posts one delivery or open receipt via native HTTP.
  static Future<void> receipt({
    required String nid,
    required UlaqNotificationStatus status,
  }) async {
    final trimmed = nid.trim();

    if (trimmed.isEmpty ||
        trimmed == '.' ||
        trimmed == '..' ||
        !nidPattern.hasMatch(trimmed)) {
      _log('receipt skip: invalid nid');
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

  static Future<void> _handleRecallMessage(RemoteMessage message) async {
    try {
      final tag = _trimmedNonEmpty(
        message.data['ulaq_cancel_tag']?.toString(),
      );
      final nid = _trimmedNonEmpty(
        message.data['ulaq_cancel_nid']?.toString(),
      ) ??
          _trimmedNonEmpty(message.data['nid']?.toString());
      await cancelNotification(tag: tag, nid: nid);
    } on Object catch (error) {
      _logError('handleRecallMessage error: $error');
    }
  }

  static Future<void> _applyIosForegroundPresentation(
    UlaqForegroundOptions options,
  ) async {
    try {
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: options.enabled && options.alert,
        badge: options.enabled && options.badge,
        sound: options.enabled && options.sound,
      );
    } on Object catch (error) {
      _logError('setForegroundNotificationPresentationOptions error: $error');
    }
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
    String? registration,
    bool? isTestDevice,
    String? userId,
    bool resolveLegacyToken = false,
  }) async {
    final resolvedRegistration =
        registration ?? (resolveLegacyToken ? await _fcmToken() : null);

    if (resolvedRegistration != null) {
      _rememberRegistration(resolvedRegistration);
    }

    _log(
      'helloArgs registration=${resolvedRegistration != null} '
      'isTestDevice=$isTestDevice',
    );

    return <String, Object?>{
      if (projectId != null) 'projectId': projectId,
      if (statsKey != null) 'statsKey': statsKey,
      'locale': Platform.localeName,
      'debugMode': kDebugMode,
      if (isTestDevice != null) 'isTestDevice': isTestDevice,
      if (userId != null) 'userId': userId,
      if (resolvedRegistration != null) 'token': resolvedRegistration,
    };
  }

  static void _rememberRegistration(String value, {bool forceFid = false}) {
    _registrationId = value;
    if (forceFid || isFid(value)) {
      _fid = value;
    }
  }

  static String? _trimmedNonEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  static Future<bool> _detectNativeFidEnabled() async {
    try {
      final enabled = await _channel.invokeMethod<bool>('isFidEnabled');
      return enabled ?? false;
    } on MissingPluginException {
      return false;
    } on Object catch (error) {
      _logError('isFidEnabled error: $error');
      return false;
    }
  }

  static Future<void> _registerFid() async {
    if (skipFirebaseAttachForTesting) {
      return;
    }
    try {
      if (!await FirebaseMessaging.instance.isSupported()) {
        _log('registerFid skip: unsupported');
        return;
      }
      await FirebaseMessaging.instance.register();
    } on Object catch (error) {
      _logError('registerFid error: $error');
    }
  }

  static Future<String?> _fcmToken() async {
    try {
      if (!await FirebaseMessaging.instance.isSupported()) {
        _log('fcmToken skip: unsupported');
        return null;
      }

      // Legacy migration fallback when FID mode is disabled.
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
