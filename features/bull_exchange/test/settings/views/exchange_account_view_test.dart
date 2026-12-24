import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeDisableSheet, ExchangeLocalizations;

import 'dart:async';

import 'package:bull_exchange/src/settings/domain/entities/account_info.dart';
import 'package:bull_exchange/src/settings/domain/manage_exchange_access_usecase.dart';
import 'package:bull_exchange/src/settings/domain/usecases/get_account_info_usecase.dart';
import 'package:bull_exchange/src/settings/presentation/account_info_cubit.dart';
import 'package:bull_exchange/src/settings/presentation/exchange_access_settings_bloc.dart';
import 'package:bull_exchange/src/settings/views/exchange_account_view.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

import '../../support/button_finder.dart';

class _MockGetAccountInfo extends Mock implements GetAccountInfoUsecase {}

const _session = ExchangeSession(
  environment: ExchangeEnvironment.mainnet,
  epoch: 1,
  sessionId: 'test',
);

const _info = AccountInfo(
  userNumber: 12345678,
  email: 'alex@example.com',
  firstName: 'Alex',
  lastName: 'Doe',
  verificationLevel: VerificationLevel.identityVerified,
);

void main() {
  testWidgets('the account shows who is signed in, its screens and Log out '
      '(prototype ex-account)', (tester) async {
    final getInfo = _MockGetAccountInfo();
    when(getInfo.execute).thenAnswer((_) async => const Ok(_info));
    final updates = StreamController<ExchangeAccess>.broadcast();
    addTearDown(updates.close);
    var signOuts = 0;
    var loggedOut = 0;
    final actions = (
      current: () => const ExchangeAccessSignedIn(_session),
      watch: () => updates.stream,
      enable: () async => const Ok<void, ExchangeFailure>(null),
      signOut: () async {
        signOuts++;
        updates.add(const ExchangeAccessDisabled());
        return const Ok<void, ExchangeFailure>(null);
      },
      resolve: () async => const Ok<void, ExchangeFailure>(null),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        locale: const Locale('en'),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          ExchangeLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider(
              create: (_) => ExchangeAccessSettingsBloc(
                WatchExchangeAccessUsecase(actions),
                ManageExchangeAccessUsecase(actions),
              ),
            ),
            BlocProvider(
              create: (_) => AccountInfoCubit(getAccountInfoUsecase: getInfo),
            ),
          ],
          child: ExchangeAccountView(
            onOpenRecipients: () async {},
            onOpenTransactions: () async {},
            onOpenDefaultWallets: () async {},
            onLoggedOut: () => loggedOut++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alex Doe'), findsOneWidget);
    expect(find.text('User 12345678'), findsOneWidget);
    expect(find.text('VERIFIED'), findsOneWidget);
    final rows = tester
        .widgetList<BullListRow>(find.byType(BullListRow))
        .map((row) => row.title)
        .toList();
    expect(rows.first, 'Alex Doe');
    expect(rows.skip(1), hasLength(ExchangeAccountView.items.length));

    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of the Exchange?'), findsOneWidget);
    expect(
      find.text(
        'You will be logged out of the Exchange on this device. '
        'Existing orders, AutoBuy and recurring buys are not cancelled.',
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(ExchangeDisableSheet),
        matching: buttonLabeled('Log out'),
      ),
    );
    await tester.pumpAndSettle();
    expect(signOuts, 1);
    expect(loggedOut, 1);
  });
}
