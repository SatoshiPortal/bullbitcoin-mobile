import 'package:bull_ui/app_theme.dart';
import 'package:scanning/scanning.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_nfc_kit/flutter_nfc_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scanning_pages/scanning_pages.dart' show NfcSessionPrompt;

void main() {
  for (final succeeds in [true, false]) {
    testWidgets(
      'finishes NFC polling on disposal after ${succeeds ? 'a tag' : 'an error'}',
      (tester) async {
        const channel = MethodChannel('flutter_nfc_kit/method');
        final messenger = tester.binding.defaultBinaryMessenger;
        final pollingError = PlatformException(code: '408');
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'finish') return null;
          expect(call.method, 'poll');
          if (!succeeds) throw pollingError;
          return '{"type":"iso15693","id":"fixture","standard":"ISO 15693"}';
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final tags = <NFCTag>[];
        final errors = <Object>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: NfcScannerWidget(
                onScanned: tags.add,
                onError: errors.add,
                loadingWidget: const Text('Waiting for tag'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final arguments = calls.single.arguments as Map;
        final technologies = arguments['technologies'] as int;
        expect(technologies & 0x8, 0x8);
        expect(technologies & 0x4, 0);
        expect(technologies & 0x80, 0);
        expect(arguments['checkNDEF'], isTrue);

        if (succeeds) {
          expect(tags.single.id, 'fixture');
          expect(errors, isEmpty);
        } else {
          expect(tags, isEmpty);
          expect(errors.single, isA<PlatformException>());
          expect((errors.single as PlatformException).code, pollingError.code);
          expect(find.text('Waiting for tag'), findsOneWidget);
        }

        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(calls.map((call) => call.method), ['poll', 'finish']);
      },
    );
  }

  for (final malformed in [false, true]) {
    testWidgets(
      'NFC read sheet ${malformed ? 'rejects malformed records' : 'reads a native NDEF tuple'}',
      (tester) async {
        const channel = MethodChannel('flutter_nfc_kit/method');
        final messenger = tester.binding.defaultBinaryMessenger;
        final calls = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'getNFCAvailability' => 'available',
            'poll' => '{"type":"iso15693","id":"fixture","standard":"ISO 15693","ndefAvailable":true}',
            'readNDEF' =>
              '[{"identifier":"","type":"54","payload":'
                  '"${malformed ? '05' : '02656ec3a9'}","typeNameFormat":"nfcWellKnown"}]',
            'finish' => null,
            _ => throw StateError('Unexpected NFC method: ${call.method}'),
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final payloads = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => NfcBottomSheet.showReadNfc(
                    context: context,
                    prompt: const NfcSessionPrompt.custom('Read tag'),
                    onDataReceived: payloads.add,
                  ),
                  child: const Text('Read'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Read'));
        await tester.pumpAndSettle();

        expect(
          calls,
          containsAllInOrder([
            'getNFCAvailability',
            'poll',
            'readNDEF',
            'finish',
          ]),
        );
        expect(calls.where((method) => method == 'readNDEF'), hasLength(1));
        final labels = ScanningLocalizations.of(
          tester.element(find.text('Read')),
        );
        if (malformed) {
          expect(payloads, isEmpty);
          expect(find.text(labels.nfcInvalidData), findsOneWidget);
          expect(find.text(labels.nfcConnectionLost), findsNothing);
        } else {
          expect(payloads, ['é']);
          expect(find.text(labels.nfcInvalidData), findsNothing);
        }
      },
    );
  }
}
