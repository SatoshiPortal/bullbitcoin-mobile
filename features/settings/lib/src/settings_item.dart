import 'package:all_seed_view/all_seed_view.dart';
import 'package:access/access.dart';
import 'package:primitives/primitives.dart';
import 'package:ark_pages/ark_pages.dart' show arkLocalizationsForLanguage;
import 'package:bull_ark/ark_ui.dart';
import 'package:bull_ark/bull_ark.dart' show ArkAvailability;
import 'package:settings/src/l10n.dart';
import 'package:settings/src/developer_switches.dart';
import 'package:settings/src/settings_links.dart';
import 'package:backups/backups.dart';
import 'package:bip85/bip85.dart';
import 'package:send/send.dart';
import 'package:network/network.dart';
import 'package:fees_feature/fees_feature.dart' show FeesNavigation;
import 'package:bull_exchange/bull_exchange.dart';
import 'package:wallet_import/wallet_import.dart' show ImportNavigation;
import 'package:label_editor/label_editor.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/settings_route.dart';
import 'package:settings/src/widgets/exchange_testnet_basic_auth_dialog.dart';
import 'package:silent/silent.dart';
import 'package:silent/localizations.dart';
import 'package:swap_feature/swap_feature.dart' show SwapNavigation;
import 'package:transactions/routes.dart';
import 'package:settings_pages/settings_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullIcons, BullListRowDensity, SettingsListRow;

import 'settings_menu.dart';

enum SettingsItemId {
  exchange,
  shortcuts,
  backup,
  recoveryPhrase,
  encryptedVault,
  dataBackup,
  labels,
  transactionHistory,
  walletSettings,
  appSettings,
  about,
  dangerZone,
  termsOfService,
  servicesStatus,
  importWallet,
  broadcastTransaction,
  payjoin,
  ark,
  swaps,
  electrum,
  mempool,
  feeSource,
  testnetMode,
  seedViewer,
  bip85,
  sp,
  language,
  theme,
  currency,
  bitcoinUnit,
  amountInput,
  securityPin,
  logs,
  sourceCode,
  tor,
  screenPrivacy,
  paymentAnimations,
  devMode,
  dataBackupFlag,
  testnetCredentials,
  regtestCredentials,
  errorReporting,
  permissions,
}

enum SettingsItemSection {
  root,
  moneyBackup,
  dataBackup,
  wallet,
  payments,
  servers,
  general,
  security,
  appearance,
  permissions,
  status,
  about,
  experimental,
  developerNetwork,
  secretTools,
}

typedef OpenSettingsItem = void Function(BuildContext context);

class SettingsItem {
  final SettingsItemId id;
  final SettingsItemSection section;
  final String title;
  final List<String> path;
  final IconData icon;
  final List<String> keywords;
  final bool isSuperuser;
  final bool isInlineControl;

  /// Optional secondary line under [title].
  final String? subtitle;

  final OpenSettingsItem _open;

  const SettingsItem({
    required this.id,
    required this.section,
    required this.title,
    required this.path,
    required this.icon,
    required OpenSettingsItem open,
    this.keywords = const [],
    this.isSuperuser = false,
    this.isInlineControl = false,
    this.subtitle,
  }) : _open = open; // ignore: prefer_initializing_formals

  void open(BuildContext context) => _open(context);

  SettingsEntry hubEntry({String? homeStatus}) => SettingsEntry(
    id: id.name,
    title: title,
    breadcrumbs: path,
    homeStatus: homeStatus,
    icon: switch (id) {
      SettingsItemId.backup => BullIcons.privacy,
      SettingsItemId.walletSettings => BullIcons.walletOutlined,
      SettingsItemId.servicesStatus => BullIcons.monitorHeart,
      _ => icon,
    },
    open: open,
    keywords: keywords,
    showOnHome: section == SettingsItemSection.root,
    isSuperuser: isSuperuser,
    indicatesServiceHealth: id == SettingsItemId.servicesStatus,
  );

  Widget buildTile(
    BuildContext context, {
    Widget? trailing,
    BullListRowDensity? density,
    bool enabled = true,
  }) {
    return SettingsListRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      density: density,
      enabled: enabled,
      external: section == SettingsItemSection.about,
      trailing: trailing,
      onTap: isInlineControl ? null : () => open(context),
    );
  }
}

