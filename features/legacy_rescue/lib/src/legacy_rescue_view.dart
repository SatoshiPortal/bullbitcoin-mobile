import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';
import 'package:legacy_rescue/generated/l10n/legacy_rescue_localizations.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_state.dart';
import 'package:legacy_rescue/src/domain/usecases/open_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/domain/usecases/release_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/domain/usecases/reveal_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/l10n.dart';
import 'package:legacy_rescue/src/presentation/bloc/legacy_rescue_cubit.dart';
import 'package:legacy_rescue/src/presentation/legacy_rescue_failure_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Language;
import 'package:screen_privacy/screen_privacy.dart';

/// Paints one revealed recovery phrase.
///
/// The composition supplies this from the member that owns the sealed widget.
/// It receives the opaque [LegacyRescuePhrase] and the current [BuildContext],
/// and returns a view that paints the words without exposing them. The host
/// keeps the words out of its own code, its state and the semantics tree.
typedef LegacyRescuePhraseViewer = Widget Function(
  BuildContext context,
  LegacyRescuePhrase phrase,
);

/// The terminal, read-only rescue of a previous install's recovery phrases.
///
/// This is a standalone [MaterialApp]: it mounts before the app's router and
/// never offers a way into the normal flow. All storage access goes through the
/// port the composition supplies, and no phrase reaches this screen's business
/// state in readable form.
class LegacyRescueView extends StatefulWidget {
  const LegacyRescueView({
    super.key,
    required this.rescue,
    required this.phraseViewer,
    required this.onContactSupport,
    this.extraLocalizations = const [],
  });

  final LegacyRescueRepository rescue;

  /// Renders a revealed phrase. The value never reaches this screen's state.
  final LegacyRescuePhraseViewer phraseViewer;

  /// The app's support action, injected into [BullSupportScope].
  final BullContactSupport onContactSupport;

  /// Extra delegates a pre-router mount needs, such as settings strings for
  /// the support sheet.
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  State<LegacyRescueView> createState() => _LegacyRescueViewState();
}

