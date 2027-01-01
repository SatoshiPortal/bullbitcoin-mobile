import '../fixtures.dart';

import 'package:network/src/mempool_settings/presentation/mempool_settings_cubit.dart';
import 'package:network/src/mempool_settings/widgets/add_custom_server_button.dart';
import 'package:network/setup.dart' show NetworkLocalizations;
import 'package:network_pages/network_pages.dart'
    show NetworkServerEncryptionOption, NetworkServerUrlField;
import 'package:bull_ui/bull_ui.dart' show BullSpacing;
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MempoolSettingsCubit extends MockCubit<MempoolSettingsState>
    implements MempoolSettingsCubit {}

Future<void> _pump(WidgetTester tester, MempoolSettingsState state) async {
  final cubit = _MempoolSettingsCubit();
  when(() => cubit.state).thenReturn(state);
  await tester.pumpWidget(
    MaterialApp(
      theme: networkTestTheme(),
      localizationsDelegates: networkTestLocalizationsDelegates,
      supportedLocales: NetworkLocalizations.supportedLocales,
      home: BlocProvider<MempoolSettingsCubit>.value(
        value: cubit,
        child: const Scaffold(body: AddCustomServerButton()),
      ),
    ),
  );
}

void main() {
  testWidgets('the server sheet stacks the SSL row under the address', (
    tester,
  ) async {
    await _pump(tester, const MempoolSettingsState());
    await tester.tap(find.bySemanticsLabel('Add Custom Server'));
    await tester.pumpAndSettle();
    final url = find.byType(NetworkServerUrlField);
    final ssl = find.byType(NetworkServerEncryptionOption);
    expect(
      tester.getTopLeft(ssl).dy,
      tester.getBottomLeft(url).dy + BullSpacing.md,
    );
    expect(
      find.descendant(
        of: ssl,
        matching: find.textContaining('SSL is typically disabled'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the add button keeps its name and its tap action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, const MempoolSettingsState());

    expect(
      tester.getSemantics(find.bySemanticsLabel('Add Custom Server')),
      isSemantics(isButton: true, hasTapAction: true, isEnabled: true),
    );
    semantics.dispose();
  });

  testWidgets('the add button is disabled while a save is in flight', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, const MempoolSettingsState(isSavingServer: true));

    expect(
      tester.getSemantics(find.bySemanticsLabel('Add Custom Server')),
      isSemantics(isButton: true, hasTapAction: false, isEnabled: false),
    );
    semantics.dispose();
  });
}