extension SettingsItemsX on Iterable<SettingsItem> {
  SettingsItem byId(SettingsItemId id) => firstWhere((item) => item.id == id);

  Iterable<SettingsItem> inSection(SettingsItemSection section) =>
      where((item) => item.section == section);

  Iterable<SettingsItem> inOrder(
    SettingsItemSection section,
    List<SettingsItemId> order,
  ) sync* {
    final items = {for (final item in inSection(section)) item.id: item};
    for (final id in order) {
      if (items[id] case final item?) yield item;
    }
  }
}

/// The settings registry for the current context.
///
/// Every settings screen goes through this instead of calling
/// [buildSettingsItems] with its own arguments, so the superuser and dev-mode
/// gating and the platform-dependent exchange title are decided in exactly one
/// place. Search depends on that: it surfaces items from every section at once,
/// so a screen-local approximation of these flags would show the wrong rows.
List<SettingsItem> settingsItemsOf(BuildContext context) {
  final visibility = SettingsAvailabilityScope.of(context);
  final experimental = DeveloperSwitchesScope.of(context);
  final isSuperuser = context.select(
    (SettingsCubit cubit) => cubit.state.isSuperuser ?? false,
  );
  final isDevModeEnabled = context.select(
    (SettingsCubit cubit) => cubit.state.isDevModeEnabled ?? false,
  );

  final isSpWalletSetup = context.select(
    (SettingsCubit cubit) => cubit.state.isSpWalletSetup,
  );

  return buildSettingsItems(
    localization: context.loc,
    isSuperuser: isSuperuser,
    isDevModeEnabled: isDevModeEnabled,
    isSpWalletSetup: isSpWalletSetup,
    hasDataBackupFlag: visibility?.dataBackup != null,
    dataBackupAvailable: visibility?.dataBackup?.value ?? false,
    arkEnabled: experimental?.ark?.effective.value ?? true,
    silentEnabled: experimental?.silent?.effective.value ?? true,
    environment: context.select(
      (SettingsCubit cubit) => cubit.state.storedSettings?.activeNetwork,
    ),
  );
}

