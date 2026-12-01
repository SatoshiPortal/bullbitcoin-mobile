import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Language;
import 'package:primitives/primitives.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:startup/generated/l10n/startup_localizations.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';
import 'package:startup/src/domain/legacy_rescue_state.dart';
import 'package:startup/src/domain/usecases/authorize_legacy_rescue_pin_usecase.dart';
import 'package:startup/src/domain/usecases/inspect_legacy_rescue_usecase.dart';
import 'package:startup/src/domain/usecases/read_legacy_labels_snapshot_usecase.dart';
import 'package:startup/src/domain/usecases/read_legacy_rescue_secret_usecase.dart';
import 'package:startup/src/domain/usecases/release_legacy_rescue_usecase.dart';
import 'package:startup/src/domain/usecases/save_legacy_labels_usecase.dart';
import 'package:startup/src/domain/usecases/verify_legacy_labels_usecase.dart';
import 'package:startup/src/l10n.dart';
import 'package:startup/src/presentation/bloc/legacy_rescue_cubit.dart';
import 'package:startup/src/presentation/legacy_rescue_failure_l10n.dart';

/// Builds the sealed representation of one legacy wallet's stored secret.
///
/// The composition supplies this from the member that owns the sealed widget.
/// It receives the opaque [LegacyRescueSecret], the current [BuildContext] so
/// the sealed widget can use the same localized passphrase label, and the
/// card's `canCopyPassphrase` predicate so the copy action rechecks capture
/// protection when it is delivered rather than when it was built.
///
/// The viewer seals its own secret: the owning widget keeps the words, raw hex
/// and passphrase label out of the semantics tree on its own. The host must not
/// exclude whatever this returns from the semantics tree wholesale, because
/// that would also hide the passphrase's copy action, which is the only way to
/// obtain the passphrase in this view. Only that generic control is exposed to
/// a reader, under the host's localized name.
typedef LegacyRescueSecretViewer = Widget Function(
  BuildContext context,
  LegacyRescueSecret secret,
  bool Function() canCopyPassphrase,
);

/// Runs an explicit labels file action after capture protection was handed
/// back to the platform.
///
/// The save and verify actions open an external file picker, which must not be
/// black to screen recording. Handing the protection back first is only safe
/// once no phrase is on screen, so the screen closes every revealed card before
/// it releases, and the action starts only if the release settled.
typedef _ReleaseProtectionThen = Future<void> Function(
  Future<void> Function() action,
);

/// The terminal, read-only rescue of a previous install's wallets.
///
/// This is a standalone [MaterialApp]: it mounts before the app's router and
/// never offers a way into the normal flow. All storage access goes through
/// the ports the composition supplies, and the screen never holds a secret in
/// its business state.
class LegacyRescueScreen extends StatefulWidget {
  const LegacyRescueScreen({
    super.key,
    required this.rescue,
    required this.labelsSnapshot,
    required this.labelsSave,
    required this.labelsVerify,
    required this.secretViewer,
    required this.onContactSupport,
    this.extraLocalizations = const [],
  });

  final LegacyRescuePort rescue;
  final LegacyLabelsSnapshotPort labelsSnapshot;
  final LegacyLabelsSavePort labelsSave;
  final LegacyLabelsVerifyPort labelsVerify;

  /// Renders a readable secret. The value never reaches this screen's state.
  final LegacyRescueSecretViewer secretViewer;

  /// The app's support action, injected into [BullSupportScope].
  final BullContactSupport onContactSupport;

  /// Extra delegates a pre-router mount needs, such as settings strings for
  /// the support sheet.
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  State<LegacyRescueScreen> createState() => _LegacyRescueScreenState();
}

