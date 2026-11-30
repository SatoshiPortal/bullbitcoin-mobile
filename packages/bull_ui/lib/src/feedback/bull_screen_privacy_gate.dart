import 'dart:async';

import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Draws a secret only once screen-capture blocking is confirmed.
///
/// [protection] is the screen's `enableScreenPrivacy()` future. Until it
/// completes nothing is drawn; if it reports `false`, the secret stays hidden
/// behind a message and [onRetry], which should call `enableScreenPrivacy()`
/// again.
///
/// That future settles once, so it cannot take back a secret it has already
/// allowed: the OS flag can be cleared later by a call issued for an older
/// state, and the repair can be refused. Both [protectionGranted] and
/// [protectionChanges] carry the permission that can be revoked: the value as
/// it stands when the gate is built, and its updates afterwards. A revocation
/// from either source hides the secret on screen, and only a later confirmed
/// permission draws it again.
///
/// The gate only hides controls: a press released after a revocation still
/// reaches the control it went down on, so an action that hands the secret
/// somewhere else — a clipboard copy, a share sheet — must read the permission
/// again at the moment it acts, typically `screenPrivacyPermitted`, and do
/// nothing when it is `false`.
class BullScreenPrivacyGate extends StatefulWidget {
  const BullScreenPrivacyGate({
    super.key,
    required this.protection,
    required this.protectionGranted,
    required this.unavailableMessage,
    required this.retryLabel,
    required this.onRetry,
    required this.builder,
    this.protectionChanges,
    this.unavailableBuilder,
  });

  final Future<bool> protection;

  /// The capture permission as it stands when this gate is built, typically the
  /// `PrivacyScreen` mixin's `screenPrivacyPermitted`.
  ///
  /// It is required because the stream alone loses whatever settled before the
  /// gate was built: a broadcast feed keeps no history, so a screen whose
  /// acquisition succeeded and was later revoked would be drawn unprotected on
  /// its first frame. `false` hides the secret immediately; a `true` here never
  /// overrides a revocation reported by [protectionChanges].
  final bool protectionGranted;

  /// Live permission updates for a screen that may already be showing its
  /// secret, typically the `PrivacyScreen` mixin's `screenPrivacyChanges`.
  ///
  /// `false` hides the secret until a later `true`. When omitted, only
  /// [protection] and [protectionGranted] decide, which is enough for a screen
  /// that has no live permission to follow.
  final Stream<bool>? protectionChanges;

  final String unavailableMessage;
  final String retryLabel;
  final VoidCallback onRetry;
  final WidgetBuilder builder;

  /// Inline failure content for hosts such as unbounded scrollable sections.
  /// When omitted, the gate shows its full-screen message and retry action.
  final WidgetBuilder? unavailableBuilder;

  @override
  State<BullScreenPrivacyGate> createState() => _BullScreenPrivacyGateState();
}

class _BullScreenPrivacyGateState extends State<BullScreenPrivacyGate> {
  StreamSubscription<bool>? _permission;

  /// The last permission a live update reported, or `null` when none has since
  /// the gate started following the stream.
  bool? _reported;

  @override
  void initState() {
    super.initState();
    _followPermission();
  }

  @override
  void didUpdateWidget(covariant BullScreenPrivacyGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.protectionChanges == widget.protectionChanges) return;
    unawaited(_permission?.cancel());
    _permission = null;
    // A different feed says nothing about the previous one.
    _reported = null;
    _followPermission();
  }

  @override
  void dispose() {
    unawaited(_permission?.cancel());
    _permission = null;
    super.dispose();
  }

  void _followPermission() {
    _permission = widget.protectionChanges?.listen((permitted) {
      if (!mounted || permitted == _reported) return;
      setState(() => _reported = permitted);
    });
  }

  /// Whether the secret may be drawn: the latest permission known.
  ///
  /// A live update is the latest word, because the caller's last build can be
  /// older than it: the future that granted the secret may have completed
  /// without a rebuild, leaving [BullScreenPrivacyGate.protectionGranted] at the
  /// value it had before. Until an update arrives, that value is the latest
  /// word, so a rebuild that hands over a revoked permission hides the secret
  /// on that same frame.
  bool get _permitted => _reported ?? widget.protectionGranted;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: widget.protection,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        // A revocation holds while the future that granted the secret is still
        // in its completed state: it never expires, so the permission has to be
        // able to override it.
        if ((snapshot.data ?? false) && _permitted) {
          return widget.builder(context);
        }
        final unavailable = widget.unavailableBuilder;
        if (unavailable != null) return unavailable(context);
        return Scaffold(
          appBar: AppBar(),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BullText(
                    widget.unavailableMessage,
                    textAlign: .center,
                    style: context.bullType.body
                        .copyWith(fontWeight: FontWeight.w500)
                        .copyWith(color: context.bull.error),
                  ),
                  const Gap(BullSpacing.md),
                  BullButton.secondary(
                    size: BullButtonSize.small,
                    label: widget.retryLabel,
                    onPressed: widget.onRetry,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
