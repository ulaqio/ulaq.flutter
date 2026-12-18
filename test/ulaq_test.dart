import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulaq/ulaq.dart';

final class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('ulaq');
  final calls = <MethodCall>[];
  var mockNativeFidEnabled = false;

  setUp(() async {
    calls.clear();
    mockNativeFidEnabled = false;
    await Ulaq.resetForTesting();
    Ulaq.platformOverride = 'ios';
    Ulaq.skipFirebaseAttachForTesting = true;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'init':
          return 'TEST-CLIENT-ID-123';
        case 'clientId':
          return 'TEST-CLIENT-ID-123';
        case 'isInitialized':
          return true;
        case 'isFidEnabled':
          return mockNativeFidEnabled;
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await Ulaq.resetForTesting();
  });

  group('Ulaq.init', () {
    test('rejects empty projectId or statsKey', () async {
      await expectLater(
        Ulaq.init(projectId: '  ', statsKey: 'secret'),
        throwsArgumentError,
      );
      await expectLater(
        Ulaq.init(projectId: 'proj', statsKey: ''),
        throwsArgumentError,
      );
    });

    test('forwards projectId, statsKey, and isTestDevice to native', () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        isTestDevice: true,
        enableLogs: false,
      );

      expect(Ulaq.isInitialized, isTrue);
      expect(Ulaq.isTestDevice, isTrue);
      expect(Ulaq.isFidEnabled, isFalse);
      expect(Ulaq.clientId, 'test-client-id-123');
      final initCall = calls.singleWhere((c) => c.method == 'init');

      final args = Map<String, Object?>.from(
        initCall.arguments as Map<Object?, Object?>,
      );
      expect(args['projectId'], 'proj_pub_1');
      expect(args['statsKey'], 'stats_sec_1');
      expect(args['isTestDevice'], isTrue);
      expect(args['enableLogs'], isFalse);
      expect(args.containsKey('debugMode'), isTrue);
    });

    test('defaults isTestDevice to false', () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
      );

      expect(Ulaq.isTestDevice, isFalse);
      final initCall = calls.singleWhere((c) => c.method == 'init');
      final args = Map<String, Object?>.from(
        initCall.arguments as Map<Object?, Object?>,
      );
      expect(args['isTestDevice'], isFalse);
    });

    test('auto-detects native isFidEnabled and supports explicit useFid',
        () async {
      mockNativeFidEnabled = true;
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
      );
      expect(Ulaq.isFidEnabled, isTrue);
      expect(calls.any((c) => c.method == 'isFidEnabled'), isTrue);

      calls.clear();
      await Ulaq.resetForTesting();
      Ulaq.platformOverride = 'ios';
      Ulaq.skipFirebaseAttachForTesting = true;
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
        useFid: false,
      );
      expect(Ulaq.isFidEnabled, isFalse);
      expect(calls.any((c) => c.method == 'isFidEnabled'), isFalse);
    });
  });

  group('FID & legacy token registration', () {
    const validFid = 'dK3x9aB2cE4fG5hI6jK7lM';
    final validLegacyToken = 'dK3x9aB2cE4fG5hI6jK7lM:APA91b${'x' * 120}';

    test('Ulaq.isFid distinguishes 22-char and 11-char FIS FIDs from legacy tokens', () {
      expect(Ulaq.isFid(validFid), isTrue);
      expect(Ulaq.isFid('cqQdF_tJux8'), isTrue);
      expect(Ulaq.isFid(validLegacyToken), isFalse);
      expect(Ulaq.isFid('short-random-token-123'), isFalse);
    });

    test('syncFid and syncRegistration cache fid/registrationId and call hello',
        () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
        useFid: true,
      );
      calls.clear();

      await Ulaq.syncFid(fid: validFid);
      expect(Ulaq.fid, validFid);
      expect(Ulaq.registrationId, validFid);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'hello');
      final fidArgs = Map<String, Object?>.from(
        calls.first.arguments as Map<Object?, Object?>,
      );
      expect(fidArgs['token'], validFid);

      calls.clear();
      await Ulaq.unregister();
      expect(Ulaq.fid, isNull);
      expect(Ulaq.registrationId, isNull);

      // Deprecated syncToken remains compatible for both legacy tokens and FIDs.
      // ignore: deprecated_member_use_from_same_package
      await Ulaq.syncToken(token: validLegacyToken);
      expect(Ulaq.registrationId, validLegacyToken);
      expect(Ulaq.fid, isNull);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'hello');
      final legacyArgs = Map<String, Object?>.from(
        calls.first.arguments as Map<Object?, Object?>,
      );
      expect(legacyArgs['token'], validLegacyToken);
    });
  });

  group('Ulaq.setTestDevice', () {
    test('updates flag and invokes native setTestDevice', () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
      );
      calls.clear();

      await Ulaq.setTestDevice(enabled: true);
      expect(Ulaq.isTestDevice, isTrue);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'setTestDevice');
      expect(
        (calls.first.arguments as Map<Object?, Object?>)['isTestDevice'],
        isTrue,
      );
    });
  });

  group('Ulaq.identify & Ulaq.logout', () {
    test('validates userId, calls identify, and clears on logout', () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        userId: 'user_42',
        enableLogs: false,
      );
      expect(Ulaq.userId, 'user_42');
      final initCall = calls.singleWhere((c) => c.method == 'init');
      final initArgs = Map<String, Object?>.from(
        initCall.arguments as Map<Object?, Object?>,
      );
      expect(initArgs['userId'], 'user_42');
      calls.clear();

      await expectLater(Ulaq.identify('   '), throwsArgumentError);
      await Ulaq.identify(' user_99 ');
      expect(Ulaq.userId, 'user_99');
      expect(calls, hasLength(1));
      expect(calls.first.method, 'identify');
      expect(calls.first.arguments, {'userId': 'user_99'});

      calls.clear();
      await Ulaq.logout();
      expect(Ulaq.userId, isNull);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'logout');
    });
  });

  group('Ulaq.receipt', () {
    test('skips empty or invalid nid and forwards trimmed nid + status id', () async {
      await Ulaq.receipt(nid: '   ', status: UlaqNotificationStatus.opened);
      await Ulaq.receipt(nid: '../bad', status: UlaqNotificationStatus.opened);
      expect(calls, isEmpty);

      await Ulaq.receipt(nid: '  order.42:v1  ', status: UlaqNotificationStatus.opened);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'receipt');
      expect(calls.first.arguments, {'nid': 'order.42:v1', 'status': 2});
    });
  });

  group('Ulaq.inbox', () {
    test('signs GET with HMAC-SHA256 and parses items envelope', () async {
      const projectId = 'proj_pub_1';
      const statsKey = 'super_secret_stats_key';

      String? capturedPath;
      String? capturedTs;
      String? capturedSig;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((request) async {
        capturedPath = request.uri.path;
        capturedTs = request.headers.value('x-timestamp');
        capturedSig = request.headers.value('x-signature');
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'status': true,
              'data': {
                'items': [
                  {
                    'nid': 'n-100',
                    'sentAt': '2026-12-07T12:00:00Z',
                    'topic': 'news',
                    'notification': {'title': 'Hello', 'body': 'World'},
                    'data': {'orderId': '42'},
                  },
                ],
              },
            }),
          );
        await request.response.close();
      });

      await Ulaq.init(
        projectId: projectId,
        statsKey: statsKey,
        enableLogs: false,
        sendBaseUrl: 'http://${server.address.address}:${server.port}',
      );

      final items = await HttpOverrides.runWithHttpOverrides(
        Ulaq.inbox,
        _RealHttpOverrides(),
      );
      expect(items, isA<List<UlaqInboxItem>>());
      expect(items, hasLength(1));
      expect(items.first.nid, 'n-100');
      expect(items.first.notification?.title, 'Hello');
      expect(items.first.data['orderId'], '42');
      expect(
        capturedPath,
        '/v1/$projectId/notifications/inbox/test-client-id-123',
      );
      expect(capturedTs, isNotNull);

      const expectedPath = '/$projectId/notifications/inbox/test-client-id-123';
      final canonical = 'GET\n$expectedPath\n$capturedTs\n';
      final digest = Hmac(
        sha256,
        utf8.encode(statsKey),
      ).convert(utf8.encode(canonical));
      final expectedSig = base64Encode(digest.bytes);
      expect(capturedSig, expectedSig);
    });
  });

  group('Foreground notifications & recall', () {
    test('defaults showForegroundNotifications to true and toggles natively',
        () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
      );

      expect(Ulaq.showForegroundNotifications, isTrue);
      final initCall = calls.singleWhere((c) => c.method == 'init');
      final initArgs = Map<String, Object?>.from(
        initCall.arguments as Map<Object?, Object?>,
      );
      expect(initArgs['showForegroundNotifications'], isTrue);

      calls.clear();
      await Ulaq.setShowForegroundNotifications(enabled: false);
      expect(Ulaq.showForegroundNotifications, isFalse);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'setShowForegroundNotifications');
      expect(
        (calls.first.arguments as Map<Object?, Object?>)['enabled'],
        isFalse,
      );

      calls.clear();
      const customFg = UlaqForegroundOptions(
        enabled: true,
        alert: true,
        sound: false,
        badge: false,
        channelId: 'news_silent',
        channelName: 'News',
      );
      await Ulaq.setForegroundOptions(customFg);
      expect(Ulaq.foregroundOptions, customFg);
      expect(Ulaq.showForegroundNotifications, isTrue);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'setForegroundOptions');
      expect(calls.first.arguments, customFg.toMap());
    });

    test('detects recall messages and cancels without posting receipt',
        () async {
      await Ulaq.init(
        projectId: 'proj_pub_1',
        statsKey: 'stats_sec_1',
        enableLogs: false,
      );
      calls.clear();

      const recallMsg = RemoteMessage(
        data: <String, dynamic>{
          'ulaq_action': 'cancel',
          'ulaq_cancel_tag': 'tag_99',
          'ulaq_cancel_nid': 'nid_99',
        },
      );
      expect(Ulaq.isRecallMessage(recallMsg), isTrue);

      await Ulaq.onBackgroundMessage(recallMsg);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'cancelNotification');
      final cancelArgs = Map<String, Object?>.from(
        calls.first.arguments as Map<Object?, Object?>,
      );
      expect(cancelArgs['tag'], 'tag_99');
      expect(cancelArgs['nid'], 'nid_99');

      calls.clear();
      const normalMsg = RemoteMessage(data: <String, dynamic>{'nid': 'nid_1'});
      expect(Ulaq.isRecallMessage(normalMsg), isFalse);
      await Ulaq.onBackgroundMessage(normalMsg);
      expect(calls, hasLength(1));
      expect(calls.first.method, 'receipt');
    });
  });
}
