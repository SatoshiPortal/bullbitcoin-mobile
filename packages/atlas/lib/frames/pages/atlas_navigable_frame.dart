import 'package:shortcuts_pages/shortcuts_pages.dart'
    show ShortcutsLocalizations;
import 'package:logs_pages/logs_pages.dart' show LogsLocalizations;
import 'package:settings_pages/settings_pages.dart' show SettingsLocalizations;
import 'package:network_pages/network_pages.dart' show NetworkLocalizations;
import 'package:signers_pages/signers_pages.dart' show SignersLocalizations;
import 'package:access_pages/access_pages.dart' show AccessLocalizations;
import 'package:address_view_pages/address_view_pages.dart'
    show AddressViewLocalizations;
import 'package:all_seed_view_pages/all_seed_view_pages.dart'
    show AllSeedViewLocalizations;
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataLocalizations;
import 'package:backups_pages/backups_pages.dart' show BackupsLocalizations;
import 'package:bip85_pages/bip85_pages.dart' show Bip85Localizations;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show BitcoinPriceLocalizations;
import 'package:btc_map_pages/btc_map_pages.dart' show BtcMapLocalizations;
import 'package:ark_pages/ark_pages.dart' show ArkFallbackDelegate;
import 'package:coins_pages/coins_pages.dart' show CoinsLocalizations;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLocalizations;
import 'package:fees_pages/fees_pages.dart' show FeesLocalizations;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelEditorLocalizations;
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingLocalizations;
import 'package:overview_pages/overview_pages.dart'
    show OverviewLocalizations, WalletHomeScaffold;
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show RecoverBullLocalizations;
import 'package:scanning_pages/scanning_pages.dart' show ScanningLocalizations;
import 'package:send_pages/send_pages.dart' show SendLocalizations;
import 'package:silent_pages/silent_pages.dart' show SilentLocalizations;
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;
import 'package:views_pages/views_pages.dart' show ViewsLocalizations;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_location.dart';
import 'package:atlas/frames/atlas_payjoin_demo.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullUiLocalizations,
        bullUiLocalizationsDelegates,
        BullTypographyX;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Mounts a `bull_ui` page the way the app mounts its real route.
///
/// A page is presentational, but the app still runs it under a `MaterialApp`
/// that supplies the design system's theme and localizations, inside a
/// `GoRouter` whose location is the entry's own path. This frame provides the
/// same three things, so the page's `context.go`, `GoRouterState.of` and
/// `BullUiLocalizations.of` lookups resolve instead of throwing:
///
/// * the atlas theme, so the viewer's light/dark toggle reaches the page;
/// * the bull_ui localizations, using the enclosing viewer locale;
/// * a nested router at [AtlasEntry.path] that also mounts every other framed
///   page, so `AtlasLink.open` can walk the flow inside the phone.
///
/// A navigation the atlas cannot follow lands on [_UnframedLocation] rather
/// than silently staying on the page, so a reviewer sees that the control went
/// somewhere the atlas does not frame. Either way the location is reported to
/// the enclosing [AtlasPhoneLocation], so the viewer's rail and entry list
/// follow the reviewer instead of staying on the entry they started from.
class AtlasNavigableFrame extends StatefulWidget {
  const AtlasNavigableFrame({
    required this.entry,
    required this.builder,
    this.initialPathParameters = const {},
    this.initialParentEntryId,
    super.key,
  });

  /// The manifest entry the page is framed for.
  ///
  /// Its [AtlasEntry.path] is the route pattern. A frame opened directly
  /// uses [initialPathParameters]; a navigated frame uses the link's values.
  final AtlasEntry entry;

  /// Builds the page inside the nested route.
  final WidgetBuilder builder;

  /// Fixture parameters for the entry point when this is not a linked frame.
  final Map<String, String> initialPathParameters;

  /// The real page beneath a directly previewed route that the app pushes.
  final String? initialParentEntryId;

  @override
  State<AtlasNavigableFrame> createState() => _AtlasNavigableFrameState();
}

