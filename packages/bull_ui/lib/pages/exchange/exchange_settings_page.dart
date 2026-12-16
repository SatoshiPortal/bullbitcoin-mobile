import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExchangeSettingsEntry = ({
  ExchangeSettingsAction action,
  String label,
  VoidCallback? onTap,
});

enum ExchangeSettingsAction {
  accountInformation(Icons.account_circle),
  security(Icons.security),
  recipients(Icons.people),
  transactions(Icons.history),
  defaultWallets(Icons.currency_bitcoin),
  appPreferences(Icons.settings),
  secureUpload(Icons.upload_file),
  statistics(Icons.bar_chart),
  referrals(Icons.share),
  signIn(Icons.login),
  deletion(Icons.delete_forever),
  signOut(Icons.logout);

  final IconData _icon;

  const ExchangeSettingsAction(this._icon);
}

typedef ExchangeAccountConfirmationData = ({
  ExchangeAccountConfirmation kind,
  String title,
  String description,
  String cancelLabel,
  String confirmLabel,
});

enum ExchangeAccountConfirmation {
  deletion(Icons.delete_forever, 5),
  signOut(Icons.logout, 4);

  final IconData _icon;
  final int _descriptionMaxLines;

  const ExchangeAccountConfirmation(this._icon, this._descriptionMaxLines);
}

class ExchangeSettingsPage extends StatelessWidget {
  final String title;
  final List<ExchangeSettingsEntry> entries;
  final List<ExchangeSettingsEntry>? accountActions;
  final VoidCallback? onBack;

  const ExchangeSettingsPage({
    required this.title,
    required this.entries,
    required this.accountActions,
    this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // A route nested under the settings route, whose page is always
        // under it: the router's own pop is this screen's Back.
        automaticallyImplyLeading: true,
        leading: onBack == null ? null : BackButton(onPressed: onBack),
        title: Text(title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final entry in entries) _entry(entry),
                if (accountActions case final accountActions?)
                  Column(
                    children: [
                      for (final entry in accountActions) _entry(entry),
                    ],
                  )
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry(ExchangeSettingsEntry entry) => BullSettingsEntryItem(
    icon: entry.action._icon,
    title: entry.label,
    onTap: entry.onTap,
  );
}

/// Content of the account confirmation; the caller presents and dismisses it.
final class ExchangeAccountConfirmationSheet extends StatelessWidget {
  final ExchangeAccountConfirmationData data;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const ExchangeAccountConfirmationSheet({
    required this.data,
    required this.onCancel,
    required this.onConfirm,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ExchangeAccountNotice(
    icon: data.kind._icon,
    title: data.title,
    description: data.description,
    descriptionMaxLines: data.kind._descriptionMaxLines,
    actions: Row(
      children: [
        Expanded(
          child: BullButton.secondary(
            size: BullButtonSize.small,
            label: data.cancelLabel,
            onPressed: onCancel,
          ),
        ),
        const Gap(BullSpacing.sm),
        Expanded(
          child: BullButton.primary(
            size: BullButtonSize.small,
            label: data.confirmLabel,
            onPressed: onConfirm,
          ),
        ),
      ],
    ),
  );
}

final class ExchangeAccountNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final int descriptionMaxLines;
  final Widget actions;

  const ExchangeAccountNotice({
    required this.icon,
    required this.title,
    required this.description,
    required this.descriptionMaxLines,
    required this.actions,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(BullSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Gap(BullSpacing.lg),
            BullIcon(icon, size: BullSpacing.xxl, color: colors.primary),
            const Gap(BullSpacing.md),
            Semantics(
              header: true,
              namesRoute: true,
              child: BullText(
                title,
                role: BullTextRole.subtitle,
                fontWeight: FontWeight.bold,
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(BullSpacing.xs),
            BullText(
              description,
              role: BullTextRole.body,
              color: colors.secondary.withValues(alpha: 0.7),
              textAlign: TextAlign.center,
              maxLines: descriptionMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
            const Gap(BullSpacing.lg),
            actions,
          ],
        ),
      ),
    );
  }
}

final class ExchangeDeletionRequestedSheet extends StatelessWidget {
  final String title;
  final String description;
  final String closeLabel;
  final VoidCallback onClose;

  const ExchangeDeletionRequestedSheet({
    required this.title,
    required this.description,
    required this.closeLabel,
    required this.onClose,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ExchangeAccountNotice(
    icon: Icons.check_circle_outline,
    title: title,
    description: description,
    descriptionMaxLines: 5,
    actions: SizedBox(
      width: double.infinity,
      child: BullButton.secondary(
        size: BullButtonSize.small,
        label: closeLabel,
        onPressed: onClose,
      ),
    ),
  );
}

final class ExchangeSignInRequiredSheet extends StatelessWidget {
  final String title;
  final String message;
  final String signInLabel;
  final VoidCallback onSignIn;

  const ExchangeSignInRequiredSheet({
    required this.title,
    required this.message,
    required this.signInLabel,
    required this.onSignIn,
    super.key,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 24),
          Icon(
            Icons.account_circle_outlined,
            size: 48,
            color: context.bull.primary,
          ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            namesRoute: true,
            child: BullText(
              title,
              role: BullTextRole.subtitle,
              fontWeight: FontWeight.bold,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          BullText(
            message,
            style: context.bullType.body.copyWith(
              color: context.bull.secondary.withValues(alpha: 0.7),
            ),
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 24),
          BullButton.secondary(label: signInLabel, onPressed: onSignIn),
        ],
      ),
    ),
  );
}
