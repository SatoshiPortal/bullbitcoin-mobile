import '../../fixtures.dart';

import 'package:network/src/electrum_settings/widgets/add_custom_server_bottom_sheet.dart';
import 'package:network/src/electrum_settings/presentation/electrum_settings_bloc.dart';
import 'package:network/src/tor_settings/presentation/tor_settings_cubit.dart';
import 'package:network/generated/l10n/network_localizations.dart';
import 'package:network_pages/network_pages.dart'
    show
        NetworkServerEncryptionOption,
        NetworkServerHelp,
        NetworkServerUrlField;
import 'package:primitives/primitives.dart' show ElectrumUrlParser;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockElectrumSettingsBloc extends Mock implements ElectrumSettingsBloc {}

class _MockTorSettingsCubit extends Mock implements TorSettingsCubit {}

void main() {
  group('isOnionInput', () {
    test('recognizes supported onion server formats', () {
      expect(ElectrumUrlParser.isOnionInput('hidden.onion:50002'), isTrue);
      expect(ElectrumUrlParser.isOnionInput('hidden.onion:50002:t'), isTrue);
      expect(ElectrumUrlParser.isOnionInput('hidden.onion:50002:s'), isTrue);
    });

    test('rejects clearnet and incomplete inputs', () {
      expect(
        ElectrumUrlParser.isOnionInput('electrum.example.com:50002'),
        isFalse,
      );
      expect(ElectrumUrlParser.isOnionInput('hidden.onion'), isFalse);
      expect(ElectrumUrlParser.isOnionInput(''), isFalse);
    });
  });

  testWidgets('exposes the server URL field under its visible label', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final electrumBloc = _MockElectrumSettingsBloc();
    when(() => electrumBloc.state).thenReturn(const ElectrumSettingsState());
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
                onPressed: () => AddCustomServerBottomSheet.show(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final url = find.byType(NetworkServerUrlField);
    final ssl = find.byType(NetworkServerEncryptionOption);
    expect(tester.getTopLeft(ssl).dy, tester.getBottomLeft(url).dy);
    expect(find.byType(NetworkServerHelp), findsNothing);
    expect(find.text('host:port, e.g. example.com:50001'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'abc');
    await tester.pump();

    // The section label above the field is hidden from assistive tech: the
    // field's own Semantics label names it once.
    final node = tester.getSemantics(find.byType(TextFormField));
    expect(node, isSemantics(value: 'abc', isTextField: true));
    expect(node.getSemanticsData().label.split('\n').first, 'Server URL');
    expect(find.text('SERVER URL'), findsOneWidget);

    semantics.dispose();
  });

  testWidgets('opens Tor settings from an onion server input', (tester) async {
    final electrumBloc = _MockElectrumSettingsBloc();
    when(() => electrumBloc.state).thenReturn(const ElectrumSettingsState());
    when(() => electrumBloc.stream)
        .thenAnswer((_) => const Stream<ElectrumSettingsState>.empty());
    final torCubit = _MockTorSettingsCubit();
    when(torCubit.refreshSettings).thenAnswer((_) async {});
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
                onPressed: () => AddCustomServerBottomSheet.show(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'hidden.onion:50002');
    await tester.pump();

    final sslSwitch = tester.widget<Switch>(find.byType(Switch));
    expect(sslSwitch.value, isFalse);
    expect(sslSwitch.onChanged, isNull);
    expect(find.text('Configure Tor'), findsNothing);

    // Android Back can hide the IME without clearing the Dart focus node.
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.hide();
    expect(field.focusNode.hasPrimaryFocus, isTrue);
    tester.testTextInput.log.clear();

    await tester.tap(find.text('Tor'));
    await tester.pumpAndSettle();

    expect(find.text('Tor Settings'), findsOneWidget);
    expect(find.text('External proxy (Orbot)'), findsOneWidget);
    expect(find.text('Connection method'), findsOneWidget);
    expect(find.text('CONNECT'), findsOneWidget);
    verify(torCubit.refreshSettings).called(1);
    await tester.tap(find.byTooltip('Close').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Tor Settings'), findsNothing);
    expect(find.text('hidden.onion:50002'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(
      tester.testTextInput.log.map((entry) => entry.method),
      isNot(contains('TextInput.show')),
    );
  });
}
