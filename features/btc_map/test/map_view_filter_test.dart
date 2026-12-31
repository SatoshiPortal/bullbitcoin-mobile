import 'package:btc_map_pages/btc_map_pages.dart';
import 'package:btc_map/src/domain/usecases/load_cached_merchants_usecase.dart';
import 'package:btc_map/src/domain/usecases/sync_merchants_usecase.dart';
import 'package:btc_map/src/map_types.dart';
import 'package:btc_map/src/presentation/map_cubit.dart';
import 'package:btc_map/src/views/map_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart' show OneSequenceGestureRecognizer;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

class _StubMapPlatform extends MapLibrePlatform {
  @override
  Future<void> initPlatform(int id) async {}

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) => const SizedBox.expand();

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakeRepository {
  _FakeRepository(this.merchants);

  final List<Merchant> merchants;

  Future<Result<List<Merchant>, BullMapFailure>> cached() async =>
      Ok(merchants);

  Future<Result<List<Merchant>, BullMapFailure>> sync() async => Ok(merchants);
}

void main() {
  final merchants = [
    Merchant(
      id: 1,
      location: GeoPoint(latitude: 0.1, longitude: 0),
      name: 'Bean There',
      category: MerchantCategory.coffee,
      verifiedAt: DateTime.now().toUtc(),
    ),
    Merchant(
      id: 2,
      location: GeoPoint(latitude: 0.2, longitude: 0),
      name: 'Sleep Inn',
      category: MerchantCategory.hotels,
    ),
  ];

  setUp(() {
    MapLibrePlatform.createInstance = () => _StubMapPlatform();
  });

  Future<MapCubit> pump(WidgetTester tester) async {
    final repository = _FakeRepository(merchants);
    final cubit = MapCubit(
      LoadCachedMerchantsUsecase(repository.cached),
      SyncMerchantsUsecase(repository.sync),
    );
    await cubit.start();
    cubit.viewportChanged(
      GeoBounds(south: -0.25, west: -0.25, north: 0.25, east: 0.25),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        locale: const Locale('en'),
        localizationsDelegates: [
          BtcMapLocalizations.delegate,
          BullUiLocalizations.delegate,
          ...BtcMapLocalizations.localizationsDelegates,
        ],
        supportedLocales: BtcMapLocalizations.supportedLocales,
        home: BlocProvider.value(value: cubit, child: const MapView()),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets(
    'filter action opens the filter sheet, exposes selection semantics, hides empty categories when zoomed in, and selects category',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final cubit = await pump(tester);
        addTearDown(cubit.close);

        await tester.tap(find.byTooltip('Filter places by category'));
        await tester.pumpAndSettle();

        expect(find.byType(BullFilterSheet), findsOne);
        expect(find.text('Filters'), findsOne);
        expect(find.text('All'), findsOne);
        expect(find.text('Coffee'), findsOne);
        expect(find.text('Hotels'), findsOne);
        // No restaurant in view when zoomed in.
        expect(find.text('Restaurants'), findsNothing);

        expect(
          tester.getSemantics(find.bySemanticsLabel('All')),
          isSemantics(
            label: 'All',
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            isInMutuallyExclusiveGroup: true,
            hasTapAction: true,
          ),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel('Hotels')),
          isSemantics(
            label: 'Hotels',
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
            isInMutuallyExclusiveGroup: true,
            hasTapAction: true,
          ),
        );

        await tester.tap(find.text('Hotels'));
        await tester.pumpAndSettle();

        expect(cubit.state.category, MerchantCategory.hotels);
        // The sheet stays open; Reset shows every place again.
        await tester.tap(find.text('RESET'));
        await tester.pumpAndSettle();
        expect(cubit.state.category, isNull);
        expect(find.byType(BullFilterSheet), findsOne);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('zoomed out, filter sheet offers every category', (tester) async {
    final cubit = await pump(tester);
    addTearDown(cubit.close);

    cubit.viewportChanged(GeoBounds(south: -5, west: -5, north: 5, east: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Filter places by category'));
    await tester.pumpAndSettle();

    expect(find.byType(BullFilterSheet), findsOne);
    expect(find.text('All'), findsOne);
    expect(find.text('Coffee'), findsOne);
    expect(find.text('Hotels'), findsOne);
    expect(find.text('Restaurants'), findsOne);
  });
}
