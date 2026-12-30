/// Self-contained Boltz swap engine: entities, one repository interface
/// (trustless Boltz today, trusted implementations later), the watcher that
/// drives every swap to resolution, and thin usecases for blocs.
library;

export 'src/swaps.dart';
export 'src/domain/autoswap.dart' show Autoswap;
export 'src/domain/entities/swap_route.dart';
export 'src/domain/swap_routing.dart' show SwapRouting;
export 'src/domain/swap_server_control.dart' show SwapServerSettings;
export 'src/domain/verify_swap_lockup.dart';
export 'src/domain/entities/auto_swap.dart';
export 'src/domain/entities/swap_server.dart';

export 'package:swaps/src/data/models/boltz_network.dart';
export 'package:swaps/src/data/boltz_swap_repository.dart';

export 'src/log.dart';

export 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
export 'package:swaps/src/domain/entities/restored_swap.dart';
export 'package:swaps/src/domain/entities/pending_claim.dart';
export 'package:swaps/src/domain/entities/zero_conf_policy.dart';
export 'package:swaps/src/domain/entities/swap.dart';
export 'package:swaps/src/domain/entities/swap_failure.dart';
export 'package:swaps/src/domain/entities/swap_master_key_info.dart';
export 'package:swaps/src/domain/entities/swap_server_connection.dart';
export 'package:swaps/src/data/models/swap_model.dart';
export 'package:swaps/src/domain/swap_store.dart';
export 'package:swaps/src/domain/swap_resolver.dart';
export 'package:swaps/src/domain/boltz_swaps.dart';
export 'package:swaps/src/data/swap_store_impl.dart';
export 'package:swaps/src/data/swap_status_mapper.dart';
export 'package:swaps/src/data/swap_storage.dart';
export 'package:swaps/src/domain/entities/swap_tx_outspend.dart';
export 'package:swaps/src/domain/swap_watcher.dart';

export 'src/domain/usecases/create_bitcoin_to_lightning_swap_usecase.dart';
export 'src/domain/usecases/create_bitcoin_to_liquid_swap_usecase.dart';
export 'src/domain/usecases/create_lightning_to_bitcoin_swap_usecase.dart';
export 'src/domain/usecases/create_lightning_to_liquid_swap_usecase.dart';
export 'src/domain/usecases/create_liquid_to_bitcoin_swap_usecase.dart';
export 'src/domain/usecases/create_liquid_to_lightning_swap_usecase.dart';
export 'src/domain/usecases/drop_pending_swap_lockup_usecase.dart';
export 'src/domain/usecases/get_swap_limits_and_fees_usecase.dart';
export 'src/domain/usecases/get_swap_usecase.dart';
export 'src/domain/usecases/get_swaps_usecase.dart';
export 'src/domain/usecases/log_swap_census_usecase.dart';
export 'src/domain/usecases/record_pending_swap_lockup_usecase.dart';
export 'src/domain/usecases/record_swap_lockup_usecase.dart';
export 'src/domain/usecases/get_rescue_lockup_amounts_usecase.dart';
export 'src/domain/usecases/rescue_swap_usecase.dart';
export 'src/domain/usecases/restore_swaps_usecase.dart';
export 'src/domain/usecases/retry_ongoing_swaps_usecase.dart';
export 'src/domain/usecases/retry_swap_usecase.dart';
export 'src/domain/usecases/watch_swap_usecase.dart';
export 'src/data/db/boltz_swaps_database.dart' show BoltzSwapsDatabase;
export 'src/data/db/drift_swap_row_store.dart' show DriftSwapRowStore;
export 'src/util.dart'
    show
        ElectrumConnection,
        ElectrumRunner,
        LockupAccepted,
        LockupAlreadyInChain,
        LockupBroadcast,
        LockupChain,
        LockupOutcomeUnknown,
        LockupRejected,
        SwapWalletInfo,
        SwapWalletTx,
        SwapsException;

export 'src/domain/swap_startup.dart' show SwapStartup;
