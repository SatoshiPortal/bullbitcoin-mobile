import 'package:exchange/setup.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullFadingLinearProgress, BullThemeX, BullTypographyX;
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_exchange/testing.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../../../settings/fake_webview_platform.dart';

class _Settings extends Mock implements Preferences {}

class _Keys extends Mock implements ExchangeCredentials {}

class _Platform extends FakeWebViewPlatform {
  _Delegate? delegate;
  _Controller? controller;
  Object Function(String)? evaluate;
  final cookies = _Cookies(const PlatformWebViewCookieManagerCreationParams());
  @override
  PlatformWebViewCookieManager createPlatformCookieManager(
    PlatformWebViewCookieManagerCreationParams params,
  ) => cookies;
  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _Controller(params, evaluate);
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _Delegate(params);
}

class _Cookies extends PlatformWebViewCookieManager {
  _Cookies(super.params) : super.implementation();
  int clears = 0;
  List<WebViewCookie> cookies = const [
    WebViewCookie(name: 'bb_session', value: '', domain: 'example.invalid'),
  ];
  @override
  Future<List<WebViewCookie>> getCookies(Uri url) async => cookies;
  @override
  Future<bool> clearCookies() async {
    clears++;
    return true;
  }
}

class _Controller extends FakePlatformWebViewController {
  final Object Function(String)? _evaluate;
  _Controller(super.params, this._evaluate);
  @override
  Future<Object> runJavaScriptReturningResult(String javascript) async =>
      _evaluate?.call(javascript) ?? '';

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {}
  @override
  Future<void> setUserAgent(String? userAgent) async {}
}

class _Delegate extends FakePlatformNavigationDelegate {
  UrlChangeCallback? changed;
  HttpAuthRequestCallback? asked;
  _Delegate(super.params);
  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {
    changed = onUrlChange;
  }

