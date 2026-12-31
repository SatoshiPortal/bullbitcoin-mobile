import 'package:material_ui/material_ui.dart' show Widget;
import 'package:widgetbook/widgetbook.dart';

import 'amount_use_cases.dart';
import 'catalogue_story.dart';
import 'receive_use_cases.dart';
import 'status_block_use_cases.dart';
import 'use_cases/animations.dart';
import 'use_cases/foundation.dart';
import 'use_cases/transactions.dart';
import 'use_cases/use_cases.dart';
import 'use_cases/wallet_home_use_case.dart';

/// The literal registry also supplies the published docs site inventory.
List<Component<Widget, StoryArgs<Widget>>> catalogueComponents() => [
  Component(
    name: 'FoundationColours',
    path: 'Foundation',
    stories: [
      CatalogueStory(name: 'Colours', builder: foundationColoursUseCase),
    ],
  ),
  Component(
    name: 'FoundationRadius',
    path: 'Foundation',
    stories: [CatalogueStory(name: 'Radius', builder: foundationRadiusUseCase)],
  ),
  Component(
    name: 'FoundationSpacing',
    path: 'Foundation',
    stories: [
      CatalogueStory(name: 'Spacing', builder: foundationSpacingUseCase),
    ],
  ),
  Component(
    name: 'FoundationTextStyles',
    path: 'Foundation',
    stories: [
      CatalogueStory(name: 'TextStyles', builder: foundationTextStylesUseCase),
    ],
  ),
  Component(
    name: 'BullActionStack',
    path: 'Transactions',
    stories: [
      CatalogueStory(
        name: 'Primary and alternatives',
        builder: transactionActionStack,
      ),
    ],
  ),
  Component(
    name: 'BullAmountHero',
    path: 'Transactions',
    stories: [
      CatalogueStory(name: 'Signed with status', builder: transactionAmount),
    ],
  ),
  Component(
    name: 'BullCopyValue',
    path: 'Transactions',
    stories: [
      CatalogueStory(name: 'Copy on tap', builder: transactionCopyValue),
    ],
  ),
  Component(
    name: 'BullDetailsSkeleton',
    path: 'Transactions',
    stories: [
      CatalogueStory(
        name: 'Waiting for details',
        builder: transactionDetailsSkeleton,
      ),
    ],
  ),
  Component(
    name: 'BullFeeSheet',
    path: 'Transactions',
    stories: [CatalogueStory(name: 'Invoice fees', builder: transactionFees)],
  ),
  Component(
    name: 'BullValueSheet',
    path: 'Transactions',
    stories: [
      CatalogueStory(
        name: 'Full transaction identifier',
        builder: transactionIdentifier,
      ),
    ],
  ),
  Component(
    name: 'BullNoteRow',
    path: 'Transactions',
    stories: [
      CatalogueStory(name: 'Copy or delete a note', builder: transactionNote),
    ],
  ),
  Component(
    name: 'BullNotice',
    path: 'Transactions',
    stories: [
      CatalogueStory(
        name: 'Tinted warning and error',
        builder: transactionNotices,
      ),
    ],
  ),
  Component(
    name: 'BullStatusSkeleton',
    path: 'Transactions',
    stories: [
      CatalogueStory(
        name: 'Waiting for status',
        builder: transactionStatusSkeleton,
      ),
    ],
  ),
  Component(
    name: 'BullTextLink',
    path: 'Transactions',
    stories: [
      CatalogueStory(name: 'Transaction ID', builder: transactionLinks),
    ],
  ),
  Component(
    name: 'WalletHomePage',
    stories: [
      CatalogueStory.withArgs(
        name: 'Wallet home',
        preview: walletHomeUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullPaymentTransition',
    path: '[Animations]/Ark',
    stories: [
      CatalogueStory.withArgs(name: 'Live', preview: animationsArkLive()),
      CatalogueStory.withArgs(
        name: 'Storyboard',
        preview: animationsArkStoryboard(),
      ),
    ],
  ),
  Component(
    name: 'BullPaymentTransition',
    path: '[Animations]/Exchange',
    stories: [
      CatalogueStory.withArgs(name: 'Live', preview: animationsExchangeLive()),
      CatalogueStory.withArgs(
        name: 'Storyboard',
        preview: animationsExchangeStoryboard(),
      ),
    ],
  ),
  Component(
    name: 'BullPaymentTransition',
    path: '[Animations]/Onboarding',
    stories: [
      CatalogueStory.withArgs(
        name: 'Live',
        preview: animationsOnboardingLive(),
      ),
      CatalogueStory.withArgs(
        name: 'Storyboard',
        preview: animationsOnboardingStoryboard(),
      ),
    ],
  ),
  Component(
    name: 'BullPaymentTransition',
    path: '[Animations]/Payment',
    stories: [
      CatalogueStory.withArgs(name: 'Live', preview: animationsPaymentLive()),
      CatalogueStory.withArgs(
        name: 'Storyboard',
        preview: animationsPaymentStoryboard(),
      ),
    ],
  ),
  Component(
    name: 'BullRecoverBullConnection',
    path: '[Animations]/RecoverBull',
    stories: [
      CatalogueStory.withArgs(
        name: 'Live',
        preview: animationsConnectionLive(),
      ),
      CatalogueStory.withArgs(
        name: 'Storyboard',
        preview: animationsConnectionStoryboard(),
      ),
    ],
  ),
  Component(
    name: 'BullRecoverBullVault',
    path: '[Animations]/RecoverBull',
    stories: [
      CatalogueStory.withArgs(name: 'Live', preview: animationsVaultLive()),
      CatalogueStory.withArgs(
        name: 'Storyboard',
        preview: animationsVaultStoryboard(),
      ),
    ],
  ),
  Component(
    name: 'BullAdvancedOptionsLink',
    path: 'buttons',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullAdvancedOptionsLinkUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullButton',
    path: 'buttons',
    stories: [
      CatalogueStory.withArgs(
        name: 'Primary',
        preview: bullButtonPrimaryUseCase(),
      ),
      CatalogueStory.withArgs(
        name: 'Secondary',
        preview: bullButtonSecondaryUseCase(),
      ),
      CatalogueStory.withArgs(
        name: 'Secondary ink',
        preview: bullButtonSecondaryInkUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullViewerActionButton',
    path: 'buttons',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullViewerActionButtonUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullPageShell',
    path: 'chrome',
    stories: [
      CatalogueStory(name: 'Collapsing title', builder: bullPageShellUseCase),
    ],
  ),
  Component(
    name: 'BullPinnedActions',
    path: 'layout',
    stories: [
      CatalogueStory(
        name: 'Scrollable form',
        builder: bullPinnedActionsUseCase,
      ),
    ],
  ),
  Component(
    name: 'BullScaffold',
    path: 'chrome',
    stories: [CatalogueStory(name: 'Default', builder: bullScaffoldUseCase)],
  ),
  Component(
    name: 'BullSelectionActionBar',
    path: 'chrome',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullSelectionActionBarUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullSuccessScreen',
    path: 'chrome',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullSuccessScreenUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullTopBar',
    path: 'chrome',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullTopBarUseCase()),
    ],
  ),
  Component(
    name: 'BullSegmented',
    path: 'controls',
    stories: [
      CatalogueStory(name: 'Single select', builder: bullSegmentedUseCase),
      CatalogueStory(
        name: 'With disabled item',
        builder: bullSegmentedDisabledUseCase,
      ),
    ],
  ),
  Component(
    name: 'BullSwitch',
    path: 'controls',
    stories: [
      CatalogueStory.withArgs(name: 'Off', preview: bullSwitchOffUseCase()),
      CatalogueStory(name: 'On', builder: bullSwitchOnUseCase),
    ],
  ),
  Component(
    name: 'BullAmount',
    path: 'data_display',
    stories: [
      CatalogueStory(name: 'Bitcoin denominations', builder: bitcoinAmounts),
    ],
  ),
  Component(
    name: 'BullBackupOptionCard',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullBackupOptionCardUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullBadge',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(name: 'Label', preview: bullBadgeUseCase()),
    ],
  ),
  Component(
    name: 'BullBorderedTile',
    path: 'data_display',
    stories: [
      CatalogueStory(name: 'Default', builder: bullBorderedTileUseCase),
    ],
  ),
  Component(
    name: 'BullDetailsTable',
    path: 'data_display',
    stories: [
      CatalogueStory(name: 'Default', builder: bullDetailsTableUseCase),
    ],
  ),
  Component(
    name: 'BullInfoBar',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullInfoBarUseCase()),
    ],
  ),
  Component(
    name: 'BullInfoCard',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullInfoCardUseCase()),
    ],
  ),
  Component(
    name: 'BullLabelChip',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullLabelChipUseCase()),
    ],
  ),
  Component(
    name: 'BullOptionsTag',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullOptionsTagUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullServerTile',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullServerTileUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullSettingsEntryItem',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullSettingsEntryItemUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullStatTile',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullStatTileUseCase()),
    ],
  ),
  Component(
    name: 'BullText',
    path: 'data_display',
    stories: [
      CatalogueStory.withArgs(name: 'Type scale', preview: bullTextUseCase()),
    ],
  ),
  Component(
    name: 'BullCountdown',
    path: 'feedback',
    stories: [
      CatalogueStory(name: 'Almost done', builder: bullCountdownShortUseCase),
      CatalogueStory.withArgs(
        name: 'Counting down',
        preview: bullCountdownUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullErrorState',
    path: 'feedback',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullErrorStateUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullFadingLinearProgress',
    path: 'feedback',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullFadingLinearProgressUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullGuidanceBlock',
    path: 'feedback',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullGuidanceBlockUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullPullableBody',
    path: 'feedback',
    stories: [
      CatalogueStory(name: 'Default', builder: bullPullableBodyUseCase),
    ],
  ),
  Component(
    name: 'BullRefreshIndicator',
    path: 'feedback',
    stories: [
      CatalogueStory(name: 'Default', builder: bullRefreshIndicatorUseCase),
    ],
  ),
  Component(
    name: 'BullShimmerBox',
    path: 'feedback',
    stories: [
      CatalogueStory.withArgs(name: 'Box', preview: bullShimmerBoxUseCase()),
    ],
  ),
  Component(
    name: 'BullShimmerLine',
    path: 'feedback',
    stories: [CatalogueStory(name: 'Line', builder: bullShimmerLineUseCase)],
  ),
  Component(
    name: 'BullSnackBar',
    path: 'feedback',
    stories: [
      CatalogueStory.withArgs(
        name: 'Show (tap)',
        preview: bullSnackBarUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullCheckbox',
    path: 'inputs',
    stories: [
      CatalogueStory(name: 'Checked', builder: bullCheckboxCheckedUseCase),
      CatalogueStory.withArgs(
        name: 'Unchecked',
        preview: bullCheckboxUncheckedUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullCopyField',
    path: 'inputs',
    stories: [
      CatalogueStory.withArgs(
        name: 'Read-only identifier',
        preview: bullCopyFieldUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullDropdown',
    path: 'inputs',
    stories: [
      CatalogueStory(name: 'Closed', builder: bullDropdownClosedUseCase),
      CatalogueStory(
        name: 'Open menu (interact)',
        builder: bullDropdownOpenUseCase,
      ),
    ],
  ),
  Component(
    name: 'BullFilterChip',
    path: 'inputs',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullFilterChipUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullInputAction',
    path: 'inputs',
    stories: [
      CatalogueStory(
        name: 'Visibility toggle',
        builder: bullInputActionUseCase,
      ),
    ],
  ),
  Component(
    name: 'BullInputText',
    path: 'inputs',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullInputTextUseCase()),
    ],
  ),
  Component(
    name: 'BullMnemonicKeyboard',
    path: 'inputs',
    stories: [
      CatalogueStory(
        name: 'AZERTY with accents',
        builder: bullMnemonicKeyboardAccentsUseCase,
      ),
      CatalogueStory(
        name: 'Character grid',
        builder: bullMnemonicKeyboardGridUseCase,
      ),
      CatalogueStory.withArgs(
        name: 'QWERTY',
        preview: bullMnemonicKeyboardUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullPinPad',
    path: 'inputs',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullPinPadUseCase()),
    ],
  ),
  Component(
    name: 'BullSelectorField',
    path: 'inputs',
    stories: [
      CatalogueStory(
        name: 'Currency picker',
        builder: bullSelectorFieldUseCase,
      ),
    ],
  ),
  Component(
    name: 'BullSwitchField',
    path: 'inputs',
    stories: [
      CatalogueStory(name: 'Form toggle', builder: bullSwitchFieldUseCase),
    ],
  ),
  Component(
    name: 'BullValueLink',
    path: 'inputs',
    stories: [
      CatalogueStory(name: 'Public reference', builder: bullValueLinkUseCase),
    ],
  ),
  Component(
    name: 'BullSelectableList',
    path: 'inputs',
    stories: [
      CatalogueStory(name: 'Default', builder: bullSelectableListUseCase),
    ],
  ),
  Component(
    name: 'BullCarousel',
    path: 'layout',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullCarouselUseCase()),
    ],
  ),
  Component(
    name: 'BullScrollableColumn',
    path: 'layout',
    stories: [
      CatalogueStory(name: 'Default', builder: bullScrollableColumnUseCase),
    ],
  ),
  Component(
    name: 'BullStackedPage',
    path: 'layout',
    stories: [CatalogueStory(name: 'Default', builder: bullStackedPageUseCase)],
  ),
  Component(
    name: 'BullBottomSheet',
    path: 'overlays',
    stories: [CatalogueStory(name: 'Inline', builder: bullBottomSheetUseCase)],
  ),
  Component(
    name: 'BullConfirmDialog',
    path: 'overlays',
    stories: [
      CatalogueStory.withArgs(
        name: 'Inline',
        preview: bullConfirmDialogUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullDialog',
    path: 'overlays',
    stories: [CatalogueStory(name: 'Inline', builder: bullDialogUseCase)],
  ),
  Component(
    name: 'BullInstructionsSheet',
    path: 'overlays',
    stories: [
      CatalogueStory.withArgs(
        name: 'Inline',
        preview: bullInstructionsSheetUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullPickerSheet',
    path: 'overlays',
    stories: [CatalogueStory(name: 'Inline', builder: bullPickerSheetUseCase)],
  ),
  Component(
    name: 'BullFilterSheet',
    path: 'overlays',
    stories: [CatalogueStory(name: 'Inline', builder: bullFilterSheetUseCase)],
  ),
  Component(
    name: 'BullSheetContent',
    path: 'overlays',
    stories: [
      CatalogueStory(name: 'Scrolling form', builder: bullSheetContentUseCase),
    ],
  ),
  Component(
    name: 'BullSupportButton',
    path: 'support',
    stories: [
      CatalogueStory.withArgs(
        name: 'Default',
        preview: bullSupportButtonUseCase(),
      ),
    ],
  ),
  Component(
    name: 'BullIcon',
    path: 'theme',
    stories: [
      CatalogueStory.withArgs(name: 'Default', preview: bullIconUseCase()),
    ],
  ),
  Component(
    name: 'BullStatusBlock',
    stories: [
      CatalogueStory(name: 'Connection states', builder: connectionStatus),
    ],
  ),
  Component(
    name: 'Receive',
    path: 'Pages',
    stories: [
      CatalogueStory(name: 'Bitcoin receive', builder: bitcoinReceive),
      CatalogueStory(name: 'Grouped options', builder: receiveFieldGroup),
    ],
  ),
];
