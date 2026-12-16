import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

class ReceiveEnlargedQrPage extends StatelessWidget {
  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullDialog.show<void>(
    context: context,
    fullscreen: true,
    padding: EdgeInsets.zero,
    barrierColor: context.bull.scrim.withValues(alpha: 0.88),
    builder: builder,
  );

  const ReceiveEnlargedQrPage({
    super.key,
    required this.data,
    required this.caption,
    required this.closeLabel,
    required this.onClose,
  });
  final String data;
  final String caption;
  final String closeLabel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onClose,
        child: Container(color: context.bull.transparent),
      ),
      SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: BullInlineIconButton(
                    tooltip: closeLabel,
                    onPressed: onClose,
                    icon: BullIcon(
                      BullIcons.close,
                      color: context.bull.surfaceFixed,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final size = constraints.maxWidth
                              .clamp(0, 358)
                              .toDouble();
                          return AbsorbPointer(
                            child: SizedBox.square(
                              dimension: size,
                              child: data.isEmpty
                                  ? const Center(child: BullLoader.small())
                                  : BullQrCode(
                                      data: data,
                                      size: size,
                                      semanticsLabel: caption,
                                    ),
                            ),
                          );
                        },
                      ),
                      const Gap(24),
                      Text(
                        caption,
                        textAlign: TextAlign.center,
                        style: context.bullType.body.copyWith(
                          color: context.bull.surfaceFixed,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Gap(92),
          ],
        ),
      ),
    ],
  );
}
