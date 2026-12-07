import 'package:bull_ui/app_theme.dart' show AppTheme, AppThemeType;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/context_localizations.dart';

/// The connection screen's bottom bar: `New route | Snowflake | Vault key`.
///
/// Private to this feature for now. The shared payment Status bar is being
/// built in `bull_ui`; once it lands, swap [ConnectionBar] for it and keep
/// the same three actions.
///
/// The bar is a dark subtree on OLED black in both themes, pinned to the
/// bottom safe area, with no surface, hairline or shadow.
class ConnectionBar extends StatelessWidget {
  /// Null while a new route cannot be tried (no failure yet, or busy).
  final VoidCallback? onNewRoute;

  /// Null when Snowflake cannot be forced right now.
  final VoidCallback? onSnowflake;

  /// True when Snowflake is the active transport.
  final bool snowflakeSelected;

  /// Null when entering a vault key instead is not offered by the flow.
  final VoidCallback? onVaultKey;

  const ConnectionBar({
    super.key,
    required this.onNewRoute,
    required this.onSnowflake,
    required this.snowflakeSelected,
    required this.onVaultKey,
  });

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return Theme(
      data: AppTheme.themeData(AppThemeType.dark),
      child: Builder(
        builder: (context) => ColoredBox(
          color: context.bull.background,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(BullSpacing.sm),
              child: Row(
                spacing: BullSpacing.sm,
                children: [
                  Expanded(
                    child: BullToolButton(
                      label: loc.recoverbullNewRoute,
                      icon: BullIcons.sync,
                      disabled: onNewRoute == null,
                      onPressed: onNewRoute ?? () {},
                    ),
                  ),
                  Expanded(
                    // The selected state joins the button's own node.
                    child: MergeSemantics(
                      child: Semantics(
                        selected: snowflakeSelected,
                        child: BullToolButton(
                          label: loc.torSettingsModeSnowflake,
                          icon: BullIcons.acUnit,
                          primary: snowflakeSelected,
                          disabled: onSnowflake == null,
                          onPressed: onSnowflake ?? () {},
                        ),
                      ),
                    ),
                  ),
                  if (onVaultKey != null)
                    Expanded(
                      child: BullToolButton(
                        label: loc.recoverbullVaultKey,
                        icon: BullIcons.lockOpen,
                        onPressed: onVaultKey!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
