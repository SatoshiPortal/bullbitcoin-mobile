// Dev-only Mirage views storybook. Not product code: see lib/mirage/README.md.
// Built only from bull_ui components and the app theme (AppTheme.themeData).
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MirageStorybook());

// ---------------------------------------------------------------- fixture

enum Net { bitcoin, liquid }

final class Seed {
  final String id;
  final String label;
  bool backedUp;
  Seed(this.id, this.label, {this.backedUp = true});
}

final class Wallet {
  final String id;
  final String name;
  final Net net;
  final int sats;
  final String? seed;
  const Wallet(this.id, this.name, this.net, this.sats, {this.seed});
  bool get watchOnly => seed == null;
  String get unit => seed ?? id;
}

final class MView {
  final String id;
  String name;
  Set<String> units;
  String? cred;
  bool background;
  MView(this.id, this.name, this.units, {this.cred, this.background = true});
}

enum PinMode { none, shared, own }

final class Store extends ChangeNotifier {
  final List<Seed> seeds = [
    Seed('a3f291c0', 'Seed a3f2 91c0'),
    Seed('7be044d1', 'Seed 7be0 44d1 (passphrase)', backedUp: false),
    Seed('c901e2a8', 'Seed c901 e2a8'),
  ];
  final List<Wallet> wallets = const [
    Wallet('w1', 'Secure Bitcoin', Net.bitcoin, 42120000, seed: 'a3f291c0'),
    Wallet('w2', 'Instant Payments', Net.liquid, 1200000, seed: 'a3f291c0'),
    Wallet('w3', 'Savings', Net.bitcoin, 125000000, seed: '7be044d1'),
    Wallet('w4', 'Coldcard Q', Net.bitcoin, 80000000),
    Wallet('w5', 'Everyday', Net.bitcoin, 310000, seed: 'c901e2a8'),
    Wallet('w6', 'Everyday Liquid', Net.liquid, 290000, seed: 'c901e2a8'),
  ];
  List<MView> views = [];
  Map<String, String> creds = {};
  List<String> opened = [];
  String? active;
  bool locked = false;
  String? error;
  final Map<String, String> lastByPin = {};
  String currentPin = '';
  int _ids = 0;
  int failed = 0;

  Store.fresh() {
    views = [MView('main', 'All wallets', _allUnits())];
    opened = ['main'];
    active = 'main';
  }

  Store.decoy() {
    creds = {'p': '1111', 'q': '2222'};
    views = [
      MView('main', 'All wallets', _allUnits(), cred: 'p'),
      MView('cold', 'Cold storage', {'7be044d1', 'w4'}, cred: 'p'),
      MView('day', 'Everyday', {'c901e2a8'}, cred: 'q', background: false),
    ];
    for (final s in seeds) {
      s.backedUp = true;
    }
    locked = true;
  }

  Store.protectedSingle() {
    creds = {'p': '1111'};
    views = [MView('main', 'All wallets', _allUnits(), cred: 'p')];
    seeds[1].backedUp = true;
    locked = true;
  }

  Set<String> _allUnits() => {for (final w in wallets) w.unit};
  bool get isProtected => views.any((v) => v.cred != null);
  List<MView> get openedViews =>
      views.where((v) => opened.contains(v.id)).toList();
  MView? get activeView => views.where((v) => v.id == active).firstOrNull;
  MView viewById(String id) => views.firstWhere((v) => v.id == id);
  List<Wallet> walletsOf(MView v) =>
      wallets.where((w) => v.units.contains(w.unit)).toList();
  Seed? seedById(String? id) => seeds.where((s) => s.id == id).firstOrNull;
  int seedCount(Set<String> units) =>
      units.where((u) => seedById(u) != null).length;
  bool sharesPin(MView v) =>
      v.cred != null && openedViews.where((o) => o.cred == v.cred).length > 1;

  void unlock(String pin) {
    final matched = {
      for (final e in creds.entries)
        if (e.value == pin) e.key,
    };
    final o = views
        .where((v) => v.cred == null || matched.contains(v.cred))
        .map((v) => v.id)
        .toList();
    if (matched.isEmpty) {
      failed++;
      error = 'Incorrect PIN. Please try again.';
      notifyListeners();
      return;
    }
    // Decision a: any accepted PIN resets the counter.
    failed = 0;
    currentPin = pin;
    opened = o;
    final last = lastByPin[pin];
    active = last != null && o.contains(last) ? last : o.first;
    locked = false;
    error = null;
    notifyListeners();
  }

  void lock() {
    if (!isProtected) return;
    final a = active;
    if (a != null) lastByPin[currentPin] = a;
    locked = true;
    opened = [];
    active = null;
    notifyListeners();
  }

  void activate(String id) {
    active = id;
    notifyListeners();
  }

  void markBackedUp(String id) {
    seeds.firstWhere((s) => s.id == id).backedUp = true;
    notifyListeners();
  }

