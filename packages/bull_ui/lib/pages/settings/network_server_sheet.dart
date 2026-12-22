import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

Future<T?> showNetworkServerSheet<T>(BuildContext context, Widget content) =>
    BullBottomSheet.show<T>(context: context, child: content);

/// The toggle state on an Electrum form, before settings are saved.
typedef ElectrumEncryptionDraft = ({bool enabled, bool detected, bool onion});

ElectrumEncryptionDraft updateElectrumEncryption(
  ElectrumEncryptionDraft current,
  String input,
) {
  final parsed = ElectrumUrlParser.tryParse(input);
  if (ElectrumUrlParser.isOnionInput(input)) {
    return (enabled: false, detected: true, onion: true);
  }
  if (parsed != null && parsed.sslExplicit) {
    return (enabled: parsed.enableSsl, detected: true, onion: false);
  }
  return current.detected
      ? (enabled: true, detected: false, onion: false)
      : (enabled: current.enabled, detected: false, onion: false);
}

class NetworkOnionHint extends StatelessWidget {
  final VoidCallback onOpenTor;

  const NetworkOnionHint({super.key, required this.onOpenTor});

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BullListGroup(
          children: [
            BullListRow(
              leading: BullIcon(BullIcons.vpnLock, color: context.bull.text),
              title: copy.torTitle,
              onTap: onOpenTor,
            ),
          ],
        ),
        const Gap(BullSpacing.sm),
        BullNotice(
          body: copy.electrumOnionUsesTorDescription,
          tone: BullNoticeTone.info,
        ),
        const Gap(BullSpacing.sm),
      ],
    );
  }
}

/// The custom-server sheet (prototype `st-electrum-add` and
/// `st-mempool-add`): title, optional introduction, the address field, the
/// SSL option, network-specific notes and the submit button.
class NetworkServerForm extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final NetworkServerSheetHeader header;
  final NetworkServerSubmitButton submit;
  final NetworkServerIntroduction? introduction;
  final NetworkServerUrlField url;
  final NetworkServerEncryptionOption? encryption;
  final List<Widget> children;

  const NetworkServerForm({
    super.key,
    required this.formKey,
    required this.header,
    required this.submit,
    this.introduction,
    required this.url,
    this.encryption,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    behavior: HitTestBehavior.opaque,
    onTap: () => FocusScope.of(context).unfocus(),
    child: SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: formKey,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(
              start: BullSpacing.page,
              end: BullSpacing.page,
              bottom: BullSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                ?introduction,
                url,
                ?encryption,
                for (final child in children) ...[
                  const Gap(BullSpacing.xs),
                  child,
                ],
                const Gap(BullSpacing.md),
                submit,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The address field under its section label: the hint carries the expected
/// format, and the address is set in the identifier face.
class NetworkServerUrlField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String label;
  final String hint;
  final String? Function(String?) validate;
  final VoidCallback onSubmit;
  final ValueChanged<String>? onChanged;
  final int? errorMaxLines;

  const NetworkServerUrlField({
    super.key,
    required this.controller,
    this.focusNode,
    required this.label,
    required this.hint,
    required this.validate,
    required this.onSubmit,
    this.onChanged,
    this.errorMaxLines,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final style = context.bullType.identifier.copyWith(
      fontSize: context.bullType.label.fontSize,
    );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(context.bullShapes.input),
          borderSide: BorderSide(color: color, width: width),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: BullSectionHeader(title: label)),
        Semantics(
          label: label,
          child: TextFormField(
            controller: controller,
            focusNode: focusNode,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            inputFormatters: [
              FilteringTextInputFormatter.deny(RegExp(r'\s')),
              BullLowerCaseTextFormatter(),
            ],
            style: style.copyWith(color: colors.text),
            decoration: InputDecoration(
              fillColor: colors.surfaceBright,
              filled: true,
              border: border(colors.outline),
              enabledBorder: border(colors.outline),
              focusedBorder: border(colors.text, 2),
              errorBorder: border(colors.error, 2),
              focusedErrorBorder: border(colors.error, 2),
              constraints: const BoxConstraints(minHeight: BullSizes.input),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: BullSpacing.md,
              ),
              hintText: hint,
              hintStyle: style.copyWith(color: colors.textMuted),
              errorMaxLines: errorMaxLines,
            ),
            onFieldSubmitted: (_) => onSubmit(),
            onChanged: onChanged,
            validator: validate,
          ),
        ),
      ],
    );
  }
}

/// The sheet heading with its close action.
class NetworkServerSheetHeader extends StatelessWidget {
  final String title;
  final String closeLabel;
  final VoidCallback? onClose;

  const NetworkServerSheetHeader({
    super.key,
    required this.title,
    required this.closeLabel,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: context.bullType.sheetTitle.copyWith(
              color: context.bull.text,
            ),
          ),
        ),
      ),
      SizedBox.square(
        dimension: BullSizes.touchTarget,
        child: IconButton(
          tooltip: closeLabel,
          onPressed: onClose,
          icon: const BullGlyph(BullGlyphShape.close),
        ),
      ),
    ],
  );
}

class NetworkServerSubmitButton extends StatelessWidget {
  final String label;
  final VoidCallback onSubmit;
  final bool loading;

  const NetworkServerSubmitButton({
    super.key,
    required this.label,
    required this.onSubmit,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) =>
      BullButton.primary(label: label, onPressed: onSubmit, loading: loading);
}

/// The SSL row: its label, an optional note that the value was detected from
/// the address, an optional [caption], and the switch.
class NetworkServerEncryptionOption extends StatelessWidget {
  final String label;
  final String? autoDetected;
  final String? caption;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const NetworkServerEncryptionOption({
    super.key,
    required this.label,
    this.autoDetected,
    this.caption,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final muted = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    final toggle = onChanged;
    // The row toggles on a tap anywhere; the switch alone carries the name.
    return InkWell(
      excludeFromSemantics: true,
      onTap: toggle == null ? null : () => toggle(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
        child: Padding(
          padding: const EdgeInsets.only(top: BullSpacing.xs),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Text(
                        label,
                        style: context.bullType.body.copyWith(
                          color: context.bull.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (autoDetected case final message?) ...[
                      const Gap(2),
                      Text(message, style: muted),
                    ],
                    if (caption case final note?) ...[
                      const Gap(2),
                      Text(note, style: muted),
                    ],
                  ],
                ),
              ),
              const Gap(BullSpacing.sm),
              BullSwitch(
                semanticLabel: label,
                value: value,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NetworkServerHelp extends StatelessWidget {
  final String message;

  const NetworkServerHelp({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Text(
    message,
    style: context.bullType.caption.copyWith(color: context.bull.textMuted),
  );
}

/// One muted sentence under the sheet title saying what to enter.
class NetworkServerIntroduction extends StatelessWidget {
  final String description;

  const NetworkServerIntroduction({super.key, required this.description});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.xxs),
    child: Text(
      description,
      style: context.bullType.body.copyWith(color: context.bull.textMuted),
    ),
  );
}

class NetworkServerFailureNotice extends StatelessWidget {
  final String message;

  const NetworkServerFailureNotice({super.key, required this.message});

  @override
  Widget build(BuildContext context) =>
      BullNotice(body: message, tone: BullNoticeTone.error);
}
