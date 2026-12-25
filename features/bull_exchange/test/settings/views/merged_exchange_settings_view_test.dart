import 'dart:async';

import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/settings/domain/entities/account_info.dart';
import 'package:bull_exchange/src/settings/domain/exchange_settings_failure.dart';
import 'package:bull_exchange/src/settings/domain/manage_exchange_access_usecase.dart';
import 'package:bull_exchange/src/settings/domain/usecases/get_account_info_usecase.dart';
import 'package:bull_exchange/src/settings/presentation/account_info_cubit.dart';
import 'package:bull_exchange/src/settings/presentation/exchange_access_settings_bloc.dart';
import 'package:bull_exchange/src/settings/widgets/exchange_account_actions.dart';
import 'package:bull_exchange/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAccountDeletionSheet,
        ExchangeDeleteAccountEntry,
        ExchangeDisableSheet;
import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart' show ExchangeAccessLifecycle;
import 'package:exchange/testing.dart' show exchangeForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/button_finder.dart';

import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

class _GetInfo extends Mock implements GetAccountInfoUsecase {}

class _DeletionAccess extends Mock implements ExchangeAccessLifecycle {}

const _environment = ExchangeEnvironment.mainnet;
const _session = ExchangeSession(
  environment: _environment,
  epoch: 1,
  sessionId: 'test',
);

final class _AccessFixture {
  ExchangeAccess access;
  final updates = StreamController<ExchangeAccess>.broadcast();
  Future<Result<void, ExchangeFailure>> Function()? signOut;
  Future<Result<void, ExchangeFailure>> Function()? retry;
  int disables = 0;
  int logouts = 0;
  int enables = 0;
  int signIns = 0;
  int retries = 0;

  _AccessFixture(this.access);

  void emit(ExchangeAccess next) {
    access = next;
    updates.add(next);
  }

