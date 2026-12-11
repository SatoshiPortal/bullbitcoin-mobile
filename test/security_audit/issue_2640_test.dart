import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:send/send.dart' show SendRoute;
import 'package:send/setup.dart' show SendPaymentLinks;
import 'package:send/testing.dart' show SendRouteArgs;

// #2640: a browsable payment intent must have a guarded consumer; it must not
// become a Flutter/GoRouter location or an unrestricted native entry point.
void main() {
  const schemes = {'bitcoin', 'liquidnetwork', 'liquidtestnet', 'lightning'};

  test('Android exposes only one specific and consumed payment filter', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    final filters = RegExp(r'<intent-filter\b[^>]*>([\s\S]*?)</intent-filter>')
        .allMatches(manifest);
    final browsable = filters
        .where(
          (match) =>
              match[0]?.contains('android.intent.category.BROWSABLE') ?? false,
        )
        .single;
    final content = browsable[1] ?? '';
    expect(
      content,
      contains('<action android:name="android.intent.action.VIEW" />'),
    );
    expect(
      content,
      contains('<category android:name="android.intent.category.DEFAULT" />'),
    );
    final dataTags = RegExp(r'<data\b[^>]*>').allMatches(content);
    expect(
      dataTags.map((tag) => tag[0]),
      unorderedEquals(
        schemes.map((scheme) => '<data android:scheme="$scheme" />'),
      ),
    );
    expect(browsable[0], isNot(contains('autoVerify')));
    expect(
      manifest,
      contains(
        '<meta-data android:name="flutter_deeplinking_enabled" android:value="false" />',
      ),
    );
  });

  test(
    'iOS payment schemes are separate from Google Drive and Flutter routing',
    () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      final entries = RegExp(
        r'<key>CFBundleURLSchemes</key>\s*<array>([\s\S]*?)</array>',
      ).allMatches(plist);
      final payment = entries
          .where(
            (entry) => entry[1]?.contains('<string>bitcoin</string>') ?? false,
          )
          .single;
      expect(
        RegExp(r'<string>([^<]*)</string>')
            .allMatches(payment[1] ?? '')
            .map((match) => match[1]),
        unorderedEquals(schemes),
      );
      expect(
        entries.where(
          (entry) => entry[1]?.contains(r'$(GOOGLE_DRIVE_URL_SCHEME)') ?? false,
        ),
        hasLength(1),
      );
      expect(
        plist,
        matches(r'<key>FlutterDeepLinkingEnabled</key>\s*<false\s*/>'),
      );
    },
  );

  testWidgets(
    'real consumer gates and claims a payment without routing its URI',
    (tester) async {
      const raw =
          'bitcoin:tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3?label=fixture';
      final source = StreamController<String>();
      final links = SendPaymentLinks.capture(source: source.stream);
      var admitted = false;
      var routeBuilds = 0;
      String? claimed;
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
          GoRoute(
            path: SendRoute.send.path,
            name: SendRoute.send.name,
            builder: (_, state) {
              routeBuilds++;
              expect(state.uri.toString(), SendRoute.send.path);
              final args = state.extra;
              expect(args, isA<SendRouteArgs>());
              if (args is SendRouteArgs) {
                final recipient = args.claimRecipient?.call();
                if (recipient != null && recipient.admitPublication()) {
                  claimed = recipient.input;
                }
                expect(args.claimRecipient?.call(), isNull);
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      );
      addTearDown(() {
        unawaited(links.close());
        router.dispose();
        unawaited(source.close());
      });
      await tester.pumpWidget(
        WidgetsApp.router(color: const Color(0xff000000), routerConfig: router),
      );
      links.attach(
        router: router,
        readHostState: () => (
          network: NetworkEnv.testnet,
          foreground: true,
          unlocked: admitted,
          navigationReady: true,
          homeVisible: !router.canPop(),
          waitingForUnlock: !admitted,
        ),
      );
      source
        ..add('https://example.com/send')
        ..add(raw)
        ..add(raw);
      await tester.pumpAndSettle();
      expect(routeBuilds, 0);
      links.walletsReady();
      await tester.pumpAndSettle();
      expect(routeBuilds, 0);
      admitted = true;
      links.admissionChanged();
      await tester.pumpAndSettle();
      expect(routeBuilds, 1);
      expect(claimed, raw);
      expect(
        router.routeInformationProvider.value.uri.toString(),
        isNot(contains(raw)),
      );
      unawaited(links.close());
    },
  );
}
