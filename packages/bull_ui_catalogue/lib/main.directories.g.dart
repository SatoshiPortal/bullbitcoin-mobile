// dart format width=80
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_import, prefer_relative_imports, directives_ordering

// GENERATED CODE - DO NOT MODIFY BY HAND

// **************************************************************************
// AppGenerator
// **************************************************************************

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'package:bull_ui_catalogue/amount_use_cases.dart'
    as _bull_ui_catalogue_amount_use_cases;
import 'package:bull_ui_catalogue/use_cases/animations.dart'
    as _bull_ui_catalogue_use_cases_animations;
import 'package:bull_ui_catalogue/use_cases/foundation.dart'
    as _bull_ui_catalogue_use_cases_foundation;
import 'package:bull_ui_catalogue/use_cases/transactions.dart'
    as _bull_ui_catalogue_use_cases_transactions;
import 'package:bull_ui_catalogue/use_cases/use_cases.dart'
    as _bull_ui_catalogue_use_cases_use_cases;
import 'package:bull_ui_catalogue/use_cases/wallet_home_use_case.dart'
    as _bull_ui_catalogue_use_cases_wallet_home_use_case;
import 'package:widgetbook/widgetbook.dart' as _widgetbook;

final directories = <_widgetbook.WidgetbookNode>[
  _widgetbook.WidgetbookFolder(
    name: 'Foundation',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'FoundationColours',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Colours',
            builder: _bull_ui_catalogue_use_cases_foundation
                .foundationColoursUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'FoundationRadius',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Radius',
            builder:
                _bull_ui_catalogue_use_cases_foundation.foundationRadiusUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'FoundationSpacing',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Spacing',
            builder: _bull_ui_catalogue_use_cases_foundation
                .foundationSpacingUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'FoundationTextStyles',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'TextStyles',
            builder: _bull_ui_catalogue_use_cases_foundation
                .foundationTextStylesUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'Transactions',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullActionStack',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Primary and alternatives',
            builder: _bull_ui_catalogue_use_cases_transactions
                .transactionActionStack,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullAmountHero',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Signed with status',
            builder:
                _bull_ui_catalogue_use_cases_transactions.transactionAmount,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullCopyValue',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Copy on tap',
            builder:
                _bull_ui_catalogue_use_cases_transactions.transactionCopyValue,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullDetailsSkeleton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Waiting for details',
            builder: _bull_ui_catalogue_use_cases_transactions
                .transactionDetailsSkeleton,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullFeeSheet',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Invoice fees',
            builder: _bull_ui_catalogue_use_cases_transactions.transactionFees,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullIdentifierSheet',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Full transaction identifier',
            builder:
                _bull_ui_catalogue_use_cases_transactions.transactionIdentifier,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullNoteRow',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Copy or delete a note',
            builder: _bull_ui_catalogue_use_cases_transactions.transactionNote,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullNoteSheet',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'New empty note',
            builder:
                _bull_ui_catalogue_use_cases_transactions.transactionAddNote,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullNotice',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Tinted warning and error',
            builder:
                _bull_ui_catalogue_use_cases_transactions.transactionNotices,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullStatusSkeleton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Waiting for status',
            builder: _bull_ui_catalogue_use_cases_transactions
                .transactionStatusSkeleton,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullTextLink',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Themed status tones',
            builder: _bull_ui_catalogue_use_cases_transactions.transactionLinks,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookCategory(
    name: 'Animations',
    children: [
      _widgetbook.WidgetbookFolder(
        name: 'Ark',
        children: [
          _widgetbook.WidgetbookComponent(
            name: 'BullPaymentTransition',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Live',
                builder:
                    _bull_ui_catalogue_use_cases_animations.animationsArkLive,
              ),
              _widgetbook.WidgetbookUseCase(
                name: 'Storyboard',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsArkStoryboard,
              ),
            ],
          ),
        ],
      ),
      _widgetbook.WidgetbookFolder(
        name: 'Exchange',
        children: [
          _widgetbook.WidgetbookComponent(
            name: 'BullPaymentTransition',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Live',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsExchangeLive,
              ),
              _widgetbook.WidgetbookUseCase(
                name: 'Storyboard',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsExchangeStoryboard,
              ),
            ],
          ),
        ],
      ),
      _widgetbook.WidgetbookFolder(
        name: 'Onboarding',
        children: [
          _widgetbook.WidgetbookComponent(
            name: 'BullPaymentTransition',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Live',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsOnboardingLive,
              ),
              _widgetbook.WidgetbookUseCase(
                name: 'Storyboard',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsOnboardingStoryboard,
              ),
            ],
          ),
        ],
      ),
      _widgetbook.WidgetbookFolder(
        name: 'Payment',
        children: [
          _widgetbook.WidgetbookComponent(
            name: 'BullPaymentTransition',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Live',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsPaymentLive,
              ),
              _widgetbook.WidgetbookUseCase(
                name: 'Storyboard',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsPaymentStoryboard,
              ),
            ],
          ),
        ],
      ),
      _widgetbook.WidgetbookFolder(
        name: 'RecoverBull',
        children: [
          _widgetbook.WidgetbookComponent(
            name: 'BullRecoverBullConnection',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Live',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsConnectionLive,
              ),
              _widgetbook.WidgetbookUseCase(
                name: 'Storyboard',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsConnectionStoryboard,
              ),
            ],
          ),
          _widgetbook.WidgetbookComponent(
            name: 'BullRecoverBullVault',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Live',
                builder:
                    _bull_ui_catalogue_use_cases_animations.animationsVaultLive,
              ),
              _widgetbook.WidgetbookUseCase(
                name: 'Storyboard',
                builder: _bull_ui_catalogue_use_cases_animations
                    .animationsVaultStoryboard,
              ),
            ],
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'buttons',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullAdvancedOptionsLink',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullAdvancedOptionsLinkUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullButton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Legacy',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullButtonLegacyUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Primary',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullButtonPrimaryUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Secondary',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullButtonSecondaryUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSyncButton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSyncButtonUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullTabMenuVerticalButton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullTabMenuVerticalButtonUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullToolButton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullToolButtonUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullViewerActionButton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullViewerActionButtonUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'chrome',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullPageShell',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Collapsing title',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullPageShellUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullScaffold',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullScaffoldUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSelectionActionBar',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullSelectionActionBarUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSuccessScreen',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSuccessScreenUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullTopBar',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullTopBarUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'controls',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullSegmented',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Single select',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSegmentedUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'With disabled item',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullSegmentedDisabledUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSwipeAction',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSwipeActionUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSwitch',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Off',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSwitchOffUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'On',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullSwitchOnUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'data_display',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullAddressText',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullAddressTextUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullAmount',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Bitcoin denominations',
            builder: _bull_ui_catalogue_amount_use_cases.bitcoinAmounts,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullBackupOptionCard',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullBackupOptionCardUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullBadge',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Label',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullBadgeUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullBorderedTile',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullBorderedTileUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullDetailsTable',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullDetailsTableUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullInfoBar',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullInfoBarUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullInfoCard',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullInfoCardUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullLabelChip',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullLabelChipUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullOptionsTag',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullOptionsTagUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullPriceCard',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullPriceCardUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullServerTile',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullServerTileUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSettingsEntryItem',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullSettingsEntryItemUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullStatTile',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullStatTileUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullText',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Type scale',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullTextUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullTransactionDirectionBadge',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Incoming',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullTxDirIncomingUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Outgoing',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullTxDirOutgoingUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'feedback',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullCountdown',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Almost done',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullCountdownShortUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Counting down',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullCountdownUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullErrorState',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullErrorStateUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullFadingLinearProgress',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullFadingLinearProgressUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullGuidanceBlock',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullGuidanceBlockUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullLoader',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Large',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullLoaderLargeUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Small',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullLoaderSmallUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullPullableBody',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullPullableBodyUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullReferenceNotice',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullReferenceNoticeUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullRefreshIndicator',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullRefreshIndicatorUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullShimmerBox',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Box',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullShimmerBoxUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullShimmerLine',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Line',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullShimmerLineUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSnackBar',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Show (tap)',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullSnackBarUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'inputs',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullCheckbox',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Checked',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullCheckboxCheckedUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Unchecked',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullCheckboxUncheckedUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullCopyField',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullCopyFieldUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullDropdown',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Closed',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullDropdownClosedUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Open menu (interact)',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullDropdownOpenUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullFilterChip',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullFilterChipUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullInputText',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullInputTextUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullMnemonicKeyboard',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'AZERTY with accents',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullMnemonicKeyboardAccentsUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'Character grid',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullMnemonicKeyboardGridUseCase,
          ),
          _widgetbook.WidgetbookUseCase(
            name: 'QWERTY',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullMnemonicKeyboardUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullPasteInput',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullPasteInputUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullPinPad',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullPinPadUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSelectableList',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullSelectableListUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'layout',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullCarousel',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullCarouselUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullScrollableColumn',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullScrollableColumnUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullStackedPage',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullStackedPageUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'overlays',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullBottomSheet',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Inline',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullBottomSheetUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullConfirmDialog',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Inline',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullConfirmDialogUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullDialog',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Inline',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullDialogUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullInstructionsSheet',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Inline',
            builder: _bull_ui_catalogue_use_cases_use_cases
                .bullInstructionsSheetUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullPickerSheet',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Inline',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullPickerSheetUseCase,
          ),
        ],
      ),
      _widgetbook.WidgetbookComponent(
        name: 'BullSheetContent',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Scrolling form',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSheetContentUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'pages',
    children: [
      _widgetbook.WidgetbookFolder(
        name: 'overview',
        children: [
          _widgetbook.WidgetbookComponent(
            name: 'WalletHomePage',
            useCases: [
              _widgetbook.WidgetbookUseCase(
                name: 'Wallet home',
                builder: _bull_ui_catalogue_use_cases_wallet_home_use_case
                    .walletHomeUseCase,
              ),
            ],
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'support',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullSupportButton',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder:
                _bull_ui_catalogue_use_cases_use_cases.bullSupportButtonUseCase,
          ),
        ],
      ),
    ],
  ),
  _widgetbook.WidgetbookFolder(
    name: 'theme',
    children: [
      _widgetbook.WidgetbookComponent(
        name: 'BullIcon',
        useCases: [
          _widgetbook.WidgetbookUseCase(
            name: 'Default',
            builder: _bull_ui_catalogue_use_cases_use_cases.bullIconUseCase,
          ),
        ],
      ),
    ],
  ),
];