  @override
  Future<void> setOnHttpAuthRequest(HttpAuthRequestCallback onRequest) async {
    asked = onRequest;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('auth configuration failure keeps the atlas layout contract', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const copy = 'Could not load sign-in. Tap to retry.';
    final url = Uri.https('example.invalid');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ExchangeAuthView(
          onExit: () {},
          onDone: () {},
          host: (
            loadConfiguration: () async =>
                const Err(ExchangeUnexpectedFailure()),
            authenticate:
                (_, _, {required environment, required isCurrent}) async =>
                    fail(
                      'the WebView should not authenticate after a configuration failure',
                    ),
            failureMessage: (_, _) => copy,
            mainnetSignInUrl: url,
            testnetSignInUrl: url,
            regtest: null,
            returnUrl: url,
            testnetKycUrl: url,
            currentAccess: () => const ExchangeAccessDisabled(),
            watchAccess: () => const Stream.empty(),
            retryAccess: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final close = tester.getRect(find.byTooltip('Close'));
    final message = find.text(copy);
    expect(close.size, const Size.square(48));
    expect(tester.getRect(message).top, greaterThan(close.bottom));
    final context = tester.element(message);
    final style = tester.widget<Text>(message).style;
    expect(style?.fontSize, context.bullType.body.fontSize);
    expect(style?.color, context.bull.error);
    expect(find.widgetWithText(BullButton, 'RETRY'), findsOneWidget);
  });

  testWidgets('the regtest login is given to its sites only, and a refused one '
      'ends with a message', (tester) async {
    final platform = _Platform();
    WebViewPlatform.instance = platform;
    final url = Uri.https('example.invalid');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ExchangeAuthView(
          onExit: () {},
          onDone: () {},
          host: (
            loadConfiguration: () async => const Ok((
              environment: Environment.regtest,
              basicAuth: (username: 'reg', password: 'secret'),
            )),
            authenticate: (
              _,
              _, {
              required environment,
              required isCurrent,
            }) async => fail('nobody signed in'),
            failureMessage: (_, failure) => '${failure.runtimeType}',
            mainnetSignInUrl: url,
            testnetSignInUrl: url,
            regtest: RegtestProfile.fromBuildEnvironment()?.exchange,
            returnUrl: url,
            testnetKycUrl: url,
            currentAccess: () => const ExchangeAccessDisabled(),
            watchAccess: () => const Stream.empty(),
            retryAccess: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final answers = <String>[];
    void ask(String host) => platform.delegate?.asked?.call(
      HttpAuthRequest(
        host: host,
        realm: 'regtest',
        onProceed: (login) => answers.add('${login.user}:${login.password}'),
        onCancel: () => answers.add('none'),
      ),
    );

    ask('accounts.bullbitcoin.com');
    ask('accounts.regtest.bull-wallet.com');
    expect(answers, ['none', 'reg:secret']);
    await tester.pump();
    expect(find.text('ExchangeServerLoginFailure'), findsNothing);

    for (var i = 0; i < 3; i++) {
      ask('accounts.regtest.bull-wallet.com');
    }
    expect(answers.last, 'none');
    await tester.pump();
    expect(find.text('ExchangeServerLoginFailure'), findsOneWidget);
  });

  for (final scenario in [
    'deferred',
    'acknowledge',
    'retry',
    'inactive',
    'no-session',
  ]) {
    testWidgets('authentication WebView: $scenario', (tester) async {
      var generations = 0;
      var exits = 0;
      var dones = 0;
      final platform = _Platform();
      if (scenario == 'no-session') platform.cookies.cookies = [];
      WebViewPlatform.instance = platform;
      final settings = _Settings();
      final keys = _Keys();
      SharedPreferences.setMockInitialValues({});
      when(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).thenAnswer((_) async => const Ok(null));
      Object? storedAccess;
      final access = ExchangeAccessLifecycle.open(
        apiKeyRepository: keys,
        readEnvironment: () async => ExchangeEnvironment.testnet,
        platformAllowed: () async => true,
        disconnectNotifications: () async {},
        clearCookies: () async {},
        readPreference: () async => storedAccess,
        writePreference: (value) async {
          storedAccess = value;
          return true;
        },
      );
      final _ = await access.enable();
      when(settings.readActiveEnvironment)
          .thenAnswer((_) async => const Ok(Environment.testnet));
      platform.evaluate = (_) {
        generations++;
        return jsonEncode(
          scenario == 'deferred'
              ? {'error': 'request refused'}
              : scenario == 'inactive'
              ? {
                  'id': 'id',
                  'key': 'synthetic',
                  'name': 'name',
                  'userId': 'user',
                  'isActive': false,
                  'createdAt': 0,
                  'updatedAt': 0,
                }
              : {},
        );
      };
      final capability = Exchange.open(
        mainnetEndpoint: Uri.https('mainnet.example.invalid'),
        testnetEndpoint: Uri.https('testnet.example.invalid'),
        readSession: () async => fail('unexpected Exchange network request'),
        access: access,
        sessionPreferences: settings,
        basicAuth: ExchangeCredentials.openBasicAuth(
          InMemoryExchangeCredentialStorage(),
        ),
        webAuthEndpoints: (
          mainnet: Uri.parse(ExchangeDefaults.bbAuthUrl),
          testnet: Uri.parse(ExchangeDefaults.bbAuthTestUrl),
          regtest: null,
        ),
      );
      locator.registerSingleton<Exchange>(
        capability,
        dispose: (value) => value.close(),
      );
      addTearDown(locator.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ExchangeAuthView(
            onExit: () => exits++,
            onDone: () => dones++,
            host: exchangeAuthHost(() => capability),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final callback = platform.delegate?.changed;
      expect(callback, isNotNull);
      callback?.call(
        const UrlChange(url: 'https://accounts.bullbitcoin.com/login'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      if (scenario == 'deferred' || scenario == 'no-session') {
        expect(find.byType(AlertDialog), findsNothing);
      } else {
        expect(find.byType(AlertDialog), findsOneWidget);
        final loc = AppLocalizations.of(
          tester.element(find.byType(AlertDialog)),
        );
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(
              (scenario == 'retry'
                      ? loc.retry
                      : loc.exchangeAuthLoginFailedOkButton)
                  .toUpperCase(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
      }
      expect(generations, scenario == 'no-session' ? 0 : 1);
      expect(platform.cookies.clears, 0);
      expect(exits, 0);
      expect(dones, 0);
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        isFalse,
      );
      expect(platform.controller?.reloadCount, scenario == 'retry' ? 1 : 0);
      verify(
        () => keys.readActiveApiKey(environment: ExchangeEnvironment.testnet),
      ).called(1);
      verifyNoMoreInteractions(keys);
    });
  }
}
