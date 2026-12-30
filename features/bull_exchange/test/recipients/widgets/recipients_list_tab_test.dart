import 'dart:async';

import 'package:bull_ui/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_account_owner_name_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/watch_virtual_iban_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/entities/account_owner_name.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/widgets/recipients_list_tab.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/src/recipients/views/virtual_iban_onboarding_view.dart';
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/recipients/recipients_scope.dart';
import 'package:bull_exchange/src/recipients/presentation/virtual_iban_onboarding_cubit.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullRefreshIndicator, BullSegmented, BullShimmerBox;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/button_finder.dart';

import 'package:mocktail/mocktail.dart';

import '../recipient_fixture.dart';

class _MockRecipientsBloc extends MockBloc<RecipientsEvent, RecipientsState>
    implements RecipientsBloc {}

class _MockWatchVirtualIban extends Mock implements WatchVirtualIbanUsecase {}

class _MockGetAccountOwnerName extends Mock
    implements GetAccountOwnerNameUsecase {}

final _recipient = recipientFixture(
  'saved-sepa',
  RecipientType.sepaEur,
  isOwner: true,
);

void main() {
  late _MockRecipientsBloc bloc;
  late RecipientsServices services;
  late StreamController<Result<VirtualIban?, RecipientsFailure>> events;

  setUp(() {
    bloc = _MockRecipientsBloc();
    events = StreamController.broadcast();
    final watch = _MockWatchVirtualIban();
    final ownerName = _MockGetAccountOwnerName();
    when(() => watch.execute(createIfAbsent: any(named: 'createIfAbsent')))
        .thenAnswer((_) => events.stream);
    when(() => ownerName.execute()).thenAnswer(
      (_) async => const Ok(
        AccountOwnerName(firstName: 'Satoshi', lastName: 'Nakamoto'),
      ),
    );
    services = (
      createRecipientsBloc: (_, _) => bloc,
      createVirtualIbanCubit: () => VirtualIbanOnboardingCubit(
        watchVirtualIbanUsecase: watch,
        getAccountOwnerNameUsecase: ownerName,
      ),
      createActivationCubit: (_) => fail('Unexpected SEPA activation'),
    );
    addTearDown(events.close);
    addTearDown(bloc.close);
  });

  Future<ExchangeLocalizations> pumpList(
    WidgetTester tester, {
    ConfidentialSepaAvailability availability =
        ConfidentialSepaAvailability.needsVirtualIban,
    RecipientsState? initialState,
    Stream<RecipientsState> updates = const Stream.empty(),
    bool isHookRunning = false,
    bool enforceRecipientFilter = false,
    ValueChanged<RecipientViewModel>? onDetails,
    VoidCallback? onNewRecipient,
  }) async {
    whenListen(
      bloc,
      updates,
      initialState:
          initialState ??
          RecipientsState(
            allowedRecipientFilters: RecipientFilterCriteria(
              types: const [
                RecipientType.sepaEur,
                RecipientType.confidentialSepaEur,
              ],
              isOwner: true,
            ),
            jurisdictionFilter: const {Jurisdiction.europe},
            confidentialSepaAvailability: availability,
            recipients: [_recipient],
          ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => RecipientsScope.withServices(
          services: services,
          child: child ?? const SizedBox.shrink(),
        ),
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: ExchangeLocalizations.localizationsDelegates,
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Scaffold(
          body: BlocProvider<RecipientsBloc>.value(
            value: bloc,
            child: RecipientsListTab(
              isHookRunning: isHookRunning,
              enforceRecipientFilter: enforceRecipientFilter,
              onDetails: onDetails ?? (_) {},
              onNewRecipient: onNewRecipient ?? () {},
            ),
          ),
        ),
      ),
    );
    return ExchangeLocalizations.of(
      tester.element(find.byType(RecipientsListTab)),
    );
  }

  testWidgets('recipient search can be cleared by its accessible action', (
    tester,
  ) async {
    final loc = await pumpList(tester);
    final field = find.widgetWithText(TextField, loc.recipientsSearchHint);
    final context = tester.element(field);
    final clearLabel = MaterialLocalizations.of(context).clearButtonTooltip;
    final clear = find.byTooltip(clearLabel);

    expect(clear, findsNothing);
    await tester.enterText(field, 'Satoshi');
    await tester.pump();
    expect(find.bySemanticsLabel(clearLabel), findsOneWidget);
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(48));
    verify(() => bloc.add(const RecipientsEvent.searchChanged('Satoshi')))
        .called(1);

    await tester.tap(clear);
    await tester.pump();
    expect(clear, findsNothing);
    expect(tester.widget<TextField>(field).controller?.text, isEmpty);
    verify(() => bloc.add(const RecipientsEvent.searchChanged(''))).called(1);
  });

  Future<void> chooseConfidentialSepa(
    WidgetTester tester,
    ExchangeLocalizations loc,
  ) async {
    await tester.tap(
      find.descendant(
        of: find.byType(BullSegmented),
        matching: find.text(loc.recipientsTypeConfidentialSepa),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('requires personal IBAN setup before switching the saved list', (
    tester,
  ) async {
    final loc = await pumpList(tester);
    await chooseConfidentialSepa(tester, loc);
    events.add(const Ok(null));
    await tester.pump();

    expect(find.text(loc.recipientsVirtualIbanIntroTitle), findsOneWidget);
    verifyNever(
      () => bloc.add(
        const RecipientsEvent.sepaTypeChanged(
          RecipientType.confidentialSepaEur,
        ),
      ),
    );
    verifyNever(() => bloc.add(RecipientsEvent.selected(_recipient)));

    events.add(const Ok(PendingVirtualIban()));
    await tester.pump();
    expect(find.text(loc.recipientsVirtualIbanActivatingTitle), findsOneWidget);

    events.add(
      Ok(
        VirtualIban.fromBankDetails(
          iban: 'FR7616958000016918327146718',
          bicCode: 'FIRPFRP2',
          bankAddress: '1 Rue de la Paix, Paris',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(buttonLabeled(loc.recipientsContinue));
    await tester.pumpAndSettle();

    verify(() => bloc.add(const RecipientsEvent.virtualIbanActivated()))
        .called(1);
    verify(
      () => bloc.add(
        const RecipientsEvent.sepaTypeChanged(
          RecipientType.confidentialSepaEur,
        ),
      ),
    ).called(1);
  });

  testWidgets('the fallback keeps the saved list on regular SEPA', (
    tester,
  ) async {
    final loc = await pumpList(tester);
    await chooseConfidentialSepa(tester, loc);
    events.add(const Ok(PendingVirtualIban()));
    await tester.pump();

    await tester.tap(
      find.text(loc.recipientsConfidentialSepaUseRegularSepa.toUpperCase()),
    );
    await tester.pumpAndSettle();

    verify(
      () => bloc.add(
        const RecipientsEvent.sepaTypeChanged(RecipientType.sepaEur),
      ),
    ).called(1);
    verifyNever(() => bloc.add(const RecipientsEvent.virtualIbanActivated()));
    verifyNever(
      () => bloc.add(
        const RecipientsEvent.sepaTypeChanged(
          RecipientType.confidentialSepaEur,
        ),
      ),
    );
    await chooseConfidentialSepa(tester, loc);
    expect(find.byType(VirtualIbanOnboardingView), findsOneWidget);
  });

  testWidgets('cancelling setup keeps regular SEPA rows pickable', (
    tester,
  ) async {
    final loc = await pumpList(tester);
    await chooseConfidentialSepa(tester, loc);

    Navigator.of(tester.element(find.byType(VirtualIbanOnboardingView))).pop();
    await tester.pumpAndSettle();

    expect(
      tester.widget<BullSegmented>(find.byType(BullSegmented)).initialValue,
      RecipientType.sepaEur.name,
    );
    await tester.tap(find.text('Satoshi Nakamoto'));
    verify(() => bloc.add(RecipientsEvent.selected(_recipient))).called(1);
    verifyNever(() => bloc.add(const RecipientsEvent.virtualIbanActivated()));
    verifyNever(
      () => bloc.add(
        const RecipientsEvent.sepaTypeChanged(
          RecipientType.confidentialSepaEur,
        ),
      ),
    );
    await chooseConfidentialSepa(tester, loc);
    expect(find.byType(VirtualIbanOnboardingView), findsOneWidget);
  });

  testWidgets('an active personal IBAN switches directly to the saved list', (
    tester,
  ) async {
    final loc = await pumpList(
      tester,
      availability: ConfidentialSepaAvailability.ready,
    );
    await chooseConfidentialSepa(tester, loc);

    expect(find.byType(VirtualIbanOnboardingView), findsNothing);
    verify(
      () => bloc.add(
        const RecipientsEvent.sepaTypeChanged(
          RecipientType.confidentialSepaEur,
        ),
      ),
    ).called(1);
    verifyNever(() => bloc.add(const RecipientsEvent.virtualIbanActivated()));
  });

  testWidgets('tapping a saved recipient picks it', (tester) async {
    await pumpList(tester);
    await tester.tap(find.text('Satoshi Nakamoto'));
    verify(() => bloc.add(RecipientsEvent.selected(_recipient))).called(1);
  });

  testWidgets('the info button opens the details instead of picking', (
    tester,
  ) async {
    final opened = <RecipientViewModel>[];
    final loc = await pumpList(tester, onDetails: opened.add);
    await tester.tap(find.byTooltip(loc.recipientsShowDetails));
    expect(opened, [_recipient]);
    verifyNever(() => bloc.add(RecipientsEvent.selected(_recipient)));
  });

  testWidgets('New recipient opens the form', (tester) async {
    var opened = 0;
    final loc = await pumpList(tester, onNewRecipient: () => opened++);
    await tester.tap(buttonLabeled(loc.recipientsTabNew));
    expect(opened, 1);
  });

  testWidgets('search and country narrow the loaded rows while the server '
      'answers', (tester) async {
    final interac = recipientFixture(
      'interac',
      RecipientType.interacEmailCad,
      name: 'Satoshi Canada',
    );
    final initial = RecipientsState(
      allowedRecipientFilters: RecipientFilterCriteria(
        types: const [RecipientType.sepaEur, RecipientType.interacEmailCad],
      ),
      recipients: [_recipient, interac],
    );
    final updates = StreamController<RecipientsState>.broadcast();
    addTearDown(updates.close);
    final loc = await pumpList(
      tester,
      initialState: initial,
      updates: updates.stream,
    );
    expect(find.text('Satoshi Nakamoto'), findsOneWidget);
    expect(find.text('Satoshi Canada'), findsOneWidget);

    final searching = initial.copyWith(
      searchQuery: 'satoshi',
      jurisdictionFilter: {Jurisdiction.canada},
      isListOutdated: true,
      isLoadingRecipients: true,
    );
    updates.add(searching);
    await tester.pump();
    expect(find.text('Satoshi Nakamoto'), findsNothing);
    expect(find.text('Satoshi Canada'), findsOneWidget);

    updates.add(searching.copyWith(searchQuery: 'nakamoto'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Satoshi Canada'), findsNothing);
    // Not empty until the server says so.
    expect(find.text(loc.recipientsListEmpty), findsNothing);
  });

  testWidgets('the first frame shows the skeleton, not the empty message', (
    tester,
  ) async {
    // The bloc has not started its first fetch yet: nothing loaded, the
    // loading flag still false.
    final loc = await pumpList(
      tester,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [RecipientType.sepaEur],
          isOwner: true,
        ),
        jurisdictionFilter: const {Jurisdiction.europe},
      ),
    );
    expect(find.text(loc.recipientsListEmpty), findsNothing);
    expect(find.byType(BullShimmerBox), findsWidgets);
  });

  testWidgets('a failed first load shows its problem, not the skeleton', (
    tester,
  ) async {
    await pumpList(
      tester,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [RecipientType.sepaEur],
          isOwner: true,
        ),
        jurisdictionFilter: const {Jurisdiction.europe},
        failedToLoadRecipients: const RecipientsNetworkFailure(),
      ),
    );
    expect(find.byType(BullShimmerBox), findsNothing);
  });

  testWidgets('loading rows cannot be picked', (tester) async {
    final updates = StreamController<RecipientsState>.broadcast();
    addTearDown(updates.close);
    final initial = RecipientsState(
      allowedRecipientFilters: RecipientFilterCriteria(
        types: [RecipientType.sepaEur],
        isOwner: true,
      ),
      jurisdictionFilter: const {Jurisdiction.europe},
      recipients: [_recipient],
    );
    await pumpList(tester, initialState: initial, updates: updates.stream);
    updates.add(initial.copyWith(isLoadingRecipients: true));
    await tester.pump();
    await tester.tap(find.text('Satoshi Nakamoto'), warnIfMissed: false);
    verifyNever(() => bloc.add(RecipientsEvent.selected(_recipient)));
  });

  testWidgets('an active caller hook blocks another selection', (tester) async {
    await pumpList(tester, isHookRunning: true);
    await tester.tap(find.text('Satoshi Nakamoto'), warnIfMissed: false);
    verifyNever(() => bloc.add(RecipientsEvent.selected(_recipient)));
  });

  testWidgets('a failed confidentiality check still permits regular SEPA', (
    tester,
  ) async {
    await pumpList(
      tester,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [RecipientType.sepaEur, RecipientType.confidentialSepaEur],
          isOwner: true,
        ),
        jurisdictionFilter: const {Jurisdiction.europe},
        failedToLoadConfidentialSepaAvailability:
            const RecipientsNetworkFailure(),
        recipients: [_recipient],
      ),
    );
    await tester.tap(find.text('Satoshi Nakamoto'));
    verify(() => bloc.add(RecipientsEvent.selected(_recipient))).called(1);
  });

  testWidgets('a failed confidentiality check blocks confidential rows', (
    tester,
  ) async {
    final confidential = recipientFixture(
      'saved-sepa',
      RecipientType.confidentialSepaEur,
      isOwner: true,
    );
    await pumpList(
      tester,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [RecipientType.confidentialSepaEur],
          isOwner: true,
        ),
        jurisdictionFilter: const {Jurisdiction.europe},
        confidentialSepaAvailability: ConfidentialSepaAvailability.ready,
        failedToLoadConfidentialSepaAvailability:
            const RecipientsNetworkFailure(),
        recipients: [confidential],
      ),
    );
    await tester.tap(find.text('Satoshi Nakamoto'), warnIfMissed: false);
    verifyNever(() => bloc.add(RecipientsEvent.selected(confidential)));
  });

  testWidgets('a short page loads more without a scroll gesture', (
    tester,
  ) async {
    await pumpList(
      tester,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [RecipientType.sepaEur],
          isOwner: true,
        ),
        jurisdictionFilter: const {Jurisdiction.europe},
        recipients: [_recipient],
        loadedPages: 1,
        totalRecipients: 100,
      ),
    );
    await tester.pump();
    verify(() => bloc.add(const RecipientsEvent.moreLoaded()))
        .called(greaterThanOrEqualTo(1));
  });

  testWidgets('refresh completes after the picker closes', (tester) async {
    final updates = StreamController<RecipientsState>.broadcast();
    await pumpList(tester, updates: updates.stream);
    final refresh = tester
        .widget<BullRefreshIndicator>(find.byType(BullRefreshIndicator))
        .onRefresh();
    await tester.pump();
    verify(() => bloc.add(const RecipientsEvent.refreshed())).called(1);
    await tester.pumpWidget(const SizedBox.shrink());
    await updates.close();
    await refresh;
    expect(tester.takeException(), isNull);
  });

  testWidgets('a plain pull keeps recipient search focused', (tester) async {
    final updates = StreamController<RecipientsState>.broadcast();
    addTearDown(updates.close);
    await pumpList(tester, updates: updates.stream);
    final field = find.byType(EditableText);
    await tester.enterText(field, 'Satoshi');
    await tester.pump();
    final focus = tester.widget<EditableText>(field).focusNode;
    final before = tester.getRect(field);
    expect(focus.hasFocus, isTrue);
    final row = find.text('Satoshi Nakamoto');
    final rowTop = tester.getTopLeft(row).dy;
    final touch = await tester.startGesture(tester.getCenter(row));
    for (var i = 1; i <= 6; i++) {
      await touch.moveBy(
        const Offset(0, 46),
        timeStamp: Duration(milliseconds: i * 40),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(tester.getTopLeft(row).dy - rowTop, greaterThan(80));
    await touch.up(timeStamp: const Duration(milliseconds: 280));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    final line = find.byType(LinearProgressIndicator);
    expect(line, findsOneWidget);
    expect(tester.getBottomLeft(line).dy, lessThan(tester.getTopLeft(row).dy));
    expect(tester.widget<EditableText>(field).focusNode, same(focus));
    expect(focus.hasFocus, isTrue);
    expect(tester.widget<EditableText>(field).controller.text, 'Satoshi');
    expect(tester.getRect(field), before);
    verify(() => bloc.add(const RecipientsEvent.refreshed())).called(1);
    updates.add(bloc.state);
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(tester.getTopLeft(row).dy, rowTop);
  });

  testWidgets(
    'callback list accepts backend-supplied non-EUR rows with unknown ownership',
    (tester) async {
      final recipient = recipientFixture(
        'sinpe',
        RecipientType.sinpeMovilCrc,
        name: 'Saved SINPE',
      );
      await pumpList(
        tester,
        initialState: RecipientsState(
          allowedRecipientFilters: RecipientFilterCriteria(
            types: [RecipientType.sinpeMovilCrc],
            isOwner: true,
          ),
          jurisdictionFilter: const {Jurisdiction.costaRica},
          recipients: [recipient],
        ),
      );
      await tester.tap(find.text('Saved SINPE'));
      verify(() => bloc.add(RecipientsEvent.selected(recipient))).called(1);
    },
  );

  testWidgets(
    'returning list hides rows outside its explicit owner and type criteria',
    (tester) async {
      final unknown = recipientFixture(
        'unknown',
        RecipientType.sepaEur,
        firstname: 'Unknown',
        lastname: 'owner',
      );
      final other = recipientFixture(
        'other',
        RecipientType.sepaEur,
        firstname: 'Other',
        lastname: 'owner',
        isOwner: false,
      );
      final wrongType = recipientFixture(
        'wrong-type',
        RecipientType.interacEmailCad,
        name: 'Wrong type',
        isOwner: true,
      );
      await pumpList(
        tester,
        enforceRecipientFilter: true,
        initialState: RecipientsState(
          allowedRecipientFilters: RecipientFilterCriteria(
            types: [RecipientType.sepaEur],
            isOwner: true,
          ),
          jurisdictionFilter: const {Jurisdiction.europe},
          recipients: [_recipient, unknown, other, wrongType],
        ),
      );
      expect(find.text('Satoshi Nakamoto'), findsOneWidget);
      expect(find.text('Unknown owner'), findsNothing);
      expect(find.text('Other owner'), findsNothing);
      expect(find.text('Wrong type'), findsNothing);
    },
  );

  for (final enforceFilter in [false, true]) {
    testWidgets(
      'unavailable confidentiality cannot advance (strict rows: $enforceFilter)',
      (tester) async {
        final confidential = recipientFixture(
          'saved-sepa',
          RecipientType.confidentialSepaEur,
          isOwner: true,
        );
        await pumpList(
          tester,
          enforceRecipientFilter: enforceFilter,
          initialState: RecipientsState(
            allowedRecipientFilters: RecipientFilterCriteria(
              types: [RecipientType.confidentialSepaEur],
              isOwner: true,
            ),
            jurisdictionFilter: const {Jurisdiction.europe},
            confidentialSepaAvailability:
                ConfidentialSepaAvailability.unavailable,
            recipients: [confidential],
          ),
        );
        // A type the list can't offer is never shown, strict or not.
        expect(find.text('Satoshi Nakamoto'), findsNothing);
        verifyNever(() => bloc.add(RecipientsEvent.selected(confidential)));
      },
    );
  }

  testWidgets('the SEPA route tab filters every row shown', (tester) async {
    final interac = recipientFixture(
      'interac',
      RecipientType.interacEmailCad,
      name: 'Email Money Transfer recipient',
      isOwner: true,
    );
    await pumpList(
      tester,
      enforceRecipientFilter: true,
      availability: ConfidentialSepaAvailability.ready,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [for (final rail in PayoutRails.all) rail.type],
        ),
        confidentialSepaAvailability: ConfidentialSepaAvailability.ready,
        jurisdictionFilter: const {Jurisdiction.europe},
        // The server answered rows of another rail too.
        recipients: [_recipient, interac],
      ),
    );
    expect(find.byType(BullSegmented), findsWidgets);
    expect(find.text('Satoshi Nakamoto'), findsOneWidget);
    expect(find.text('Email Money Transfer recipient'), findsNothing);
  });

  testWidgets('under all jurisdictions no SEPA route tab is offered', (
    tester,
  ) async {
    final loc = await pumpList(
      tester,
      enforceRecipientFilter: true,
      availability: ConfidentialSepaAvailability.ready,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: [for (final rail in PayoutRails.all) rail.type],
        ),
        confidentialSepaAvailability: ConfidentialSepaAvailability.ready,
        recipients: [_recipient],
      ),
    );
    expect(find.text(loc.recipientsTypeConfidentialSepa), findsNothing);
    expect(find.text('Satoshi Nakamoto'), findsOneWidget);
  });

  testWidgets('loading more with nothing to show is the empty list, not '
      'placeholders', (tester) async {
    final interac = recipientFixture(
      'interac',
      RecipientType.interacEmailCad,
      isOwner: true,
    );
    final loc = await pumpList(
      tester,
      enforceRecipientFilter: true,
      availability: ConfidentialSepaAvailability.ready,
      initialState: RecipientsState(
        allowedRecipientFilters: RecipientFilterCriteria(
          types: const [
            RecipientType.sepaEur,
            RecipientType.confidentialSepaEur,
          ],
        ),
        confidentialSepaAvailability: ConfidentialSepaAvailability.ready,
        jurisdictionFilter: const {Jurisdiction.europe},
        sepaType: RecipientType.confidentialSepaEur,
        isLoadingRecipients: true,
        recipients: [interac],
        totalRecipients: 1,
        loadedPages: 1,
      ),
    );
    expect(find.byType(BullShimmerBox), findsNothing);
    expect(find.text(loc.recipientsListEmpty), findsOneWidget);
  });
}
