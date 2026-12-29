import 'package:bull_ui/bull_ui.dart' show BullButton, BullThemeX;

import 'dart:async';

import 'package:bull_ui/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_account_owner_name_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/entities/account_owner_name.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/watch_virtual_iban_usecase.dart';
import 'package:bull_exchange/src/recipients/presentation/virtual_iban_onboarding_cubit.dart';
import 'package:bull_exchange/src/recipients/views/virtual_iban_onboarding_view.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/button_finder.dart';

import 'package:mocktail/mocktail.dart';

class _MockWatchVirtualIbanUsecase extends Mock
    implements WatchVirtualIbanUsecase {}

class _MockGetAccountOwnerNameUsecase extends Mock
    implements GetAccountOwnerNameUsecase {}

typedef _Event = Result<VirtualIban?, RecipientsFailure>;

void main() {
  late StreamController<_Event> events;
  late VirtualIbanOnboardingCubit cubit;
  late _MockWatchVirtualIbanUsecase watch;
  late int activated;
  late int usedRegularSepa;
  late int returnedHome;

  Future<ExchangeLocalizations> pumpView(
    WidgetTester tester, {
    bool withReturnHome = false,
  }) async {
    events = StreamController<_Event>.broadcast();
    watch = _MockWatchVirtualIbanUsecase();
    final ownerName = _MockGetAccountOwnerNameUsecase();
    when(() => ownerName.execute()).thenAnswer(
      (_) async => const Ok(
        AccountOwnerName(firstName: 'Satoshi', lastName: 'Nakamoto'),
      ),
    );
    when(() => watch.execute(createIfAbsent: any(named: 'createIfAbsent')))
        .thenAnswer((_) => events.stream);
    cubit = VirtualIbanOnboardingCubit(
      watchVirtualIbanUsecase: watch,
      getAccountOwnerNameUsecase: ownerName,
    );
    addTearDown(cubit.close);
    activated = 0;
    usedRegularSepa = 0;
    returnedHome = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: BlocProvider.value(
          value: cubit,
          child: VirtualIbanOnboardingBody(
            onActivated: () => activated++,
            onUseRegularSepa: () => usedRegularSepa++,
            onBack: () {},
            onReturnHome: withReturnHome ? () => returnedHome++ : null,
          ),
        ),
      ),
    );
    await cubit.start();
    await tester.pump();
    return ExchangeLocalizations.of(
      tester.element(find.byType(VirtualIbanOnboardingBody)),
    );
  }

  Future<void> emit(WidgetTester tester, _Event event) async {
    events.add(event);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('retry is the only primary when return home is available', (
    tester,
  ) async {
    final loc = await pumpView(tester, withReturnHome: true);
    await emit(tester, const Ok(PendingVirtualIban()));
    await emit(tester, const Err(RecipientsNetworkFailure()));
    final buttons = find.byType(BullButton);
    final colors = tester.element(buttons.first).bull;
    BoxDecoration decoration(Finder button) =>
        tester
                .widget<Container>(
                  find
                      .descendant(of: button, matching: find.byType(Container))
                      .first,
                )
                .decoration
            as BoxDecoration;
    Finder buttonWithLabel(String label) => buttonLabeled(label);

    final primaryButtons = buttons.evaluate().where(
      (element) =>
          decoration(find.byWidget(element.widget)).color == colors.primary,
    );
    expect(primaryButtons, hasLength(1));
    expect(decoration(buttonWithLabel(loc.retry)).color, colors.primary);
    final returnHome = decoration(buttonWithLabel(loc.recipientsReturnHome));
    expect(returnHome.color, colors.transparent);
    expect(returnHome.border, Border.all(color: colors.text, width: 1.5));
  });

  testWidgets('activating needs the name to be confirmed first', (
    tester,
  ) async {
    final loc = await pumpView(tester);
    await emit(tester, const Ok(null));
    expect(find.text('Satoshi Nakamoto'), findsOne);

    await tester.tap(buttonLabeled(loc.recipientsVirtualIbanActivate));
    await tester.pump();
    verifyNever(() => watch.execute(createIfAbsent: true));

    final confirmation = find.text(loc.recipientsVirtualIbanNameConfirmation);
    await tester.ensureVisible(confirmation);
    await tester.tap(confirmation);
    await tester.pump();
    await tester.tap(buttonLabeled(loc.recipientsVirtualIbanActivate));
    // Cancelling the previous watch completes on the real event loop.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    verify(() => watch.execute(createIfAbsent: true)).called(1);
  });

  testWidgets('while it is being created the user can use regular SEPA', (
    tester,
  ) async {
    final loc = await pumpView(tester);

    await emit(tester, const Ok(PendingVirtualIban()));
    expect(find.text(loc.recipientsVirtualIbanActivatingTitle), findsOne);

    await tester.tap(
      find.text(loc.recipientsConfidentialSepaUseRegularSepa.toUpperCase()),
    );
    expect(usedRegularSepa, 1);
  });

  testWidgets('no Return Home button is shown when none is provided', (
    tester,
  ) async {
    final loc = await pumpView(tester);
    await emit(tester, const Ok(PendingVirtualIban()));
    expect(find.text(loc.recipientsReturnHome.toUpperCase()), findsNothing);
  });

  testWidgets('while it is being created the user can return home', (
    tester,
  ) async {
    final loc = await pumpView(tester, withReturnHome: true);
    await emit(tester, const Ok(PendingVirtualIban()));

    final returnHome = find.text(loc.recipientsReturnHome.toUpperCase());
    await tester.ensureVisible(returnHome);
    await tester.tap(returnHome);
    expect(returnedHome, 1);
  });

  testWidgets('an active virtual IBAN continues the flow', (tester) async {
    final loc = await pumpView(tester);

    await emit(
      tester,
      Ok(
        VirtualIban.fromBankDetails(
          iban: 'FR7616958000016918327146718',
          bicCode: 'FIRPFRP2',
          bankAddress: '1 Rue de la Paix, Paris',
        ),
      ),
    );
    expect(find.text(loc.recipientsVirtualIbanActivatedTitle), findsOne);

    await tester.tap(buttonLabeled(loc.recipientsContinue));
    expect(activated, 1);
  });

  testWidgets('a user outside the EU is told why', (tester) async {
    final loc = await pumpView(tester);
    await emit(tester, const Ok(null));

    await emit(tester, const Err(RecipientsEuResidencyRequiredFailure()));

    expect(find.text(loc.recipientsErrorEuResidencyRequired), findsOne);
  });
}
