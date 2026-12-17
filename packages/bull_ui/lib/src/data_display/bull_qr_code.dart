import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../theme/bull_theme.dart';

/// Exact public request rendering; parsing, copying and sharing belong to callers.
final class BullQrCode extends StatelessWidget {
  final String data;
  final double size;
  final String? semanticsLabel;
  final WidgetBuilder? errorBuilder;

  /// A mark drawn over the centre (prototype `.qr .badge`). The code then uses
  /// the highest error correction, so the modules it covers stay readable.
  final Widget? logo;

  /// Blank modules around the code. The standard asks for 4; a code on its
  /// own white card can use less.
  final int quietZone;

  /// The light the modules sit on; defaults to the fixed paper. Keep it
  /// light: a dark ground does not scan.
  final Color? backgroundColor;

  /// Fills [size] exactly. By default a module snaps to half pixels, which
  /// leaves a dense code (a Lightning invoice) with a wider white margin than
  /// an address; on a card the code should fill it the same way.
  final bool fill;

  /// A light ground for a QR that matches the cards around it: the card white
  /// in a light theme, the fixed paper in a dark one, where the card is dark.
  static Color cardColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light
      ? context.bull.cardBackground
      : context.bull.onSecondaryFixed;

  const BullQrCode({
    super.key,
    required this.data,
    required this.size,
    this.semanticsLabel,
    this.errorBuilder,
    this.logo,
    this.quietZone = 4,
    this.backgroundColor,
    this.fill = false,
  }) : assert(size > 0 && size < double.infinity),
       assert(quietZone >= 0);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final side = math.min(size, math.min(bounds.maxWidth, bounds.maxHeight));
      Widget unavailable() => Align(
        child: SizedBox.square(
          dimension: side,
          child: errorBuilder?.call(context),
        ),
      );
      if (data.isEmpty) return unavailable();
      final validated = QrValidator.validate(
        data: data,
        errorCorrectionLevel: logo == null
            ? QrErrorCorrectLevel.L
            : QrErrorCorrectLevel.H,
      );
      final qr = validated.qrCode;
      if (!validated.isValid || qr == null) return unavailable();
      try {
        QrImage.withMaskPattern(qr, 0);
      } on InputTooLongException {
        return unavailable();
      }
      // Match the pinned painter's half-logical-pixel module rounding without
      // expanding beyond the available square or consuming the quiet zone.
      final margin = 2 * quietZone;
      final step = fill
          ? side / (qr.moduleCount + margin)
          : (2 * side / (qr.moduleCount + margin)).floor() / 2;
      if (step <= 0) return unavailable();
      final total = (qr.moduleCount + margin) * step;
      final colors = context.bull;
      final image = ExcludeSemantics(
        child: QrImageView.withQr(
          qr: qr,
          size: total,
          padding: EdgeInsets.all(quietZone * step),
          gapless: true,
          backgroundColor: backgroundColor ?? colors.onSecondaryFixed,
          semanticsLabel: '',
          eyeStyle: QrEyeStyle(
            eyeShape: QrEyeShape.square,
            color: colors.onSurfaceFixed,
          ),
          dataModuleStyle: QrDataModuleStyle(
            dataModuleShape: QrDataModuleShape.square,
            color: colors.onSurfaceFixed,
          ),
        ),
      );
      final label = semanticsLabel;
      final mark = logo;
      // About a fifth of the code: well inside what high error correction
      // restores, on a white square that clears the modules beneath it.
      final markSide = (qr.moduleCount * 0.22).ceil() * step;
      final code = mark == null
          ? image
          : Stack(
              alignment: Alignment.center,
              children: [
                image,
                Container(
                  width: markSide,
                  height: markSide,
                  color: backgroundColor ?? colors.onSecondaryFixed,
                  padding: EdgeInsets.all(step),
                  child: ExcludeSemantics(child: mark),
                ),
              ],
            );
      return Align(
        child: SizedBox.square(
          dimension: total,
          child: label == null
              ? code
              : Semantics(image: true, label: label, child: code),
        ),
      );
    },
  );
}
