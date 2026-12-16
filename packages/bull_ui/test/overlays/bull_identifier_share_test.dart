import 'package:bull_ui/bull_ui.dart'
    show BullIdentifierShare, BullIdentifierShareUnavailable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  const channel = MethodChannel('dev.fluttercommunity.plus/share');

  testWidgets('shares the entire identifier with a view anchor', (
    tester,
  ) async {
    const raw = 'ab01234567actualIdentifier01234567cd';
    final messenger = tester.binding.defaultBinaryMessenger;
    MethodCall? request;
    messenger.setMockMethodCallHandler(channel, (call) async {
      request = call;
      return 'dev.fluttercommunity.plus/share/dismissed';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const SizedBox(width: 80, height: 60));
    final result = await BullIdentifierShare.share(
      tester.element(find.byType(SizedBox)),
      raw,
    );
    expect(result, isA<Ok>());
    expect(request?.method, 'share');
    expect(request?.arguments, containsPair('text', raw));
    expect(request?.arguments, contains('originWidth'));
  });

  testWidgets('maps a platform failure without retaining its detail', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'failed', message: 'private host details');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const SizedBox());
    final result = await BullIdentifierShare.share(
      tester.element(find.byType(SizedBox)),
      'raw identifier',
    );
    expect(
      result,
      isA<Err>().having(
        (error) => error.failure,
        'failure',
        isA<BullIdentifierShareUnavailable>().having(
          (failure) => failure.logMessage,
          'diagnostic message',
          isNull,
        ),
      ),
    );
  });
}
