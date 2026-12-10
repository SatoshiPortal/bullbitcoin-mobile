import 'package:bull_ui/app_theme.dart' show ThemeEx;
import 'package:bull_ui/bull_ui.dart' show BullButton, BullTypographyX;
import 'package:material_ui/material_ui.dart';

class ScanWatchOnlyView extends StatelessWidget {
  final Widget scanner;
  final IconData closeIcon;
  final VoidCallback onClose;
  final String? scannedLabel;
  final VoidCallback? onCopy;

  const ScanWatchOnlyView({
    super.key,
    required this.scanner,
    required this.closeIcon,
    required this.onClose,
    this.scannedLabel,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height;
    return Scaffold(
      backgroundColor: context.appColors.overlay,
      body: Stack(
        fit: .expand,
        children: [
          scanner,
          if (scannedLabel case final label?)
            Positioned(
              bottom: height * 0.25,
              left: 24,
              right: 24,
              child: BullButton.secondary(
                iconData: Icons.copy,
                textStyle: context.bullType.caption,
                onPressed: onCopy,
                label: label,
              ),
            ),
          Positioned(
            bottom: height * 0.02,
            left: 0,
            right: 0,
            child: Center(
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onClose,
                icon: Icon(
                  closeIcon,
                  color: context.appColors.onPrimary,
                  size: 64,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
