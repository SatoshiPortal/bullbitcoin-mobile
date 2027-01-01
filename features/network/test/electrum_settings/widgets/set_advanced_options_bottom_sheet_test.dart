import '../../fixtures.dart';

import 'package:network/src/electrum_settings/widgets/set_advanced_options_bottom_sheet.dart';
import 'package:network/src/electrum_settings/presentation/electrum_advanced_options_view_model.dart';
import 'package:network/src/electrum_settings/presentation/electrum_settings_bloc.dart';
import 'package:network/src/tor_settings/presentation/tor_settings_cubit.dart';
import 'package:network_pages/network_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullListGroup, BullSwitch, BullSwitchField, BullTextFormField;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockElectrumSettingsBloc extends Mock implements ElectrumSettingsBloc {}

class _MockTorSettingsCubit extends Mock implements TorSettingsCubit {}

void main() {
  group('shouldShowTorInAdvancedOptions', () {
    test('shows Tor only for an active custom Bitcoin onion', () {
      expect(
        shouldShowTorInAdvancedOptions(
          const ElectrumSettingsState(hasActiveCustomBitcoinOnionServer: true),
        ),
        isTrue,
      );
      expect(
        shouldShowTorInAdvancedOptions(
          const ElectrumSettingsState(hasActiveCustomBitcoinOnionServer: false),
        ),
        isFalse,
      );
      expect(
        shouldShowTorInAdvancedOptions(
          const ElectrumSettingsState(
            isLiquid: true,
            hasActiveCustomBitcoinOnionServer: true,
          ),
        ),
        isFalse,
      );
    });
  });

  group('field labels', () {
    Future<void> openSheet(WidgetTester tester) async {
      final electrumBloc = _MockElectrumSettingsBloc();
      when(() => electrumBloc.state).thenReturn(
        const ElectrumSettingsState(
          advancedOptions: ElectrumAdvancedOptionsViewModel(
            stopGap: 20,
            timeout: 5,
            retry: 5,
            validateDomain: true,
          ),
        ),
      );
      when(() => electrumBloc.stream)
          .thenAnswer((_) => const Stream<ElectrumSettingsState>.empty());
      final torCubit = _MockTorSettingsCubit();
      when(() => torCubit.state).thenReturn(const TorSettingsState());
      when(() => torCubit.stream)
          .thenAnswer((_) => const Stream<TorSettingsState>.empty());

      await tester.pumpWidget(
        MaterialApp(
          theme: networkTestTheme(),
          localizationsDelegates: networkTestLocalizationsDelegates,
          supportedLocales: NetworkLocalizations.supportedLocales,
          home: MultiBlocProvider(
            providers: [
              BlocProvider<ElectrumSettingsBloc>.value(value: electrumBloc),
              BlocProvider<TorSettingsCubit>.value(value: torCubit),
            ],
            child: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => SetAdvancedOptionsBottomSheet.show(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('names each number field with its visible label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSheet(tester);

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(3));
      final boxes = find.byType(BullTextFormField);
      expect(boxes, findsNWidgets(3));
      for (final (index, label) in [
        'STOP GAP',
        'TIMEOUT (SECONDS)',
        'RETRY COUNT',
      ].indexed) {
        final box = tester.getRect(boxes.at(index));
        final caption = tester.getRect(find.text(label));
        expect(box.width, greaterThan(250));
        expect(caption.top, greaterThanOrEqualTo(box.top));
        expect(caption.bottom, lessThan(box.bottom));
      }
      expect(find.byType(BullListGroup), findsNothing);
      expect(
        tester.getTopLeft(boxes.at(2)).dy -
            tester.getBottomLeft(boxes.at(1)).dy,
        greaterThanOrEqualTo(16),
      );
      expect(
        tester.getTopLeft(find.byType(BullSwitchField)).dy -
            tester.getBottomLeft(boxes.at(2)).dy,
        greaterThanOrEqualTo(16),
      );
      expect(
        tester.getSemantics(fields.at(0)),
        isSemantics(label: 'Stop Gap', value: '20', isTextField: true),
      );
      expect(
        tester.getSemantics(fields.at(1)),
        isSemantics(label: 'Timeout (seconds)', value: '5', isTextField: true),
      );
      expect(
        tester.getSemantics(fields.at(2)),
        isSemantics(label: 'Retry Count', value: '5', isTextField: true),
      );

      semantics.dispose();
    });

    testWidgets('validate domain toggles from its row and is named once', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSheet(tester);

      bool value() => tester.widget<BullSwitch>(find.byType(BullSwitch)).value;
      final before = value();
      expect(find.byType(BullSwitchField), findsOneWidget);
      expect(
        tester.getSize(find.byType(BullSwitchField)).height,
        greaterThanOrEqualTo(64),
      );
      await tester.ensureVisible(find.text('Validate Domain'));
      await tester.tap(find.text('Validate Domain'));
      await tester.pump();

      expect(value(), isNot(before));
      expect(find.bySemanticsLabel('Validate Domain'), findsOneWidget);

      semantics.dispose();
    });

    testWidgets('keeps one label per field once the value is cleared', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openSheet(tester);

      final fields = find.byType(TextField);
      for (var index = 0; index < 3; index++) {
        await tester.enterText(fields.at(index), '');
      }
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(fields.at(0)),
        isSemantics(label: 'Stop Gap', isTextField: true),
      );
      expect(
        tester.getSemantics(fields.at(1)),
        isSemantics(label: 'Timeout (seconds)', isTextField: true),
      );
      expect(
        tester.getSemantics(fields.at(2)),
        isSemantics(label: 'Retry Count', isTextField: true),
      );

      semantics.dispose();
    });
  });
}
