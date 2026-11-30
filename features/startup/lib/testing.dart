/// Startup internals for focused tests of the app composition.
library;

export 'src/data/legacy_labels_adapter.dart'
    show LegacyLabelsAdapter, LegacyLabelsCapture;
export 'src/data/legacy_rescue_adapter.dart'
    show LegacyRescueAdapter, LegacyRescueOpener;
export 'src/domain/app_startup_failure.dart';
export 'src/domain/legacy_rescue_ports.dart';
export 'src/legacy_rescue_feature.dart' show legacyRescueSecretViewer;
export 'src/domain/legacy_rescue_state.dart';
export 'src/domain/usecases/authorize_legacy_rescue_pin_usecase.dart';
export 'src/domain/usecases/check_for_existing_default_wallets_usecase.dart';
export 'src/domain/usecases/get_startup_pin_status_usecase.dart';
export 'src/domain/usecases/inspect_legacy_rescue_usecase.dart';
export 'src/domain/usecases/initialize_required_tor_usecase.dart';
export 'src/domain/usecases/prepare_wallet_startup_usecase.dart';
export 'src/domain/usecases/read_legacy_labels_snapshot_usecase.dart';
export 'src/domain/usecases/read_legacy_rescue_secret_usecase.dart';
export 'src/domain/usecases/release_legacy_rescue_usecase.dart';
export 'src/domain/usecases/restore_missing_default_secret_usecase.dart';
export 'src/domain/usecases/save_legacy_labels_usecase.dart';
export 'src/domain/usecases/verify_legacy_labels_usecase.dart';
export 'src/presentation/app_startup_failure_l10n.dart';
export 'src/presentation/bloc/app_startup_bloc.dart';
export 'src/presentation/bloc/legacy_rescue_cubit.dart';
export 'src/presentation/legacy_rescue_failure_l10n.dart';
export 'src/ui/app_startup_widget.dart';
export 'src/ui/screens/legacy_rescue_screen.dart'
    show LegacyRescueScreen, LegacyRescueSecretViewer;
export 'src/ui/screens/restore_default_secret_screen.dart';
