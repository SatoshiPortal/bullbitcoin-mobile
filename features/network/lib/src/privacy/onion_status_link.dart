import 'dart:async';

import 'package:bull_tor/tor.dart' show TorTransport;
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show ElectrumUrlParser;
import 'package:material_ui/material_ui.dart'
    show AlignmentDirectional, Icons, InkWell, ModalRoute, Size, TextButton;
import 'package:mempool/mempool.dart' show MempoolServer;

import '../network_l10n.dart';
import 'onion_setup.dart';

/// The status associated with the staged setup, not a global Tor switch.
final class OnionStatusLink extends StatelessWidget {
  final OnionSetup setup;
  final Future<void> Function(BuildContext) showTorSettings;

  const OnionStatusLink({
    super.key,
    required this.setup,
    required this.showTorSettings,
  });

  @override
  Widget build(BuildContext context) => BullStreamValueBuilder(
    stream: setup.states,
    initialValue: setup.current,
    builder: (context, state) {
      if (state.phase == OnionSetupPhase.inactive) {
        return const SizedBox.shrink();
      }
      final loc = context.loc;
      final colors = context.bull;
      final (label, tone) = switch (state.phase) {
        OnionSetupPhase.inactive || OnionSetupPhase.connecting => (
          loc.onionConnecting,
          colors.onPrimaryFixed,
        ),
        OnionSetupPhase.verifying => (loc.onionVerifying, colors.warning),
        OnionSetupPhase.connected => (loc.onionConnected, colors.success),
        OnionSetupPhase.torFailed ||
        OnionSetupPhase.serverFailed => (loc.onionProblem, colors.error),
      };
      final text = '${loc.torTitle} · $label';
      void open() => unawaited(
        BullBottomSheet.show<void>(
          context: context,
          child: _OnionStatusSheet(
            setup: setup,
            showTorSettings: showTorSettings,
          ),
        ),
      );
      const hitSlop = BullSizes.touchTarget - BullSizes.compactTouchTarget;
      return Padding(
        padding: const EdgeInsets.only(top: BullSpacing.xs - hitSlop),
        child: Center(
          child: Semantics(
            button: true,
            label: text,
            onTap: open,
            excludeSemantics: true,
            child: InkWell(
              onTap: open,
              excludeFromSemantics: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.xs,
                  hitSlop,
                  BullSpacing.xs,
                  0,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: BullSizes.compactTouchTarget,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: BullSpacing.xs,
                        height: BullSpacing.xs,
                        decoration: BoxDecoration(
                          color: tone,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const Gap(BullSpacing.xs),
                      Flexible(
                        child: Text(
                          text.toUpperCase(),
                          style: context.bullType.caption.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                            color: colors.onPrimaryFixed,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

final class _OnionStatusSheet extends StatelessWidget {
  final OnionSetup setup;
  final Future<void> Function(BuildContext) showTorSettings;

  const _OnionStatusSheet({required this.setup, required this.showTorSettings});

  Future<void> _useDefault(BuildContext context, OnionService service) async {
    final route = ModalRoute.of(context);
    final applied = await setup.useDefault(service);
    if (applied &&
        setup.current.phase == OnionSetupPhase.inactive &&
        context.mounted &&
        route?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => BullStreamValueBuilder(
    stream: setup.states,
    initialValue: setup.current,
    builder: (context, status) {
      final loc = context.loc;
      final (title, description, icon, tone) = switch (status.phase) {
        OnionSetupPhase.inactive => (
          loc.mempoolSettingsDefaultServer,
          null,
          Icons.dns_outlined,
          BullStatusTone.neutral,
        ),
        OnionSetupPhase.connected => (
          loc.onionVerified,
          loc.onionVerifiedDescription,
          Icons.check_circle_outline,
          BullStatusTone.success,
        ),
        OnionSetupPhase.connecting => (
          loc.onionConnectingTitle,
          loc.torSettingsActiveTransport(
            status.transport == TorTransport.snowflake
                ? loc.torSettingsModeSnowflake
                : loc.torSettingsModeDirect,
          ),
          Icons.sync,
          BullStatusTone.warning,
        ),
        OnionSetupPhase.verifying => (
          loc.onionVerifyingTitle,
          loc.torSettingsStatusConnected,
          Icons.sync,
          BullStatusTone.warning,
        ),
        OnionSetupPhase.torFailed => (
          loc.torSettingsStatusTorNotConnected,
          loc.onionNotChecked,
          Icons.error_outline,
          BullStatusTone.error,
        ),
        OnionSetupPhase.serverFailed => (
          loc.onionVerificationFailed,
          loc.torSettingsStatusConnected,
          Icons.error_outline,
          BullStatusTone.error,
        ),
      };
      final torFailed = status.phase == OnionSetupPhase.torFailed;
      final serverFailed = status.phase == OnionSetupPhase.serverFailed;
      final verifying = status.phase == OnionSetupPhase.verifying;
      final connecting = status.phase == OnionSetupPhase.connecting;
      return BullSheetContent(
        title: loc.torTitle,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullStatusBlock(
              icon: icon,
              tone: tone,
              title: title,
              description: description,
              progress: connecting
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BullFadingLinearProgress(
                          trigger: true,
                          value: switch (status.progress) {
                            final p? when p > 0 => p.clamp(0.0, 1.0),
                            _ => null,
                          },
                        ),
                        if (status.progress case final p? when p > 0) ...[
                          const Gap(BullSpacing.xs),
                          Text(
                            loc.torSettingsBootstrapProgress(
                              (p.clamp(0.0, 1.0) * 100).round(),
                            ),
                            style: context.bullType.caption.copyWith(
                              color: context.bull.textMuted,
                            ),
                          ),
                        ],
                      ],
                    )
                  : null,
            ),
            if (verifying || serverFailed)
              for (final server in status.servers)
                if (verifying || server.check != OnionCheck.verified)
                  _ServerRow(
                    server: server,
                    setup: setup,
                    actions: serverFailed,
                    onUseDefault: () =>
                        unawaited(_useDefault(context, server.service)),
                  ),
            if (torFailed || serverFailed) ...[
              const Gap(BullSpacing.md),
              BullButton.primary(
                label: loc.torSettingsRetry,
                uppercase: true,
                onPressed: () => unawaited(setup.retry()),
              ),
            ],
            if (torFailed) ...[
              const Gap(BullSpacing.sm),
              BullListRow(
                title: loc.torSettingsTitle,
                density: BullListRowDensity.compact,
                padding: EdgeInsets.zero,
                onTap: () => unawaited(showTorSettings(context)),
              ),
            ],
          ],
        ),
      );
    },
  );
}

final class _ServerRow extends StatelessWidget {
  final OnionServerStatus server;
  final OnionSetup setup;
  final bool actions;
  final VoidCallback onUseDefault;

  const _ServerRow({
    required this.server,
    required this.setup,
    required this.actions,
    required this.onUseDefault,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final colors = context.bull;
    final name = switch (server.service) {
      OnionService.electrum => 'Electrum',
      OnionService.mempool => 'Mempool',
    };
    final reason = switch (server.check) {
      OnionCheck.wrongNetwork => loc.onionWrongNetwork,
      OnionCheck.unreachable => loc.onionUnreachable,
      OnionCheck.notSaved => loc.mempoolCustomServerSaveFailed,
      OnionCheck.pending || OnionCheck.verified => null,
    };
    final host = server.host;
    final shortHost = host.length > 17
        ? '${host.substring(0, 4)}…${host.substring(host.length - 10)}'
        : host;
    return Padding(
      padding: const EdgeInsets.only(top: BullSpacing.md),
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: BullSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                actions && reason != null ? '$name · $reason' : name,
                style: context.bullType.subtitle,
              ),
              Text(
                shortHost,
                style: context.bullType.caption.copyWith(
                  color: colors.textMuted,
                ),
              ),
              if (actions)
                Wrap(
                  spacing: BullSpacing.md,
                  children: [
                    _SheetTextAction(
                      label: loc.onionEditServer,
                      onPressed: () => BullBottomSheet.show<void>(
                        context: context,
                        child: _EditOnionSheet(
                          setup: setup,
                          service: server.service,
                        ),
                      ),
                    ),
                    _SheetTextAction(
                      label: loc.onionUseDefault,
                      onPressed: onUseDefault,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _SheetTextAction extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _SheetTextAction({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: context.bull.text,
      minimumSize: const Size.square(BullSizes.touchTarget),
      padding: EdgeInsets.zero,
      alignment: AlignmentDirectional.centerStart,
      textStyle: context.bullType.caption.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: BullSizes.buttonTracking,
      ),
    ),
    onPressed: onPressed,
    child: Text(label.toUpperCase(), semanticsLabel: label),
  );
}

final class _EditOnionSheet extends StatefulWidget {
  final OnionSetup setup;
  final OnionService service;

  const _EditOnionSheet({required this.setup, required this.service});

  @override
  State<_EditOnionSheet> createState() => _EditOnionSheetState();
}

final class _EditOnionSheetState extends State<_EditOnionSheet> {
  late String _address;
  var _saving = false;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    final selection = widget.setup.address(widget.service);
    _address = switch ((widget.service, selection)) {
      (OnionService.electrum, final value?) =>
        '${value.url}:${value.enableSsl ? 's' : 't'}',
      (_, final value?) =>
        '${value.enableSsl ? 'https' : 'http'}://${value.url}',
      _ => '',
    };
  }

  Future<void> _save() async {
    final route = ModalRoute.of(context);
    setState(() {
      _saving = true;
      _failed = false;
    });
    final input = _address.trim().toLowerCase();
    final parsed = switch (widget.service) {
      OnionService.electrum => switch (ElectrumUrlParser.tryParse(input)) {
        final value? => (url: value.cleanUrl, enableSsl: value.enableSsl),
        _ => null,
      },
      OnionService.mempool => switch (MempoolServer.suggestedSsl(input)) {
        final value? => (url: _address.trim(), enableSsl: value),
        _ => null,
      },
    };
    final applied =
        parsed != null && await widget.setup.edit(widget.service, parsed);
    if (!mounted || route?.isCurrent != true) return;
    if (applied) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: context.loc.onionEditServer,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullLabeledTextInput(
          label: context.loc.networkServerUrl,
          value: _address,
          onChanged: _saving
              ? null
              : (value) => setState(() {
                  _address = value;
                  _failed = false;
                }),
          autocorrect: false,
          enableSuggestions: false,
        ),
        if (_failed) ...[
          const Gap(BullSpacing.xs),
          Semantics(
            liveRegion: true,
            child: BullText(
              context.loc.onionEditFailed,
              role: BullTextRole.caption,
              color: context.bull.primaryText,
            ),
          ),
        ],
        const Gap(BullSpacing.md),
        BullButton.primary(
          label: context.loc.save,
          onPressed: _saving ? null : _save,
        ),
      ],
    ),
  );
}
