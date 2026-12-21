import 'dart:async';

import 'package:wallet_import/src/domain/watch_only/import_watch_only_descriptor_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/import_watch_only_xpub_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/parse_watch_only_input_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/read_watch_only_network_usecase.dart';
import 'package:wallet_import/src/domain/watch_only/watch_only_wallet_entity.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_cubit.dart';
import 'package:primitives/primitives.dart' show Err, Ok;
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:preferences/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:satoshifier/satoshifier.dart' as satoshifier;

class _MockImportWatchOnlyDescriptorUsecase extends Mock
    implements ImportWatchOnlyDescriptorUsecase {}

class _MockImportWatchOnlyXpubUsecase extends Mock
    implements ImportWatchOnlyXpubUsecase {}

class _MockParseWatchOnlyInputUsecase extends Mock
    implements ParseWatchOnlyInputUsecase {}

class _MockActiveEnvironmentReader extends Mock
    implements ActiveEnvironmentReader {}

class _MockWatchOnlyDescriptor extends Mock
    implements satoshifier.WatchOnlyDescriptor {}

class _MockDescriptor extends Mock implements satoshifier.Descriptor {}

void main() {
  test('unavailable preferences prevent confirmation', () async {
    final descriptor = _MockDescriptor();
    final watchOnlyDescriptor = _MockWatchOnlyDescriptor();
    when(() => watchOnlyDescriptor.descriptor).thenReturn(descriptor);
    final wallet = WatchOnlyDescriptorEntity(
      watchOnlyDescriptor: watchOnlyDescriptor,
      label: 'Reviewed wallet',
    );
    final settings = _MockActiveEnvironmentReader();
    when(settings.readActiveEnvironment)
        .thenAnswer((_) async => const Err(PreferencesReadFailure()));
    final importer = _MockImportWatchOnlyDescriptorUsecase();
    final cubit = ImportWatchOnlyCubit(
      watchOnlyWallet: wallet,
      importWatchOnlyDescriptorUsecase: importer,
      importWatchOnlyXpubUsecase: _MockImportWatchOnlyXpubUsecase(),
      parseWatchOnlyInputUsecase: ParseWatchOnlyInputUsecase(),
      readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
    );
    addTearDown(cubit.close);

    await cubit.import();

    expect(cubit.state.failure, isA<ImportFailedFailure>());
    expect(cubit.state.imported, isFalse);
    verifyZeroInteractions(importer);
  });

  test('successful parsing clears a previous validation failure', () async {
    final settings = _MockActiveEnvironmentReader();
    when(() => settings.readActiveEnvironment())
        .thenAnswer((_) async => Ok(Environment.testnet));
    final cubit = ImportWatchOnlyCubit(
      importWatchOnlyDescriptorUsecase: _MockImportWatchOnlyDescriptorUsecase(),
      importWatchOnlyXpubUsecase: _MockImportWatchOnlyXpubUsecase(),
      parseWatchOnlyInputUsecase: ParseWatchOnlyInputUsecase(),
      readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
    );
    addTearDown(cubit.close);
    await cubit.import();
    expect(cubit.state.failure, isA<NoWalletSelectedFailure>());
    await cubit.parsePastedInput(
      'vpub5Y6cjg78GGuNLsaPhmYsiw4gYX3HoQiRBiSwDaBXKUafCt9bNwWQiitDk5VZ5BVxYnQdwoTyXSs2JHRPAgjAvtbBrf8ZhDYe2jWAqvZVnsc',
    );
    expect(cubit.state.watchOnlyWallet, isA<WatchOnlyXpubEntity>());
    expect(cubit.state.failure, isNull);
  });

  test('rejects a watch-only wallet from the inactive environment', () async {
    final descriptor = _MockDescriptor();
    when(() => descriptor.network)
        .thenReturn(satoshifier.Network.bitcoinMainnet);
    final watchOnlyDescriptor = _MockWatchOnlyDescriptor();
    when(() => watchOnlyDescriptor.descriptor).thenReturn(descriptor);
    final wallet = WatchOnlyDescriptorEntity(
      watchOnlyDescriptor: watchOnlyDescriptor,
      label: 'SeedSigner',
    );
    final importDescriptor = _MockImportWatchOnlyDescriptorUsecase();
    final settings = _MockActiveEnvironmentReader();
    when(() => settings.readActiveEnvironment())
        .thenAnswer((_) async => Ok(Environment.testnet));
    final cubit = ImportWatchOnlyCubit(
      watchOnlyWallet: wallet,
      importWatchOnlyDescriptorUsecase: importDescriptor,
      importWatchOnlyXpubUsecase: _MockImportWatchOnlyXpubUsecase(),
      parseWatchOnlyInputUsecase: _MockParseWatchOnlyInputUsecase(),
      readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
    );
    addTearDown(cubit.close);

    await cubit.import();

    expect(cubit.state.failure, isA<NetworkMismatchFailure>());
    verifyNever(() => importDescriptor.execute(watchOnlyDescriptor: wallet));
  });

  test('a second tap while importing does not import twice', () async {
    final descriptor = _MockDescriptor();
    when(() => descriptor.network)
        .thenReturn(satoshifier.Network.bitcoinTestnet);
    final watchOnlyDescriptor = _MockWatchOnlyDescriptor();
    when(() => watchOnlyDescriptor.descriptor).thenReturn(descriptor);
    final wallet = WatchOnlyDescriptorEntity(
      watchOnlyDescriptor: watchOnlyDescriptor,
      label: 'Coldcard',
    );
    final importDescriptor = _MockImportWatchOnlyDescriptorUsecase();
    final release = Completer<void>();
    when(() => importDescriptor.execute(watchOnlyDescriptor: wallet))
        .thenAnswer((_) async {
          await release.future;
          return const Ok(null);
        });
    final settings = _MockActiveEnvironmentReader();
    when(() => settings.readActiveEnvironment())
        .thenAnswer((_) async => Ok(Environment.testnet));
    final cubit = ImportWatchOnlyCubit(
      watchOnlyWallet: wallet,
      importWatchOnlyDescriptorUsecase: importDescriptor,
      importWatchOnlyXpubUsecase: _MockImportWatchOnlyXpubUsecase(),
      parseWatchOnlyInputUsecase: _MockParseWatchOnlyInputUsecase(),
      readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
    );
    addTearDown(cubit.close);

    final first = cubit.import();
    expect(cubit.state.importing, isTrue);
    await cubit.import();
    release.complete();
    await first;
    await cubit.import();

    expect(cubit.state.importing, isFalse);
    expect(cubit.state.imported, isTrue);
    verify(() => importDescriptor.execute(watchOnlyDescriptor: wallet))
        .called(1);
  });

  test('editing a parsed key clears the previous wallet immediately', () async {
    const vpub =
        'vpub5Y6cjg78GGuNLsaPhmYsiw4gYX3HoQiRBiSwDaBXKUafCt9bNwWQiitDk5VZ5BVxYnQdwoTyXSs2JHRPAgjAvtbBrf8ZhDYe2jWAqvZVnsc';
    final settings = _MockActiveEnvironmentReader();
    final release = Completer<void>();
    var reads = 0;
    when(() => settings.readActiveEnvironment()).thenAnswer((_) async {
      reads++;
      if (reads > 1) await release.future;
      return Ok(Environment.testnet);
    });
    final cubit = ImportWatchOnlyCubit(
      importWatchOnlyDescriptorUsecase: _MockImportWatchOnlyDescriptorUsecase(),
      importWatchOnlyXpubUsecase: _MockImportWatchOnlyXpubUsecase(),
      parseWatchOnlyInputUsecase: ParseWatchOnlyInputUsecase(),
      readNetworkUsecase: ReadWatchOnlyNetworkUsecase(settings),
    );
    addTearDown(cubit.close);

    await cubit.parsePastedInput(vpub);
    expect(cubit.state.watchOnlyWallet, isA<WatchOnlyXpubEntity>());

    final edited = '${vpub}x';
    final reparsing = cubit.parsePastedInput(edited);
    expect(cubit.state.input, edited);
    expect(cubit.state.watchOnlyWallet, isNull);
    expect(cubit.state.failure, isNull);

    release.complete();
    await reparsing;
    expect(cubit.state.watchOnlyWallet, isNull);
    expect(cubit.state.failure, isA<InvalidFormatFailure>());
  });
}
