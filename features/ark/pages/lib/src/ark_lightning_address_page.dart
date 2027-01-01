import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show ScrollViewKeyboardDismissBehavior;

import 'ark_l10n.dart' show arkLocalizationsOf;

final class ArkLightningAddressPageData {
  /// Reading whether the wallet has an address.
  final bool loading;
  final bool saving;
  final String? failure;

  /// The wallet's address. With one, the page shows it in place of the form.
  final String? address;

  /// The wallet is known to have no address: it can set one up.
  final bool form;

  /// What follows the `@`.
  final String domain;
  final String handle;

  /// Why the handle was refused.
  final String? error;
  const ArkLightningAddressPageData({
    required this.loading,
    required this.saving,
    required this.failure,
    required this.address,
    required this.form,
    required this.domain,
    required this.handle,
    required this.error,
  });
}

/// Sets up the wallet's Lightning address, then shows it. There is nothing to change or remove afterwards.
class ArkLightningAddressPage extends StatelessWidget {
  final ArkLightningAddressPageData data;
  final VoidCallback onBack;
  final ValueChanged<String> onHandle;
  final VoidCallback? onSetUp;
  final VoidCallback onCopy;

  /// The mark in the middle of the address's QR code.
  final Widget? qrLogo;

  const ArkLightningAddressPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onHandle,
    required this.onSetUp,
    required this.onCopy,
    this.qrLogo,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return BullPageShell(
      title: loc.arkLightningAddressTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: data.loading || data.saving),
      scrollable: false,
      footer: data.form
          ? BullButton.primary(
              label: loc.arkLightningAddressSetUp,
              uppercase: true,
              onPressed: onSetUp,
            )
          : null,
      body: BullKeyboardActions(
        doneText: loc.done,
        disableScroll: true,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.failure case final failure?)
                Semantics(
                  liveRegion: true,
                  child: BullInfoCard(
                    description: failure,
                    tagColor: context.bull.error,
                    bgColor: context.bull.errorContainer,
                  ),
                ),
              if (data.address case final address?)
                ..._address(context, address)
              else if (data.form)
                ..._handle(context),
              const Gap(BullSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _address(BuildContext context, String address) {
    final loc = arkLocalizationsOf(context);
    return [
      const Gap(BullSpacing.md),
      BullText(
        loc.arkLightningAddressYours.toUpperCase(),
        style: context.bullType.sectionLabel.copyWith(
          color: context.bull.textMuted,
        ),
      ),
      const Gap(BullSpacing.xs),
      LayoutBuilder(
        builder: (context, constraints) => BullQrCard(
          data: address,
          size: constraints.maxWidth,
          logo: qrLogo,
          semanticsLabel: address,
        ),
      ),
      const Gap(BullSpacing.md),
      BullText(
        address,
        style: context.bullType.subtitle.copyWith(color: context.bull.text),
      ),
      const Gap(BullSpacing.md),
      BullButton.secondary(
        label: loc.arkCopy,
        uppercase: true,
        onPressed: onCopy,
      ),
      const Gap(BullSpacing.md),
      _Muted(loc.arkLightningAddressIntro, body: true),
    ];
  }

  List<Widget> _handle(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return [
      const Gap(BullSpacing.md),
      _Muted(loc.arkLightningAddressIntro, body: true),
      const Gap(BullSpacing.md),
      BullText(
        loc.arkLightningAddressHandle,
        style: context.bullType.body.copyWith(
          fontWeight: FontWeight.w500,
          color: context.bull.text,
        ),
      ),
      const Gap(BullSpacing.xs),
      BullInputText(
        semanticLabel: loc.arkLightningAddressHandle,
        value: data.handle,
        disabled: data.saving,
        maxLength: 64,
        showCounter: false,
        enableSuggestions: false,
        autocorrect: false,
        onChanged: onHandle,
      ),
      if (data.error case final error?) ...[
        const Gap(BullSpacing.xs),
        Semantics(
          liveRegion: true,
          child: BullText(
            error,
            style: context.bullType.label.copyWith(
              fontWeight: FontWeight.w400,
              color: context.bull.error,
            ),
          ),
        ),
      ],
      if (data.handle.isNotEmpty) ...[
        const Gap(BullSpacing.xs),
        BullText(
          '${data.handle}@${data.domain}',
          style: context.bullType.body.copyWith(color: context.bull.text),
        ),
      ],
      const Gap(BullSpacing.xs),
      _Muted(loc.arkLightningAddressRule),
      const Gap(BullSpacing.xxs),
      _Muted(loc.arkLightningAddressPermanent),
    ];
  }
}

class _Muted extends StatelessWidget {
  final String text;
  final bool body;
  const _Muted(this.text, {this.body = false});

  @override
  Widget build(BuildContext context) => BullText(
    text,
    style: (body ? context.bullType.body : context.bullType.caption).copyWith(
      color: context.bull.textMuted,
    ),
  );
}
