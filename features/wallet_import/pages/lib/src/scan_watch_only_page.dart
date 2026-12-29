import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'import_hardware_page.dart' show ImportHardwareDevice;

/// The camera screen that reads a hardware wallet's QR code (`i-hw-connect`):
/// the device name and a one-line prompt over the preview, and a link to the
/// device's instructions at the bottom.
///
/// The [scanner] owns the preview, its viewfinder and its own controls.
class ScanWatchOnlyPage extends StatelessWidget {
  /// Clears the scanner's own bottom action row.
  static const _scannerControls = 72.0;

  final Widget scanner;
  final ImportHardwareDevice? device;
  final VoidCallback onBack;
  final VoidCallback? onInstructions;
  final String? scannedLabel;
  final VoidCallback? onCopy;

  const ScanWatchOnlyPage({
    super.key,
    required this.scanner,
    required this.onBack,
    this.device,
    this.onInstructions,
    this.scannedLabel,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    final colors = context.bull;
    // The preview is dark in both themes, so its chrome keeps fixed colours.
    final ink = colors.surfaceFixed;
    final safeArea = MediaQuery.paddingOf(context);
    final deviceName = device?.localizedName(context);
    final title = deviceName ?? loc.importWatchOnlyScanQR;
    final prompt = deviceName == null
        ? null
        : loc.importQrDeviceScanPrompt(deviceName);
    final instructionsLabel = onInstructions == null
        ? null
        : loc.importQrDeviceButtonInstructions;
    return Scaffold(
      backgroundColor: colors.onSurfaceFixed,
      body: Stack(
        fit: StackFit.expand,
        children: [
          scanner,
          PositionedDirectional(
            top: safeArea.top,
            start: 0,
            end: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: BullSizes.topBar,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        constraints: const BoxConstraints(
                          minWidth: BullSizes.touchTarget,
                          minHeight: BullSizes.touchTarget,
                        ),
                        onPressed: onBack,
                        icon: BullGlyph(BullGlyphShape.back, color: ink),
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          label: title,
                          child: ExcludeSemantics(
                            child: Text(
                              title.toUpperCase(),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.bullType.eyebrow.copyWith(
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: BullSizes.touchTarget),
                    ],
                  ),
                ),
                if (prompt case final prompt?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      BullSpacing.xl,
                      BullSpacing.sm,
                      BullSpacing.xl,
                      0,
                    ),
                    child: Text(
                      prompt,
                      textAlign: TextAlign.center,
                      style: context.bullType.body.copyWith(color: ink),
                    ),
                  ),
              ],
            ),
          ),
          if (scannedLabel case final label?)
            Positioned(
              bottom: MediaQuery.sizeOf(context).height * 0.25,
              left: BullSpacing.lg,
              right: BullSpacing.lg,
              child: BullButton.onDark(
                iconData: Icons.copy,
                textStyle: context.bullType.caption,
                onPressed: onCopy,
                label: label,
                uppercase: false,
              ),
            ),
          if (instructionsLabel case final label?)
            Positioned(
              bottom: safeArea.bottom + _scannerControls,
              left: BullSpacing.page,
              right: BullSpacing.page,
              child: Center(
                child: _OnCameraLink(
                  label: label,
                  color: ink,
                  onTap: onInstructions,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OnCameraLink extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _OnCameraLink({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    button: true,
    enabled: onTap != null,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: BullSizes.touchTarget,
            minHeight: BullSizes.touchTarget,
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: ExcludeSemantics(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: color,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