class _LegacyRescueViewState extends State<LegacyRescueView>
    with WidgetsBindingObserver, PrivacyScreen {
  late final LegacyRescueCubit _cubit;
  bool _veiled = false;
  bool _lockRequested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cubit = LegacyRescueCubit(
      open: OpenLegacyRescueUsecase(widget.rescue),
      reveal: RevealLegacyRescueUsecase(widget.rescue),
      release: ReleaseLegacyRescueUsecase(widget.rescue),
    );
    // The bootstrap awaits the probe before mounting this screen, so the app
    // may already have lost the foreground: the notification that would have
    // veiled and locked a mounted screen was dispatched before this observer
    // existed. The current state decides instead, and the first admission waits
    // for the foreground. A test environment that never reported a state is the
    // ordinary foreground.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      _veiled = true;
      // The background state this screen mounts into is already accounted for:
      // there is no session yet to end.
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
        // The veil is on screen before anything is closed: the app switcher
        // must not show a revealed phrase while the session is being ended.
        if (!_veiled) setState(() => _veiled = true);
        if (!_lockRequested) {
          _lockRequested = true;
          unawaited(_cubit.lock());
        }
      case AppLifecycleState.resumed:
        _lockRequested = false;
        if (_veiled) setState(() => _veiled = false);
        // The first admission may have been suspended in its native
        // classification when the lock landed: it is attempted again here,
        // once, in the foreground.
        unawaited(_cubit.resume());
      case AppLifecycleState.detached:
        break;
    }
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
                      key: ValueKey('backup-${state.sessionEpoch}'),
                      state: state,
                      phraseViewer: widget.phraseViewer,
                      ensureProtection: enableScreenPrivacy,
                      protectionGranted: () => screenPrivacyPermitted,
                      protectionChanges: screenPrivacyChanges,
                    ),
                    LegacyRescueStage.unavailable => _UnavailableView(
                      onRetry: () => unawaited(_cubit.retry()),
                    ),
                    LegacyRescueStage.terminal => const _TerminalView(),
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
        LegacyRescueLocalizations.delegate,
        ...extraLocalizations,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: LegacyRescueLocalizations.supportedLocales,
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
      body: const SafeArea(
        child: Column(
          children: [BullFadingLinearProgress(trigger: true), Spacer()],
        ),
      ),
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

  /// Takes OS capture protection for the revealed digits, exactly as a wallet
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
      backgroundColor: colors.background,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(BullSizes.topBar),
        child: BullTopBar(title: loc.rescuePinTitle),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: BullSpacing.page,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Gap(BullSpacing.md),
                      BullText(
                        loc.rescuePinMessage,
                        style: context.bullType.body.copyWith(
                          color: colors.textMuted,
                        ),
                        textAlign: TextAlign.start,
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

class _BackupView extends StatefulWidget {
  const _BackupView({
    super.key,
    required this.state,
    required this.phraseViewer,
    required this.ensureProtection,
    required this.protectionGranted,
    required this.protectionChanges,
  });

  final LegacyRescueState state;
  final LegacyRescuePhraseViewer phraseViewer;
  final Future<bool> Function() ensureProtection;
  final bool Function() protectionGranted;
  final Stream<bool> protectionChanges;

  @override
  State<_BackupView> createState() => _BackupViewState();
}

class _BackupViewState extends State<_BackupView> {
  /// The cards whose phrase has been on screen at least once.
  final Set<int> _shown = {};

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    final backup = widget.state.backup;
    final phrases = backup.phrases;
    final complete = backup.isComplete;
    final mayReinstall = backup.allowsReinstall(phrasesShown: _shown.length);
    final scrollable = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        complete ? 24 : 0,
        16,
        complete ? 24 : 0,
        32,
      ),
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
          if (!complete)
            _WarningPanel(
              title: loc.rescueDoNotUninstallWarningTitle,
              message: loc.rescueDoNotUninstallWarningMessage,
            )
          else if (!mayReinstall)
            _WarningPanel(
              title: loc.rescueDoNotUninstallYetTitle,
              message: loc.rescueDoNotUninstallYetMessage,
            ),
          const Gap(20),
          for (var index = 0; index < phrases.length; index++) ...[
            if (index > 0) const Gap(12),
            _WalletPhraseCard(
              // The session epoch is part of the identity: a card rebuilt
              // after a lock is a new card, so no phrase and no "shown"
              // state survives the session that revealed it.
              key: ValueKey('wallet-${index + 1}-${widget.state.sessionEpoch}'),
              number: index + 1,
              phrase: phrases[index],
              viewer: widget.phraseViewer,
              ensureProtection: widget.ensureProtection,
              protectionGranted: widget.protectionGranted,
              protectionChanges: widget.protectionChanges,
              onShown: () => setState(() => _shown.add(index)),
            ),
          ],
          for (
            var number = phrases.length + 1;
            number <= phrases.length + backup.unreadableWallets;
            number++
          ) ...[
            if (number > 1) const Gap(12),
            _UnreadableWalletCard(
              key: ValueKey('unreadable-wallet-$number'),
              number: number,
            ),
          ],
          if (mayReinstall) ...[
            const Gap(20),
            _WarningPanel(
              key: const Key('legacyRescueReinstallStep'),
              title: loc.rescueReinstallTitle,
              message: loc.rescueReinstallMessage,
            ),
          ],
        ],
      ),
    );
    return BullScaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: complete,
        child: complete
            ? scrollable
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: BullPinnedActions(
                  applyHorizontalPadding: false,
                  child: scrollable,
                  actions: BullSupportButton.big(
                    label: loc.rescueContactSupport,
                    icon: BullIcons.openInNew,
                    bgColor: colors.primary,
                    textColor: colors.onPrimary,
                  ),
                ),
              ),
      ),
    );
  }
}

