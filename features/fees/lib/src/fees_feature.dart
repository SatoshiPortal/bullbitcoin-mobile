import 'package:fees/fees.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

import 'domain/fee_source_settings_failure.dart';
import 'domain/usecases/load_fee_source_usecase.dart';
import 'domain/usecases/save_fee_source_usecase.dart';
import 'fees_l10n.dart';
import 'presentation/fee_source_cubit.dart';
import 'fee_source_view.dart';

const _feeSourceRoute = 'bitcoinFeeSource';

final class FeesFeature {
  final List<GoRoute> routes;
  final Future<Result<FeeSource, FeeSourceSettingsFailure>> Function()
  _loadSource;

  const FeesFeature._(this.routes, this._loadSource);

  factory FeesFeature.mount({
    required Fees Function() fees,
    required Future<Result<BitcoinNetwork, Failure>> Function()
    readBitcoinNetwork,
  }) {
    Future<Result<FeeSource, FeeSourceSettingsFailure>> load() =>
        LoadFeeSourceUsecase(fees().readSource, readBitcoinNetwork).execute();
    return FeesFeature._(
      List.unmodifiable([
        GoRoute(
          path: '/bitcoin-fee-source',
          name: _feeSourceRoute,
          builder: (_, _) => BlocProvider(
            create: (_) {
              final capability = fees();
              return FeeSourceCubit(
                loadSource: LoadFeeSourceUsecase(
                  capability.readSourceSettings,
                  readBitcoinNetwork,
                ),
                saveSource: SaveFeeSourceUsecase(capability),
              )..load();
            },
            child: const FeeSourceView(),
          ),
        ),
      ]),
      load,
    );
  }

  Future<String?> selectedSourceLabel(String localeName) async {
    final copy = feesCopy(localeName);
    return switch (await _loadSource()) {
      Ok(value: FeeSource.mempool) => copy.mempoolLabel,
      Ok(value: FeeSource.electrum) => copy.electrumLabel,
      Err() => null,
    };
  }
}

abstract final class FeesNavigation {
  static String settingsTitle(String localeName) =>
      feesCopy(localeName).settingsTitle;

  static Future<void> openSettings(BuildContext context) =>
      context.pushNamed<void>(_feeSourceRoute);
}