  Future<void> mount(
    WidgetTester tester, {
    bool websiteOnly = false,
    ExchangeSettingsGroup? initialGroup,
    Widget accountDeletion = const Text('Delete account'),
    VoidCallback? onSessionLostUnderAccountRoute,
    Future<Result<AccountInfo, ExchangeSettingsFailure>> Function()? readInfo,
  }) async {
    addTearDown(updates.close);
    final actions = (
      current: () => access,
      watch: () => updates.stream,
      enable: () async {
        enables++;
        emit(const ExchangeAccessSignedOut(_environment));
        return const Ok<void, ExchangeFailure>(null);
      },
      signOut: () async {
        logouts++;
        if (signOut case final command?) return command();
        emit(const ExchangeAccessSignedOut(_environment));
        return const Ok<void, ExchangeFailure>(null);
      },
      disable: () async {
        disables++;
        emit(const ExchangeAccessDisabled());
        return const Ok<void, ExchangeFailure>(null);
      },
      resolve: () async {
        retries++;
        if (retry case final command?) return command();
        return const Ok<void, ExchangeFailure>(null);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        locale: const Locale('en'),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: BlocProvider(
          create: (_) => ExchangeAccessSettingsBloc(
            WatchExchangeAccessUsecase(actions),
            ManageExchangeAccessUsecase(actions),
          ),
          child: ExchangeSettingsView(
            websiteOnly: websiteOnly,
            initialGroup: initialGroup,
            onBack: () {},
            onAuthenticate: () async {
              signIns++;
            },
            onSessionLostUnderAccountRoute:
                onSessionLostUnderAccountRoute ??
                () => fail('Settings is current'),
            onSessionLostOnPage: () {},
            createAccountInfo: () {
              final info = _GetInfo();
              when(info.execute).thenAnswer(
                (_) async =>
                    await readInfo?.call() ??
                    const Err(ExchangeSettingsNotAuthenticatedFailure()),
              );
              return AccountInfoCubit(getAccountInfoUsecase: info);
            },
            accountDeletion: accountDeletion,
            onOpenRecipients: () async {},
            onOpenTransactions: () async {},
            onOpenDefaultWallets: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  final toggle = find.byType(Switch);
  final signIn = buttonLabeled('Sign in or create an account');
  final logOut = buttonLabeled('Log out');
  final confirmLogOut = find.descendant(
    of: find.byType(ExchangeDisableSheet),
    matching: logOut,
  );

  testWidgets('account profile includes verification and the ordered rows', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    await fixture.mount(
      tester,
      readInfo: () async => const Ok(
        AccountInfo(
          userNumber: 12345678,
          email: '',
          firstName: 'Alex',
          lastName: 'Doe',
          verificationLevel: VerificationLevel.identityVerified,
        ),
      ),
    );
    expect(find.text('User 12345678'), findsOne);
    expect(find.text('VERIFIED'), findsOne);
    expect(
      tester
          .widgetList<BullListRow>(find.byType(BullListRow))
          .map((row) => row.title),
      [
        'Alex Doe',
        'Security',
        'Statistics',
        'Referrals',
        'Recipients',
        'Default Bitcoin wallets',
        'Transactions',
        'Preferences',
        'Secure file upload',
      ],
    );
  });

  testWidgets(
    'a website-only deletion confirmation cannot delete a replacement account',
    (tester) async {
      final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
      final access = _DeletionAccess();
      when(() => access.current).thenAnswer((_) => fixture.access);
      when(() => access.session)
          .thenAnswer((_) => fixture.access.signedInSession);
      var sent = 0;
      final exchange = exchangeForTesting(
        access: access,
        chat: (
          sendMessage: ({required text, attachments}) async {
            sent++;
            return const Err(ExchangeChatSendMessageFailure());
          },
          getMessages: ({page, pageSize}) => fail('Unexpected support history'),
          getAttachment: (_) => fail('Unexpected attachment'),
          getUnreadCount: (_) => fail('Unexpected unread count'),
          markAllRead: (_) => fail('Unexpected mark read'),
        ),
      );
      await fixture.mount(
        tester,
        websiteOnly: true,
        accountDeletion: ExchangeAccountActions(
          exchange: () => exchange,
          failureMessage: (_, _) => 'Request failed',
        ),
      );
      await tester.tap(find.byType(ExchangeDeleteAccountEntry));
      await tester.pumpAndSettle();
      fixture.emit(
        const ExchangeAccessSignedIn(
          ExchangeSession(
            environment: _environment,
            epoch: 2,
            sessionId: 'replacement',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ExchangeAccountDeletionSheet),
          matching: buttonLabeled('Delete Account'),
        ),
      );
      await tester.pumpAndSettle();
      expect(sent, 0);
    },
  );

  testWidgets('cancel preserves the account; logout keeps it enabled', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    await fixture.mount(tester);
    expect(find.text('Account information'), findsOneWidget);
    expect(logOut, findsOne);
    expect(toggle, findsNothing);
    expect(signIn, findsNothing);

    await tester.tap(logOut);
    await tester.pumpAndSettle();
    expect(find.text('Log out of the Exchange?'), findsOneWidget);
    expect(
      find.text(
        'You will be logged out of the Exchange on this device. Existing orders, AutoBuy and recurring buys are not cancelled.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(fixture.disables, 0);
    expect(toggle, findsNothing);
    expect(find.text('Account information'), findsOneWidget);

    await tester.tap(logOut);
    await tester.pumpAndSettle();
    await tester.tap(confirmLogOut);
    await tester.pumpAndSettle();
    expect(fixture.logouts, 1);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(signIn, findsOne);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byType(ExchangeDisableSheet), findsNothing);
    expect(fixture.disables, 1);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(find.text('Account information'), findsNothing);
    expect(signIn, findsNothing);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(fixture.enables, 1);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(signIn, findsOneWidget);
    expect(fixture.signIns, 0);
    await tester.tap(signIn);
    expect(fixture.signIns, 1);
  });

  for (final updateDelivered in [true, false]) {
    testWidgets(
      'a logout confirmation cannot sign out a replacement session (stream delivered: $updateDelivered)',
      (tester) async {
        final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
        const replacement = ExchangeSession(
          environment: _environment,
          epoch: 2,
          sessionId: 'replacement',
        );
        await fixture.mount(tester);
        await tester.tap(logOut);
        await tester.pumpAndSettle();
        expect(find.text('Log out of the Exchange?'), findsOneWidget);

        const access = ExchangeAccessSignedIn(replacement);
        if (updateDelivered) {
          fixture.emit(access);
          await tester.pumpAndSettle();
        } else {
          fixture.access = access;
        }
        await tester.tap(confirmLogOut);
        await tester.pumpAndSettle();

        expect(fixture.logouts, 0);
        expect(fixture.access.signedInSession, replacement);
        expect(toggle, findsNothing);
      },
    );
  }

  testWidgets('a replacement session never displays the former profile', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    final replacementInfo =
        Completer<Result<AccountInfo, ExchangeSettingsFailure>>();
    const replacement = ExchangeSession(
      environment: _environment,
      epoch: 2,
      sessionId: 'replacement',
    );
    AccountInfo profile(String name, int number) => AccountInfo(
      userNumber: number,
      email: '',
      firstName: name,
      lastName: 'Fixture',
      verificationLevel: VerificationLevel.identityVerified,
    );
    await fixture.mount(
      tester,
      readInfo: () async => fixture.access.signedInSession == _session
          ? Ok(profile('First', 42))
          : replacementInfo.future,
    );
    expect(find.text('First Fixture'), findsOne);
    fixture.emit(const ExchangeAccessSignedIn(replacement));
    await tester.pump();
    await tester.pump();
    expect(find.text('First Fixture'), findsNothing);
    replacementInfo.complete(Ok(profile('Second', 43)));
    await tester.pumpAndSettle();
    expect(find.text('Second Fixture'), findsOne);
    expect(find.text('User 43'), findsOne);
  });

  for (final (access, text, enabled) in [
    (const ExchangeAccessResolving(), 'Loading', false),
    (
      const ExchangeAccessSignOutIncomplete(),
      'Sign out is incomplete. Finish signing out before enabling exchange.',
      false,
    ),
    (
      const ExchangeAccessUnreadable(),
      'Exchange access could not be read. Retry or reset it.',
      false,
    ),
    (
      const ExchangeAccessCredentialUnreadable(_environment),
      'Your Exchange credentials could not be read. Retry or reset Exchange access.',
      true,
    ),
    (
      const ExchangeAccessExpiring(_session),
      'Your session expired. Signing you out on this device.',
      true,
    ),
  ]) {
    testWidgets('${access.runtimeType} has a notice, not sign-in', (
      tester,
    ) async {
      await _AccessFixture(access).mount(tester);
      expect(find.text(text), findsOneWidget);
      expect(signIn, findsNothing);
      expect(find.text('Account information'), findsNothing);
      final control = tester.widget<Switch>(toggle);
      expect(control.value, enabled);
      expect(control.onChanged, isNull);
    });
  }

  testWidgets('unreadable access permits retry and a confirmed reset', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessUnreadable());
    await fixture.mount(tester);
    await tester.tap(buttonLabeled('Retry'));
    await tester.pumpAndSettle();
    expect(fixture.retries, 1);
    await tester.tap(buttonLabeled('Reset exchange access'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Turn off'));
    await tester.pumpAndSettle();
    expect(fixture.disables, 1);
  });

  testWidgets('retrying an unreadable credential does not request sign-out', (
    tester,
  ) async {
    const unreadable = ExchangeAccessCredentialUnreadable(_environment);
    final fixture = _AccessFixture(unreadable);
    await fixture.mount(tester);
    await tester.tap(buttonLabeled('Retry'));
    await tester.pumpAndSettle();

    expect(fixture.retries, 1);
    expect(fixture.disables, 0);
    expect(fixture.access, unreadable);
    expect(signIn, findsNothing);
  });

  testWidgets('finishing sign-out is single-flight with inactive recovery', (
    tester,
  ) async {
    final pending = Completer<Result<void, ExchangeFailure>>();
    final fixture = _AccessFixture(const ExchangeAccessSignOutIncomplete())
      ..retry = () => pending.future;
    await fixture.mount(tester);
    final finish = buttonLabeled('Finish signing out');
    await tester.tap(finish);
    await tester.pumpAndSettle();
    expect(find.text('Loading'), findsOneWidget);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(tester.widget<BullButton>(finish).disabled, isTrue);
    expect(fixture.retries, 1);
    fixture.emit(const ExchangeAccessDisabled());
    pending.complete(const Ok(null));
    await tester.pumpAndSettle();
    expect(find.text('Loading'), findsNothing);
  });

  testWidgets('failed cleanup leaves a retry rather than allowing sign-in', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    fixture.signOut = () async {
      fixture.emit(const ExchangeAccessSignOutIncomplete());
      return const Err(ExchangeSessionClearFailure());
    };
    await fixture.mount(tester);
    await tester.tap(logOut);
    await tester.pumpAndSettle();
    await tester.tap(confirmLogOut);
    await tester.pumpAndSettle();
    expect(buttonLabeled('Finish signing out'), findsOneWidget);
    expect(
      find.text('That setting could not be saved. Please try again.'),
      findsOneWidget,
    );
    expect(signIn, findsNothing);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
  });

  testWidgets('website-only hides sign-in and retains signed-in deletion', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    await fixture.mount(tester, websiteOnly: true);
    expect(find.text('Delete account'), findsOneWidget);
    expect(logOut, findsOneWidget);
    expect(find.text('Account information'), findsNothing);
    expect(find.byType(BullNotice), findsOneWidget);
    fixture.emit(const ExchangeAccessSignedOut(_environment));
    await tester.pumpAndSettle();
    expect(find.text('Delete account'), findsNothing);
    expect(signIn, findsNothing);
    expect(tester.widget<Switch>(toggle).onChanged, isNotNull);
  });

  testWidgets('website-only access can turn off but not back on', (
    tester,
  ) async {
    final fixture = _AccessFixture(const ExchangeAccessSignedOut(_environment));
    await fixture.mount(tester, websiteOnly: true);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(signIn, findsNothing);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byType(ExchangeDisableSheet), findsNothing);

    expect(fixture.disables, 1);
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(fixture.enables, 0);
    expect(signIn, findsNothing);
  });