/// A wallet the store holds whose recovery phrase could not be read.
class _UnreadableWalletCard extends StatelessWidget {
  const _UnreadableWalletCard({super.key, required this.number});

  final int number;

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
              BullIcon(BullIcons.warningAmber, size: 18, color: colors.error),
              const Gap(8),
              BullText(
                loc.rescueWalletNumber(number),
                role: BullTextRole.label,
                fontWeight: FontWeight.w700,
              ),
            ],
          ),
          const Gap(12),
          BullText(
            loc.rescueUnreadableWallet,
            role: BullTextRole.caption,
            color: colors.error,
          ),
        ],
      ),
    );
  }
}

/// One wallet's recovery phrase, closed or revealed.
///
/// Show/hide is local presentation state: opening wallet 1 never touches
/// wallet 2, and the phrase is only painted behind confirmed capture
/// protection.
class _WalletPhraseCard extends StatefulWidget {
  const _WalletPhraseCard({
    super.key,
    required this.number,
    required this.phrase,
    required this.viewer,
    required this.ensureProtection,
    required this.protectionGranted,
    required this.protectionChanges,
    required this.onShown,
  });

  /// 1-based display ordinal. Never an identity.
  final int number;

  /// Reports that the phrase was painted behind confirmed capture protection.
  final VoidCallback onShown;

  final LegacyRescuePhrase phrase;
  final LegacyRescuePhraseViewer viewer;

  final Future<bool> Function() ensureProtection;
  final bool Function() protectionGranted;
  final Stream<bool> protectionChanges;

  @override
  State<_WalletPhraseCard> createState() => _WalletPhraseCardState();
}

class _WalletPhraseCardState extends State<_WalletPhraseCard> {
  bool _revealed = false;
  Future<bool>? _protection;

  void _toggle() {
    if (_revealed) {
      setState(() => _revealed = false);
      return;
    }
    unawaited(_show());
  }

  /// Takes capture protection before the phrase may be painted. The gate below
  /// keeps it hidden until the platform confirmed the protection, and hides it
  /// again if that protection is taken back later.
  Future<void> _show() async {
    final protection = widget.ensureProtection();
    setState(() {
      _revealed = true;
      _protection = protection;
    });
    final bool granted;
    try {
      granted = await protection;
    } on Exception {
      // The gate renders its unavailable message; the phrase stays hidden.
      return;
    }
    if (!mounted) return;
    if (granted && _revealed && widget.phrase.isCurrent) widget.onShown();
    // Rebuild so the gate reads the permission that just settled: it is
    // captured when the gate is built, and the first build happened before the
    // confirmation arrived.
    setState(() {});
  }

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
              BullIcon(
                _revealed ? BullIcons.lockOpen : BullIcons.lock,
                size: 18,
                color: colors.textMuted,
              ),
              const Gap(8),
              BullText(
                loc.rescueWalletNumber(widget.number),
                role: BullTextRole.label,
                fontWeight: FontWeight.w700,
              ),
            ],
          ),
          const Gap(12),
          BullButton.secondary(
            label: _revealed ? loc.rescueHidePhrase : loc.rescueShowPhrase,
            iconData: _revealed ? BullIcons.lock : BullIcons.lockOpen,
            iconFirst: true,
            onPressed: _toggle,
          ),
          if (_revealed) ...[
            const Gap(16),
            BullScreenPrivacyGate(
              protection: _protection ?? Future.value(false),
              protectionGranted: widget.protectionGranted(),
              protectionChanges: widget.protectionChanges,
              unavailableMessage: loc.rescuePrivacyUnavailable,
              retryLabel: loc.rescuePrivacyRetry,
              onRetry: () => unawaited(_show()),
              unavailableBuilder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BullText(
                    loc.rescuePrivacyUnavailable,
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
                      onPressed: () => unawaited(_show()),
                    ),
                  ),
                ],
              ),
              builder: (context) {
                if (!widget.phrase.isCurrent) return const SizedBox.shrink();
                return widget.viewer(context, widget.phrase);
              },
            ),
            if (widget.phrase.hasPassphrase) ...[
              const Gap(16),
              const _PassphraseWarning(),
            ],
          ],
        ],
      ),
    );
  }
}