class _LegacyRescueScreenState extends State<LegacyRescueScreen>
    with WidgetsBindingObserver, PrivacyScreen {
  late final LegacyRescueCubit _cubit;
  bool _veiled = false;
  bool _lockRequested = false;

  /// Bumped whenever capture protection is handed back while secrets are on
  /// screen. Every card watches it and closes its revealed phrase, because a
  /// phrase painted after the OS capture flag is cleared would be recordable.
  int _secretsClosedEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cubit = LegacyRescueCubit(
      inspect: InspectLegacyRescueUsecase(widget.rescue),
      authorizePin: AuthorizeLegacyRescuePinUsecase(widget.rescue),
      readSecret: ReadLegacyRescueSecretUsecase(widget.rescue),
      release: ReleaseLegacyRescueUsecase(widget.rescue),
      readLabelsSnapshot: ReadLegacyLabelsSnapshotUsecase(
        widget.labelsSnapshot,
      ),
      saveLabels: SaveLegacyLabelsUsecase(widget.labelsSave),
      verifyLabels: VerifyLegacyLabelsUsecase(widget.labelsVerify),
    );
    // The bootstrap awaits directories and logging before mounting this screen,
    // so the app may already have lost the foreground: the notification that
    // would have veiled and locked a mounted screen was dispatched before this
    // observer existed. The current state decides instead, and the first
    // admission waits for the foreground. A test environment that never
    // reported a state is the ordinary foreground.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      _veiled = true;
      // The background state this screen mounts into is already accounted for:
      // there is no admission or grant yet to end.
      _lockRequested = true;
    } else {
      unawaited(_cubit.start());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final release = _cubit.revoke();
    _cubit.close();
    unawaited(release);
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        // The veil is on screen before anything is revoked: the app switcher
        // must not show an opened region while the session is being ended.
        if (!_veiled) setState(() => _veiled = true);
        if (!_lockRequested) {
          _lockRequested = true;
          unawaited(_cubit.lock());
        }
      case AppLifecycleState.resumed:
        _lockRequested = false;
        if (_veiled) setState(() => _veiled = false);
        // The first admission may have been suspended in its native
        // classification when the lock landed: it was revoked there, and it is
        // admitted again here, once.
        unawaited(_cubit.resume());
        // A store without a PIN resumes the same backup view: its labels
        // snapshot must be captured again before any proof counts, because the
        // one preserved by the lock belongs to the hidden session.
        unawaited(_cubit.recaptureLabels());
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Hands capture protection back, closes every revealed phrase, and only then
  /// starts [action].
  ///
  /// The OS capture flag is process-wide, so leaving it set while a file picker
  /// runs turns that picker black to screen recording. Clearing it while a
  /// phrase is still painted would expose that frame instead, so the cards close
  /// and the frame that paints the closed cards must finish before the release:
  /// the flag is only handed back once nothing secret is on screen. The next
  /// reveal takes the protection back through [enableScreenPrivacy]. A release
  /// that throws leaves [action] unstarted: the protection state is unknown, and
  /// an unknown state is not a reason to open an external picker.
  Future<void> _releaseProtectionThen(Future<void> Function() action) async {
    if (!mounted) return;
    setState(() => _secretsClosedEpoch++);
    // `endOfFrame` resolves after the frame built from this `setState` has been
    // laid out, painted and submitted: the closed cards are what the platform
    // holds when the capture flag is cleared, never the phrase's last frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    try {
      await disableScreenPrivacy();
    } on Exception {
      return;
    }
    if (!mounted) return;
    await action();
  }

  @override
  Widget build(BuildContext context) {
    return _RescueAppShell(
      onContactSupport: widget.onContactSupport,
      extraLocalizations: widget.extraLocalizations,
      child: Stack(
        children: [
          ExcludeSemantics(
            excluding: _veiled,
            child: IgnorePointer(
              ignoring: _veiled,
              child: BlocProvider.value(
                value: _cubit,
                child: BlocBuilder<LegacyRescueCubit, LegacyRescueState>(
                  builder: (context, state) => switch (state.stage) {
                    LegacyRescueStage.admitting => const _LoadingView(),
                    LegacyRescueStage.pinGate => _PinGateView(
                      // A new session resets the entered digits and the
                      // visibility they were left in.
                      key: ValueKey('pin-gate-${state.sessionEpoch}'),
                      state: state,
                      ensureProtection: enableScreenPrivacy,
                      protectionGranted: () => screenPrivacyPermitted,
                      protectionChanges: screenPrivacyChanges,
                    ),
                    LegacyRescueStage.backup => _BackupView(
                      state: state,
                      ensureProtection: enableScreenPrivacy,
                      protectionGranted: () => screenPrivacyPermitted,
                      protectionChanges: screenPrivacyChanges,
                      releaseProtection: _releaseProtectionThen,
                      secretsClosedEpoch: _secretsClosedEpoch,
                      secretViewer: widget.secretViewer,
                    ),
                    LegacyRescueStage.terminal => _TerminalView(state: state),
                  },
                ),
              ),
            ),
          ),
          if (_veiled)
            const Positioned.fill(
              child: _RescueVeil(key: Key('legacyRescueVeil')),
            ),
        ],
      ),
    );
  }
}

/// The standalone rescue application shell: its own [MaterialApp], its own
/// locale, the injected support action and a terminal [PopScope].
///
/// It is shared by the storage-backed rescue and the directory-independent
/// terminal screen, so both keep the same safety copy, support action and
/// Back behaviour without either of them relying on the app's router.
class _RescueAppShell extends StatelessWidget {
  const _RescueAppShell({
    required this.onContactSupport,
    required this.child,
    this.extraLocalizations = const [],
  });

