import 'package:bloc_test/bloc_test.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/src/recipients/widgets/jurisdiction_dropdown.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/bank_account_cop_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/interac_email_cad_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/sepa_eur_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/spei_clabe_mxn_form.dart';
import 'package:bull_exchange/src/recipients/widgets/recipient_owner_choice.dart';
import 'package:bull_exchange/src/recipients/widgets/recipient_type_selector.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MockRecipientsBloc extends MockBloc<RecipientsEvent, RecipientsState>
    implements RecipientsBloc {}

void main() {
  Future<void> pumpInViewport(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(400, 420),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final bloc = _MockRecipientsBloc();
    whenListen(
      bloc,
      const Stream<RecipientsState>.empty(),
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: RecipientType.values,
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Scaffold(
          body: BlocProvider<RecipientsBloc>.value(value: bloc, child: child),
        ),
      ),
    );
  }

  for (final (name, form, hasOwnerChoice) in [
    ('InteracEmailCadForm', const InteracEmailCadForm(), true),
    ('SepaEurForm', const SepaEurForm(), true),
    ('SpeiClabeMxnForm', const SpeiClabeMxnForm(), false),
    ('BankAccountCopForm', const BankAccountCopForm(), false),
  ]) {
    testWidgets('$name pins CONTINUE at the bottom of a short viewport', (
      tester,
    ) async {
      await pumpInViewport(tester, form);

      if (hasOwnerChoice) {
        expect(find.byType(RecipientOwnerChoice), findsOneWidget);
      }

      final button = find.byType(BullButton);
      expect(button, findsOneWidget);
      final buttonRect = tester.getRect(button);
      // Pinned at viewport bottom (420) minus bottom padding (BullSpacing.md).
      expect(buttonRect.bottom, closeTo(420 - BullSpacing.md, 1.0));

      final firstField = find.byType(BullTextFormField).first;
      final fieldRect = tester.getRect(firstField);
      expect(buttonRect.left, closeTo(fieldRect.left, 0.5));
      expect(buttonRect.right, closeTo(fieldRect.right, 0.5));
      if (hasOwnerChoice) {
        final ownerRect = tester.getRect(find.byType(RecipientOwnerChoice));
        expect(buttonRect.left, closeTo(ownerRect.left, 0.5));
        expect(buttonRect.right, closeTo(ownerRect.right, 0.5));
      }
    });
  }

  testWidgets(
    'Country and Method selectors use BullDropdown without chevronRight',
    (tester) async {
      await pumpInViewport(
        tester,
        Column(
          children: [
            JurisdictionsDropdown(
              label: 'Country',
              selectedJurisdiction: null,
              onChanged: (_) {},
            ),
            RecipientTypeSelector(
              selectedJurisdiction: null,
              selectedType: null,
              onTypeSelected: (_) {},
            ),
          ],
        ),
      );

      expect(find.byType(BullDropdown<Jurisdiction?>), findsOneWidget);
      expect(find.byType(BullDropdown<RecipientType>), findsOneWidget);
      expect(find.byIcon(BullIcons.chevronRight), findsNothing);
      expect(find.byIcon(BullIcons.expandMore), findsNWidgets(2));

      final countryHint = find.text('Choose a country');
      expect(countryHint, findsOneWidget);
      final hintWidget = tester.widget<Text>(countryHint);
      expect(hintWidget.style?.fontStyle, FontStyle.italic);
      expect(
        hintWidget.style?.color,
        tester.element(countryHint).bull.textMuted,
      );
    },
  );
}
