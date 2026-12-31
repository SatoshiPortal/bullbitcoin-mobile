import 'package:bull_ui/bull_ui.dart' show BullSwitchField, BullTextFormField;
import 'package:bull_ui/testing.dart';
import 'package:bull_exchange/src/recipients/domain/entities/account_owner_name.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/sepa_eur_form.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/presentation/models/recipient_form_data_model.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bloc_test/bloc_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRecipientsBloc extends MockBloc<RecipientsEvent, RecipientsState>
    implements RecipientsBloc {}

void main() {
  setUpAll(
    () => registerFallbackValue(
      const RecipientsEvent.added(
        SepaEurFormDataModel(iban: '', isCorporate: false, isOwner: true),
      ),
    ),
  );

  Future<(_MockRecipientsBloc, ExchangeLocalizations)> pumpForm(
    WidgetTester tester, {
    required bool isConfidential,
  }) async {
    final bloc = _MockRecipientsBloc();
    whenListen(
      bloc,
      const Stream<RecipientsState>.empty(),
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(),
        accountOwnerName: const AccountOwnerName(
          firstName: 'Mary Ann',
          lastName: 'Smith',
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: BlocProvider<RecipientsBloc>.value(
              value: bloc,
              child: SepaEurForm(isConfidential: isConfidential),
            ),
          ),
        ),
      ),
    );
    return (
      bloc,
      ExchangeLocalizations.of(tester.element(find.byType(SepaEurForm))),
    );
  }

  testWidgets('a Confidential SEPA recipient carries the account owner name', (
    tester,
  ) async {
    final (bloc, loc) = await pumpForm(tester, isConfidential: true);

    expect(find.text('Mary Ann Smith'), findsOneWidget);
    expect(find.text(loc.recipientsFieldFirstName.toUpperCase()), findsNothing);
    expect(find.text(loc.recipientsFieldLastName.toUpperCase()), findsNothing);
    expect(
      find.text(loc.recipientsConfidentialSepaNameMustMatchHint),
      findsOneWidget,
    );

    await tester.enterText(
      find.byType(TextFormField).first,
      'FR7630006000011234567890189',
    );
    await tester.showKeyboard(find.byType(TextFormField).last);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    final event =
        verify(() => bloc.add(captureAny())).captured.last as RecipientsAdded;
    final data = event.recipient as SepaEurFormDataModel;
    expect(data.type, RecipientType.confidentialSepaEur);
    expect(data.isOwner, isTrue);
    expect(data.firstname, 'Mary Ann');
    expect(data.lastname, 'Smith');
  });

  testWidgets('a regular SEPA recipient still asks for the name', (
    tester,
  ) async {
    final (_, loc) = await pumpForm(tester, isConfidential: false);

    expect(
      find.text(loc.recipientsFieldFirstName.toUpperCase()),
      findsOneWidget,
    );
    expect(
      find.text(loc.recipientsFieldLastName.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text('Mary Ann Smith'), findsNothing);
    expect(find.byType(BullSwitchField), findsOneWidget);
    expect(tester.getSize(find.byType(BullSwitchField)).height, 64);
    final iban = tester.getRect(find.byType(BullTextFormField).at(0));
    final corporate = tester.getRect(find.byType(BullSwitchField));
    final firstName = tester.getRect(find.byType(BullTextFormField).at(1));
    final lastName = tester.getRect(find.byType(BullTextFormField).at(2));
    expect(corporate.top - iban.bottom, 12);
    expect(firstName.top - corporate.bottom, 12);
    expect(lastName.top - firstName.bottom, 12);

    await tester.tap(find.text(loc.recipientsFieldCorporateAccount));
    await tester.pump();
    expect(
      find.text(loc.recipientsFieldCorporateName.toUpperCase()),
      findsOneWidget,
    );
  });
}
