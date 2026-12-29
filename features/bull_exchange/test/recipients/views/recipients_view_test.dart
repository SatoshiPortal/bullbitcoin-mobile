import 'package:bloc_test/bloc_test.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/src/recipients/recipients_scope.dart';
import 'package:bull_exchange/src/recipients/views/recipients_view.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_tab.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullCopyValue, BullFilterButton, BullFilterSheet, BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/button_finder.dart';
import '../recipient_fixture.dart';

class _MockRecipientsBloc extends MockBloc<RecipientsEvent, RecipientsState>
    implements RecipientsBloc {}

final _recipient = recipientFixture(
  'saved-sepa',
  RecipientType.sepaEur,
  isOwner: true,
  label: 'Rent',
);

void main() {
  late _MockRecipientsBloc bloc;
  var backs = 0;

  setUp(() {
    backs = 0;
    bloc = _MockRecipientsBloc();
    whenListen(
      bloc,
      const Stream<RecipientsState>.empty(),
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: const [RecipientType.sepaEur],
          isOwner: true,
        ),
        jurisdictionFilter: const {Jurisdiction.europe},
        recipients: [_recipient],
      ),
    );
    addTearDown(bloc.close);
  });

  Future<ExchangeLocalizations> pumpView(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => RecipientsScope.withServices(
          services: (
            createRecipientsBloc: (_, _) => bloc,
            createVirtualIbanCubit: () => fail('Unexpected virtual IBAN'),
            createActivationCubit: (_) => fail('Unexpected activation'),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: [
          ...ExchangeLocalizations.localizationsDelegates,
          BullUiLocalizations.delegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: RecipientsView(
          filter: RecipientFilterCriteria(types: const [RecipientType.sepaEur]),
          onRecipientSelected: (_, {required isNew}) => null,
          onBack: () => backs++,
        ),
      ),
    );
    await tester.pump();
    return ExchangeLocalizations.of(tester.element(find.byType(Scaffold)));
  }

  testWidgets('the details show the recipient and pick it from there', (
    tester,
  ) async {
    final loc = await pumpView(tester);
    expect(find.text('FR7616958000016918327146718'), findsNothing);

    await tester.tap(find.byTooltip(loc.recipientsShowDetails));
    await tester.pump();

    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('FR7616958000016918327146718'), findsOneWidget);
    // Copyable as the app marks it: red text, no separate copy icon.
    expect(find.byTooltip(loc.copyDialogButton), findsNothing);
    expect(
      tester.widget<BullCopyValue>(find.byType(BullCopyValue)).value,
      'FR7616958000016918327146718',
    );
    await tester.tap(buttonLabeled(loc.recipientsContinue));
    verify(() => bloc.add(RecipientsEvent.selected(_recipient))).called(1);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    expect(backs, 0);
    expect(find.byTooltip(loc.recipientsShowDetails), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
  });

  testWidgets('New recipient opens the form and Back returns to the list', (
    tester,
  ) async {
    final loc = await pumpView(tester);
    await tester.tap(buttonLabeled(loc.recipientsTabNew));
    await tester.pump();
    expect(find.byType(NewRecipientTab), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    expect(find.byType(NewRecipientTab), findsNothing);
    expect(backs, 0);
  });

  testWidgets('returning from the details keeps the search in its field', (
    tester,
  ) async {
    whenListen(
      bloc,
      const Stream<RecipientsState>.empty(),
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: const [RecipientType.sepaEur],
        ),
        searchQuery: 'satoshi',
        recipients: [_recipient],
      ),
    );
    final loc = await pumpView(tester);
    await tester.tap(find.byTooltip(loc.recipientsShowDetails));
    await tester.pump();
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();

    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'satoshi',
    );
  });

  testWidgets('one country leaves nothing to filter', (tester) async {
    final loc = await pumpView(tester);
    expect(find.text(loc.recipientsSearchHint), findsOneWidget);
    expect(find.byType(BullFilterButton), findsNothing);
  });

  testWidgets('the filters sheet narrows the list by country, live', (
    tester,
  ) async {
    whenListen(
      bloc,
      const Stream<RecipientsState>.empty(),
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: const [RecipientType.sepaEur, RecipientType.interacEmailCad],
        ),
        recipients: [_recipient],
      ),
    );
    final loc = await pumpView(tester);
    await tester.tap(find.byType(BullFilterButton));
    await tester.pumpAndSettle();
    final sheet = find.byType(BullFilterSheet);

    await tester.tap(
      find.descendant(
        of: sheet,
        matching: find.textContaining(loc.recipientsJurisdictionCanada),
      ),
    );
    await tester.pumpAndSettle();
    verify(
      () => bloc.add(
        const RecipientsEvent.jurisdictionsChanged({Jurisdiction.canada}),
      ),
    ).called(1);
    expect(sheet, findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await tester.tap(find.text('RESET'));
    await tester.pumpAndSettle();
    verify(() => bloc.add(const RecipientsEvent.jurisdictionsChanged({})))
        .called(1);
  });
}
