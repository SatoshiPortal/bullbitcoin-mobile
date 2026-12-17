import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

const broadcastQrCloseIcon = CupertinoIcons.xmark_circle;

/// The overlays around a caller-provided QR scanner.
class BroadcastScanQrPage extends StatelessWidget {
  const BroadcastScanQrPage({
    super.key,
    required this.scanner,
    required this.closeIcon,
    required this.closeLabel,
    required this.onClose,
    this.progress,
  });

  final Widget scanner;
  final IconData closeIcon;
  final String closeLabel;
  final VoidCallback onClose;
  final String? progress;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        scanner,
        Positioned(
          bottom: MediaQuery.of(context).size.height * 0.02,
          left: 0,
          right: 0,
          child: Center(
            child: IconButton(
              tooltip: closeLabel,
              onPressed: onClose,
              icon: Icon(
                closeIcon,
                color: context.appColors.onPrimary,
                size: 64,
              ),
            ),
          ),
        ),
        if (progress case final label?)
          Positioned(
            bottom: MediaQuery.of(context).size.height * 0.2,
            left: 0,
            right: 0,
            child: Center(
              child: BullText(
                label,
                style: context.bullType.caption,
                color: context.appColors.onPrimary,
              ),
            ),
          ),
      ],
    ),
  );
}
