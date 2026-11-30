import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:mempool/mempool.dart' show MempoolLinks;
import 'package:preferences/preferences.dart' show ActiveEnvironmentReader;
import 'package:secrets/secrets.dart' show WalletInventory;
import 'package:silent/silent.dart' show Silent;

import 'domain/usecases/get_explorer_link_usecase.dart';
import 'domain/usecases/identify_scanned_content_usecase.dart';
import 'presentation/scan_anything_cubit.dart';
import 'scan_action_handlers.dart';
import 'scan_anything_navigation.dart';
import 'ui/scan_anything_screen.dart';

final class ScanAnythingFeature {
  final GoRoute route;

  const ScanAnythingFeature._(this.route);

  /// The host supplies the screens actions open, and whether a swap can be
  /// funded, both owned by features the scanner does not depend on.
  factory ScanAnythingFeature.mount({
    required WalletInventory Function() inventory,
    required ActiveEnvironmentReader Function() environment,
    required Silent Function() silent,
    required MempoolLinks Function() links,
    required CanSwapTo canSwapTo,
    required ScanActionHandlers actions,
  }) => ScanAnythingFeature._(
    GoRoute(
      name: ScanAnythingNavigation.routeName,
      path: ScanAnythingNavigation.routePath,
      builder: (context, state) => BlocProvider(
        create: (_) => ScanAnythingCubit(
          identify: IdentifyScannedContentUsecase(
            environment: environment(),
            inventory: inventory(),
            silent: silent(),
            canSwapTo: canSwapTo,
          ),
          explorerLink: GetExplorerLinkUsecase(links: links()),
        ),
        child: ScanAnythingScreen(actions: actions),
      ),
    ),
  );
}
