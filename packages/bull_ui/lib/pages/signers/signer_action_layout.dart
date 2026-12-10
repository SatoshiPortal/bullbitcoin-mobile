import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        AppBar,
        ClampingScrollPhysics,
        Icon,
        Icons,
        InkWell,
        Material,
        PreferredSizeWidget,
        Scaffold;

/// Resolved copy for one hardware signer state.
final class SignerActionCopy {
  final String title;
  final String headline;
  final String detail;

  const SignerActionCopy({
    required this.title,
    required this.headline,
    required this.detail,
  });
}

/// A missing action is not rendered. A supplied label with no callback can
/// represent an unavailable action in the atlas.
typedef SignerActionControl = ({String label, VoidCallback? onPressed});

typedef SignerWalletType = ({
  String label,
  String value,
  VoidCallback onPressed,
});

class SignerActionLayout extends StatelessWidget {
  final SignerActionCopy copy;
  final VoidCallback? onBack;
  final Widget indicator;
  final PreferredSizeWidget? progress;
  final Widget? details;
  final SignerActionControl? primary;
  final SignerActionControl? permissions;
  final SignerActionControl? help;

  const SignerActionLayout({
    super.key,
    required this.copy,
    required this.onBack,
    required this.indicator,
    this.progress,
    this.details,
    this.primary,
    this.permissions,
    this.help,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.bull.background,
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        title: copy.title,
        color: context.bull.background,
        onBack: onBack,
      ),
      bottom: progress,
    ),
    body: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Center(
          child: Column(
            children: [
              const Gap(32),
              indicator,
              const Gap(24),
              Semantics(
                container: true,
                header: true,
                liveRegion: true,
                child: BullText(
                  copy.headline,
                  textAlign: .center,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Gap(16),
              BullText(
                copy.detail,
                textAlign: .center,
                color: context.bull.textMuted,
                style: context.bullType.body,
              ),
              if (details case final child?) ...[const Gap(24), child],
              const Gap(32),
              if (primary case final action?)
                BullButton.primary(
                  label: action.label,
                  onPressed: action.onPressed,
                ),
              if (permissions case final action?) ...[
                const Gap(16),
                BullButton.secondary(
                  label: action.label,
                  onPressed: action.onPressed,
                ),
              ],
              const Gap(16),
              if (help case final action?)
                BullButton.secondary(
                  size: BullButtonSize.small,
                  label: action.label,
                  onPressed: action.onPressed,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class SignerWalletTypeButton extends StatelessWidget {
  final SignerWalletType walletType;

  const SignerWalletTypeButton({super.key, required this.walletType});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ExcludeSemantics(
        child: BullText(
          walletType.label,
          style: context.bullType.body,
          color: context.bull.textMuted,
        ),
      ),
      const Gap(12),
      Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.input),
          border: Border.all(color: context.bull.border),
        ),
        child: Material(
          color: context.bull.transparent,
          child: Semantics(
            label: walletType.label,
            value: walletType.value,
            button: true,
            enabled: true,
            excludeSemantics: true,
            onTap: walletType.onPressed,
            child: InkWell(
              borderRadius: BorderRadius.circular(context.bullShapes.input),
              onTap: walletType.onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: BullText(
                          walletType.value,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down,
                        color: context.bull.textMuted,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// Wallet type sheet content. The host opens and closes its own sheet route.
class SignerWalletTypeSheet extends StatelessWidget {
  final String title;
  final String selectedValue;
  final List<BullSelectableListItem> items;
  final ValueChanged<String> onSelected;

  const SignerWalletTypeSheet({
    super.key,
    required this.title,
    required this.selectedValue,
    required this.items,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: SafeArea(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            const Gap(16),
            Semantics(
              header: true,
              namesRoute: true,
              child: BullText(
                title,
                style: context.bullType.subtitle.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const Gap(16),
            BullSelectableList(
              selectedValue: selectedValue,
              items: items,
              onSelected: onSelected,
            ),
            const Gap(24),
          ],
        ),
      ),
    ),
  );
}

String groupSignerAddress(String address) =>
    address.replaceAllMapped(RegExp('.{1,4}'), (m) => '${m.group(0)} ').trim();
