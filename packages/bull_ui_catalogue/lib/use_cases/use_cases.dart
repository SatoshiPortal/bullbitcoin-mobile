// Catalogue use-cases for the bull_ui design system.
//
// Use-cases live HERE in the catalogue app, never in bull_ui — the design
// system stays codegen-free and Widgetbook-free. Each `@widgetbook.UseCase`
// renders one Bull* component; build_runner aggregates them into the generated
// `main.directories.g.dart`.
//
// Many components are wrapped in `_Frame` / sheets so they get a bounded,
// padded canvas. Knobs drive the interesting variants.

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:widgetbook/widgetbook.dart';
import 'package:widgetbook_annotation/widgetbook_annotation.dart' as widgetbook;

/// Centres a use-case widget on the active surface with some breathing room.
m.Widget _frame(m.BuildContext context, m.Widget child) {
  return m.ColoredBox(
    color: context.bull.surface,
    child: m.Center(
      child: m.Padding(padding: const m.EdgeInsets.all(16), child: child),
    ),
  );
}

// ---------------------------------------------------------------------------
// Theme / foundations
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Default', type: BullIcon)
m.Widget bullIconUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullIcon(
      BullIcons.accountBalanceWallet,
      size: context.knobs.double.slider(
        label: 'size',
        initialValue: 48,
        min: 12,
        max: 96,
      ),
      color: context.bull.primary,
    ),
  );
}

@widgetbook.UseCase(name: 'Type scale', type: BullText)
m.Widget bullTextUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullText(
      context.knobs.string(label: 'text', initialValue: 'The quick brown fox'),
      style: context.bullType.subtitle.copyWith(fontWeight: m.FontWeight.w500),
      color: context.bull.text,
    ),
  );
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Primary', type: BullButton)
m.Widget bullButtonPrimaryUseCase(m.BuildContext context) {
  final disabled = context.knobs.boolean(label: 'disabled');
  return _frame(
    context,
    BullButton.primary(
      label: context.knobs.string(label: 'label', initialValue: 'Continue'),
      onPressed: disabled ? null : () {},
      iconData: context.knobs.boolean(label: 'with icon')
          ? BullIcons.check
          : null,
      compact: context.knobs.boolean(label: 'compact'),
    ),
  );
}

@widgetbook.UseCase(name: 'Secondary', type: BullButton)
m.Widget bullButtonSecondaryUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullButton.secondary(
      size: BullButtonSize.small,
      label: context.knobs.string(label: 'label', initialValue: 'Cancel'),
      onPressed: context.knobs.boolean(label: 'disabled') ? null : () {},
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullAdvancedOptionsLink)
m.Widget bullAdvancedOptionsLinkUseCase(m.BuildContext context) => _frame(
  context,
  BullAdvancedOptionsLink(
    label: context.knobs.string(
      label: 'label',
      initialValue: 'Advanced options',
    ),
    onPressed: context.knobs.boolean(label: 'disabled') ? null : () {},
  ),
);

@widgetbook.UseCase(name: 'Legacy', type: BullButton)
m.Widget bullButtonLegacyUseCase(m.BuildContext context) => _frame(
  context,
  BullButton.small(
    label: context.knobs.string(label: 'label', initialValue: 'Legacy'),
    onPressed: () {},
    bgColor: context.bull.secondary,
    textColor: context.bull.onSecondary,
    outlined: context.knobs.boolean(label: 'outlined'),
    compact: context.knobs.boolean(label: 'compact'),
    disabled: context.knobs.boolean(label: 'disabled'),
  ),
);

@widgetbook.UseCase(name: 'Default', type: BullToolButton)
m.Widget bullToolButtonUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullToolButton(
      label: context.knobs.string(label: 'label', initialValue: 'Freeze'),
      icon: BullIcons.acUnit,
      onPressed: () {},
      primary: context.knobs.boolean(label: 'primary'),
      disabled: context.knobs.boolean(label: 'disabled'),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSyncButton)
m.Widget bullSyncButtonUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullSyncButton(
      label: context.knobs.string(label: 'label', initialValue: 'Sync'),
      syncing: context.knobs.boolean(label: 'syncing', initialValue: true),
      onPressed: () {},
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullViewerActionButton)
m.Widget bullViewerActionButtonUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullViewerActionButton(
      icon: BullIcons.contentCopy,
      label: context.knobs.string(label: 'label', initialValue: 'Copy'),
      onTap: () {},
    ),
  );
}

enum _SupportVariant { big, icon, text, tile }

@widgetbook.UseCase(name: 'Default', type: BullSupportButton)
m.Widget bullSupportButtonUseCase(m.BuildContext context) {
  final variant = context.knobs.object.dropdown<_SupportVariant>(
    label: 'variant',
    options: _SupportVariant.values,
    labelBuilder: (v) => v.name,
  );
  final label = context.knobs.string(
    label: 'label',
    initialValue: 'Contact support',
  );
  final message = context.knobs.stringOrNull(
    label: 'message',
    defaultToNull: true,
  );
  final button = switch (variant) {
    _SupportVariant.big => BullSupportButton.big(
      label: label,
      message: message,
    ),
    _SupportVariant.icon => BullSupportButton.icon(
      label: label,
      message: message,
      color: context.bull.text,
    ),
    _SupportVariant.text => BullSupportButton.text(
      label: label,
      message: message,
    ),
    _SupportVariant.tile => BullSupportButton.tile(
      label: label,
      message: message,
    ),
  };
  // The catalogue has no support channel: a no-op scope keeps the button
  // enabled. Without the scope it renders disabled.
  return _frame(
    context,
    BullSupportScope(onContactSupport: (context, {message}) {}, child: button),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullTabMenuVerticalButton)
m.Widget bullTabMenuVerticalButtonUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullTabMenuVerticalButton(
      icon: BullIcon(BullIcons.accountBalanceWallet, color: context.bull.text),
      title: context.knobs.string(label: 'title', initialValue: 'Wallet'),
      onTap: () {},
    ),
  );
}

