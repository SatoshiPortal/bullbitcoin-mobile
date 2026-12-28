import 'dart:async';

import 'package:backup_storage/backup_storage.dart' show StorageAccount;
import 'package:bull_recoverbull/src/domain/entities/drive_vault_read_receipt.dart';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart';
import 'package:bull_recoverbull/src/domain/entities/drive_file_metadata.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_presentation.dart';
import 'package:bull_recoverbull/src/views/vault_provider_selection_view.dart';
import 'package:bull_recoverbull/src/views/vault_selected_view.dart';
import 'package:bull_recoverbull/src/recoverbull_flow_navigator.dart';
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:file_system/file_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  for (final flow in [
    RecoverBullFlow.testVault,
    RecoverBullFlow.recoverVault,
  ]) {
    for (final scenario in [
      'exit',
      'exit_read',
      'drive',
      'cancel',
      'see_more',
      'delete_refresh',
    ]) {
      testWidgets('$flow opening ($scenario)', (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 2.75;
        addTearDown(tester.view.reset);
        final drive = _Drive(holdRead: scenario == 'exit_read');
        final files = _Files();
        final vaults = _Vaults();
        final wallets = _Wallets();
        final previous = EncryptedVault(
          id: '44' * 32,
          salt: '55' * 16,
          ciphertext: List.filled(64, 0),
          createdAt: DateTime.utc(2025),
        );
        final cubit = VaultFlowCubit(
          const ManageBackupSettingsUsecase(
            null,
            RecoverBullStorageFullFailure(),
          ),
          (
            pick: PickVaultUsecase(files),
            list: ListDriveVaultsUsecase(drive),
            select: ReadDriveVaultUsecase(drive),
            delete: DeleteDriveVaultUsecase(drive),
            export: ExportDriveVaultUsecase(files, drive),
          ),
          null,
          CompleteVaultUsecase(
            TestVaultUsecase(vaults, wallets),
            RestoreVaultUsecase(vaults, wallets),
            null,
            null,
          ),
          unavailable: const RecoverBullStorageFullFailure(),
          vault: previous,
        );
        addTearDown(cubit.close);
        final presentation = VaultFlowPresentation(
          cubit,
          const Ok(BitcoinNetwork.testnet),
          null,
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => TextButton(
                onPressed: () => context.push('/selection'),
                child: const Text('Open'),
              ),
            ),
            GoRoute(
              path: '/selection',
              builder: (_, _) => RecoverBullFlowHost(
                flow: flow,
                presentation: presentation,
                page: const VaultProviderSelectionView(),
                copiedMessage: 'Copied',
                onTestVault: () {},
                onFinished: () {},
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: [
              BullUiLocalizations.delegate,
              ...RecoverBullFeature.localizationsDelegates,
            ],
            supportedLocales: RecoverBullLocalizations.supportedLocales,
            routerConfig: router,
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        if (scenario == 'cancel') {
          await tester.tap(find.text('Custom location').first);
          await tester.pumpAndSettle();
          expect(files.picks, 1);
          expect(cubit.state.failure, isNull);
          expect(cubit.state.vault, same(previous));
          expect(find.byType(VaultSelectedView), findsNothing);
          expect(find.text('Custom location'), findsOneWidget);
          return;
        }
        await tester.tap(find.text('Google Drive').first);
        await tester.pump();
        expect(drive.listStarted, isTrue);
        expect(drive.interactiveConnections, 1);
        if (scenario == 'exit') {
          router.pop();
          await tester.pumpAndSettle();
        }
        drive.answer.complete(
          Ok([
            DriveFileMetadata(
              id: 'a',
              name: 'vault',
              createdTime: DateTime.utc(2026),
            ),
          ]),
        );
        await tester.pump();
        if (scenario == 'exit_read') {
          expect(drive.reads, 1);
          router.pop();
          await tester.pumpAndSettle();
          drive.readAnswer.complete(Ok(drive.receipt));
        }
        await tester.pumpAndSettle();
        if (scenario == 'exit' || scenario == 'exit_read') {
          expect(drive.reads, scenario == 'exit' ? 0 : 1);
          expect(cubit.state.vault, same(previous));
          expect(find.text('Open'), findsOneWidget);
        } else {
          expect(drive.reads, 1);
          expect(drive.readId, 'a');
          expect(cubit.state.vault, same(drive.vault));
          expect(find.byType(VaultSelectedView), findsOneWidget);
          if (scenario == 'see_more' || scenario == 'delete_refresh') {
            await tester.tap(find.text('See more vaults'));
            await tester.pumpAndSettle();
            expect(find.byType(DriveVaultsListView), findsOneWidget);
            expect(drive.listings, 2);
            if (scenario == 'delete_refresh') {
              await tester.tap(find.byTooltip('More actions'));
              await tester.pumpAndSettle();
              await tester.tap(find.text('DELETE'));
              await tester.pumpAndSettle();
              await tester.tap(find.text('DELETE'));
              await tester.pumpAndSettle();
              expect(drive.trashes, 1);
              expect(drive.listings, 3);
              expect(find.byTooltip('More actions'), findsNothing);
            }
            expect(drive.interactiveConnections, 1);
          }
        }
      });
    }
  }
}

final class _Files extends Fake implements FileSystem {
  int picks = 0;
  @override
  Future<Result<PickedDocument?, FileSystemFailure>> pick({
    List<String> allowedExtensions = const [],
  }) async {
    picks++;
    return const Ok(null);
  }
}

final class _Vaults extends Fake implements VaultRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {}

final class _Drive extends Fake implements GoogleDriveRepository {
  final bool holdRead;
  _Drive({this.holdRead = false});
  int listings = 0;
  bool get listStarted => listings > 0;
  int interactiveConnections = 0;
  int trashes = 0;
  int reads = 0;
  final readAnswer =
      Completer<Result<DriveVaultReadReceipt, RecoverBullFailure>>();
  String? readId;
  final vault = EncryptedVault(
    id: '11' * 32,
    salt: '22' * 16,
    ciphertext: List.filled(64, 0),
    createdAt: DateTime.utc(2026),
  );
  DriveVaultReadReceipt get receipt =>
      (vault: vault, account: const StorageAccount(id: 'drive'));
  final answer =
      Completer<Result<List<DriveFileMetadata>, RecoverBullFailure>>();
  @override
  Future<Result<List<DriveFileMetadata>, RecoverBullFailure>> fetchAllMetadata({
    required bool interactive,
  }) {
    if (interactive) interactiveConnections++;
    listings++;
    return trashes > 0 ? Future.value(const Ok([])) : answer.future;
  }

  @override
  Future<Result<Null, RecoverBullFailure>> trash(DriveFileMetadata file) async {
    trashes++;
    return const Ok(null);
  }

  @override
  Future<Result<DriveVaultReadReceipt, RecoverBullFailure>> fetchVault(
    DriveFileMetadata file,
  ) async {
    reads++;
    readId = file.id;
    return holdRead ? readAnswer.future : Ok(receipt);
  }
}
