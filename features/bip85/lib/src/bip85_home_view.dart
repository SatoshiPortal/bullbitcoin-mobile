import 'dart:async';

import 'package:bip85/src/presentation/bip85_cubit.dart';
import 'package:bip85/src/presentation/bip85_failure_l10n.dart';
import 'package:bip85/src/presentation/bip85_l10n.dart';
import 'package:bip85/src/presentation/bip85_state.dart';
import 'package:bip85/src/bip85_derivation_widget.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullScreenPrivacyGate, BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_privacy/screen_privacy.dart';

class Bip85HomeView extends StatefulWidget {
  final Bip85EntropyCubit Function() createCubit;

  const Bip85HomeView({super.key, required this.createCubit});

  @override
  State<Bip85HomeView> createState() => _Bip85HomeViewState();
}

class _Bip85HomePageView extends StatelessWidget {
  final bool Function() canCopy;

  const _Bip85HomePageView({required this.canCopy});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<Bip85EntropyCubit, Bip85EntropyState>(
      listenWhen: (p, c) => p.failure != c.failure && c.failure != null,
      listener: (context, state) {
        if (state.failure case final failure?) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
      builder: (context, state) {
        final cubit = context.read<Bip85EntropyCubit>();
        final copy = context.bip85Loc;
        return Bip85Page(
          title: copy.bip85Title,
          onBack: () => Navigator.of(context).maybePop(),
          warning: copy.bip85ExperimentalWarning,
          mnemonicLabel: copy.bip85NextMnemonic,
          hexLabel: copy.bip85NextHex,
          onDeriveMnemonic: () => cubit.deriveNextMnemonic(),
          onDeriveHex: () => cubit.deriveNextHex(),
          loading: state.isLoading,
          derivationCount: state.derivations.length,
          derivationBuilder: (_, index) {
            final item = state.derivations[index];
            return Bip85DerivationWidget(
              key: ValueKey((
                item.derivation.parentFingerprint,
                item.derivation.path,
              )),
              derivation: item.derivation,
              entropy: item.entropy,
              canCopy: canCopy,
              onAliasChanged: cubit.aliasDerivation,
              onDerivationRevoked: cubit.revokeDerivation,
              onDerivationActivated: cubit.activateDerivation,
            );
          },
        );
      },
    );
  }
}

class _Bip85HomeViewState extends State<Bip85HomeView> with PrivacyScreen {
  // The page shows BIP85 children: nothing draws before capture blocking is
  // confirmed, and they stay hidden if the platform refused it.
  late Future<bool> _privacyFuture = enableScreenPrivacy();

  @override
  Widget build(BuildContext context) => BullScreenPrivacyGate(
    unavailableMessage: context.bip85Loc.screenPrivacyUnavailable,
    retryLabel: context.bip85Loc.retry,
    protection: _privacyFuture,
    protectionGranted: screenPrivacyPermitted,
    protectionChanges: screenPrivacyChanges,
    onRetry: () => setState(() {
      _privacyFuture = enableScreenPrivacy();
    }),
    builder: (context) => BlocProvider(
      create: (_) => widget.createCubit()..init(),
      child: _Bip85HomePageView(canCopy: () => screenPrivacyPermitted),
    ),
  );

  @override
  void dispose() {
    unawaited(disableScreenPrivacy());
    super.dispose();
  }
}