  final BullContactSupport onContactSupport;
  final Widget child;
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  Widget build(BuildContext context) {
    final platform = PlatformDispatcher.instance.locale;
    final language = Language.fromLocaleTags(
      languageCode: platform.languageCode,
      countryCode: platform.countryCode,
      scriptCode: platform.scriptCode,
    );
    final locale = Locale.fromSubtags(
      languageCode: language.languageCode,
      scriptCode: language.scriptCode,
      countryCode: language.countryCode,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(AppThemeType.dark),
      locale: locale,
      localizationsDelegates: [
        StartupLocalizations.delegate,
        ...extraLocalizations,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: StartupLocalizations.supportedLocales,
      home: BullSupportScope(
        onContactSupport: onContactSupport,
        child: Builder(
          builder: (context) => PopScope(
            key: const Key('legacyRescuePopScope'),
            // Terminal: Back and the OS back gesture never leave the rescue
            // for the normal app.
            canPop: false,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The rescue's terminal screen when a directory it needs cannot be resolved.
///
/// The rescue branch must never fall back to the generic init error screen:
/// that screen's backup section tells the user to reinstall, which is the one
/// action this cohort's data cannot survive. This screen keeps the same safety
/// copy as a store-level terminal state, offers support, and retries the
/// directory resolution, without reading anything it does not have.
class LegacyRescueUnavailableScreen extends StatelessWidget {
  const LegacyRescueUnavailableScreen({
    super.key,
    required this.onRetry,
    required this.onContactSupport,
    this.extraLocalizations = const [],
  });

  final VoidCallback onRetry;
  final BullContactSupport onContactSupport;
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  Widget build(BuildContext context) {
    return _RescueAppShell(
      onContactSupport: onContactSupport,
      extraLocalizations: extraLocalizations,
      child: Builder(
        builder: (context) {
          final loc = context.loc;
          return _TerminalPanel(
            title: loc.rescueUnreadableTitle,
            message: loc.rescueUnreadableMessage,
            onRetry: onRetry,
          );
        },
      ),
    );
  }
}

class _RescueVeil extends StatelessWidget {
  const _RescueVeil({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: context.bull.background);
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: const SafeArea(child: Center(child: BullLoader.large())),
    );
  }
}

class _PinGateView extends StatefulWidget {
  const _PinGateView({
    super.key,
    required this.state,
    required this.ensureProtection,
    required this.protectionGranted,
    required this.protectionChanges,
  });

  final LegacyRescueState state;

  /// Takes OS capture protection for the revealed digits, exactly as a seed
  /// card does before it paints a phrase.
  final Future<bool> Function() ensureProtection;
  final bool Function() protectionGranted;
  final Stream<bool> protectionChanges;

  @override
  State<_PinGateView> createState() => _PinGateViewState();
}

class _PinGateViewState extends State<_PinGateView> {
  /// The entered digits. They live only in this widget, are cleared as soon as
  /// they are submitted, and never reach the cubit's state or a log.
  String _pin = '';
  bool _obscurePin = true;

  /// Whether the user asked to see the digits. The field then renders through
  /// [BullScreenPrivacyGate] and stays hidden until protection is confirmed.
  bool _revealRequested = false;
  Future<bool>? _protection;

  @override
  void dispose() {
    _pin = '';
    super.dispose();
  }

  void _onDigit(int digit) {
    if (_pin.length >= 8 || widget.state.pinChecking) return;
    setState(() => _pin = '$_pin$digit');
  }

  void _onBackspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    final pin = _pin;
    if (pin.length < 4) return;
    setState(() => _pin = '');
    await context.read<LegacyRescueCubit>().submitPin(pin);
  }

  Future<void> _toggleObscure() async {
    if (!_obscurePin) {
      setState(() => _obscurePin = true);
      return;
    }
    await _reveal();
  }

  /// Takes capture protection before the digits may be painted.
  ///
  /// The digits stay obscured until the platform confirmed the protection, and
  /// the field is then rendered through [BullScreenPrivacyGate], which hides it
  /// again if that protection is taken back later.
  Future<void> _reveal() async {
    final protection = widget.ensureProtection();
    setState(() {
      _revealRequested = true;
      _protection = protection;
    });
    final granted = await _granted(protection);
    if (!mounted) return;
    setState(() => _obscurePin = !granted);
  }

  Future<bool> _granted(Future<bool> protection) async {
    try {
      return await protection;
    } on Exception {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    final state = widget.state;
    final failure = state.pinFailure;
    return BullScaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: loc.rescuePinTitle),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Gap(30),
                      BullText(
                        loc.rescuePinMessage,
                        role: BullTextRole.subtitle,
                        fontWeight: FontWeight.w500,
                        textAlign: TextAlign.center,
                      ),
                      const Gap(30),
                      Builder(
                        builder: (context) {
                          final dots = BullPinDots(
                            value: _pin,
                            obscure: _obscurePin,
                            showLabel: loc.rescuePinShow,
                            hideLabel: loc.rescuePinHide,
                            semanticLabel: loc.rescuePinSemantics,
                            onToggleObscure: () => unawaited(_toggleObscure()),
                          );
                          if (!_revealRequested) return dots;
                          return BullScreenPrivacyGate(
                            protection: _protection ?? Future.value(false),
                            protectionGranted: widget.protectionGranted(),
                            protectionChanges: widget.protectionChanges,
                            unavailableMessage:
                                loc.rescuePinProtectionUnavailable,
                            retryLabel: loc.rescuePrivacyRetry,
                            onRetry: () => unawaited(_reveal()),
                            unavailableBuilder: (context) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                BullText(
                                  loc.rescuePinProtectionUnavailable,
                                  role: BullTextRole.caption,
                                  textAlign: TextAlign.center,
                                  color: colors.error,
                                ),
                                const Gap(8),
                                Align(
                                  alignment: Alignment.center,
                                  child: BullButton.secondary(
                                    size: BullButtonSize.small,
                                    label: loc.rescuePrivacyRetry,
                                    onPressed: () => unawaited(_reveal()),
                                  ),
                                ),
                              ],
                            ),
                            builder: (_) => dots,
                          );
                        },
                      ),
                      if (failure != null) ...[
                        const Gap(16),
                        Semantics(
                          liveRegion: true,
                          child: BullText(
                            failure.toTranslated(context),
                            role: BullTextRole.caption,
                            textAlign: TextAlign.center,
                            color: failure is LegacyRescuePinLockedFailure
                                ? colors.warning
                                : colors.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: BullPinPad(
                scrambleHint: loc.rescuePinScrambleHint,
                enabled: !state.pinChecking,
                onDigit: _onDigit,
                onBackspace: _onBackspace,
              ),
            ),
            const Gap(16),
            BullSupportButton.text(label: loc.rescuePinForgot),
            const Gap(16),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: BullButton.primary(
            label: loc.rescueUnlock,
            loading: state.pinChecking,
            onPressed: _pin.length >= 4 && !state.pinChecking
                ? () => unawaited(_submit())
                : null,
          ),
        ),
      ),
    );
  }
}

class _BackupView extends StatelessWidget {
  const _BackupView({
    required this.state,
    required this.ensureProtection,
    required this.protectionGranted,
    required this.protectionChanges,
    required this.releaseProtection,
    required this.secretsClosedEpoch,
    required this.secretViewer,
  });

  final LegacyRescueState state;
  final Future<bool> Function() ensureProtection;
  final bool Function() protectionGranted;
  final Stream<bool> protectionChanges;
  final _ReleaseProtectionThen releaseProtection;

  /// Changes whenever the screen hands capture protection back: a revealed
  /// phrase must close with it.
  final int secretsClosedEpoch;
  final LegacyRescueSecretViewer secretViewer;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    final cubit = context.read<LegacyRescueCubit>();
    final attestationHint = switch ((
      state.anyBytesOnlyWallet,
      state.anyWalletUnreadable,
    )) {
      (true, _) => loc.rescueBytesOnlyWalletHint,
      (_, true) => loc.rescueUnreadableWalletHint,
      _ => loc.rescueOpenAllHint,
    };
    final attestationWarning =
        state.anyBytesOnlyWallet || state.anyWalletUnreadable;
    return BullScaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: BullText(
                  loc.rescueTitle,
                  role: BullTextRole.subtitle,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Gap(8),
              BullText(
                loc.rescueIntro,
                role: BullTextRole.body,
                color: colors.textMuted,
              ),
              const Gap(16),
              _WarningPanel(
                title: loc.rescueDoNotUninstallYetTitle,
                message: loc.rescueDoNotUninstallYetMessage,
              ),
              const Gap(12),
              Align(
                alignment: Alignment.centerLeft,
                child: BullButton.secondary(
                  size: BullButtonSize.small,
                  compact: true,
                  label: loc.rescueCheckStorageAgain,
                  iconData: BullIcons.sync,
                  iconFirst: true,
                  onPressed: () => unawaited(cubit.checkStorageAgain()),
                ),
              ),
              if (state.storageRechecked) ...[
                const Gap(8),
                BullText(
                  loc.rescueStorageRechecked,
                  role: BullTextRole.caption,
                  color: colors.textMuted,
                ),
              ],
              const Gap(24),
              for (var index = 0; index < state.wallets.length; index++) ...[
                _WalletSecretCard(
                  key: ValueKey(
                    'wallet-${state.wallets[index].id}-${state.sessionEpoch}',
                  ),
                  wallet: state.wallets[index],
                  ensureProtection: ensureProtection,
                  protectionGranted: protectionGranted,
                  protectionChanges: protectionChanges,
                  secretsClosedEpoch: secretsClosedEpoch,
                  secretViewer: secretViewer,
                  onRendered: () =>
                      cubit.markWalletOpened(state.wallets[index].id),
                ),
                if (index < state.wallets.length - 1) const Gap(12),
              ],
              const Gap(16),
              MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BullCheckbox(
                      checked: state.attested,
                      disabled: !state.attestationAvailable,
                      onChanged: state.attestationAvailable
                          ? cubit.setAttested
                          : null,
                    ),
                    const Gap(8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: BullText(
                          loc.rescueAttestation,
                          role: BullTextRole.body,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!state.attestationAvailable) ...[
                const Gap(8),
                Semantics(
                  liveRegion: true,
                  child: BullText(
                    attestationHint,
                    role: BullTextRole.caption,
                    color: attestationWarning
                        ? colors.warning
                        : colors.textMuted,
                  ),
                ),
              ],
              const Gap(24),
              Divider(color: colors.border),
              const Gap(24),
              _LabelsPanel(state: state, releaseProtection: releaseProtection),
              if (state.nextStepsUnlocked) ...[
                const Gap(24),
                _NextStepsPanel(labelCount: state.labelCount ?? 0),
              ],
              const Gap(24),
              Center(
                child: BullSupportButton.text(label: loc.rescueContactSupport),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LabelsPanel extends StatelessWidget {
  const _LabelsPanel({required this.state, required this.releaseProtection});

  final LegacyRescueState state;
  final _ReleaseProtectionThen releaseProtection;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    final cubit = context.read<LegacyRescueCubit>();
    final count = state.labelCount;
    final failure = state.labelsFailure;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              BullIcon(
                BullIcons.receiptLong,
                size: 20,
                color: colors.textMuted,
              ),
              const Gap(8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: BullText(
                    loc.rescueLabelsTitle,
                    role: BullTextRole.subtitle,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const Gap(8),
          // A capture in flight decides which branch is true, so it is shown
          // first: the count, the no-file guidance and the export actions all
          // describe an answer that may still change.
          if (state.labelsLoading)
            const Align(
              alignment: Alignment.centerLeft,
              child: BullLoader.small(),
            )
          else if (count == null) ...[
            BullText(
              (failure ?? const LegacyRescueLabelsSnapshotUnavailableFailure())
                  .toTranslated(context),
              role: BullTextRole.body,
              color: colors.error,
            ),
          ] else if (count == 0) ...[
            BullText(loc.rescueNoLabelsMessage, role: BullTextRole.body),
            const Gap(4),
            BullText(
              loc.rescueNoLabelsContinue,
              role: BullTextRole.caption,
              color: colors.textMuted,
            ),
          ] else ...[
            BullText(loc.rescueLabelsCount(count), role: BullTextRole.body),
            const Gap(4),
            BullText(
              loc.rescueLabelsAnnotationsOnly,
              role: BullTextRole.caption,
              color: colors.textMuted,
            ),
            const Gap(16),
            BullButton.secondary(
              label: loc.rescueSaveLabels,
              iconData: Icons.file_download_outlined,
              iconFirst: true,
              loading: state.labelsSaving,
              onPressed: state.labelsSaving || state.labelsVerifying
                  ? null
                  : () => unawaited(releaseProtection(cubit.saveLabels)),
            ),
            if (state.labelsSaved) ...[
              const Gap(8),
              BullText(
                loc.rescueLabelsSaved,
                role: BullTextRole.caption,
                color: colors.textMuted,
              ),
              const Gap(12),
              BullButton.secondary(
                label: loc.rescueVerifySavedLabels,
                iconData: Icons.fact_check_outlined,
                iconFirst: true,
                loading: state.labelsVerifying,
                onPressed: state.labelsSaving || state.labelsVerifying
                    ? null
                    : () => unawaited(releaseProtection(cubit.verifyLabels)),
              ),
              const Gap(8),
              BullText(
                loc.rescueVerifySavedLabelsHint,
                role: BullTextRole.caption,
                color: colors.textMuted,
              ),
            ],
            // A cancelled or failed picker drops the saved proof, so the
            // reason is rendered outside that branch: it explains what to
            // repeat even when no file was produced.
            if (failure case final failure?) ...[
              const Gap(8),
              Semantics(
                liveRegion: true,
                child: BullText(
                  failure.toTranslated(context),
                  role: BullTextRole.caption,
                  color: colors.error,
                ),
              ),
            ],
            if (state.labelsVerified) ...[
              const Gap(8),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BullIcon(
                      BullIcons.checkCircle,
                      size: 18,
                      color: colors.success,
                    ),
                    const Gap(8),
                    Expanded(
                      child: BullText(
                        loc.rescueLabelsVerified,
                        role: BullTextRole.caption,
                        color: colors.success,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _WalletSecretCard extends StatefulWidget {
  const _WalletSecretCard({
    super.key,
    required this.wallet,
    required this.ensureProtection,
    required this.protectionGranted,
    required this.protectionChanges,
    required this.secretsClosedEpoch,
    required this.secretViewer,
    required this.onRendered,
  });

  final LegacyRescueWalletState wallet;
  final Future<bool> Function() ensureProtection;
  final bool Function() protectionGranted;
  final Stream<bool> protectionChanges;

  /// Changes when the screen hands capture protection back: nothing secret may
  /// stay painted once the OS capture flag is cleared.
  final int secretsClosedEpoch;
  final LegacyRescueSecretViewer secretViewer;

  /// Reports that this wallet's sealed viewer rendered. Hiding it afterwards
  /// does not revoke the opening.
  final VoidCallback onRendered;

  @override
  State<_WalletSecretCard> createState() => _WalletSecretCardState();
}

class _WalletSecretCardState extends State<_WalletSecretCard> {
  bool _revealed = false;
  bool _loading = false;
  LegacyRescueSecret? _secret;
  LegacyRescueFailure? _failure;
  Future<bool>? _protection;

  /// The handle whose sealed viewer actually mounted in this reveal. The
  /// card's success row is backup evidence, so it appears only while this is
  /// the current handle; a refused protection, a failed read, a pending load,
  /// a hidden card or an unmounted viewer never shows it.
  LegacyRescueSecret? _rendered;

  /// Bumped on every hide, unreadable update and dispose. A protection
  /// acquisition or a native read that settles afterwards must neither paint
  /// the old handle nor report the wallet as opened.
  int _generation = 0;

  @override
  void dispose() {
    _generation++;
    _secret = null;
    _rendered = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(_WalletSecretCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A wallet that could be read before and cannot now must not keep its
    // sealed viewer, or the value behind it, anywhere on screen or in state.
    if (widget.wallet.isUnreadable && !oldWidget.wallet.isUnreadable) {
      _close();
    }
    // The screen handed capture protection back: the phrase closes with it, and
    // the next reveal acquires protection again before it paints.
    if (widget.secretsClosedEpoch != oldWidget.secretsClosedEpoch) {
      _close();
    }
  }

  /// Drops the displayed phrase and every pending read that could paint one.
  void _close() {
    _generation++;
    _revealed = false;
    _loading = false;
    _secret = null;
    _rendered = null;
    _failure = null;
  }

  void _toggle() {
    if (_revealed) {
      _generation++;
      setState(_close);
      return;
    }
    unawaited(_open());
  }

  /// The sealed viewer mounted with this handle: only now is the phrase
  /// actually on screen, so only now may the card claim it was loaded.
  void _onRendered(LegacyRescueSecret secret) {
    if (!mounted || !_revealed || !identical(secret, _secret)) return;
    setState(() => _rendered = secret);
    widget.onRendered();
  }

  /// The sealed viewer left the tree, so nothing proves the phrase is still
  /// displayed: a revoked permission takes the success row away with it.
  void _onDismissed(LegacyRescueSecret secret) {
    if (!identical(_rendered, secret)) return;
    _rendered = null;
    if (!mounted || !_revealed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rendered == null) setState(() {});
    });
  }

  Future<bool> _acquireProtection() async {
    final future = widget.ensureProtection();
    setState(() {
      _protection = future;
    });
    try {
      return await future;
    } on Exception {
      return false;
    }
  }

  Future<void> _open() async {
    final generation = ++_generation;
    // The session this reveal belongs to is the one on screen when the user
    // asked for it, captured before the capture-protection wait: a lock can
    // land during that wait, and its read must then never reach the adapter
    // with the newer session.
    final cubit = context.read<LegacyRescueCubit>();
    final epoch = cubit.sessionEpoch;
    setState(() {
      _revealed = true;
      _loading = true;
      _secret = null;
      _rendered = null;
      _failure = null;
    });
    final granted = await _acquireProtection();
    if (!mounted || generation != _generation || !_revealed) return;
    if (!granted) {
      setState(() => _loading = false);
      return;
    }
    // Rebuild so the gate sees the permission it just acquired.
    setState(() {});
    final result = await cubit.readWalletSecret(
      widget.wallet.wallet,
      expectedEpoch: epoch,
    );
    if (!mounted || generation != _generation || !_revealed) return;
    switch (result) {
      case Ok(:final value):
        setState(() {
          _secret = value;
          _loading = false;
        });
      case Err(:final failure):
        setState(() {
          _failure = failure;
          _loading = false;
        });
    }
  }

  /// Retries an unreadable wallet. The read renders nothing, so it does not
  /// need capture protection: a recovered wallet stays closed and must be
  /// opened itself before the attestation becomes available.
  Future<void> _recheck() async {
    final result = await context.read<LegacyRescueCubit>().readWalletSecret(
      widget.wallet.wallet,
    );
    if (!mounted) return;
    if (result case Err()) {
      // The wallet stays unreadable; its card already explains why and offers
      // support. A recovered wallet becomes closed again through the cubit.
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    final wallet = widget.wallet;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              BullIcon(
                wallet.isUnreadable ? BullIcons.errorOutline : BullIcons.lock,
                size: 18,
                color: wallet.isUnreadable ? colors.warning : colors.textMuted,
              ),
              const Gap(8),
              BullText(
                loc.rescueWalletNumber(wallet.number),
                role: BullTextRole.label,
                fontWeight: FontWeight.w700,
              ),
            ],
          ),
          if (wallet.isBytesOnly && !wallet.isUnreadable) ...[
            const Gap(12),
            BullText(
              loc.rescueWalletBytesOnlyTitle,
              role: BullTextRole.label,
              fontWeight: FontWeight.w700,
              color: colors.warning,
            ),
            const Gap(4),
            BullText(
              loc.rescueWalletBytesOnlyMessage,
              role: BullTextRole.caption,
              color: colors.textMuted,
            ),
            const Gap(12),
            BullSupportButton.text(label: loc.rescueWalletSupport),
          ],
          if (wallet.isUnreadable) ...[
            const Gap(12),
            BullText(
              loc.rescueWalletUnreadableTitle,
              role: BullTextRole.label,
              fontWeight: FontWeight.w700,
              color: colors.warning,
            ),
            const Gap(4),
            BullText(
              loc.rescueWalletUnreadableMessage,
              role: BullTextRole.caption,
              color: colors.textMuted,
            ),
            const Gap(12),
            BullSupportButton.text(label: loc.rescueWalletSupport),
            const Gap(4),
            BullButton.secondary(
              label: loc.rescueWalletRetry,
              iconData: BullIcons.sync,
              iconFirst: true,
              onPressed: () => unawaited(_recheck()),
            ),
          ] else ...[
            const Gap(16),
            BullButton.secondary(
              label: _revealed ? loc.rescueHideSecret : loc.rescueShowSecret,
              iconData: _revealed ? BullIcons.lock : BullIcons.lockOpen,
              iconFirst: true,
              onPressed: _toggle,
            ),
            if (_revealed) ...[
              const Gap(16),
              BullText(
                loc.rescueRecoveryPhrase,
                role: BullTextRole.caption,
                color: colors.textMuted,
              ),
              const Gap(8),
              BullScreenPrivacyGate(
                protection: _protection ?? Future.value(false),
                protectionGranted: widget.protectionGranted(),
                protectionChanges: widget.protectionChanges,
                unavailableMessage: loc.rescuePrivacyUnavailable,
                retryLabel: loc.rescuePrivacyRetry,
                onRetry: () => unawaited(_open()),
                unavailableBuilder: (context) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BullText(
                      loc.rescuePrivacyUnavailable,
                      role: BullTextRole.caption,
                      color: colors.error,
                    ),
                    const Gap(8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: BullButton.secondary(
                        size: BullButtonSize.small,
                        label: loc.rescuePrivacyRetry,
                        onPressed: () => unawaited(_open()),
                      ),
                    ),
                  ],
                ),
                builder: (context) {
                  final secret = _secret;
                  if (secret != null) {
                    return _SealedSecretViewer(
                      secret: secret,
                      viewer: widget.secretViewer,
                      canCopyPassphrase: widget.protectionGranted,
                      onRendered: _onRendered,
                      onDismissed: _onDismissed,
                    );
                  }
                  if (_failure case final failure?) {
                    return BullText(
                      failure.toTranslated(context),
                      role: BullTextRole.caption,
                      color: colors.error,
                    );
                  }
                  if (_loading) return const BullLoader.small();
                  return const SizedBox.shrink();
                },
              ),
              if (_rendered != null && identical(_rendered, _secret)) ...[
                const Gap(12),
                Row(
                  children: [
                    BullIcon(
                      BullIcons.checkCircle,
                      size: 16,
                      color: colors.success,
                    ),
                    const Gap(6),
                    BullText(
                      loc.rescueLoadedFromOldStore,
                      role: BullTextRole.caption,
                      color: colors.success,
                    ),
                  ],
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class _SealedSecretViewer extends StatefulWidget {
  const _SealedSecretViewer({
    required this.secret,
    required this.viewer,
    required this.canCopyPassphrase,
    required this.onRendered,
    required this.onDismissed,
  });

  final LegacyRescueSecret secret;
  final LegacyRescueSecretViewer viewer;

  /// The card's live capture-protection permission, handed to the viewer
  /// unchanged: the passphrase copy rechecks it when a tap is delivered, so a
  /// revocation that lands without a rebuild still copies nothing.
  final bool Function() canCopyPassphrase;
  final void Function(LegacyRescueSecret secret) onRendered;

  /// Reports that this viewer left the tree for any reason: hidden, revoked or
  /// replaced. The mounted viewer is the only proof the phrase is displayed.
  final void Function(LegacyRescueSecret secret) onDismissed;

  @override
  State<_SealedSecretViewer> createState() => _SealedSecretViewerState();
}

class _SealedSecretViewerState extends State<_SealedSecretViewer> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.secret.isCurrent) widget.onRendered(widget.secret);
    });
  }

  @override
  void dispose() {
    widget.onDismissed(widget.secret);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The sealed viewer keeps the secret itself out of the semantics tree, and
    // its copy action reachable. Wrapping it here would hide that action too.
    return widget.viewer(context, widget.secret, widget.canCopyPassphrase);
  }
}

class _TerminalView extends StatelessWidget {
  const _TerminalView({required this.state});

  final LegacyRescueState state;

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final ambiguous = state.terminal == LegacyRescueTerminal.ambiguous;
    return _TerminalPanel(
      title: ambiguous ? loc.rescueAmbiguousTitle : loc.rescueUnreadableTitle,
      message: ambiguous
          ? loc.rescueAmbiguousMessage
          : loc.rescueUnreadableMessage,
      onRetry: () =>
          unawaited(context.read<LegacyRescueCubit>().checkStorageAgain()),
      rechecked: state.storageRechecked,
    );
  }
}

/// The terminal safety presentation: what could not be read, the do-not-
/// uninstall warning, support and a retry.
///
/// It reads no state and depends on no store, so the same copy is used by a
/// store-level terminal classification and by a rescue whose directories could
/// not be resolved.
class _TerminalPanel extends StatelessWidget {
  const _TerminalPanel({
    required this.title,
    required this.message,
    required this.onRetry,
    this.rechecked = false,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final bool rechecked;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    return BullScaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: SvgPicture.asset(
                  'assets/misc/undraw_forgot-password.svg',
                  height: 120,
                  fit: BoxFit.contain,
                  placeholderBuilder: (_) => const SizedBox(height: 120),
                ),
              ),
              const Gap(16),
              Semantics(
                header: true,
                child: BullText(
                  title,
                  role: BullTextRole.subtitle,
                  fontWeight: FontWeight.bold,
                  textAlign: TextAlign.center,
                ),
              ),
              const Gap(8),
              BullText(
                message,
                role: BullTextRole.body,
                textAlign: TextAlign.center,
              ),
              const Gap(16),
              _WarningPanel(
                title: loc.rescueDoNotUninstallWarningTitle,
                message: loc.rescueDoNotUninstallWarningMessage,
              ),
              const Gap(24),
              BullSupportButton.big(
                label: loc.rescueContactSupport,
                icon: Icons.open_in_new,
                bgColor: colors.primary,
                textColor: colors.onPrimary,
              ),
              const Gap(12),
              BullButton.secondary(
                label: loc.rescueCheckStorageAgain,
                iconData: BullIcons.sync,
                iconFirst: true,
                onPressed: onRetry,
              ),
              if (rechecked) ...[
                const Gap(12),
                Semantics(
                  liveRegion: true,
                  child: BullText(
                    loc.rescueStorageStillUnreadable,
                    role: BullTextRole.caption,
                    color: colors.textMuted,
                  ),
                ),
              ],
              const Gap(24),
              BullText(
                loc.rescueNothingChangesNotice,
                role: BullTextRole.caption,
                color: colors.textMuted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NextStepsPanel extends StatelessWidget {
  const _NextStepsPanel({required this.labelCount});

  final int labelCount;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              BullIcon(BullIcons.checkCircle, size: 20, color: colors.success),
              const Gap(8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: BullText(
                    loc.rescueNextStepsTitle,
                    role: BullTextRole.subtitle,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const Gap(12),
          _Step(number: '1', text: loc.rescueNextStepUninstall),
          const Gap(8),
          _Step(number: '2', text: loc.rescueNextStepRecover),
          const Gap(8),
          _Step(
            number: '3',
            text: labelCount == 0
                ? loc.rescueNextStepNoLabels
                : loc.rescueNextStepImportLabels,
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: BullText(
            number,
            role: BullTextRole.label,
            fontWeight: FontWeight.w700,
            color: colors.textMuted,
          ),
        ),
        const Gap(8),
        Expanded(child: BullText(text, role: BullTextRole.body)),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        border: Border.all(color: colors.border),
      ),
      child: child,
    );
  }
}

class _WarningPanel extends StatelessWidget {
  const _WarningPanel({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        border: Border.all(color: colors.warning),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullIcon(BullIcons.warningAmber, size: 20, color: colors.warning),
          const Gap(8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullText(
                  title,
                  role: BullTextRole.label,
                  fontWeight: FontWeight.w700,
                ),
                const Gap(4),
                BullText(message, role: BullTextRole.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
