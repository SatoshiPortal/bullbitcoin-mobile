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
      settingsAppSettingsTitle: 'Preferences',
      preferredLanguageLabel: 'Preferred Language',
      defaultCurrencyLabel: 'Default Currency',
      validationWarning:
          'Please set both language and currency preferences before saving.',
      saveButton: 'Save',
      emailNotificationsLabel: 'Email Notifications',
      emailNotificationsDescription:
          'Receive email notifications for orders and account updates',
      retryLabel: 'Retry',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),

      language: 'EN',
      currency: 'CAD',
      emailEnabled: true,
      languages: const [
        (value: 'EN', label: 'English'),
        (value: 'FR', label: 'French'),
        (value: 'ES', label: 'Spanish'),
        (value: 'IT', label: 'Italian'),
      ],
      currencies: const [
        (value: 'USD', label: 'USD'),
        (value: 'CAD', label: 'CAD'),
        (value: 'CRC', label: 'CRC'),
        (value: 'EUR', label: 'EUR'),
        (value: 'MXN', label: 'MXN'),
        (value: 'ARS', label: 'ARS'),
        (value: 'COP', label: 'COP'),
      ],
      onLanguage: (_) {},
      onCurrency: (_) {},
      onEmail: (_) {},
      onSave: () {},
    ),
  );
}