  /// Decision 4: a PIN already used by any view (open or not) is joined, never
  /// refused nor revealed. A shared PIN is one credential.
  String _credFor(String pin) {
    for (final e in creds.entries) {
      if (e.value == pin) return e.key;
    }
    final id = 'c${_ids++}';
    creds[id] = pin;
    return id;
  }

  /// Seeds without a tested backup among those a PIN would newly protect.
  /// Never lists a seed of a view the session did not open.
  List<Seed> unbackedFor(Set<String> units, PinMode mode) {
    if (mode == PinMode.none || isProtected) {
      return isProtected && mode != PinMode.none
          ? seeds.where((s) => units.contains(s.id) && !s.backedUp).toList()
          : [];
    }
    final scope = {...units, for (final v in openedViews) ...v.units};
    return seeds.where((s) => scope.contains(s.id) && !s.backedUp).toList();
  }

  MView create({
    required String name,
    required Set<String> units,
    required PinMode mode,
    String pinA = '',
    String pinB = '',
  }) {
    final source = activeView;
    String? cred;
    // One atomic step: the view, its wallets and every PIN assignment.
    if (!isProtected) {
      if (mode == PinMode.shared) {
        cred = _credFor(pinA);
        for (final v in views) {
          v.cred = cred;
        }
        currentPin = pinA;
      } else if (mode == PinMode.own) {
        final others = _credFor(pinA);
        for (final v in views) {
          v.cred = others;
        }
        cred = _credFor(pinB);
        currentPin = pinA;
      }
    } else {
      cred = mode == PinMode.own ? _credFor(pinA) : source?.cred;
    }
    final v = MView(
      'v${_ids++}',
      name,
      units,
      cred: cred,
      background: mode != PinMode.own,
    );
    views.add(v);
    opened.add(v.id);
    notifyListeners();
    return v;
  }

  /// Dissociates [v] and gives it [pin] (joined if another view uses it).
  void useDifferentPin(MView v, String pin) {
    v.cred = _credFor(pin);
    v.background = false;
    notifyListeners();
  }

  void rename(MView v, String name) {
    v.name = name;
    notifyListeners();
  }

  void toggleBackground(MView v) {
    v.background = !v.background;
    notifyListeners();
  }

  String? deleteRefusal(MView v) {
    if (openedViews.length < 2) return 'The last view cannot be deleted.';
    if (v.id == active) {
      return 'Switch to another view before deleting this one.';
    }
    final others = views.where((o) => o.id != v.id);
    final alone = v.units.where(
      (u) => seedById(u) != null && !others.any((o) => o.units.contains(u)),
    );
    if (alone.isNotEmpty) {
      return 'This view holds a seed no other view holds. Add it to another view first.';
    }
    return null;
  }

  void delete(MView v) {
    views.remove(v);
    opened.remove(v.id);
    notifyListeners();
  }
}

final class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child})
    : super(notifier: store);

  static Store of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<StoreScope>();
    final store = scope?.notifier;
    if (store == null) throw StateError('No StoreScope');
    return store;
  }
}

String btc(int sats) =>
    '${(sats / 100000000).toStringAsFixed(sats < 1000000 ? 5 : 4)} BTC';

// ---------------------------------------------------------------- shell

enum Scenario { fresh, protectedSingle, decoy }

final class MirageStorybook extends StatefulWidget {
  const MirageStorybook({super.key});

  @override
  State<MirageStorybook> createState() => _MirageStorybookState();
}

final class _MirageStorybookState extends State<MirageStorybook> {
  Scenario scenario = Scenario.fresh;
  bool dark = false;
  late Store store = Store.fresh();
  int generation = 0;