class _AtlasNavigableFrameState extends State<AtlasNavigableFrame> {
  bool _ownsRouter = false;
  final _payjoinDemo = AtlasPayjoinDemo();
  late final AtlasWalletSession _walletSession = AtlasWalletSession();
  String? _reportedLocation;
  late final String _path = _pathOf(widget.entry);
  String get _initialTarget => widget.initialPathParameters.isEmpty
      ? _path
      : AtlasLink.locationOf(
          widget.entry.id,
          pathParameters: widget.initialPathParameters,
        );

  late final GoRouter _router = GoRouter(
    initialLocation: switch (widget.initialParentEntryId) {
      final parent? => AtlasLink.locationOf(parent),
      null => _initialTarget,
    },
    routes: _routes(),
    errorBuilder: (context, state) =>
        _UnframedLocation(location: state.uri.path),
  );

  List<RouteBase> _routes() {
    final parent = atlasEntryById('settings-hub');
    final settings = atlasEntryById('exchange-settings');
    final buildParent = atlasPageFrames['settings-hub'];
    final buildSettings = atlasPageFrames['exchange-settings'];
    if (parent == null ||
        settings == null ||
        buildParent == null ||
        buildSettings == null) {
      throw StateError('The exchange settings route is not framed.');
    }
    return [
      GoRoute(
        path: _pathOf(parent),
        builder: (context, _) => widget.entry.id == parent.id
            ? widget.builder(context)
            : _LinkedPage(child: buildParent(parent)),
        routes: [
          GoRoute(
            path: 'exchange-settings',
            builder: (context, _) => widget.entry.id == settings.id
                ? widget.builder(context)
                : _LinkedPage(child: buildSettings(settings)),
          ),
        ],
      ),
      if (widget.entry.id != parent.id && widget.entry.id != settings.id)
        GoRoute(
          path: _path,
          builder: (context, _) =>
              _exchangeShell(widget.entry.id, widget.builder(context)),
        ),
      ..._linkedRoutes(_path, excluded: {_pathOf(parent), _pathOf(settings)}),
    ];
  }

  static Widget _exchangeShell(String id, Widget child) => switch (id) {
    'exchange-dashboard' => WalletHomeScaffold(appBar: null, body: child),
    'exchange-kyc' => Scaffold(extendBodyBehindAppBar: true, body: child),
    _ => child,
  };

  /// The other framed pages, so a link inside the phone can reach them.
  ///
  /// A frame's control names a manifest id; `AtlasLink.open` pushes that
  /// entry's path. Mounting every page frame here keeps the phone on one
  /// router while the reviewer walks the flow, and a target that has no frame
  /// still lands on [_UnframedLocation] with its path.
  static List<RouteBase> _linkedRoutes(
    String current, {
    Set<String> excluded = const {},
  }) {
    final routes = <RouteBase>[];
    for (final MapEntry(key: id, value: build) in atlasPageFrames.entries) {
      final entry = atlasEntryById(id);
      final path = entry?.path;
      if (entry == null ||
          path == null ||
          path == current ||
          excluded.contains(path)) {
        continue;
      }
      routes.add(
        GoRoute(
          path: path,
          builder: (context, _) =>
              _exchangeShell(id, _LinkedPage(child: build(entry))),
        ),
      );
    }
    return routes;
  }

  static String _pathOf(AtlasEntry entry) {
    final path = entry.path;
    if (path == null) {
      throw StateError(
        '${entry.id} declares no path, so it has no route to frame. Only a '
        'route entry can be framed with a nested router.',
      );
    }
    return path;
  }