@widgetbook.UseCase(name: 'Hero', type: BullActionDock)
m.Widget bullActionDockHeroUseCase(m.BuildContext context) {
  final disabled = context.knobs.boolean(label: 'disabled');
  return _frame(
    context,
    m.SizedBox(
      width: 390,
      child: BullActionDock(
        featuredIndex: 1,
        actions: [
          BullDockAction(
            label: 'Receive',
            icon: BullIcons.arrowDownward,
            onPressed: disabled ? null : () {},
          ),
          BullDockAction(
            label: 'Scan',
            icon: BullIcons.qrCodeScanner,
            onPressed: () {},
          ),
          BullDockAction(
            label: 'Send',
            icon: BullIcons.arrowUpward,
            onPressed: () {},
          ),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Equal', type: BullActionDock)
m.Widget bullActionDockEqualUseCase(m.BuildContext context) {
  final disabled = context.knobs.boolean(label: 'disabled');
  return _frame(
    context,
    m.SizedBox(
      width: 390,
      child: BullActionDock(
        style: BullDockStyle.equal,
        actions: [
          BullDockAction(
            label: 'Buy',
            icon: BullIcons.shoppingCart,
            onPressed: () {},
          ),
          BullDockAction(
            label: 'Sell',
            icon: BullIcons.sell,
            onPressed: disabled ? null : () {},
          ),
          BullDockAction(
            label: 'Pay',
            icon: BullIcons.payments,
            onPressed: () {},
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Chrome
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Default', type: BullScaffold)
m.Widget bullScaffoldUseCase(m.BuildContext context) {
  return BullScaffold(
    body: m.Column(
      children: [
        const BullTopBar(title: 'Bull Scaffold'),
        m.Expanded(
          child: m.Center(
            child: BullText('Body content', style: context.bullType.body),
          ),
        ),
      ],
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSuccessScreen)
m.Widget bullSuccessScreenUseCase(m.BuildContext context) {
  return BullSuccessScreen(
    title: context.knobs.string(label: 'title', initialValue: 'Sell'),
    headline: context.knobs.string(
      label: 'headline',
      initialValue: 'Order completed',
    ),
    amountLine: context.knobs.string(
      label: 'amount',
      initialValue: '100 000 sats for \$50.00',
    ),
    message: const m.Text('Your payment was completed successfully.'),
    onClose: () {},
  );
}

@widgetbook.UseCase(name: 'Default', type: BullTopBar)
m.Widget bullTopBarUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullTopBar(
        title: context.knobs.string(label: 'title', initialValue: 'Coins'),
        onBack: () {},
        onAction: () {},
        actionIcon: BullIcons.tune,
        actionTooltip: 'Sort and filter',
        actionBadge: context.knobs.boolean(label: 'action badge'),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSelectionActionBar)
m.Widget bullSelectionActionBarUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullSelectionActionBar(
        summary: context.knobs.string(
          label: 'summary',
          initialValue: '2 selected',
        ),
        actions: [
          BullToolButton(
            label: 'Freeze',
            icon: BullIcons.acUnit,
            onPressed: () {},
          ),
          BullToolButton(label: 'Tag', icon: BullIcons.sell, onPressed: () {}),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSteps)
m.Widget bullStepsUseCase(m.BuildContext context) {
  final caption = context.knobs.stringOrNull(
    label: 'caption',
    defaultToNull: true,
  );
  final currentIndex = context.knobs.int.slider(
    label: 'currentIndex',
    initialValue: 1,
    min: 0,
    max: 2,
  );
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullSteps(
        currentIndex: currentIndex,
        semanticLabel: 'Payment progress',
        steps: [
          BullStep('Choose amount', caption: caption),
          BullStep('Review details', caption: caption),
          BullStep('Confirm payment', caption: caption),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullPatternHeader)
m.Widget bullPatternHeaderUseCase(m.BuildContext context) {
  final scheme = context.knobs.object.dropdown<BullPatternScheme>(
    label: 'scheme',
    options: BullPatternScheme.values,
    initialOption: BullPatternScheme.bitcoin,
    labelBuilder: (value) => value.name,
  );
  final dark = context.knobs.boolean(label: 'dark backdrop');
  return m.ColoredBox(
    color: dark ? context.bull.secondary : context.bull.surface,
    // Top-aligned with loose constraints so the header takes its content
    // height, as it does inside a screen, instead of filling the canvas.
    child: m.Align(
      alignment: m.Alignment.topCenter,
      child: m.SizedBox(
        width: 390,
        child: BullPatternHeader(
          scheme: scheme,
          child: m.Column(
            mainAxisSize: m.MainAxisSize.min,
            crossAxisAlignment: m.CrossAxisAlignment.start,
            children: [
              m.SizedBox(
                height: 52,
                child: m.Row(
                  children: [
                    const BullIcon(
                      BullIcons.currencyBitcoin,
                      color: BullPatternInk.text,
                    ),
                    const m.SizedBox(width: 10),
                    BullText(
                      'Wallet',
                      style: context.bullType.title.copyWith(
                        color: BullPatternInk.text,
                      ),
                    ),
                    const m.Spacer(),
                    const BullIcon(
                      BullIcons.moreHoriz,
                      color: BullPatternInk.text,
                    ),
                  ],
                ),
              ),
              const m.SizedBox(height: 44),
              const BullAmountHero(
                amount: '50,949,246',
                unit: 'SATS',
                fiat: r'$30,759.07',
                label: 'Available balance',
                tone: BullSurfaceTone.ink,
              ),
              const m.SizedBox(height: 14),
              const BullStatusLine(
                message: 'Last update 9:32',
                detail: 'mainnet',
                tone: BullStatusTone.success,
                surface: BullSurfaceTone.ink,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Controls
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Single select', type: BullSegmented)
m.Widget bullSegmentedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      // Phone width: uppercase labels with tracking need the room.
      width: 390,
      child: BullSegmented(
        items: const {'All', 'Spendable', 'Frozen'},
        initialValue: 'All',
        onSelected: (_) {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'With disabled item', type: BullSegmented)
m.Widget bullSegmentedDisabledUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 390,
      child: BullSegmented(
        items: const {'Bitcoin', 'Lightning', 'Liquid'},
        initialValue: 'Bitcoin',
        disabledItems: const {'Liquid'},
        onSelected: (_) {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSwipeAction)
m.Widget bullSwipeActionUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullSwipeAction(
        actionLabel: 'Freeze',
        actionIcon: BullIcons.acUnit,
        actionColor: context.bull.info,
        onAction: () {},
        enabled: context.knobs.boolean(label: 'enabled', initialValue: true),
        child: BullBorderedTile(
          child: m.Column(
            crossAxisAlignment: m.CrossAxisAlignment.start,
            mainAxisSize: m.MainAxisSize.min,
            children: [
              BullText(
                'Swipe me left',
                style: context.bullType.body.copyWith(
                  fontWeight: m.FontWeight.w500,
                ),
              ),
              const Gap(BullSpacing.xxs),
              BullText(
                'to reveal the Freeze action',
                style: context.bullType.label.copyWith(
                  fontWeight: m.FontWeight.w400,
                ),
                color: context.bull.textMuted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'On', type: BullSwitch)
m.Widget bullSwitchOnUseCase(m.BuildContext context) {
  return _frame(context, BullSwitch(value: true, onChanged: (_) {}));
}

@widgetbook.UseCase(name: 'Off', type: BullSwitch)
m.Widget bullSwitchOffUseCase(m.BuildContext context) {
  final enabled = context.knobs.boolean(label: 'enabled', initialValue: true);
  return _frame(
    context,
    BullSwitch(value: false, onChanged: enabled ? (_) {} : null),
  );
}

@widgetbook.UseCase(name: 'Network', type: BullTabs)
m.Widget bullTabsNetworkUseCase(m.BuildContext context) {
  final selected = context.knobs.int.slider(
    label: 'selected',
    initialValue: 0,
    min: 0,
    max: 2,
    divisions: 2,
  );
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullTabs(
        items: const [
          BullTabItem(label: 'Lightning'),
          BullTabItem(label: 'Bitcoin'),
          BullTabItem(label: 'Liquid'),
        ],
        selectedIndex: selected,
        onSelected: (_) {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'With icons', type: BullTabs)
m.Widget bullTabsWithIconsUseCase(m.BuildContext context) {
  final selected = context.knobs.int.slider(
    label: 'selected',
    initialValue: 0,
    min: 0,
    max: 2,
    divisions: 2,
  );
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullTabs(
        items: [
          // BullIcons ships no bolt glyph; the catalogue follows the
          // existing wallet-row preview and borrows Material's.
          const BullTabItem(label: 'Lightning', icon: m.Icons.bolt),
          const BullTabItem(label: 'Bitcoin', icon: BullIcons.currencyBitcoin),
          const BullTabItem(label: 'Liquid', icon: BullIcons.swapHoriz),
        ],
        selectedIndex: selected,
        onSelected: (_) {},
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Inputs
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Checked', type: BullCheckbox)
m.Widget bullCheckboxCheckedUseCase(m.BuildContext context) {
  return _frame(context, BullCheckbox(checked: true, onChanged: (_) {}));
}

@widgetbook.UseCase(name: 'Unchecked', type: BullCheckbox)
m.Widget bullCheckboxUncheckedUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullCheckbox(
      checked: false,
      disabled: context.knobs.boolean(label: 'disabled'),
      onChanged: (_) {},
    ),
  );
}

const _mnemonicLanguages = [
  BullKeyboardLanguage(code: 'EN', name: 'English'),
  BullKeyboardLanguage(code: 'FR', name: 'French'),
  BullKeyboardLanguage(code: 'JA', name: 'Japanese'),
];

@widgetbook.UseCase(name: 'QWERTY', type: BullMnemonicKeyboard)
m.Widget bullMnemonicKeyboardUseCase(m.BuildContext context) {
  // Resize the viewport to watch the panel keep 35% of its height.
  return m.Align(
    alignment: m.Alignment.bottomCenter,
    child: BullMnemonicKeyboard(
      enabledLetters: BullMnemonicKeyboard.qwerty.toSet().difference({'x'}),
      canBackspace: true,
      canAdvance: context.knobs.boolean(label: 'can advance'),
      onLetter: (_) {},
      onBackspace: () {},
      onEnter: () {},
      shuffleActive: context.knobs.boolean(label: 'shuffle active'),
      onToggleShuffle: () {},
      shuffleHint: 'Scramble the keys and suggestions on every tap',
      suggestions: const ['able', 'about', 'above'],
      languages: _mnemonicLanguages,
      onLanguage: (_) {},
      languageHint: 'Recovery phrase language',
    ),
  );
}

@widgetbook.UseCase(name: 'AZERTY with accents', type: BullMnemonicKeyboard)
m.Widget bullMnemonicKeyboardAccentsUseCase(m.BuildContext context) {
  // Long press e for its accents, or open them with the page key.
  const rows = ['azertyuiop', 'qsdfghjklm', 'wxcvbn'];
  final layout = [for (final row in rows) ...row.split('')];
  const accents = ['e\u0301', 'e\u0300'];
  return m.Align(
    alignment: m.Alignment.bottomCenter,
    child: BullMnemonicKeyboard(
      layout: layout,
      rows: [for (final row in rows) row.length],
      accents: accents,
      variants: const {'e': accents},
      enabledLetters: {...layout, ...accents},
      canBackspace: false,
      canAdvance: true,
      onLetter: (_) {},
      onBackspace: () {},
      onEnter: () {},
      shuffleActive: false,
      onToggleShuffle: () {},
      shuffleHint: 'Scramble the keys and suggestions on every tap',
      languages: _mnemonicLanguages,
      selectedLanguage: 1,
      onLanguage: (_) {},
      languageHint: 'Recovery phrase language',
    ),
  );
}

@widgetbook.UseCase(name: 'Character grid', type: BullMnemonicKeyboard)
m.Widget bullMnemonicKeyboardGridUseCase(m.BuildContext context) {
  final layout = [
    for (var code = 0x3042; code < 0x3042 + 44; code++)
      String.fromCharCode(code),
  ];
  return m.Align(
    alignment: m.Alignment.bottomCenter,
    child: BullMnemonicKeyboard(
      layout: layout,
      scrollable: true,
      enabledLetters: layout.toSet(),
      canBackspace: true,
      canAdvance: false,
      onLetter: (_) {},
      onBackspace: () {},
      onEnter: () {},
      shuffleActive: false,
      onToggleShuffle: () {},
      shuffleHint: 'Scramble the keys and suggestions on every tap',
      languages: _mnemonicLanguages,
      selectedLanguage: 2,
      onLanguage: (_) {},
      languageHint: 'Recovery phrase language',
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullPinPad)
m.Widget bullPinPadUseCase(m.BuildContext context) {
  // Keys are surface-coloured, so the pad sits on the screen background, as on
  // the PIN screens. Resize the viewport to watch the keys follow the space.
  return m.ColoredBox(
    color: context.bull.background,
    child: m.Align(
      alignment: m.Alignment.bottomCenter,
      child: m.Padding(
        padding: const m.EdgeInsets.all(16),
        child: BullPinPad(
          onDigit: (_) {},
          onBackspace: () {},
          scrambleHint: 'Scramble the digits on every tap',
          enabled: context.knobs.boolean(label: 'enabled', initialValue: true),
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Closed', type: BullDropdown)
m.Widget bullDropdownClosedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullDropdown<String>(
        value: 'Mainnet',
        items: const [
          BullPickerItem(value: 'Mainnet', label: 'Mainnet'),
          BullPickerItem(value: 'Testnet', label: 'Testnet'),
          BullPickerItem(value: 'Signet', label: 'Signet'),
        ],
        onChanged: (_) {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Open menu (interact)', type: BullDropdown)
m.Widget bullDropdownOpenUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullDropdown<int>(
        hint: 'Choose fee priority',
        value: null,
        items: const [
          BullPickerItem(value: 1, label: 'Slow'),
          BullPickerItem(value: 2, label: 'Medium'),
          BullPickerItem(value: 3, label: 'Fast'),
        ],
        onChanged: (_) {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullFilterChip)
m.Widget bullFilterChipUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullFilterChip(
      label: context.knobs.string(label: 'label', initialValue: 'Frozen'),
      onRemove: () {},
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullInputText)
m.Widget bullInputTextUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullInputText(
        value: context.knobs.string(label: 'value', initialValue: ''),
        hint: context.knobs.string(label: 'hint', initialValue: 'Enter label'),
        disabled: context.knobs.boolean(label: 'disabled'),
        onChanged: (_) {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullPasteInput)
m.Widget bullPasteInputUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullPasteInput(text: '', onChanged: (_) {}),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSelectableList)
m.Widget bullSelectableListUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullSelectableList(
        selectedValue: 'btc',
        items: const [
          BullSelectableListItem(
            title: 'Bitcoin',
            subtitle1: 'On-chain',
            subtitle2: 'BTC',
            value: 'btc',
          ),
          BullSelectableListItem(
            title: 'Lightning',
            subtitle1: 'Instant',
            subtitle2: 'LN',
            value: 'ln',
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Data display
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Default', type: BullAddressText)
m.Widget bullAddressTextUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullAddressText(
      address: 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq',
      onCopied: () {},
      head: context.knobs.int.slider(
        label: 'head',
        initialValue: 8,
        min: 4,
        max: 16,
      ),
      tail: context.knobs.int.slider(
        label: 'tail',
        initialValue: 8,
        min: 4,
        max: 16,
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullBackupOptionCard)
m.Widget bullBackupOptionCardUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullBackupOptionCard(
        icon: BullIcon(BullIcons.accountTree, color: context.bull.text),
        title: context.knobs.string(
          label: 'title',
          initialValue: 'Recovery phrase',
        ),
        description: 'Write down 12 words and store them safely.',
        tag: context.knobs.boolean(label: 'with tag', initialValue: true)
            ? 'Recommended'
            : null,
        selected: context.knobs.boolean(label: 'choice', initialValue: false)
            ? context.knobs.boolean(label: 'selected', initialValue: true)
            : null,
        onTap: () {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Label', type: BullBadge)
m.Widget bullBadgeUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullBadge(
      label: context.knobs.string(label: 'label', initialValue: 'Frozen'),
      background: context.bull.info.withValues(alpha: 0.15),
      foreground: context.bull.info,
      icon: context.knobs.boolean(label: 'with icon', initialValue: true)
          ? BullIcons.acUnit
          : null,
      uppercase: context.knobs.boolean(label: 'uppercase'),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullServerTile)
m.Widget bullServerTileUseCase(m.BuildContext context) {
  final unencrypted = context.knobs.boolean(label: 'unencrypted');
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullServerTile(
        title: 'electrum.example.com:50002',
        statusColor: context.bull.success,
        statusLabel: 'Online',
        badgeLabel: unencrypted ? 'Unencrypted' : 'Encrypted',
        badgeIsWarning: unencrypted,
        showDragHandle: context.knobs.boolean(label: 'drag handle'),
        disabled: context.knobs.boolean(label: 'disabled'),
        disabledLabel: 'Not used',
        onDelete: context.knobs.boolean(label: 'deletable', initialValue: true)
            ? () {}
            : null,
        deleteTooltip: 'Delete',
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullBorderedTile)
m.Widget bullBorderedTileUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullBorderedTile(
        onTap: () {},
        child: m.Row(
          children: [
            BullText(
              'Setting row',
              style: context.bullType.body,
              color: context.bull.text,
            ),
            const m.Spacer(),
            BullIcon(BullIcons.chevronRight, color: context.bull.textMuted),
          ],
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullDetailsTable)
m.Widget bullDetailsTableUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: const BullDetailsTable(
        items: [
          BullDetailsTableItem(label: 'Amount', displayValue: '0.0123 BTC'),
          BullDetailsTableItem(label: 'Fee', displayValue: '142 sats'),
          BullDetailsTableItem(
            label: 'Txid',
            displayValue: 'a1b2…f9e8',
            copyValue: 'a1b2c3d4f9e8',
          ),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullInfoBar)
m.Widget bullInfoBarUseCase(m.BuildContext context) {
  final tone = context.knobs.object.dropdown<BullInfoTone>(
    label: 'tone',
    options: BullInfoTone.values,
    labelBuilder: (t) => t.name,
  );
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullInfoBar(
        message: context.knobs.string(
          label: 'message',
          initialValue: 'This UTXO is frozen and will not be spent.',
        ),
        tone: tone,
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullStatusLine)
m.Widget bullStatusLineUseCase(m.BuildContext context) {
  final tone = context.knobs.object.dropdown<BullStatusTone>(
    label: 'tone',
    options: BullStatusTone.values,
    labelBuilder: (t) => t.name,
  );
  final detail = context.knobs.stringOrNull(
    label: 'detail',
    defaultToNull: true,
  );
  final withAction = context.knobs.boolean(label: 'action', initialValue: true);
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullStatusLine(
        message: context.knobs.string(
          label: 'message',
          initialValue: 'Last backup: 3 days ago',
        ),
        tone: tone,
        detail: detail,
        action: withAction
            ? m.TextButton(onPressed: () {}, child: const m.Text('Back up'))
            : null,
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Paper', type: BullAmountHero)
m.Widget bullAmountHeroPaperUseCase(m.BuildContext context) {
  final flip = context.knobs.boolean(label: 'flip');
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullAmountHero(
        amount: context.knobs.string(
          label: 'amount',
          initialValue: '50,949,246',
        ),
        unit: 'SATS',
        fiat: r'$30,759.07',
        fiatUnit: 'USD',
        label: 'Available balance',
        onUnitTap: () {},
        onFiatTap: () {},
        onFlip: flip ? () {} : null,
        flipSemanticsLabel: flip ? 'Switch input' : null,
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'On pattern', type: BullAmountHero)
m.Widget bullAmountHeroOnPatternUseCase(m.BuildContext context) {
  final flip = context.knobs.boolean(label: 'flip');
  return _frame(
    context,
    m.SizedBox(
      width: 390,
      child: BullPatternHeader(
        padding: const m.EdgeInsets.fromLTRB(20, 28, 20, 28),
        child: BullAmountHero(
          amount: context.knobs.string(
            label: 'amount',
            initialValue: '50,949,246',
          ),
          unit: 'SATS',
          fiat: r'$30,759.07',
          fiatUnit: 'USD',
          label: 'Available balance',
          tone: BullSurfaceTone.ink,
          onUnitTap: () {},
          onFiatTap: () {},
          onFlip: flip ? () {} : null,
          flipSemanticsLabel: flip ? 'Switch input' : null,
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Placeholder', type: BullAmountHero)
m.Widget bullAmountHeroPlaceholderUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullAmountHero(
        amount: '0',
        unit: 'SATS',
        fiat: r'$0.00',
        fiatUnit: 'USD',
        label: 'Available balance',
        placeholder: true,
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullInfoCard)
m.Widget bullInfoCardUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullInfoCard(
        title: context.knobs.string(label: 'title', initialValue: 'Heads up'),
        description: 'Your change output stays on the same keychain.',
        tagColor: context.bull.warning,
        bgColor: context.bull.warning.withValues(alpha: 0.12),
        boldDescription: context.knobs.boolean(label: 'bold description'),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullCopyField)
m.Widget bullCopyFieldUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullCopyField(
        text: context.knobs.string(
          label: 'text',
          initialValue: '4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b',
        ),
        copiedMessage: 'Copied to clipboard',
        maxLines: 1,
        overflow: m.TextOverflow.ellipsis,
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullReferenceNotice)
m.Widget bullReferenceNoticeUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullReferenceNotice(
        message: context.knobs.string(
          label: 'message',
          initialValue:
              'Payment sent. The exchange reports that the payment deadline '
              'for this order expired. Keep the transaction ID below and '
              'contact support if the order is not updated.',
        ),
        reference:
            '4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b',
        copiedMessage: 'Copied to clipboard',
        actionLabel: context.knobs.string(
          label: 'action label',
          initialValue: 'Leave',
        ),
        onAction: () {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullLabelChip)
m.Widget bullLabelChipUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullLabelChip(
      label: context.knobs.string(label: 'label', initialValue: 'savings'),
      onRemove: context.knobs.boolean(label: 'removable', initialValue: true)
          ? () {}
          : null,
      removeTooltip: 'Remove',
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullOptionsTag)
m.Widget bullOptionsTagUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullOptionsTag(
      text: context.knobs.string(label: 'text', initialValue: 'NEW'),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullPriceCard)
m.Widget bullPriceCardUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullPriceCard(
      text: context.knobs.string(
        label: 'text',
        initialValue: '1 BTC = \$98,420',
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullWalletRow)
m.Widget bullWalletRowDefaultUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullWalletRow(
        title: 'Bitcoin',
        iconData: BullIcons.currencyBitcoin,
        iconColor: context.bull.bitcoinOrange,
        value: context.knobs.string(label: 'value', initialValue: '49,999,984'),
        onTap: () {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'With subtitle', type: BullWalletRow)
m.Widget bullWalletRowWithSubtitleUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullWalletRow(
        title: 'Instant',
        subtitle: 'For spending',
        iconData: m.Icons.bolt,
        iconColor: context.bull.info,
        value: context.knobs.string(label: 'value', initialValue: '949,262'),
        onTap: () {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Selected', type: BullWalletRow)
m.Widget bullWalletRowSelectedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullWalletRow(
        title: 'Bitcoin',
        subtitle: 'On-chain savings',
        iconData: BullIcons.currencyBitcoin,
        iconColor: context.bull.bitcoinOrange,
        tagColor: context.bull.primary,
        trailing: BullBadge(
          label: 'Default',
          background: context.bull.surfaceContainer,
          foreground: context.bull.textMuted,
        ),
        showChevron: true,
        onTap: () {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSectionHeader)
m.Widget bullSectionHeaderUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      // The caption row of the prototype's lists (`.sec`), e.g. "Recent".
      child: BullSectionHeader(
        label: context.knobs.string(label: 'label', initialValue: 'Recent'),
      ),
    ),
  );
}

// Top-line glyphs and dock actions of the prototype's home (`#h-funded`). The
// screen takes them as slots, so the previews supply the Field Manual set.
List<m.Widget> _homeTopActions() => const [
  BullIcon(BullIcons.schedule, color: BullPatternInk.text),
  BullIcon(BullIcons.moreHoriz, color: BullPatternInk.text),
  BullIcon(BullIcons.settings, color: BullPatternInk.text),
];

List<BullDockAction> _homeDockActions() => [
  BullDockAction(
    label: 'Receive',
    icon: BullIcons.arrowDownward,
    onPressed: () {},
  ),
  BullDockAction(
    label: 'Scan',
    icon: BullIcons.qrCodeScanner,
    onPressed: () {},
  ),
  BullDockAction(label: 'Send', icon: BullIcons.arrowUpward, onPressed: () {}),
];

@widgetbook.UseCase(name: 'Funded', type: BullHomeScreen)
m.Widget bullHomeScreenFundedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      // The prototype's home header also shows the brand mark; the kit ships
      // no asset, so the app passes its own wordmark in `logo`.
      width: 390,
      height: 844,
      // Copy and amounts from the prototype's `#h-funded`: on-chain and Instant
      // balances, then the recent movements.
      child: BullHomeScreen(
        amount: '50,949,246',
        unit: 'SATS',
        fiat: r'$30,759.07',
        networkLabel: 'REGTEST',
        topActions: _homeTopActions(),
        dockActions: _homeDockActions(),
        featuredDockIndex: 1,
        child: m.Column(
          crossAxisAlignment: m.CrossAxisAlignment.stretch,
          children: [
            BullWalletRow(
              title: 'Bitcoin',
              iconData: BullIcons.currencyBitcoin,
              iconColor: context.bull.bitcoinOrange,
              value: '49,999,984',
            ),
            BullWalletRow(
              title: 'Instant',
              subtitle: 'For spending',
              // BullIcons ships no bolt glyph; the catalogue follows the
              // existing wallet-row preview and borrows Material's.
              iconData: m.Icons.bolt,
              iconColor: context.bull.info,
              value: '949,262',
            ),
            const BullSectionHeader(label: 'Recent'),
            BullWalletRow(
              title: 'Moving to Bitcoin',
              // `#h-funded` gives the bar 70 % of the title column.
              detail: const m.Align(
                alignment: m.Alignment.centerLeft,
                child: m.FractionallySizedBox(
                  widthFactor: 0.7,
                  child: BullProgressBar(value: 0.5),
                ),
              ),
              trailing: m.Text(
                '100,536',
                style: context.bullType.body.copyWith(
                  fontWeight: m.FontWeight.w600,
                  color: context.bull.warning,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            BullWalletRow(
              title: 'Received',
              subtitle: '9 min ago',
              trailing: m.Text(
                '+49,825',
                style: context.bullType.body.copyWith(
                  fontWeight: m.FontWeight.w600,
                  color: context.bull.success,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              showDivider: false,
            ),
          ],
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Degraded', type: BullHomeScreen)
m.Widget bullHomeScreenDegradedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 390,
      height: 844,
      // `#h-degraded`: the same header and dock, the warning in the hero, and
      // no rows while the server reconnects.
      child: BullHomeScreen(
        amount: '50,949,246',
        unit: 'SATS',
        networkLabel: 'REGTEST',
        status: const BullStatusLine(
          message: 'Reconnecting',
          detail: 'last update 9:32',
          tone: BullStatusTone.warning,
          surface: BullSurfaceTone.ink,
        ),
        topActions: _homeTopActions(),
        dockActions: _homeDockActions(),
        featuredDockIndex: 1,
        child: const m.SizedBox.shrink(),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullSettingsEntryItem)
m.Widget bullSettingsEntryItemUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullSettingsEntryItem(
        icon: BullIcons.tune,
        title: context.knobs.string(
          label: 'title',
          initialValue: 'Preferences',
        ),
        isSuperUser: context.knobs.boolean(label: 'super user'),
        onTap: () {},
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullStatTile)
m.Widget bullStatTileUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullStatTile(
      label: context.knobs.string(label: 'label', initialValue: 'Balance'),
      value: context.knobs.string(label: 'value', initialValue: '0.5421 BTC'),
      sub: '\$53,210',
      accent: context.bull.success,
    ),
  );
}

@widgetbook.UseCase(name: 'Incoming', type: BullTransactionDirectionBadge)
m.Widget bullTxDirIncomingUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullTransactionDirectionBadge(
      isIncoming: true,
      isSwap: context.knobs.boolean(label: 'is swap'),
    ),
  );
}

@widgetbook.UseCase(name: 'Outgoing', type: BullTransactionDirectionBadge)
m.Widget bullTxDirOutgoingUseCase(m.BuildContext context) {
  return _frame(
    context,
    const BullTransactionDirectionBadge(isIncoming: false),
  );
}

// ---------------------------------------------------------------------------
// Feedback
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Counting down', type: BullCountdown)
m.Widget bullCountdownUseCase(m.BuildContext context) {
  final minutes = context.knobs.int.slider(
    label: 'minutes',
    initialValue: 10,
    min: 1,
    max: 60,
  );
  return _frame(
    context,
    BullCountdown(
      until: DateTime.now().add(Duration(minutes: minutes)),
      textStyle: context.bullType.subtitle
          .copyWith(fontWeight: m.FontWeight.w700)
          .copyWith(
            fontFeatures: const [m.FontFeature.tabularFigures()],
            color: context.bull.text,
          ),
    ),
  );
}

@widgetbook.UseCase(name: 'Almost done', type: BullCountdown)
m.Widget bullCountdownShortUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullCountdown(
      until: DateTime.now().add(const Duration(seconds: 30)),
      textStyle: context.bullType.subtitle
          .copyWith(fontWeight: m.FontWeight.w700)
          .copyWith(
            fontFeatures: const [m.FontFeature.tabularFigures()],
            color: context.bull.warning,
          ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullFadingLinearProgress)
m.Widget bullFadingLinearProgressUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullFadingLinearProgress(
        trigger: context.knobs.boolean(label: 'trigger', initialValue: true),
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullProgressBar)
m.Widget bullProgressBarUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      // A bounded width so the fill is visible.
      width: 240,
      child: BullProgressBar(
        value: context.knobs.double.slider(
          label: 'value',
          initialValue: 0.5,
          min: 0,
          max: 1,
        ),
        semanticLabel: 'Swap progress',
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullRefreshIndicator)
m.Widget bullRefreshIndicatorUseCase(m.BuildContext context) {
  return BullRefreshIndicator(
    onRefresh: () async {},
    child: m.ListView(
      children: [
        for (var i = 0; i < 12; i++)
          BullBorderedTile(
            child: BullText(
              'Pull to refresh — row $i',
              style: context.bullType.body,
            ),
          ),
      ],
    ),
  );
}

@widgetbook.UseCase(name: 'Large', type: BullLoader)
m.Widget bullLoaderLargeUseCase(m.BuildContext context) {
  return _frame(context, const BullLoader.large());
}

@widgetbook.UseCase(name: 'Small', type: BullLoader)
m.Widget bullLoaderSmallUseCase(m.BuildContext context) {
  return _frame(context, const BullLoader.small());
}

@widgetbook.UseCase(name: 'Box', type: BullShimmerBox)
m.Widget bullShimmerBoxUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullShimmerBox(
      height: context.knobs.double.slider(
        label: 'height',
        initialValue: 80,
        min: 16,
        max: 200,
      ),
      width: 240,
    ),
  );
}

@widgetbook.UseCase(name: 'Line', type: BullShimmerLine)
m.Widget bullShimmerLineUseCase(m.BuildContext context) {
  return _frame(
    context,
    const m.SizedBox(width: 280, child: BullShimmerLine()),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullErrorState)
m.Widget bullErrorStateUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullErrorState(
      message: context.knobs.string(
        label: 'message',
        initialValue: 'Could not load your recipients.',
      ),
      retryLabel: 'Retry',
      onRetry: context.knobs.boolean(label: 'enabled', initialValue: true)
          ? () {}
          : null,
    ),
  );
}

@widgetbook.UseCase(name: 'Show (tap)', type: BullSnackBar)
m.Widget bullSnackBarUseCase(m.BuildContext context) {
  final withAction = context.knobs.boolean(
    label: 'with action',
    initialValue: true,
  );
  return _frame(
    context,
    BullButton.big(
      label: 'Show snack bar',
      bgColor: context.bull.secondary,
      textColor: context.bull.onSecondary,
      onPressed: () {
        BullSnackBar.show(
          context,
          message: 'Address copied to clipboard',
          leadingIcon: BullIcons.checkCircle,
          actionLabel: withAction ? 'Undo' : null,
          onAction: withAction ? () {} : null,
        );
      },
    ),
  );
}

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Default', type: BullScrollableColumn)
m.Widget bullScrollableColumnUseCase(m.BuildContext context) {
  return BullScrollableColumn(
    spacing: 12,
    children: [
      for (var i = 0; i < 8; i++)
        BullBorderedTile(
          child: BullText('Scrollable row $i', style: context.bullType.body),
        ),
    ],
  );
}

@widgetbook.UseCase(name: 'Default', type: BullCarousel)
m.Widget bullCarouselUseCase(m.BuildContext context) {
  final count = context.knobs.int.slider(
    label: 'pages',
    initialValue: 2,
    min: 1,
    max: 4,
  );
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: BullCarousel(
        children: [
          for (var i = 0; i < count; i++)
            BullInfoCard(
              title: 'Warning ${i + 1}',
              description: 'Swipe to see the next card.',
              tagColor: context.bull.error,
              bgColor: context.bull.error.withValues(alpha: 0.12),
            ),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullStackedPage)
m.Widget bullStackedPageUseCase(m.BuildContext context) {
  return BullStackedPage(
    bottomChild: BullButton.big(
      label: 'Confirm',
      bgColor: context.bull.primary,
      textColor: context.bull.onPrimary,
      onPressed: () {},
    ),
    child: m.Center(
      child: BullText('Scrolling content', style: context.bullType.body),
    ),
  );
}

@widgetbook.UseCase(name: 'Default', type: BullPullableBody)
m.Widget bullPullableBodyUseCase(m.BuildContext context) {
  return BullPullableBody(
    onRefresh: () async {},
    slivers: [
      m.SliverList.builder(
        itemCount: 10,
        itemBuilder: (_, i) => BullBorderedTile(
          child: BullText('Sliver row $i', style: context.bullType.body),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Overlays (rendered inline so they show without a launch action)
// ---------------------------------------------------------------------------

@widgetbook.UseCase(name: 'Inline', type: BullBottomSheet)
m.Widget bullBottomSheetUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullBottomSheet(
      child: m.Column(
        mainAxisSize: m.MainAxisSize.min,
        children: [
          BullText(
            'Bottom sheet title',
            style: context.bullType.subtitle.copyWith(
              fontWeight: m.FontWeight.w500,
            ),
            color: context.bull.text,
          ),
          const Gap(12),
          BullText(
            'Sheet body content goes here.',
            style: context.bullType.body,
            color: context.bull.textMuted,
          ),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Inline', type: BullDialog)
m.Widget bullDialogUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullDialog(
      child: m.Column(
        mainAxisSize: m.MainAxisSize.min,
        children: [
          BullText(
            'Confirm action',
            style: context.bullType.subtitle.copyWith(
              fontWeight: m.FontWeight.w500,
            ),
            color: context.bull.text,
          ),
          const Gap(12),
          BullButton.small(
            label: 'OK',
            bgColor: context.bull.primary,
            textColor: context.bull.onPrimary,
            onPressed: () {},
          ),
        ],
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Inline', type: BullConfirmDialog)
m.Widget bullConfirmDialogUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullDialog(
      child: BullConfirmDialog(
        title: context.knobs.string(
          label: 'title',
          initialValue: 'Delete custom server?',
        ),
        message: context.knobs.string(
          label: 'message',
          initialValue: 'This server will no longer be used.',
        ),
        confirmLabel: 'Delete',
        cancelLabel: 'Cancel',
      ),
    ),
  );
}

@widgetbook.UseCase(name: 'Inline', type: BullInstructionsSheet)
m.Widget bullInstructionsSheetUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullInstructionsSheet(
      title: context.knobs.string(
        label: 'title',
        initialValue: 'Before you start',
      ),
      subtitle: 'Follow these steps carefully.',
      instructions: const [
        'Write down your recovery phrase.',
        'Store it somewhere safe and offline.',
        'Never share it with anyone.',
      ],
      onClose: () {},
    ),
  );
}

@widgetbook.UseCase(name: 'Inline', type: BullPickerSheet)
m.Widget bullPickerSheetUseCase(m.BuildContext context) {
  return _frame(
    context,
    BullPickerSheet<String>(
      title: 'Choose a network',
      options: const ['Mainnet', 'Testnet', 'Signet'],
      isSelected: (o) => o == 'Mainnet',
      label: (o) => o,
    ),
  );
}
