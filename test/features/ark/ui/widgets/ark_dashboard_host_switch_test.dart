import 'package:overview_pages/overview_pages.dart'
    show OverviewLocalizations, WalletCard, WalletCardKind;

import 'dart:async';

import 'package:bb_mobile/localizations.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:bull_ark/ark_ui.dart' show ArkHomeCard;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:secrets/secrets.dart' show WalletInventory;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

class _Inventory extends Mock implements WalletInventory {}

final class _Cache extends InMemorySharedPreferencesAsync {
  _Cache() : super.empty();

  final reads = <(String, Completer<String?>)>[];

  @override
  Future<String?> getString(String key, SharedPreferencesOptions options) {
    final pending = Completer<String?>();
    reads.add((key, pending));
    return pending.future;
  }
}

void main() {
  testWidgets(
    'a late remembered balance cannot cross Ark hosts at equal scope',
    (tester) async {
      final previous = SharedPreferencesAsyncPlatform.instance;
      final cache = _Cache();
      SharedPreferencesAsyncPlatform.instance = cache;
      addTearDown(() {
        SharedPreferencesAsyncPlatform.instance =
            previous ?? InMemorySharedPreferencesAsync.empty();
      });
      ArkForegroundHost host(int port) {
        final services = GetIt.asNewInstance();
        final host = ArkForegroundHost(
          services,
          arkUrl: Uri.parse('http://127.0.0.1:$port'),
          primaryEsploraUrl: Uri.parse('http://127.0.0.1:3000'),
          initializeNew: false,
          boardFunding: () => throw StateError('Home must not open funding'),
          inventory: _Inventory(),
        );
        addTearDown(() async {
          await host.close();
          await services.reset();
        });
        return host;
      }

      final a = host(7070);
      final b = host(7071);
      Future<void> pump(ArkForegroundHost host) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            OverviewLocalizations.delegate,
            bullUiLocalizationsDelegate,
            ...appLocalizationsDelegates,
          ],
          home: MultiBlocProvider(
            providers: [BitcoinPriceFixture.prices()],
            child: Scaffold(
              body: ArkHomeCard(
                host: host,
                refresh: 0,
                scope: 'same-scope',
                buildCard:
                    (
                      context, {
                      required title,
                      required description,
                      required balanceSat,
                      required isSyncing,
                      required onTap,
                    }) => WalletCard(
                      kind: WalletCardKind.ark,
                      title: title,
                      description: description,
                      balanceSat: balanceSat,
                      isSyncing: isSyncing,
                      onTap: onTap,
                    ),
              ),
            ),
          ),
        ),
      );
      await pump(a);
      expect(cache.reads, hasLength(1));
      await pump(b);
      cache.reads.first.$2.complete('900');
      await tester.pump();
      expect(
        find.byType(WalletCard),
        findsNothing,
        reason: 'Host A is retired',
      );
      expect(cache.reads, hasLength(2));
      expect(cache.reads.first.$1, cache.reads.last.$1);
      cache.reads.last.$2.complete('21');
      await tester.pump();
      expect(tester.widget<WalletCard>(find.byType(WalletCard)).balanceSat, 21);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