/// One wallet's passphrase caveat: the exact sentence, never the value and
/// never a copy control.
class _PassphraseWarning extends StatelessWidget {
  const _PassphraseWarning();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        border: Border.all(color: colors.warning),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BullIcon(BullIcons.warningAmber, size: 20, color: colors.warning),
              const Gap(8),
              Expanded(
                child: BullText(
                  loc.rescuePassphraseWarning,
                  role: BullTextRole.caption,
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: BullSupportButton.text(label: loc.rescueContactSupport),
          ),
        ],
      ),
    );
  }
}

/// A read of the previous install's storage that failed: the safety sentences,
/// a retry and the support action. Never a way into the normal app.
class _UnavailableView extends StatelessWidget {
  const _UnavailableView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    return BullScaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: BullPinnedActions(
            applyHorizontalPadding: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Gap(24),
                  _WarningPanel(
                    title: loc.rescueUnavailableTitle,
                    message: loc.rescueUnavailableMessage,
                    header: true,
                  ),
                ],
              ),
            ),
            actions: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BullButton.primary(label: loc.rescueRetry, onPressed: onRetry),
                const Gap(12),
                BullSupportButton.text(label: loc.rescueContactSupport),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown by the startup admission when the previous install's storage could not
/// be classified. Nothing has been read; [onRetry] classifies it again.
class LegacyRescueRetryView extends StatefulWidget {
  const LegacyRescueRetryView({
    super.key,
    required this.onRetry,
    required this.onContactSupport,
    this.extraLocalizations = const [],
  });

  final VoidCallback onRetry;
  final BullContactSupport onContactSupport;
  final List<LocalizationsDelegate<dynamic>> extraLocalizations;

  @override
  State<LegacyRescueRetryView> createState() => _LegacyRescueRetryViewState();
}

class _LegacyRescueRetryViewState extends State<LegacyRescueRetryView> {
  bool _retrying = false;

  void _retry() {
    if (_retrying) return;
    setState(() => _retrying = true);
    widget.onRetry();
  }

  @override
  Widget build(BuildContext context) {
    return _RescueAppShell(
      onContactSupport: widget.onContactSupport,
      extraLocalizations: widget.extraLocalizations,
      child: _retrying
          ? const _LoadingView()
          : _UnavailableView(onRetry: _retry),
    );
  }
}

/// The terminal support-only state: the two approved sentences and the support
/// action, nothing else. No wallet, phrase, retry or removed control.
class _TerminalView extends StatelessWidget {
  const _TerminalView();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.loc;
    return BullScaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: BullPinnedActions(
            applyHorizontalPadding: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Gap(24),
                  _WarningPanel(
                    title: loc.rescueDoNotUninstallWarningTitle,
                    message: loc.rescueDoNotUninstallWarningMessage,
                    header: true,
                  ),
                ],
              ),
            ),
            actions: BullSupportButton.big(
              label: loc.rescueContactSupport,
              icon: BullIcons.openInNew,
              bgColor: colors.primary,
              textColor: colors.onPrimary,
            ),
          ),
        ),
      ),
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
  const _WarningPanel({
    super.key,
    required this.title,
    required this.message,
    this.header = false,
  });

  final String title;
  final String message;

  /// Whether [title] is the screen's heading. The terminal state has no top
  /// bar, so its panel title is the only heading a reader can navigate to.
  final bool header;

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
                Semantics(
                  header: header,
                  child: BullText(
                    title,
                    role: BullTextRole.label,
                    fontWeight: FontWeight.w700,
                  ),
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
