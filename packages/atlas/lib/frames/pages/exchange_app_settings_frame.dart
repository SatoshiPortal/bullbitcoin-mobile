import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAppSettingsPage;
import 'package:material_ui/material_ui.dart';

class ExchangeAppSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAppSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeAppSettingsPage(
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),

      language: 'EN',
      currency: 'CAD',
      emailEnabled: true,
      languages: [
        for (final language in const {
          'EN': 'English',
          'FR': 'French',
          'ES': 'Spanish',
          'IT': 'Italian',
        }.entries)
          (value: language.key, label: language.value),
      ],
      currencies: [
        for (final code in const [
          'USD',
          'CAD',
          'CRC',
          'EUR',
          'MXN',
          'ARS',
          'COP',
        ])
          (value: code, label: code),
      ],
      onLanguage: (_) {},
      onCurrency: (_) {},
      onEmail: (_) {},
      onSave: () {},
    ),
  );
}
