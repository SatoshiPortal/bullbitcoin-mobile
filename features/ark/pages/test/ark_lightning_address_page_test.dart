import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullQrCard;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show EditableText, Locale;

import 'ark_test_app.dart';

const _intro =
    'Anyone can pay you at this address from a Lightning wallet. Payments '
    'arrive in your Ark wallet.';

ArkLightningAddressPageData _data({
  bool loading = false,
  bool saving = false,
  String? failure,
  String? address,
  bool form = true,
  String handle = '',
  String? error,
}) => ArkLightningAddressPageData(
  loading: loading,
  saving: saving,
  failure: failure,
  address: address,
  form: form,
  domain: 'pay.example.com',
  handle: handle,
  error: error,
);

void main() {
  testWidgets('the form previews the address and says the handle is for '
      'good', (tester) async {
    var setUp = 0;
    final typed = <String>[];
    await mountArk(
      tester,
      ArkLightningAddressPage(
        data: _data(handle: 'alice'),
        onBack: () {},
        onHandle: typed.add,
        onSetUp: () => setUp++,
        onCopy: () {},
      ),
    );
    expect(find.text('LIGHTNING ADDRESS'), findsOneWidget);
    expect(find.text(_intro), findsOneWidget);
    expect(find.text('Handle'), findsOneWidget);
    expect(find.text('alice@pay.example.com'), findsOneWidget);
    expect(
      find.text(
        'Lowercase letters, numbers, dots, dashes and underscores. Up to 64 '
        'characters.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Choose carefully: it cannot be changed later.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(EditableText), 'bob');
    expect(typed, ['bob']);
    await tester.tap(find.text('SET UP'));
    expect(setUp, 1);
    expect(find.text('COPY'), findsNothing);
  });

  testWidgets('an empty handle has no preview, and a refusal shows under '
      'the field', (tester) async {
    var setUp = 0;
    await mountArk(
      tester,
      ArkLightningAddressPage(
        data: _data(),
        onBack: () {},
        onHandle: (_) {},
        onSetUp: null,
        onCopy: () {},
      ),
    );
    expect(find.textContaining('@pay.example.com'), findsNothing);
    await tester.tap(find.text('SET UP'), warnIfMissed: false);
    expect(setUp, 0);

    await mountArk(
      tester,
      ArkLightningAddressPage(
        data: _data(handle: 'alice', error: 'That Lightning address is taken.'),
        onBack: () {},
        onHandle: (_) {},
        onSetUp: () => setUp++,
        onCopy: () {},
      ),
    );
    expect(find.text('That Lightning address is taken.'), findsOneWidget);
    expect(find.text('alice@pay.example.com'), findsOneWidget);
  });

  testWidgets('a wallet with an address shows it with Copy and nothing to '
      'change', (tester) async {
    var copied = 0;
    await mountArk(
      tester,
      ArkLightningAddressPage(
        data: _data(address: 'alice@pay.example.com', form: false),
        onBack: () {},
        onHandle: (_) {},
        onSetUp: null,
        onCopy: () => copied++,
      ),
    );
    expect(find.text('YOUR LIGHTNING ADDRESS'), findsOneWidget);
    expect(
      tester.widget<BullQrCard>(find.byType(BullQrCard)).data,
      'alice@pay.example.com',
    );
    expect(find.text('alice@pay.example.com'), findsOneWidget);
    expect(find.text(_intro), findsOneWidget);
    await tester.ensureVisible(find.text('COPY'));
    await tester.tap(find.text('COPY'));
    expect(copied, 1);
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('SET UP'), findsNothing);
  });

  testWidgets('while the address is unknown there is no form', (tester) async {
    for (final data in [
      _data(loading: true, form: false),
      _data(failure: 'Ark is unavailable.', form: false),
    ]) {
      await mountArk(
        tester,
        ArkLightningAddressPage(
          data: data,
          onBack: () {},
          onHandle: (_) {},
          onSetUp: null,
          onCopy: () {},
        ),
      );
      expect(find.byType(EditableText), findsNothing);
      expect(find.text('SET UP'), findsNothing);
      expect(find.text('COPY'), findsNothing);
      expect(
        find.text('Ark is unavailable.'),
        data.failure == null ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('the page is translated', (tester) async {
    await mountArk(
      tester,
      ArkLightningAddressPage(
        data: _data(handle: 'alice'),
        onBack: () {},
        onHandle: (_) {},
        onSetUp: () {},
        onCopy: () {},
      ),
      locale: const Locale('fr'),
    );
    expect(find.text('ADRESSE LIGHTNING'), findsOneWidget);
    expect(find.text('Identifiant'), findsOneWidget);
    expect(
      find.text('Choisissez bien : il ne pourra plus être modifié.'),
      findsOneWidget,
    );
    expect(find.text('CONFIGURER'), findsOneWidget);
  });
}
