import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notifications/notifications.dart';
import 'package:notifications/src/data/flutter_local_notification_gateway.dart';
import 'package:primitives/primitives.dart';

class _Android extends AndroidFlutterLocalNotificationsPlugin {
  bool? appEnabled = true;
  bool? granted = true;
  Object? failure;
  List<AndroidNotificationChannel>? channels = const [];

  @override
  Future<bool> initialize({
    required AndroidInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async => false;

  @override
  Future<bool?> areNotificationsEnabled() async {
    final error = failure;
    if (error != null) throw error;
    return appEnabled;
  }

  @override
  Future<List<AndroidNotificationChannel>?> getNotificationChannels() async =>
      channels;

  @override
  Future<bool?> requestNotificationsPermission() async => granted;
}

class _IOS extends IOSFlutterLocalNotificationsPlugin {
  final bool? initialized;
  final Exception? failure;

  _IOS(this.initialized, {this.failure});

  @override
  Future<bool?> initialize({
    required DarwinInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    expect(settings.requestAlertPermission, isFalse);
    expect(settings.requestBadgePermission, isFalse);
    expect(settings.requestSoundPermission, isFalse);
    final error = failure;
    if (error != null) throw error;
    return initialized;
  }
}

class _MacOS extends MacOSFlutterLocalNotificationsPlugin {
  @override
  Future<bool?> initialize({
    required DarwinInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  }) async {
    expect(settings.requestAlertPermission, isFalse);
    expect(settings.requestBadgePermission, isFalse);
    expect(settings.requestSoundPermission, isFalse);
    return false;
  }
}

Matcher _ok(bool value) => isA<Ok<bool, NotificationsFailure>>().having(
  (r) => r.value,
  'value',
  value,
);

void main() {
  late _Android android;
  final gateway = FlutterLocalNotificationGateway(
    channelId: 'payments',
    channelName: 'Payments',
    androidIconResource: 'ic_notification',
  );

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    android = _Android();
    FlutterLocalNotificationsPlatform.instance = android;
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  final initialized = isA<Ok<void, NotificationsFailure>>().having(
    (r) => r.value,
    'value',
    isNull,
  );
  final gatewayFailure = isA<Err<void, NotificationsFailure>>().having(
    (r) => r.failure,
    'failure',
    isA<NotificationsGatewayFailure>(),
  );

  test(
    'iOS initializes when it returns false without requesting permissions',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterLocalNotificationsPlatform.instance = _IOS(false);
      expect(await gateway.initialize(), initialized);
    },
  );

  test('iOS initialization returning null is a gateway failure', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    FlutterLocalNotificationsPlatform.instance = _IOS(null);
    expect(await gateway.initialize(), gatewayFailure);
  });

  test(
    'iOS initialization throwing an exception is a gateway failure',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      FlutterLocalNotificationsPlatform.instance = _IOS(
        null,
        failure: Exception('native initialization failed'),
      );
      expect(await gateway.initialize(), gatewayFailure);
    },
  );

  test('macOS initializes without requesting permissions', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    FlutterLocalNotificationsPlatform.instance = _MacOS();
    expect(await gateway.initialize(), initialized);
  });

  test('Android initialization returning false is a gateway failure', () async {
    expect(await gateway.initialize(), gatewayFailure);
  });

  test('a blocked payment channel reports notifications as hidden', () async {
    android.channels = const [
      AndroidNotificationChannel(
        'payments',
        'Payments',
        importance: Importance.none,
      ),
    ];

    expect(await gateway.isEnabled(), _ok(false));
  });

  test(
    'an allowed app with no channel yet reports notifications shown',
    () async {
      expect(await gateway.isEnabled(), _ok(true));
    },
  );

  test('another blocked channel does not hide payments', () async {
    android.channels = const [
      AndroidNotificationChannel('other', 'Other', importance: Importance.none),
      AndroidNotificationChannel('payments', 'Payments'),
    ];

    expect(await gateway.isEnabled(), _ok(true));
  });

  test(
    'plugin exceptions become failures but programming errors propagate',
    () async {
      android.failure = Exception('private platform detail');
      expect(await gateway.isEnabled(), isA<Err>());
      android.failure = StateError('programming error');
      await expectLater(gateway.isEnabled(), throwsStateError);
    },
  );

  test('a disabled app reports notifications as hidden', () async {
    android.appEnabled = false;

    expect(await gateway.isEnabled(), _ok(false));
  });

  test('an undetermined status is a failure, never a permission', () async {
    android.appEnabled = null;
    android.granted = null;

    final undetermined = isA<Err<bool, NotificationsFailure>>().having(
      (r) => r.failure,
      'failure',
      isA<NotificationsPermissionUndeterminedFailure>(),
    );
    expect(await gateway.isEnabled(), undetermined);
    expect(await gateway.requestPermission(), undetermined);
  });
}
