import 'package:bull_ui/bull_ui.dart'
    show BullSizes, BullThemeX, BullTypographyX;
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// A centered caption that accepts the terms ("By continuing you accept the
/// terms."), with the terms word underlined; the whole line opens them.
class ExchangeAcceptTerms extends StatelessWidget {
  const ExchangeAcceptTerms({
    super.key,
    required this.sentence,
    required this.onTap,
  });

  /// The line with the translated terms word in its `{terms}` placeholder.
  final String Function(String terms) sentence;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final link = ExchangeLocalizations.of(context).exchangeTermsLink;
    final sentence = this.sentence(link);
    final at = sentence.indexOf(link);
    final style = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    return Semantics(
      button: true,
      label: sentence,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: BullSizes.touchTarget),
          child: Center(
            child: Text.rich(
              at < 0
                  ? TextSpan(text: sentence)
                  : TextSpan(
                      children: [
                        TextSpan(text: sentence.substring(0, at)),
                        TextSpan(
                          text: link,
                          style: TextStyle(
                            color: context.bull.text,
                            decoration: TextDecoration.underline,
                            decorationColor: context.bull.text,
                          ),
                        ),
                        TextSpan(text: sentence.substring(at + link.length)),
                      ],
                    ),
              style: style,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