  void load(Scenario s) => setState(() {
    scenario = s;
    store = switch (s) {
      Scenario.fresh => Store.fresh(),
      Scenario.protectedSingle => Store.protectedSingle(),
      Scenario.decoy => Store.decoy(),
    };
    generation++;
  });

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.themeData(
      dark ? AppThemeType.dark : AppThemeType.light,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Mirage storybook',
      theme: theme,
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          final wide = MediaQuery.sizeOf(context).width >= 820;
          final panel = _Panel(
            scenario: scenario,
            dark: dark,
            onScenario: load,
            onDark: (v) => setState(() => dark = v),
            compact: !wide,
          );
          final device = _Device(
            key: ValueKey(generation),
            store: store,
            theme: theme,
          );
          return Scaffold(
            backgroundColor: context.appColors.surface,
            body: SafeArea(
              child: wide
                  ? Row(
                      children: [
                        SizedBox(width: 340, child: panel),
                        Expanded(child: Center(child: device)),
                      ],
                    )
                  : Column(
                      children: [
                        panel,
                        Expanded(child: device),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}

final class _Panel extends StatelessWidget {
  final Scenario scenario;
  final bool dark;
  final ValueChanged<Scenario> onScenario;
  final ValueChanged<bool> onDark;
  final bool compact;

  const _Panel({
    required this.scenario,
    required this.dark,
    required this.onScenario,
    required this.onDark,
    required this.compact,
  });

  static const _labels = {
    Scenario.fresh: 'No PIN, no view yet',
    Scenario.protectedSingle: 'PIN 1111, one view',
    Scenario.decoy: 'Two PINs (1111 / 2222)',
  };

  @override
  Widget build(BuildContext context) {
    final type = context.bullType;
    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in Scenario.values)
          ChoiceChip(
            label: Text(_labels[s] ?? ''),
            selected: s == scenario,
            onSelected: (_) => onScenario(s),
          ),
        FilterChip(
          label: const Text('Dark'),
          selected: dark,
          onSelected: onDark,
        ),
      ],
    );
    if (compact) {
      return Padding(padding: const EdgeInsets.all(8), child: chips);
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Mirage views', style: type.headline),
        const Gap(4),
        Text(
          'Storybook · bull_ui + AppTheme · sample data',
          style: type.caption.copyWith(color: context.appColors.textMuted),
        ),
        const Gap(16),
        chips,
        const Gap(20),
        Text('Try', style: type.subtitle),
        const Gap(6),
        for (final line in const [
          'Settings › Wallet › Mirage: tick a wallet (its seed siblings follow), then Create view.',
          'Turn the PIN on: one PIN for every view. "Use a different PIN" gives the new view its own.',
          'Two PINs: 1111 opens All wallets and Cold storage (switcher in the header); 2222 opens Everyday.',
          'Settings › Lock app returns to the PIN screen.',
          'Seed 7be0 44d1 has no tested backup: protecting it asks for the backup first.',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('• $line', style: type.body),
          ),
      ],
    );
  }
}

final class _Device extends StatelessWidget {
  final Store store;
  final ThemeData theme;

  const _Device({super.key, required this.store, required this.theme});

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 24, bottom: 16),
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: StoreScope(store: store, child: const _Root()),
        builder: (context, child) =>
            StoreScope(store: store, child: child ?? const SizedBox.shrink()),
      ),
    );
    return FittedBox(
      child: Container(
        margin: const EdgeInsets.all(16),
        width: 390 + 20,
        height: 844 + 20,
        padding: const EdgeInsets.all(10),
        // A plain device bezel: corner radii are design-system roles only.
        decoration: BoxDecoration(
          color: context.appColors.inverseSurface,
          borderRadius: BorderRadius.circular(context.bullShapes.sheet),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(context.bullShapes.sheet),
          child: screen,
        ),
      ),
    );
  }
}

/// The phone app alone, for screenshots.
Widget mirageApp(Store store, ThemeData theme) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: theme,
  localizationsDelegates: bullUiLocalizationsDelegates,
  supportedLocales: BullUiLocalizations.supportedLocales,
  home: const _Root(),
  builder: (context, child) =>
      StoreScope(store: store, child: child ?? const SizedBox.shrink()),
);

final class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return store.locked ? const UnlockScreen() : const HomeScreen();
  }
}

PreferredSizeWidget topBar(
  BuildContext context,
  String title, {
  bool back = true,
}) => AppBar(
  forceMaterialTransparency: true,
  automaticallyImplyLeading: false,
  flexibleSpace: BullTopBar(
    title: title,
    onBack: back ? () => Navigator.of(context).maybePop() : null,
  ),
);

void push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

// ---------------------------------------------------------------- unlock

final class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

final class _UnlockScreenState extends State<UnlockScreen> {
  String pin = '';
  bool obscure = true;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return PinEntry(
      title: 'Authentication',
      prompt: 'Enter your pin code to unlock',
      value: pin,
      obscure: obscure,
      error: store.error,
      onToggle: () => setState(() => obscure = !obscure),
      onChanged: (v) => setState(() => pin = v),
      button: 'Unlock',
      onSubmit: pin.length < 4
          ? null
          : () {
              store.unlock(pin);
              setState(() => pin = '');
            },
      back: false,
    );
  }
}

final class PinEntry extends StatelessWidget {
  final String title;
  final String prompt;
  final String value;
  final bool obscure;
  final String? error;
  final VoidCallback onToggle;
  final ValueChanged<String> onChanged;
  final String button;
  final VoidCallback? onSubmit;
  final bool back;
  final Widget? top;

  const PinEntry({
    super.key,
    required this.title,
    required this.prompt,
    required this.value,
    required this.obscure,
    required this.onToggle,
    required this.onChanged,
    required this.button,
    required this.onSubmit,
    this.error,
    this.back = true,
    this.top,
  });