  for (final fromDeletion in [true, false]) {
    final label = fromDeletion ? 'Delete account' : 'Testnet credentials';
    testWidgets('session loss does not redirect above the $label dialog', (
      tester,
    ) async {
      final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
      var redirects = 0;
      Future<void> open(BuildContext context) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('$label dialog'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      final opener = Builder(
        builder: (context) =>
            TextButton(onPressed: () => open(context), child: Text(label)),
      );

      await fixture.mount(
        tester,
        websiteOnly: fromDeletion,
        accountDeletion: fromDeletion ? opener : const SizedBox.shrink(),
        onSessionLostUnderAccountRoute: () => redirects++,
      );
      if (fromDeletion) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
      } else {
        unawaited(open(tester.element(find.byType(ExchangeSettingsView))));
      }
      await tester.pumpAndSettle();
      final dialogTitle = find.text('$label dialog');
      expect(dialogTitle, findsOneWidget);

      fixture.emit(const ExchangeAccessSignedOut(_environment));
      await tester.pumpAndSettle();
      expect(redirects, 0);
      expect(dialogTitle, findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(dialogTitle, findsNothing);
    });
  }

  testWidgets('hidden deletion cannot take focus or be activated by keyboard', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var requests = 0;
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    await fixture.mount(
      tester,
      accountDeletion: TextButton(
        focusNode: focus,
        onPressed: () => requests++,
        child: const Text('Delete account'),
      ),
    );

    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(requests, 0);
    expect(focus.hasFocus, isFalse);
    expect(find.bySemanticsLabel('Delete account'), findsNothing);
  });

  testWidgets('losing access removes focus from the deletion action', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var requests = 0;
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    await fixture.mount(
      tester,
      websiteOnly: true,
      accountDeletion: TextButton(
        focusNode: focus,
        onPressed: () => requests++,
        child: const Text('Delete account'),
      ),
    );
    expect(find.bySemanticsLabel('Delete account'), findsOneWidget);
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);

    fixture.emit(const ExchangeAccessSignedOut(_environment));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(requests, 0);
    expect(focus.hasFocus, isFalse);
    expect(find.bySemanticsLabel('Delete account'), findsNothing);
  });

  testWidgets('search anchor reveals the requested section', (tester) async {
    tester.view.physicalSize = const Size(390, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = _AccessFixture(const ExchangeAccessSignedIn(_session));
    await fixture.mount(
      tester,
      initialGroup: ExchangeSettingsGroup.accountSettings,
    );
    expect(find.text('ACCOUNT SETTINGS').hitTestable(), findsOneWidget);
    expect(find.text('Preferences').hitTestable(), findsOneWidget);
  });
}
