import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:signers/generated/l10n/signers_localizations.dart';
import 'package:signers/src/psbt_flow/domain/generate_psbt_qr_parts_usecase.dart';
import 'package:signers/src/psbt_flow/domain/psbt_flow_failure.dart';
import 'package:signers/src/psbt_flow/show_animated_qr/show_animated_qr_cubit.dart';
import 'package:signers/src/psbt_flow/show_animated_qr/show_animated_qr_widget.dart';
import 'package:signers/src/signer_device.dart';

class _StubGeneratePsbtQrPartsUsecase implements GeneratePsbtQrPartsUsecase {
  final Future<Result<List<String>, PsbtFlowFailure>> Function() onExecute;

  _StubGeneratePsbtQrPartsUsecase(this.onExecute);

  @override
  Future<Result<List<String>, PsbtFlowFailure>> execute({
    required String psbt,
    required QrType qrType,
    required int fragmentLength,
  }) => onExecute();
}

void main() {
  testWidgets(
    'ShowAnimatedQrWidget uses cardBackground for loading and error states',
    (tester) async {
      final completer = Completer<Result<List<String>, PsbtFlowFailure>>();
      final sl = GetIt.asNewInstance();
      sl.registerFactoryParam<ShowAnimatedQrCubit, String, QrType>(
        (psbt, qrType) => ShowAnimatedQrCubit(
          generatePsbtQrPartsUsecase: _StubGeneratePsbtQrPartsUsecase(
            () => completer.future,
          ),
          psbt: psbt,
          qrType: qrType,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates: const [
            ...SignersLocalizations.localizationsDelegates,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: SignersLocalizations.supportedLocales,
          home: Scaffold(
            body: ShowAnimatedQrWidget(
              semanticsLabel: 'QR Code',
              services: sl,
              psbt: 'psbt',
              qrType: QrType.urqr,
            ),
          ),
        ),
      );
      await tester.pump();

      final loadingContainer = tester.widget<Container>(
        find.descendant(
          of: find.byType(ShowAnimatedQrWidget),
          matching: find.byType(Container),
        ),
      );
      expect(
        (loadingContainer.decoration as BoxDecoration?)?.color,
        AppColors.dark.cardBackground,
      );

      completer.complete(const Err(PsbtFlowQrEncodingFailure('boom')));
      await tester.pumpAndSettle();

      final errorContainer = tester.widget<Container>(
        find.descendant(
          of: find.byType(ShowAnimatedQrWidget),
          matching: find.byType(Container),
        ),
      );
      expect(
        (errorContainer.decoration as BoxDecoration?)?.color,
        AppColors.dark.cardBackground,
      );
    },
  );
}