  @override
  Widget build(BuildContext context) {
    final type = context.bullType;
    final err = error;
    return Scaffold(
      backgroundColor: context.bull.surface,
      appBar: topBar(context, title, back: back),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    if (top case final t?) ...[const Gap(8), t],
                    const Gap(24),
                    Text(prompt, style: type.body, textAlign: TextAlign.center),
                    const Gap(30),
                    BullPinDots(
                      value: value,
                      obscure: obscure,
                      onToggleObscure: onToggle,
                      showLabel: 'Show PIN',
                      hideLabel: 'Hide PIN',
                      semanticLabel: prompt,
                    ),
                    const Gap(8),
                    if (err != null)
                      Text(
                        err,
                        textAlign: TextAlign.center,
                        style: type.caption.copyWith(
                          color: context.appColors.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            BullPinPad(
              scrambleHint: 'Scramble the digits on every tap',
              onDigit: (d) {
                if (value.length < 8) onChanged('$value$d');
              },
              onBackspace: () {
                if (value.isNotEmpty) {
                  onChanged(value.substring(0, value.length - 1));
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: BullButton.primary(label: button, onPressed: onSubmit),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- home

final class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final view = store.activeView;
    if (view == null) return const SizedBox.shrink();
    final wallets = store.walletsOf(view);
    final total = wallets.fold<int>(0, (a, w) => a + w.sats);
    final type = context.bullType;
    final onHeader = context.appColors.onSecondaryFixed;
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: Column(
        children: [
          Container(
            color: context.appColors.homeHeaderBackground,
            padding: const EdgeInsets.fromLTRB(8, 28, 8, 24),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Notifications',
                      color: onHeader,
                      icon: const Icon(Icons.notifications_none),
                      onPressed: () {},
                    ),
                    Expanded(
                      child: Center(
                        child: store.openedViews.length > 1
                            ? const _ViewSwitcher()
                            : const SizedBox(height: 48),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Settings',
                      color: onHeader,
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => push(context, const SettingsScreen()),
                    ),
                  ],
                ),
                const Gap(12),
                Text(btc(total), style: type.display.copyWith(color: onHeader)),
                const Gap(4),
                Text(
                  '≈ \$${_group((total / 100000000 * 91200).round())}',
                  style: type.body.copyWith(
                    color: context.appColors.secondaryFixedDim,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final w in wallets) ...[
                  WalletTile(wallet: w),
                  const Gap(8),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Row(
              children: [
                Expanded(
                  child: BullButton.primary(label: 'Receive', onPressed: () {}),
                ),
                const Gap(8),
                Expanded(
                  child: BullButton.primary(label: 'Send', onPressed: () {}),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final class _ViewSwitcher extends StatelessWidget {
  const _ViewSwitcher();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final view = store.activeView;
    return Semantics(
      button: true,
      label: 'Switch view',
      value: view?.name,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(context.bullShapes.dot),
        onTap: () => BullBottomSheet.show<void>(
          context: context,
          child: StoreScope(store: store, child: const _SwitchSheet()),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    view?.name ?? '',
                    overflow: TextOverflow.ellipsis,
                    style: context.bullType.subtitle.copyWith(
                      color: context.appColors.onSecondaryFixed,
                    ),
                  ),
                ),
                Icon(
                  Icons.expand_more,
                  color: context.appColors.onSecondaryFixed,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _SwitchSheet extends StatelessWidget {
  const _SwitchSheet();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Switch view', style: context.bullType.title),
          const Gap(12),
          for (final v in store.openedViews) ...[
            BullBorderedTile(
              onTap: () {
                store.activate(v.id);
                Navigator.of(context).pop();
              },
              child: Row(
                children: [
                  Expanded(child: Text(v.name, style: context.bullType.body)),
                  if (v.id == store.active) const _InUse(),
                ],
              ),
            ),
            const Gap(8),
          ],
        ],
      ),
    );
  }
}

final class WalletTile extends StatelessWidget {
  final Wallet wallet;
  final Widget? leading;
  final VoidCallback? onTap;

  const WalletTile({super.key, required this.wallet, this.leading, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    final tag = wallet.watchOnly
        ? c.secondary
        : wallet.net == Net.bitcoin
        ? c.onTertiary
        : c.tertiary;
    final desc = wallet.watchOnly
        ? 'Watch-only'
        : wallet.net == Net.bitcoin
        ? 'Bitcoin network'
        : 'Liquid network';
    final type = context.bullType;
    final radius = BorderRadius.circular(context.bullShapes.card);
    return Material(
      elevation: 2,
      shadowColor: c.onSurface.withValues(alpha: 0.5),
      color: c.walletCardBackground,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: tag, width: 4)),
            borderRadius: radius,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              if (leading case final l?) ...[l, const Gap(8)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wallet.name,
                      style: type.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                    const Gap(4),
                    Text(
                      desc,
                      style: type.caption.copyWith(color: c.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(
                btc(wallet.sats),
                style: type.body.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _InUse extends StatelessWidget {
  const _InUse();

  @override
  Widget build(BuildContext context) => BullBadge(
    label: 'In use',
    background: context.appColors.primary,
    foreground: context.appColors.onPrimary,
  );
}

// ---------------------------------------------------------------- settings

final class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final type = context.bullType;
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        t,
        style: type.label.copyWith(color: context.appColors.textMuted),
      ),
    );
    return BullScaffold(
      appBar: topBar(context, 'Settings'),
      body: ListView(
        children: [
          section('App'),
          BullSettingsEntryItem(
            icon: Icons.lock_outline,
            title: 'Security PIN',
            onTap: () {},
          ),
          BullSettingsEntryItem(
            icon: Icons.language,
            title: 'Language',
            onTap: () {},
          ),
          section('Wallet'),
          BullSettingsEntryItem(
            icon: Icons.download_outlined,
            title: 'Import wallet',
            onTap: () {},
          ),
          BullSettingsEntryItem(
            icon: Icons.swap_horiz,
            title: 'Auto transfer',
            onTap: () {},
          ),
          BullSettingsEntryItem(
            icon: Icons.layers_outlined,
            title: 'Mirage',
            subtitle: 'Developer mode',
            isSuperUser: true,
            onTap: () => push(context, const MirageScreen()),
          ),
          if (store.isProtected) ...[
            section('Prototype only'),
            BullSettingsEntryItem(
              icon: Icons.logout,
              title: 'Lock app',
              onTap: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                store.lock();
              },
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- mirage

final class MirageScreen extends StatefulWidget {
  const MirageScreen({super.key});

  @override
  State<MirageScreen> createState() => _MirageScreenState();
}

final class _MirageScreenState extends State<MirageScreen> {
  final Set<String> selected = {};

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final view = store.activeView;
    if (view == null) return const SizedBox.shrink();
    final type = context.bullType;
    final c = context.appColors;
    final views = store.openedViews;
    final wallets = store.walletsOf(view);
    final groups = <String, List<Wallet>>{};
    for (final w in wallets) {
      groups.putIfAbsent(w.unit, () => []).add(w);
    }
    final count = wallets.where((w) => selected.contains(w.unit)).length;
    return BullScaffold(
      appBar: topBar(context, 'Mirage'),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    views.length > 1 ? 'Your views' : 'Your view',
                    style: type.subtitle,
                  ),
                ),
                const Gap(8),
                for (final v in views) ...[_ViewTile(view: v), const Gap(8)],
                const Gap(16),
                Semantics(
                  header: true,
                  child: Text('New view', style: type.subtitle),
                ),
                const Gap(4),
                Text(
                  'Select its wallets. Wallets from the same seed come together, and they also stay in ${view.name}.',
                  style: type.body.copyWith(color: c.textMuted),
                ),
                const Gap(12),
                for (final entry in groups.entries) ...[
                  _GroupHeader(
                    label:
                        store.seedById(entry.key)?.label ?? 'Watch-only wallet',
                    backedUp: store.seedById(entry.key)?.backedUp,
                  ),
                  for (final w in entry.value) ...[
                    _SelectableWallet(
                      wallet: w,
                      siblings: entry.value.length - 1,
                      checked: selected.contains(w.unit),
                      onToggle: () => _toggle(w.unit),
                    ),
                    const Gap(8),
                  ],
                  const Gap(4),
                ],
                const Gap(8),
                BullInfoCard(
                  title: 'Shared by every view for now',
                  description: 'Exchange account, label export, swaps, Payjoin, RecoverBull and Silent Payments are not split by view yet.',
                  tagColor: c.warning,
                  bgColor: c.surface,
                ),
              ],
            ),
          ),
          if (selected.isNotEmpty)
            BullSelectionActionBar(
              summary: unitSummary(count, store.seedCount(selected)),
              actions: [
                BullToolButton(
                  label: 'Clear',
                  icon: Icons.close,
                  onPressed: () => setState(selected.clear),
                ),
                BullToolButton(
                  label: 'Create view',
                  icon: Icons.add,
                  primary: true,
                  onPressed: () async {
                    final units = {...selected};
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CreateViewScreen(units: units),
                      ),
                    );
                    if (mounted) setState(selected.clear);
                  },
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _toggle(String unit) => setState(() {
    if (!selected.remove(unit)) selected.add(unit);
  });
}

/// One named, actionable, checked control per row: the checkbox is drawn but
/// excluded from semantics, the row carries the state.
final class _SelectableWallet extends StatelessWidget {
  final Wallet wallet;
  final int siblings;
  final bool checked;
  final VoidCallback onToggle;

  const _SelectableWallet({
    required this.wallet,
    required this.siblings,
    required this.checked,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    checked: checked,
    label: siblings == 0
        ? wallet.name
        : '${wallet.name}, with $siblings other wallet${siblings == 1 ? '' : 's'} from the same seed',
    excludeSemantics: true,
    onTap: onToggle,
    child: WalletTile(
      wallet: wallet,
      onTap: onToggle,
      leading: ExcludeSemantics(
        child: BullCheckbox(checked: checked, onChanged: (_) => onToggle()),
      ),
    ),
  );
}

final class _GroupHeader extends StatelessWidget {
  final String label;
  final bool? backedUp;

  const _GroupHeader({required this.label, required this.backedUp});

  @override
  Widget build(BuildContext context) {
    final c = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: context.bullType.label.copyWith(color: c.textMuted),
            ),
          ),
          if (backedUp == false)
            BullBadge(
              label: 'Backup not tested',
              background: c.warningContainer,
              foreground: c.onSurface,
            ),
        ],
      ),
    );
  }
}

final class _ViewTile extends StatelessWidget {
  final MView view;

  const _ViewTile({required this.view});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final c = context.appColors;
    final n = store.walletsOf(view).length;
    final active = view.id == store.active;
    return Semantics(
      container: true,
      button: true,
      selected: active,
      child: BullBorderedTile(
        onTap: () => push(context, ViewDetailScreen(viewId: view.id)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(view.name, style: context.bullType.body),
                  const Gap(4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      BullBadge(
                        label: '$n wallet${n == 1 ? '' : 's'}',
                        background: c.surfaceContainer,
                        foreground: c.onSurface,
                      ),
                      BullBadge(
                        label: view.cred == null ? 'No PIN' : 'PIN',
                        background: c.surfaceContainer,
                        foreground: c.onSurface,
                      ),
                      if (active) const _InUse(),
                    ],
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: c.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- create

final class CreateViewScreen extends StatefulWidget {
  final Set<String> units;

  const CreateViewScreen({super.key, required this.units});

  @override
  State<CreateViewScreen> createState() => _CreateViewScreenState();
}

final class _CreateViewScreenState extends State<CreateViewScreen> {
  final name = TextEditingController();
  bool protect = false;
  bool different = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final type = context.bullType;
    final c = context.appColors;
    final source = store.activeView?.name ?? '';
    final wallets = store.wallets
        .where((w) => widget.units.contains(w.unit))
        .toList();
    final pinOn = store.isProtected || protect;
    final mode = !pinOn
        ? PinMode.none
        : different
        ? PinMode.own
        : PinMode.shared;
    final needsPinEntry =
        mode == PinMode.own || (!store.isProtected && mode == PinMode.shared);
    return BullScaffold(
      appBar: topBar(context, 'New view'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BullLabeledTextInput(
            label: 'Name',
            hint: 'Everyday',
            value: name.text,
            controller: name,
            onChanged: (_) => setState(() {}),
          ),
          const Gap(12),
          BullBorderedTile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unitSummary(wallets.length, store.seedCount(widget.units)),
                  style: type.body,
                ),
                const Gap(2),
                Text(
                  wallets.map((w) => w.name).join(', '),
                  style: type.caption.copyWith(color: c.textMuted),
                ),
              ],
            ),
          ),
          const Gap(20),
          if (!store.isProtected)
            MergeSemantics(
              child: Row(
                children: [
                  Expanded(child: Text('Protect with a PIN', style: type.body)),
                  BullSwitch(
                    value: protect,
                    onChanged: (v) => setState(() {
                      protect = v;
                      if (!v) different = false;
                    }),
                  ),
                ],
              ),
            )
          else
            Text('PIN', style: type.body),
          const Gap(4),
          Text(
            !pinOn
                ? 'Without a PIN, anyone who opens the app sees every view.'
                : different
                ? 'This view gets a different PIN. Views using the same PIN open together.'
                : store.isProtected
                ? 'Opens with the PIN of $source, together with the views that use it.'
                : 'One PIN for every view, $source included.',
            style: type.caption.copyWith(color: c.textMuted),
          ),
          if (pinOn) ...[
            const Gap(4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => different = !different),
                child: Text(
                  different ? 'Use the same PIN' : 'Use a different PIN',
                ),
              ),
            ),
          ],
          if (different) ...[
            const Gap(4),
            BullInfoCard(
              title: 'Using Mirage as a decoy?',
              description:
                  'Give the decoy its own PIN and a small, believable balance.',
              tagColor: c.info,
              bgColor: c.surface,
            ),
          ],
          const Gap(20),
          BullButton.primary(
            label: needsPinEntry ? 'Continue' : 'Create view',
            onPressed: name.text.trim().isEmpty
                ? null
                : () => _continue(context, store, mode),
          ),
        ],
      ),
    );
  }

  void _continue(BuildContext context, Store store, PinMode mode) {
    final n = name.text.trim();
    final missing = store.unbackedFor(widget.units, mode);
    if (missing.isNotEmpty) {
      push(
        context,
        BackupCheckScreen(
          seedIds: missing.map((s) => s.id).toList(),
          everyView: !store.isProtected,
          onReady: () => _continue(context, store, mode),
        ),
      );
      return;
    }
    if (mode == PinMode.none || (store.isProtected && mode == PinMode.shared)) {
      _done(context, store.create(name: n, units: widget.units, mode: mode));
      return;
    }
    final source = store.activeView?.name ?? '';
    push(
      context,
      ChoosePinFlow(
        steps: [
          if (mode == PinMode.shared) 'All views',
          if (mode == PinMode.own && !store.isProtected) source,
          if (mode == PinMode.own) n,
        ],
        onDone: (pins) {
          final first = pins.first;
          final second = pins.length > 1 ? pins[1] : '';
          _done(
            context,
            store.create(
              name: n,
              units: widget.units,
              mode: mode,
              pinA: first,
              pinB: second,
            ),
          );
        },
      ),
    );
  }

  void _done(BuildContext context, MView v) {
    final store = StoreScope.of(context);
    final n = store.walletsOf(v).length;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (route) => BullSuccessScreen(
          title: 'Mirage',
          headline: '${v.name} is ready',
          message: Text(
            v.cred == null || store.sharesPin(v)
                ? 'It holds $n wallet${n == 1 ? '' : 's'}. Switch to it from the home screen.'
                : 'It holds $n wallet${n == 1 ? '' : 's'}. After you lock the app, enter its PIN to open it.',
            textAlign: TextAlign.center,
          ),
          onClose: () => Navigator.of(route).popUntil((r) => r.isFirst),
          actions: [
            BullButton.primary(
              label: 'Done',
              onPressed: () => Navigator.of(route).popUntil((r) => r.isFirst),
            ),
          ],
        ),
      ),
      (r) => r.isFirst,
    );
  }
}

final class BackupCheckScreen extends StatelessWidget {
  final List<String> seedIds;
  final bool everyView;
  final VoidCallback onReady;

  const BackupCheckScreen({
    super.key,
    required this.seedIds,
    required this.everyView,
    required this.onReady,
  });

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final seeds = store.seeds.where((s) => seedIds.contains(s.id)).toList();
    final missing = seeds.where((s) => !s.backedUp).toList();
    return BullScaffold(
      appBar: topBar(context, 'Test your backups'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BullAlertCard(
            title: 'A PIN can only protect seeds with a tested backup.',
            body: everyView
                ? 'Every view gets a PIN, so every seed you can see here needs a tested backup. If you forget the PIN, the backup is the way back.'
                : 'If you forget the PIN, the backup is the way back.',
          ),
          const Gap(16),
          for (final s in seeds) ...[
            BullBorderedTile(
              child: Row(
                children: [
                  Expanded(child: Text(s.label, style: context.bullType.body)),
                  if (s.backedUp)
                    Icon(Icons.check, color: context.appColors.success)
                  else
                    BullButton.secondary(
                      label: 'Test backup',
                      compact: true,
                      size: BullButtonSize.small,
                      onPressed: () => store.markBackedUp(s.id),
                    ),
                ],
              ),
            ),
            const Gap(8),
          ],
          const Gap(12),
          BullButton.primary(
            label: 'Continue',
            onPressed: missing.isNotEmpty
                ? null
                : () {
                    Navigator.of(context).pop();
                    onReady();
                  },
          ),
        ],
      ),
    );
  }
}

/// Chooses one PIN per step. Never refuses a PIN another view uses
/// (decision 4): the views simply share it.
final class ChoosePinFlow extends StatefulWidget {
  final List<String> steps;
  final ValueChanged<List<String>> onDone;

  const ChoosePinFlow({super.key, required this.steps, required this.onDone});

  @override
  State<ChoosePinFlow> createState() => _ChoosePinFlowState();
}

final class _ChoosePinFlowState extends State<ChoosePinFlow> {
  final List<String> pins = [];
  String first = '';
  String value = '';
  bool confirming = false;
  bool obscure = true;
  String? error;

  @override
  Widget build(BuildContext context) {
    final total = widget.steps.length;
    final step = pins.length < total ? pins.length : total - 1;
    final target = widget.steps[step];
    return PinEntry(
      title: confirming ? 'Confirm PIN' : 'Choose PIN',
      prompt: confirming
          ? 'Enter the same PIN again'
          : target == 'All views'
          ? 'Choose the PIN of every view'
          : 'Choose the PIN of $target',
      value: value,
      obscure: obscure,
      error: error,
      top: total > 1
          ? BullStepBar(
              labels: widget.steps,
              currentStep: step,
              semanticLabel: (i, label) => 'PIN ${i + 1} of $total: $label',
            )
          : null,
      onToggle: () => setState(() => obscure = !obscure),
      onChanged: (v) => setState(() {
        value = v;
        error = null;
      }),
      button: confirming ? 'Confirm' : 'Continue',
      onSubmit: value.length < 4 ? null : _submit,
    );
  }

  void _submit() => setState(() {
    if (!confirming) {
      first = value;
      value = '';
      confirming = true;
      return;
    }
    if (value != first) {
      error = 'The PINs do not match. Choose it again.';
      value = '';
      confirming = false;
      return;
    }
    pins.add(value);
    value = '';
    confirming = false;
    if (pins.length == widget.steps.length) widget.onDone(pins);
  });
}

// ---------------------------------------------------------------- detail

final class ViewDetailScreen extends StatelessWidget {
  final String viewId;

  const ViewDetailScreen({super.key, required this.viewId});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final v = store.views.where((x) => x.id == viewId).firstOrNull;
    if (v == null) return const SizedBox.shrink();
    final type = context.bullType;
    final c = context.appColors;
    final together = store.openedViews
        .where((o) => o.id != v.id && o.cred != null && o.cred == v.cred)
        .map((o) => o.name)
        .join(', ');
    return BullScaffold(
      appBar: topBar(context, v.name),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (v.id != store.active) ...[
            BullButton.primary(
              label: 'Use this view',
              onPressed: () {
                store.activate(v.id);
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
            const Gap(12),
          ],
          BullBorderedTile(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PIN', style: type.body),
                const Gap(2),
                Text(
                  v.cred == null
                      ? 'No PIN. Anyone who opens the app sees this view.'
                      : together.isEmpty
                      ? 'Protected by a PIN.'
                      : 'Opens together with $together.',
                  style: type.caption.copyWith(color: c.textMuted),
                ),
              ],
            ),
          ),
          if (v.cred != null)
            BullSettingsEntryItem(
              icon: Icons.pin_outlined,
              title: 'Use a different PIN',
              subtitle: 'Views using the same PIN open together.',
              onTap: () => push(
                context,
                ChoosePinFlow(
                  steps: [v.name],
                  onDone: (pins) {
                    store.useDifferentPin(v, pins.first);
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    store.lock();
                  },
                ),
              ),
            ),
          BullSettingsEntryItem(
            icon: Icons.edit_outlined,
            title: 'Rename',
            trailing: Text(
              v.name,
              style: type.caption.copyWith(color: c.textMuted),
            ),
            onTap: () => _rename(context, store, v),
          ),
          const Gap(8),
          MergeSemantics(
            child: BullBorderedTile(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Sync in the background', style: type.body),
                        const Gap(2),
                        Text(
                          'Public wallet data only. Its notifications can appear on the lock screen.',
                          style: type.caption.copyWith(color: c.textMuted),
                        ),
                      ],
                    ),
                  ),
                  BullSwitch(
                    value: v.background,
                    onChanged: (_) => store.toggleBackground(v),
                  ),
                ],
              ),
            ),
          ),
          const Gap(16),
          Semantics(header: true, child: Text('Wallets', style: type.subtitle)),
          const Gap(8),
          for (final w in store.walletsOf(v)) ...[
            WalletTile(wallet: w),
            const Gap(8),
          ],
          const Gap(16),
          BullButton.secondary(
            label: 'Delete this view',
            onPressed: () => _delete(context, store, v),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, Store store, MView v) async {
    final controller = TextEditingController(text: v.name);
    final result = await BullBottomSheet.show<String>(
      context: context,
      avoidKeyboard: true,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: Text('Rename view', style: context.bullType.title),
            ),
            const Gap(12),
            BullLabeledTextInput(
              label: 'Name',
              value: v.name,
              controller: controller,
              onChanged: (_) {},
            ),
            const Gap(12),
            Builder(
              builder: (sheet) => BullButton.primary(
                label: 'Rename',
                onPressed: () => Navigator.of(sheet).pop(controller.text),
              ),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (result != null && result.trim().isNotEmpty) {
      store.rename(v, result.trim());
    }
  }

  Future<void> _delete(BuildContext context, Store store, MView v) async {
    final refusal = store.deleteRefusal(v);
    if (refusal != null) {
      await BullBottomSheet.show<void>(
        context: context,
        child: Builder(
          builder: (sheet) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BullAlertCard(title: refusal),
                const Gap(12),
                BullButton.primary(
                  label: 'OK',
                  onPressed: () => Navigator.of(sheet).pop(),
                ),
              ],
            ),
          ),
        ),
      );
      return;
    }
    final ok = await BullBottomSheet.show<bool>(
      context: context,
      child: Builder(
        builder: (sheet) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Delete “${v.name}”? Its wallets stay in the other views that hold them.',
                style: context.bullType.body,
              ),
              const Gap(12),
              BullButton.primary(
                label: 'Delete',
                onPressed: () => Navigator.of(sheet).pop(true),
              ),
              const Gap(8),
              BullButton.secondary(
                label: 'Cancel',
                onPressed: () => Navigator.of(sheet).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true && context.mounted) {
      store.delete(v);
      Navigator.of(context).pop();
    }
  }
}

String _group(int n) => n.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

String unitSummary(int wallets, int seeds) {
  final w = '$wallets wallet${wallets == 1 ? '' : 's'}';
  if (seeds == 0) return w;
  return '$w · $seeds seed${seeds == 1 ? '' : 's'}';
}
