import 'dart:ui' show kTextHeightNone;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, BackButton, Image, Scaffold;

/// Resolved, translated content for the native exchange landing.
final class ExchangeLandingData {
  final String brandName;
  final String heading;
  final List<String> benefits;
  final String disclaimer;
  final String signInLabel;

  const ExchangeLandingData({
    required this.brandName,
    required this.heading,
    required this.benefits,
    required this.disclaimer,
    required this.signInLabel,
  });
}

/// The native landing, without the app's exit policy or authentication route.
class ExchangeLandingPage extends StatelessWidget {
  final ExchangeLandingData data;
  final VoidCallback onSignIn;
  final VoidCallback onExit;

  const ExchangeLandingPage({
    required this.data,
    required this.onSignIn,
    required this.onExit,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.bull.background,
    appBar: AppBar(
      leading: BackButton(color: context.bull.onSurface, onPressed: onExit),
    ),
    extendBodyBehindAppBar: true,
    body: Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Gap(32),
                Center(
                  child: Column(
                    children: [
                      const Image(
                        image: BullBrandAssets.mark,
                        width: 120,
                        height: 120,
                      ),
                      const Gap(16),
                      BullText(
                        data.brandName,
                        style: context.bullType.display.copyWith(
                          fontSize: 64, // Brand wordmark: match the landing layout, not a type role.
                          height: kTextHeightNone,
                          color: context.bull.primary,
                        ),
                      ),
                      const Gap(12),
                      Semantics(
                        header: true,
                        child: BullText(
                          data.heading,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w400,
                            color: context.bull.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Gap(32),
                Container(
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: context.bull.surfaceContainer,
                    border: Border.all(color: context.bull.outline, width: 0),
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.card,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (index, benefit) in data.benefits.indexed) ...[
                        if (index > 0) const Gap(12),
                        BullText(
                          benefit,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w500,
                            color: context.bull.onSurface,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Gap(16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.bull.warningContainer,
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.card,
                    ),
                  ),
                  child: BullText(
                    data.disclaimer,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: context.bull.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 8, 13, 16),
            child: SizedBox(
              width: double.infinity,
              child: BullButton.primary(
                label: data.signInLabel,
                onPressed: onSignIn,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