List<SettingsItem> buildSettingsItems({
  required SettingsLocalizations localization,
  bool isSuperuser = false,
  bool isDevModeEnabled = false,
  bool isSpWalletSetup = false,
  bool hasDataBackupFlag = false,
  bool dataBackupAvailable = false,
  bool arkEnabled = true,
  bool silentEnabled = true,
  required NetworkEnv? environment,
}) {
  final english = SettingsLocalizationsEn();
  final silent = silentCopy(localization.localeName);
  final feeSourceTitle = localization.settingsWalletFeeEstimatesTitle;
  final arkTitle = arkLocalizationsForLanguage(localization.localeName).title;
  final rootSection = localization.settingsScreenTitle;
  final backupSection = localization.settingsBackupTitle;
  final dataBackupLabels = BackupsNavigation.dataSectionLabels(
    localization.localeName,
  );
  final formerDataSection = [
    localization.settingsNotesHistorySection,
    english.settingsNotesHistorySection,
    'notes',
    'history',
  ];
  final walletSection = localization.settingsWalletTitle;
  final appSection = localization.settingsAppTitle;
  final permissionsSection = localization.permissionsTitle;
  final network = switch (environment) {
    NetworkEnv.mainnet => BitcoinNetwork.mainnet,
    NetworkEnv.testnet => BitcoinNetwork.testnet,
    NetworkEnv.regtest => BitcoinNetwork.regtest,
    NetworkEnv.signet => BitcoinNetwork.signet,
    null => null,
  };
  final includeAutoSwap =
      network != null &&
      NetworkCapabilities.supports(network, NetworkCapability.automaticSwaps);

  List<String> path(SettingsItemSection section, String title) =>
      switch (section) {
        SettingsItemSection.root => [rootSection, title],
        SettingsItemSection.moneyBackup => [
          rootSection,
          backupSection,
          localization.settingsMoneyBackupSection,
          title,
        ],
        SettingsItemSection.dataBackup => [
          rootSection,
          backupSection,
          dataBackupLabels.section,
          title,
        ],
        SettingsItemSection.wallet => [rootSection, walletSection, title],
        SettingsItemSection.payments => [
          rootSection,
          walletSection,
          localization.settingsPaymentsSection,
          title,
        ],
        SettingsItemSection.servers => [
          rootSection,
          walletSection,
          localization.settingsServersSection,
          title,
        ],
        SettingsItemSection.general => [
          rootSection,
          appSection,
          localization.settingsGeneralSection,
          title,
        ],
        SettingsItemSection.security => [
          rootSection,
          appSection,
          localization.settingsSecuritySection,
          title,
        ],
        SettingsItemSection.appearance => [
          rootSection,
          appSection,
          localization.settingsAppearanceSection,
          title,
        ],
        SettingsItemSection.permissions => [
          rootSection,
          appSection,
          localization.settingsSecuritySection,
          permissionsSection,
          title,
        ],
        SettingsItemSection.status => [
          rootSection,
          localization.settingsServiceStatusTitle,
          title,
        ],
        SettingsItemSection.about => [
          rootSection,
          localization.settingsAboutTitle,
          title,
        ],
        SettingsItemSection.experimental => [
          rootSection,
          localization.settingsDangerZoneTitle,
          localization.settingsExperimentalSection,
          title,
        ],
        SettingsItemSection.developerNetwork => [
          rootSection,
          localization.settingsDangerZoneTitle,
          localization.settingsDeveloperNetworkSection,
          title,
        ],
        SettingsItemSection.secretTools => [
          rootSection,
          localization.settingsDangerZoneTitle,
          localization.settingsSecretToolsSection,
          title,
        ],
      };

  return [
    SettingsItem(
      id: SettingsItemId.appSettings,
      section: SettingsItemSection.root,
      title: appSection,
      path: path(SettingsItemSection.root, appSection),
      icon: BullIcons.device,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchAppSettingsKeywords,
        english.settingsSearchAppSettingsKeywords,
        [english.settingsAppTitle, english.settingsAppSettingsTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.backup,
      section: SettingsItemSection.root,
      title: backupSection,
      path: path(SettingsItemSection.root, backupSection),
      icon: BullIcons.backup,
      open: BackupsNavigation.open,
      keywords: _keywords(
        localization.settingsSearchBackupKeywords,
        english.settingsSearchBackupKeywords,
        [english.settingsBackupTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.recoveryPhrase,
      section: SettingsItemSection.moneyBackup,
      title: localization.settingsRecoveryPhraseTitle,
      path: path(
        SettingsItemSection.moneyBackup,
        localization.settingsRecoveryPhraseTitle,
      ),
      icon: BullIcons.editOutlined,
      open: BackupsNavigation.openPhysical,
      keywords: _keywords(
        localization.settingsSearchStartBackupKeywords,
        english.settingsSearchStartBackupKeywords,
        [english.settingsRecoveryPhraseTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.encryptedVault,
      section: SettingsItemSection.moneyBackup,
      title: localization.settingsEncryptedVaultTitle,
      path: path(
        SettingsItemSection.moneyBackup,
        localization.settingsEncryptedVaultTitle,
      ),
      icon: BullIcons.cloudSync,
      open: BackupsNavigation.open,
      keywords: _keywords(
        localization.settingsSearchRecoverbullKeywords,
        english.settingsSearchRecoverbullKeywords,
        [english.settingsEncryptedVaultTitle],
      ),
    ),
    if (dataBackupAvailable && isSuperuser && isDevModeEnabled)
      SettingsItem(
        id: SettingsItemId.dataBackup,
        section: SettingsItemSection.dataBackup,
        title: dataBackupLabels.metadata,
        path: path(SettingsItemSection.dataBackup, dataBackupLabels.metadata),
        icon: BullIcons.cloudSync,
        open: BackupsNavigation.openDataBackup,
        keywords: [
          'metadata',
          english.settingsDataBackupTitle,
          ...formerDataSection,
        ],
      ),
    SettingsItem(
      id: SettingsItemId.labels,
      section: SettingsItemSection.dataBackup,
      title: localization.backupSettingsLabelsButton,
      path: path(
        SettingsItemSection.dataBackup,
        localization.backupSettingsLabelsButton,
      ),
      icon: BullIcons.sell,
      open: LabelEditor.open,
      keywords: _keywords(
        localization.settingsSearchLabelsKeywords,
        english.settingsSearchLabelsKeywords,
        [english.backupSettingsLabelsButton, ...formerDataSection],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.transactionHistory,
      section: SettingsItemSection.dataBackup,
      title: dataBackupLabels.transactions,
      path: path(SettingsItemSection.dataBackup, dataBackupLabels.transactions),
      icon: BullIcons.arrowDownward,
      open: (context) => TransactionsNavigation.openExport(context),
      keywords: _keywords(
        localization.settingsSearchTransactionHistoryKeywords,
        english.settingsSearchTransactionHistoryKeywords,
        [
          localization.transactionHistoryTitle,
          english.transactionHistoryTitle,
          ...formerDataSection,
        ],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.walletSettings,
      section: SettingsItemSection.root,
      title: walletSection,
      path: path(SettingsItemSection.root, walletSection),
      icon: BullIcons.currencyBitcoin,
      open: (context) =>
          context.pushNamed(SettingsRoute.walletSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchWalletSettingsKeywords,
        english.settingsSearchWalletSettingsKeywords,
        [english.settingsWalletTitle, english.settingsWalletSettingsTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.exchange,
      section: SettingsItemSection.root,
      title: localization.settingsExchangeTitle,
      path: path(SettingsItemSection.root, localization.settingsExchangeTitle),
      icon: BullIcons.swapHoriz,
      open: ExchangeAccessSettingsNavigation.open,
      keywords: _keywords(
        localization.settingsSearchExchangeKeywords,
        english.settingsSearchExchangeKeywords,
        [
          english.settingsExchangeTitle,
          english.settingsExchangeSettingsTitle,
          english.settingsAccountSettingsTitle,
        ],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.termsOfService,
      section: SettingsItemSection.about,
      title: localization.settingsTermsOfServiceTitle,
      path: path(
        SettingsItemSection.about,
        localization.settingsTermsOfServiceTitle,
      ),
      icon: BullIcons.description,
      open: (_) => launchUrl(
        Uri.parse(SettingsLinks.termsAndConditionsLink),
        mode: LaunchMode.inAppBrowserView,
      ),
      keywords: _keywords(
        localization.settingsSearchTermsOfServiceKeywords,
        english.settingsSearchTermsOfServiceKeywords,
        [english.settingsTermsOfServiceTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.servicesStatus,
      section: SettingsItemSection.root,
      title: localization.settingsServiceStatusTitle,
      path: path(
        SettingsItemSection.root,
        localization.settingsServiceStatusTitle,
      ),
      icon: BullIcons.monitorHeart,
      open: (context) =>
          NetworkNavigation.open(context, section: NetworkSection.status),
      keywords: _keywords(
        localization.settingsSearchServicesStatusKeywords,
        english.settingsSearchServicesStatusKeywords,
        [english.settingsServiceStatusTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.logs,
      section: SettingsItemSection.status,
      title: localization.logSettingsLogsTitle,
      path: path(SettingsItemSection.status, localization.logSettingsLogsTitle),
      icon: BullIcons.receiptLong,
      open: (context) => context.pushNamed('logs'),
      keywords: _keywords(
        localization.settingsSearchLogsKeywords,
        english.settingsSearchLogsKeywords,
        [english.logSettingsLogsTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.sourceCode,
      section: SettingsItemSection.about,
      title: localization.settingsSourceCodeTitle,
      path: path(
        SettingsItemSection.about,
        localization.settingsSourceCodeTitle,
      ),
      icon: BullIcons.code,
      open: (_) => launchUrl(
        Uri.parse(SettingsLinks.githubSupportLink),
        mode: LaunchMode.externalApplication,
      ),
      keywords: [
        localization.settingsSourceCodeTitle,
        english.settingsSourceCodeTitle,
        'GitHub',
      ],
    ),
    SettingsItem(
      id: SettingsItemId.about,
      section: SettingsItemSection.root,
      title: localization.settingsAboutTitle,
      path: path(SettingsItemSection.root, localization.settingsAboutTitle),
      icon: BullIcons.infoOutline,
      open: (context) => context.pushNamed(SettingsRoute.about.routeName),
    ),
    if (isSuperuser)
      SettingsItem(
        id: SettingsItemId.dangerZone,
        section: SettingsItemSection.root,
        title: localization.settingsDangerZoneTitle,
        path: path(
          SettingsItemSection.root,
          localization.settingsDangerZoneTitle,
        ),
        icon: BullIcons.warningAmber,
        open: (context) =>
            context.pushNamed(SettingsRoute.experimental.routeName),
        isSuperuser: true,
      ),
    SettingsItem(
      id: SettingsItemId.importWallet,
      section: SettingsItemSection.wallet,
      title: localization.walletSettingsImportWalletTitle,
      path: path(
        SettingsItemSection.wallet,
        localization.walletSettingsImportWalletTitle,
      ),
      icon: BullIcons.addCircleOutline,
      open: (context) => ImportNavigation.open(context),
      keywords: _keywords(
        localization.settingsSearchImportWalletKeywords,
        english.settingsSearchImportWalletKeywords,
        [english.walletSettingsImportWalletTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.broadcastTransaction,
      section: SettingsItemSection.wallet,
      title: localization.bitcoinSettingsBroadcastTransactionTitle,
      path: path(
        SettingsItemSection.wallet,
        localization.bitcoinSettingsBroadcastTransactionTitle,
      ),
      icon: BullIcons.broadcast,
      open: (context) =>
          context.pushNamed(BroadcastSignedTxRoute.broadcastHome.name),
      keywords: _keywords(
        localization.settingsSearchBroadcastTransactionKeywords,
        english.settingsSearchBroadcastTransactionKeywords,
        [english.bitcoinSettingsBroadcastTransactionTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.payjoin,
      section: SettingsItemSection.payments,
      title: localization.bitcoinSettingsPayjoinTitle,
      path: path(
        SettingsItemSection.payments,
        localization.bitcoinSettingsPayjoinTitle,
      ),
      icon: BullIcons.callMerge,
      open: (context) =>
          context.pushNamed(SettingsRoute.payjoinSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchPayjoinKeywords,
        english.settingsSearchPayjoinKeywords,
        [english.bitcoinSettingsPayjoinTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.swaps,
      section: SettingsItemSection.payments,
      title: SwapNavigation.settingsTitle(localization.localeName),
      path: path(
        SettingsItemSection.payments,
        SwapNavigation.settingsTitle(localization.localeName),
      ),
      icon: BullIcons.swapHoriz,
      open: SwapNavigation.openSettings,
      keywords: _keywords(
        localization.settingsSearchSwapsKeywords,
        english.settingsSearchSwapsKeywords,
        [
          ...SwapNavigation.settingsSearchTerms(
            localization.localeName,
            includeAutoSwap: includeAutoSwap,
          ),
          ...SwapNavigation.settingsSearchTerms(
            english.localeName,
            includeAutoSwap: includeAutoSwap,
          ),
          ...localization.settingsSearchSwapRestoreKeywords.split('|'),
          ...english.settingsSearchSwapRestoreKeywords.split('|'),
          localization.swapRestoreTitle,
          english.swapRestoreTitle,
          if (includeAutoSwap) ...[
            ...localization.settingsSearchAutoswapKeywords.split('|'),
            ...english.settingsSearchAutoswapKeywords.split('|'),
            localization.bitcoinSettingsAutoTransferTitle,
            english.bitcoinSettingsAutoTransferTitle,
          ],
        ],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.electrum,
      section: SettingsItemSection.servers,
      title: localization.bitcoinSettingsElectrumServerTitle,
      path: path(
        SettingsItemSection.servers,
        localization.bitcoinSettingsElectrumServerTitle,
      ),
      icon: BullIcons.accountTree,
      open: (context) =>
          NetworkNavigation.open(context, section: NetworkSection.electrum),
      keywords: _keywords(
        localization.settingsSearchElectrumKeywords,
        english.settingsSearchElectrumKeywords,
        [english.bitcoinSettingsElectrumServerTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.mempool,
      section: SettingsItemSection.servers,
      title: localization.bitcoinSettingsMempoolServerTitle,
      path: path(
        SettingsItemSection.servers,
        localization.bitcoinSettingsMempoolServerTitle,
      ),
      icon: BullIcons.memory,
      open: (context) =>
          NetworkNavigation.open(context, section: NetworkSection.mempool),
      keywords: _keywords(
        localization.settingsSearchMempoolKeywords,
        english.settingsSearchMempoolKeywords,
        [english.bitcoinSettingsMempoolServerTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.feeSource,
      section: SettingsItemSection.payments,
      title: feeSourceTitle,
      path: path(SettingsItemSection.payments, feeSourceTitle),
      icon: BullIcons.tune,
      open: FeesNavigation.openSettings,
      keywords: _keywords(
        localization.settingsSearchFeeSourceKeywords,
        english.settingsSearchFeeSourceKeywords,
        [
          FeesNavigation.settingsTitle(localization.localeName),
          FeesNavigation.settingsTitle('en'),
          'Electrum',
          'Mempool',
        ],
      ),
    ),
    if (isSuperuser)
      SettingsItem(
        id: SettingsItemId.seedViewer,
        section: SettingsItemSection.secretTools,
        title: localization.allSeedViewTitle,
        path: path(
          SettingsItemSection.secretTools,
          localization.allSeedViewTitle,
        ),
        icon: BullIcons.vpnKeyOutlined,
        open: (context) =>
            context.pushNamed<void>(AllSeedViewRoute.allSeedView.name),
        keywords: _keywords(
          localization.settingsSearchSeedViewerKeywords,
          english.settingsSearchSeedViewerKeywords,
          [english.allSeedViewTitle],
        ),
        isSuperuser: true,
      ),
    if (isSuperuser && isDevModeEnabled)
      SettingsItem(
        id: SettingsItemId.bip85,
        section: SettingsItemSection.secretTools,
        title: localization.bitcoinSettingsBip85EntropiesTitle,
        path: path(
          SettingsItemSection.secretTools,
          localization.bitcoinSettingsBip85EntropiesTitle,
        ),
        icon: BullIcons.scienceOutlined,
        open: const Bip85Route().push,
        keywords: _keywords(
          localization.settingsSearchBip85Keywords,
          english.settingsSearchBip85Keywords,
          [english.bitcoinSettingsBip85EntropiesTitle],
        ),
        isSuperuser: true,
      ),
    if (arkEnabled &&
        ArkAvailability.visible(environment, isSuperuser, isDevModeEnabled))
      SettingsItem(
        id: SettingsItemId.ark,
        section: SettingsItemSection.experimental,
        title: arkTitle,
        path: path(SettingsItemSection.experimental, arkTitle),
        icon: BullIcons.walletOutlined,
        open: ArkNavigation.open,
        isSuperuser: true,
      ),
    // One row either way: it offers to create the SP wallet until there is one,
    // then opens the wallet.
    if (silentEnabled &&
        SilentAvailability.visible(environment, isSuperuser, isDevModeEnabled))
      SettingsItem(
        id: SettingsItemId.sp,
        section: SettingsItemSection.experimental,
        title: localization.settingsSilentPaymentsTitle,
        path: path(
          SettingsItemSection.experimental,
          localization.settingsSilentPaymentsTitle,
        ),
        keywords: [silent.silentSettingsTitle, silent.silentSetupTitle],
        icon: BullIcons.visibilityOff,
        open: (context) async {
          await SilentNavigation.openFromSettings(
            context,
            isSetUp: isSpWalletSetup,
          );
          if (context.mounted) {
            await context.read<SettingsCubit>().checkSpWalletSetup();
          }
        },
        isSuperuser: true,
      ),
    SettingsItem(
      id: SettingsItemId.language,
      section: SettingsItemSection.general,
      title: localization.settingsLanguageTitle,
      path: path(
        SettingsItemSection.general,
        localization.settingsLanguageTitle,
      ),
      icon: BullIcons.language,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchLanguageKeywords,
        english.settingsSearchLanguageKeywords,
        [english.settingsLanguageTitle],
      ),
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.currency,
      section: SettingsItemSection.general,
      title: localization.settingsCurrencyTitle,
      path: path(
        SettingsItemSection.general,
        localization.settingsCurrencyTitle,
      ),
      icon: BullIcons.payments,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchCurrencyKeywords,
        english.settingsSearchCurrencyKeywords,
        [english.settingsCurrencyTitle],
      ),
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.bitcoinUnit,
      section: SettingsItemSection.general,
      title: localization.settingsBitcoinUnitTitle,
      path: path(
        SettingsItemSection.general,
        localization.settingsBitcoinUnitTitle,
      ),
      icon: BullIcons.currencyBitcoin,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: ['BTC', 'sats', english.settingsBitcoinUnitTitle],
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.amountInput,
      section: SettingsItemSection.general,
      title: localization.amountInputTitle,
      path: path(SettingsItemSection.general, localization.amountInputTitle),
      icon: BullIcons.calculateOutlined,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: [english.amountInputTitle, 'Default amount input'],
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.shortcuts,
      section: SettingsItemSection.general,
      title: localization.quickActionsSettingsTitle,
      path: path(
        SettingsItemSection.general,
        localization.quickActionsSettingsTitle,
      ),
      icon: BullIcons.tune,
      open: (context) => context.pushNamed(SettingsRoute.shortcuts.routeName),
      keywords: _keywords(
        localization.settingsSearchShortcutsKeywords,
        english.settingsSearchShortcutsKeywords,
        [english.quickActionsSettingsTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.securityPin,
      section: SettingsItemSection.security,
      title: localization.settingsSecurityPinTitle,
      path: path(
        SettingsItemSection.security,
        localization.settingsSecurityPinTitle,
      ),
      icon: BullIcons.pinOutlined,
      open: (context) => const PinSettingsRouteData().push(context),
      keywords: _keywords(
        localization.settingsSearchSecurityPinKeywords,
        english.settingsSearchSecurityPinKeywords,
        [english.settingsSecurityPinTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.tor,
      section: SettingsItemSection.security,
      title: localization.torSettingsTitle,
      path: path(SettingsItemSection.security, localization.torSettingsTitle),
      icon: BullIcons.vpnLock,
      open: (context) =>
          NetworkNavigation.open(context, section: NetworkSection.tor),
      keywords: _keywords(
        localization.settingsSearchTorKeywords,
        english.settingsSearchTorKeywords,
        [english.torSettingsTitle],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.theme,
      section: SettingsItemSection.appearance,
      title: localization.settingsDarkModeTitle,
      path: path(
        SettingsItemSection.appearance,
        localization.settingsDarkModeTitle,
      ),
      icon: BullIcons.paletteOutlined,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchThemeKeywords,
        english.settingsSearchThemeKeywords,
        [
          localization.settingsThemeTitle,
          english.settingsThemeTitle,
          english.settingsDarkModeTitle,
        ],
      ),
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.screenPrivacy,
      section: SettingsItemSection.security,
      title: localization.settingsScreenPrivacyTitle,
      path: path(
        SettingsItemSection.security,
        localization.settingsScreenPrivacyTitle,
      ),
      icon: BullIcons.screenshotMonitor,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchScreenPrivacyKeywords,
        english.settingsSearchScreenPrivacyKeywords,
        [english.settingsScreenPrivacyTitle],
      ),
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.paymentAnimations,
      section: SettingsItemSection.appearance,
      title: localization.settingsPaymentAnimationsTitle,
      path: path(
        SettingsItemSection.appearance,
        localization.settingsPaymentAnimationsTitle,
      ),
      icon: BullIcons.swipe,
      open: (context) => context.pushNamed(SettingsRoute.appSettings.routeName),
      keywords: _keywords(
        localization.settingsSearchPaymentAnimationsKeywords,
        english.settingsSearchPaymentAnimationsKeywords,
        [english.settingsPaymentAnimationsTitle],
      ),
      isInlineControl: true,
    ),
    SettingsItem(
      id: SettingsItemId.errorReporting,
      section: SettingsItemSection.permissions,
      title: localization.errorReportingConsentTitle,
      path: path(
        SettingsItemSection.permissions,
        localization.errorReportingConsentTitle,
      ),
      icon: BullIcons.bugReportOutlined,
      open: (context) => context.pushNamed(SettingsRoute.permissions.routeName),
      keywords: _keywords(
        localization.settingsSearchErrorReportingKeywords,
        english.settingsSearchErrorReportingKeywords,
        [
          english.settingsErrorReportingTitle,
          english.errorReportingConsentTitle,
        ],
      ),
    ),
    SettingsItem(
      id: SettingsItemId.permissions,
      section: SettingsItemSection.security,
      title: localization.permissionsTitle,
      path: path(SettingsItemSection.security, localization.permissionsTitle),
      icon: BullIcons.verifiedOutlined,
      open: (context) => context.pushNamed(SettingsRoute.permissions.routeName),
      keywords: _keywords(
        localization.settingsSearchPermissionsKeywords,
        english.settingsSearchPermissionsKeywords,
        [english.permissionsTitle],
      ),
    ),
    if (isSuperuser)
      SettingsItem(
        id: SettingsItemId.devMode,
        section: SettingsItemSection.experimental,
        title: localization.appSettingsDevModeTitle,
        path: path(
          SettingsItemSection.experimental,
          localization.appSettingsDevModeTitle,
        ),
        icon: BullIcons.scienceOutlined,
        open: (context) =>
            context.pushNamed(SettingsRoute.experimental.routeName),
        keywords: _keywords(
          localization.settingsSearchDevModeKeywords,
          english.settingsSearchDevModeKeywords,
          [english.appSettingsDevModeTitle],
        ),
        isSuperuser: true,
        isInlineControl: true,
      ),
    if (isSuperuser && isDevModeEnabled && hasDataBackupFlag)
      SettingsItem(
        id: SettingsItemId.dataBackupFlag,
        section: SettingsItemSection.experimental,
        title: localization.settingsDataBackupTitle,
        path: path(
          SettingsItemSection.experimental,
          localization.settingsDataBackupTitle,
        ),
        icon: BullIcons.cloudSync,
        open: (context) =>
            context.pushNamed(SettingsRoute.experimental.routeName),
        keywords: ['metadata', english.settingsDataBackupTitle],
        isSuperuser: true,
        isInlineControl: true,
      ),
    if (isSuperuser)
      SettingsItem(
        id: SettingsItemId.testnetMode,
        section: SettingsItemSection.developerNetwork,
        title: localization.networkSelectorTitle,
        path: path(
          SettingsItemSection.developerNetwork,
          localization.networkSelectorTitle,
        ),
        icon: BullIcons.accountTree,
        open: (context) =>
            context.pushNamed(SettingsRoute.experimental.routeName),
        keywords: _keywords(
          localization.settingsSearchTestnetModeKeywords,
          english.settingsSearchTestnetModeKeywords,
          [english.bitcoinSettingsTestnetModeTitle],
        ),
        isSuperuser: true,
        isInlineControl: true,
      ),
    if (isSuperuser && environment == NetworkEnv.testnet)
      SettingsItem(
        id: SettingsItemId.testnetCredentials,
        section: SettingsItemSection.experimental,
        title: localization.exchangeTestnetBasicAuthTitle,
        path: path(
          SettingsItemSection.experimental,
          localization.exchangeTestnetBasicAuthTitle,
        ),
        icon: BullIcons.lockOutlined,
        open: showExchangeTestnetBasicAuthDialog,
        isSuperuser: true,
        keywords: _keywords(
          localization.settingsSearchTestnetCredentialsKeywords,
          english.settingsSearchTestnetCredentialsKeywords,
          [english.exchangeTestnetBasicAuthTitle],
        ),
      ),
    if (isSuperuser &&
        environment == NetworkEnv.regtest &&
        RegtestProfile.fromBuildEnvironment()?.asksForLogin == true)
      SettingsItem(
        id: SettingsItemId.regtestCredentials,
        section: SettingsItemSection.experimental,
        title: localization.exchangeRegtestBasicAuthTitle,
        path: path(
          SettingsItemSection.experimental,
          localization.exchangeRegtestBasicAuthTitle,
        ),
        icon: BullIcons.lockOutlined,
        open: showRegtestBasicAuthDialog,
        isSuperuser: true,
        keywords: _keywords(
          localization.settingsSearchRegtestCredentialsKeywords,
          english.settingsSearchRegtestCredentialsKeywords,
          [english.exchangeRegtestBasicAuthTitle],
        ),
      ),
  ].where((item) {
    final capability = switch (item.id) {
      SettingsItemId.exchange => NetworkCapability.exchange,
      SettingsItemId.payjoin => NetworkCapability.payjoin,
      SettingsItemId.mempool ||
      SettingsItemId.feeSource => NetworkCapability.publicFeeEstimates,
      _ => null,
    };
    if (capability == null) return true;
    if (network == null) return false;
    return NetworkCapabilities.supports(network, capability);
  }).toList();
}

List<String> _keywords(
  String localized,
  String english,
  Iterable<String> englishFallbacks,
) => {...localized.split('|'), ...english.split('|'), ...englishFallbacks}
    .map((keyword) => keyword.trim())
    .where((keyword) => keyword.isNotEmpty)
    .toList();
