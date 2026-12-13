import 'package:bull_ui/src/theme/bull_sheet_border.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('copy, scale and interpolation preserve the sheet outline', () {
    final a = BullSheetBorder(radius: 8, edge: const Color(0xFF000000));
    final b = BullSheetBorder(radius: 16, edge: const Color(0xFFFFFFFF));
    final copy = a.copyWith(side: b.side);
    expect(copy, isA<BullSheetBorder>());
    expect(copy.side, b.side);
    expect(copy.borderRadius, a.borderRadius);
    final scaled = a.scale(0.5);
    expect(scaled, isA<BullSheetBorder>());
    expect((scaled as RoundedRectangleBorder).side.width, 0.5);
    for (final interpolated in [
      ShapeBorder.lerp(a, b, .5),
      a.lerpTo(b, .5),
      b.lerpFrom(a, .5),
    ]) {
      expect(interpolated, isA<BullSheetBorder>());
      expect(
        (interpolated as RoundedRectangleBorder).borderRadius,
        a.borderRadius * 1.5,
      );
    }
  });
}
