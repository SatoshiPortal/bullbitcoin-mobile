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
/// state, and the repair can be refused. Pass [protectionChanges] — the screen's
/// live permission — and a secret on screen is hidden the moment protection is
/// revoked, until a later confirmed permission allows it again.
class BullScreenPrivacyGate extends StatefulWidget {
  const BullScreenPrivacyGate({
    super.key,
    required this.protection,
    required this.unavailableMessage,
    required this.retryLabel,
    required this.onRetry,
    required this.builder,
    this.protectionChanges,
    this.unavailableBuilder,
  });

  final Future<bool> protection;

  /// Live permission updates for a screen that may already be showing its
  /// secret, typically the `PrivacyScreen` mixin's `screenPrivacyChanges`.
  ///
  /// `false` hides the secret until a later `true`. When omitted, only
  /// [protection] decides, which is enough for a screen whose first answer
  /// cannot change underneath it.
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
  bool? _permitted;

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
    _permitted = null;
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
      if (!mounted || permitted == _permitted) return;
      setState(() => _permitted = permitted);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: widget.protection,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        // A revocation holds while the future that granted the secret is still
        // in its completed state: it never expires, so the live permission has
        // to be able to override it.
        if ((snapshot.data ?? false) && _permitted != false) {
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
