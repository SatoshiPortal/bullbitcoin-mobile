import 'package:bull_ui/bull_ui.dart';

/// The layout every home shares for its announcements: a [BullCarousel] of
/// cards under the shortcuts. Renders nothing (zero height) without cards,
/// and animates closed when the last one is dismissed.
class AnnouncementSection extends StatelessWidget {
  const AnnouncementSection({
    super.key,
    required this.cards,
    this.onPageChanged,
  });

  /// Space left on each side of the cards.
  static const double sideInset = 13;

  final List<Widget> cards;

  /// Called when another card becomes the visible one.
  final VoidCallback? onPageChanged;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeInOut,
    alignment: Alignment.topCenter,
    child: cards.isEmpty
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.only(
              left: sideInset,
              right: sideInset,
              top: BullSizes.homeCardGap,
            ),
            child: BullCarousel(
              onPageChanged: onPageChanged,
              children: [
                for (final card in cards)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: BullSizes.homeCard,
                    ),
                    child: card,
                  ),
              ],
            ),
          ),
  );
}
