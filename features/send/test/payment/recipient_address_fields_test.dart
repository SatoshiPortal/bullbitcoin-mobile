import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullPaymentDestinationInput,
        BullValueLink,
        BullValueSheet,
        bullUiLocalizationsDelegate;
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/widgets/recipient_fields.dart';
import 'package:address_view/routes.dart' show AddressViewLocalizations;
import 'package:send/setup.dart' show SendLocalizations;
import 'package:silent/localizations.dart' show SilentLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const first = (
    id: 1,
    address: 'bc1qexample',
    amount: '',
    receivesRemainder: false,
    isValid: true,
  );
  const invalid = (
    id: 2,
    address: '',
    amount: '',
    receivesRemainder: false,
    isValid: false,
  );

  Widget app(
    List<SendRecipientDraft> recipients, {
    bool multi = false,
    Future<void> Function(int, String)? onAddressChanged,
  }) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: const [
      bullUiLocalizationsDelegate,
      AddressViewLocalizations.delegate,
      SendLocalizations.delegate,
      SilentLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: SendLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        child: RecipientAddressFields(
          recipients: recipients,
          multipleRecipients: multi,
          primaryField: const Text('Primary editor'),
          onRemoveRecipient: (_) {},
          onAddressChanged: onAddressChanged ?? (_, _) async {},
        ),
      ),
    ),
  );

  testWidgets(
    'multiple mode collapses a valid primary and displays an empty second editor',
    (tester) async {
      await tester.pumpWidget(app([first, invalid], multi: true));
      expect(find.text('Primary editor'), findsNothing);
      expect(find.byType(BullValueLink), findsOneWidget);
      // Prototype `s-multi`: each recipient under its own section label.
      expect(find.text('RECIPIENT 1'), findsOneWidget);
      expect(find.text('RECIPIENT 2'), findsOneWidget);
      final editor = find.byType(BullPaymentDestinationInput);
      expect(
        tester.widget<BullPaymentDestinationInput>(editor).label,
        "To recipient's address",
      );
      expect(find.text("TO RECIPIENT'S ADDRESS"), findsNWidgets(2));
      expect(find.bySemanticsLabel('Paste'), findsNothing);
      expect(find.bySemanticsLabel('Scan'), findsOneWidget);
      expect(find.byTooltip('Remove Recipient'), findsOneWidget);
    },
  );

  testWidgets('valid extra recipient keeps a 48dp remove target', (
    tester,
  ) async {
    final second = (
      id: 2,
      address: 'bc1qsecond',
      amount: '',
      receivesRemainder: false,
      isValid: true,
    );
    await tester.pumpWidget(app([first, second], multi: true));
    final remove = find.byTooltip('Remove Recipient');
    expect(remove, findsOneWidget);
    // Shows only "Remove"; the control is still named for its recipient.
    expect(find.text('REMOVE'), findsOneWidget);
    final size = tester.getSize(remove);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('single mode keeps the primary editor', (tester) async {
    await tester.pumpWidget(app([first]));
    expect(find.text('Primary editor'), findsOneWidget);
    expect(find.byType(BullValueLink), findsNothing);
  });

  testWidgets(
    'multi-recipient links cannot edit and the new row reports typing',
    (tester) async {
      final edits = <(int, String)>[];
      await tester.pumpWidget(
        app(
          [first, invalid],
          multi: true,
          onAddressChanged: (id, raw) async => edits.add((id, raw)),
        ),
      );
      await tester.tap(find.byType(BullValueLink));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsNothing);
      Navigator.of(tester.element(find.byType(BullValueSheet))).pop();
      await tester.pumpAndSettle();
      final input = find.byType(EditableText);
      await tester.enterText(input, 'x');
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      expect(edits, [(2, 'x')]);
    },
  );
}
