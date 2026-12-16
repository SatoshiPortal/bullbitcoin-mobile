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
  final String title;
  final String description;
  final VoidCallback onOpenTor;

  const NetworkOnionHint({
    super.key,
    required this.title,
    required this.description,
    required this.onOpenTor,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      BullSettingsEntryItem(
        icon: Icons.vpn_lock,
        title: title,
        onTap: onOpenTor,
      ),
      const Gap(8),
      BullInfoCard(
        description: description,
        tagColor: context.bull.primary,
        bgColor: context.bull.surfaceContainer,
      ),
      const Gap(8),
    ],
  );
}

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
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                header,
                const Gap(8),
                ?introduction,
                url,
                const Gap(8),
                if (encryption case final option?) ...[option, const Gap(8)],
                ...children,
                const Gap(24),
                submit,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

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
    OutlineInputBorder border([double alpha = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(context.bullShapes.input),
      borderSide: BorderSide(
        color: context.bull.border.withValues(alpha: alpha),
      ),
    );
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      autofocus: true,
      textInputAction: TextInputAction.done,
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'\s')),
        BullLowerCaseTextFormatter(),
      ],
      style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        fillColor: context.bull.surface,
        filled: true,
        border: border(),
        enabledBorder: border(),
        disabledBorder: border(0.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        labelText: label,
        hintText: hint,
        hintStyle: context.bullType.body.copyWith(
          color: context.bull.textMuted,
        ),
        errorMaxLines: errorMaxLines,
      ),
      onFieldSubmitted: (_) => onSubmit(),
      onChanged: onChanged,
      validator: validate,
    );
  }
}

/// The common header, URL field and submit button used in the custom-server
/// sheets. Callers supply the network-specific explanatory text and options.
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
        child: Text(
          title,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      IconButton(
        tooltip: closeLabel,
        onPressed: onClose,
        icon: const Icon(Icons.close),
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

class NetworkServerEncryptionOption extends StatelessWidget {
  final String label;
  final String? autoDetected;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const NetworkServerEncryptionOption({
    super.key,
    required this.label,
    this.autoDetected,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: context.bullType.body),
            if (autoDetected case final message?) ...[
              const Gap(2),
              Text(
                message,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: context.bull.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ],
        ),
      ),
      Semantics(
        label: label,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Switch(value: value, onChanged: onChanged),
        ),
      ),
    ],
  );
}

class NetworkServerHelp extends StatelessWidget {
  final String message;

  const NetworkServerHelp({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4),
    child: Text(
      message,
      style: context.bullType.label.copyWith(
        fontWeight: FontWeight.w400,
        color: context.bull.onSurface.withValues(alpha: 0.6),
      ),
      textAlign: TextAlign.start,
    ),
  );
}

class NetworkServerIntroduction extends StatelessWidget {
  final String description;
  final String info;

  const NetworkServerIntroduction({
    super.key,
    required this.description,
    required this.info,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        description,
        style: context.bullType.body.copyWith(color: context.bull.textMuted),
      ),
      const Gap(12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: context.bull.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: context.bull.secondary, size: 20),
            const Gap(8),
            Expanded(
              child: Text(
                info,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: context.bull.onSurface.withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ),
      ),
      const Gap(16),
    ],
  );
}

class NetworkServerFailureNotice extends StatelessWidget {
  final String message;

  const NetworkServerFailureNotice({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const Gap(16),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: context.bull.errorContainer,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: context.bull.error, size: 20),
            const Gap(8),
            Expanded(
              child: Text(
                message,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                  color: context.bull.error,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