  @override
  void dispose() {
    // A linked frame never creates a router of its own.
    if (_ownsRouter) {
      _router.dispose();
      _walletSession.dispose();
    }
    _payjoinDemo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<_LinkedPage>() != null) {
      return Builder(builder: widget.builder);
    }
    if (!_ownsRouter) {
      _ownsRouter = true;
      // The router is built lazily, so this is the first place it exists;
      // subscribing here keeps a linked page from creating one of its own.
      _router.routerDelegate.addListener(_reportLocation);
      if (widget.initialParentEntryId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _router.push<void>(_initialTarget);
        });
      }
    }
    return AtlasPayjoinScope(
      demo: AtlasPayjoinScope.maybeOf(context) ?? _payjoinDemo,
      child: AtlasWalletScope(
        session: _walletSession,
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: Theme.of(context),
          locale: Localizations.maybeLocaleOf(context) ?? const Locale('en'),
          localizationsDelegates: const [
            ReceiveLocalizations.delegate,
            AccessLocalizations.delegate,
            AddressViewLocalizations.delegate,
            AllSeedViewLocalizations.delegate,
            BackupMetadataLocalizations.delegate,
            BackupsLocalizations.delegate,
            Bip85Localizations.delegate,
            BitcoinPriceLocalizations.delegate,
            BtcMapLocalizations.delegate,
            CoinsLocalizations.delegate,
            ArkFallbackDelegate(),
            ExchangeLocalizations.delegate,
            FeesLocalizations.delegate,
            LabelEditorLocalizations.delegate,
            OnboardingLocalizations.delegate,
            OverviewLocalizations.delegate,
            RecoverBullLocalizations.delegate,
            ScanningLocalizations.delegate,
            SendLocalizations.delegate,
            SilentLocalizations.delegate,
            SignersLocalizations.delegate,
            NetworkLocalizations.delegate,
            SettingsLocalizations.delegate,
            LogsLocalizations.delegate,
            ShortcutsLocalizations.delegate,
            SwapLocalizations.delegate,
            TransactionsLocalizations.delegate,
            ViewsLocalizations.delegate,
            ImportLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: BullUiLocalizations.supportedLocales,
          routerConfig: _router,
          builder: (context, router) {
            final session = AtlasWalletScope.of(context);
            return BullAmountScope(
              snapshot: BullAmountSnapshot(
                unit: session.unit,
                hideAmounts: session.hideAmounts,
                isReady: true,
                defaultCurrencyCode: session.currency,
              ),
              writeUnit: (unit) async {
                session.unit = unit;
                return true;
              },
              overlayResolver: () =>
                  _router.routerDelegate.navigatorKey.currentState?.overlay,
              child: router ?? const SizedBox.shrink(),
            );
          },
        ),
      ),
    );
  }

  /// Reports where the phone went, so the viewer can follow it.
  ///
  /// The router notifies before it rebuilds, so its current configuration still
  /// describes the previous location; the report therefore reads the location
  /// after the next frame instead of inside the notification, and the viewer
  /// never rebuilds inside the navigation that triggered it.
  void _reportLocation() {
    final onLocation = AtlasPhoneLocation.maybeOnLocation(context);
    if (onLocation == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final location = _currentLocation();
      if (location == _reportedLocation) return;
      _reportedLocation = location;
      onLocation(location);
    });
  }

  /// The path the phone is on.
  ///
  /// A pushed route stays above the match it came from, and the configuration's
  /// own `uri` keeps describing that first match, so the last match is the page
  /// a reviewer sees.
  String _currentLocation() {
    final matches = _router.routerDelegate.currentConfiguration.matches;
    if (matches.isEmpty) return '/';
    return matches.last.matchedLocation;
  }
}

/// A page reached through a link already has the frame's scope and router.
class _LinkedPage extends InheritedWidget {
  const _LinkedPage({required super.child});

  @override
  bool updateShouldNotify(_LinkedPage oldWidget) => false;
}

/// What the frame shows when the page navigates outside the framed route.
class _UnframedLocation extends StatelessWidget {
  const _UnframedLocation({required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Not framed by the atlas', style: context.bullType.label),
              const SizedBox(height: 6),
              Text(
                location,
                textAlign: TextAlign.center,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                ),
              ),
              // A pushed target keeps the route it came from, so the reviewer
              // can return to the framed page that linked here.
              if (router.canPop()) ...[
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => AtlasLink.back(context),
                  child: const Text('Back'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
