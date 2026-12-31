// Catalogue use-cases for the bull_ui design system.
//
// Stories live here in the catalogue app; the design system stays
// Widgetbook-free. The registry lives in catalogue_components.dart.
//
// Many components are wrapped in `_Frame` / sheets so they get a bounded,
// padded canvas. Story args drive the interesting variants.

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:widgetbook/widgetbook.dart';

import '../catalogue_story.dart';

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

CataloguePreview bullIconUseCase() {
  final sizeArg = DoubleArg(
    48,
    name: 'size',
    style: SliderDoubleArgStyle(min: 12, max: 96, divisions: (96 - 12) * 10),
  );
  return (
    args: [sizeArg],
    builder: (context) {
      return _frame(
        context,
        BullIcon(
          BullIcons.accountBalanceWallet,
          size: sizeArg.value,
          color: context.bull.primary,
        ),
      );
    },
  );
}

CataloguePreview bullTextUseCase() {
  final textArg = StringArg('The quick brown fox', name: 'text');
  return (
    args: [textArg],
    builder: (context) {
      return _frame(
        context,
        BullText(
          textArg.value,
          style: context.bullType.subtitle.copyWith(
            fontWeight: m.FontWeight.w500,
          ),
          color: context.bull.text,
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

CataloguePreview bullButtonPrimaryUseCase() {
  final disabledArg = BoolArg(false, name: 'disabled');
  final labelArg = StringArg('Continue', name: 'label');
  final withIconArg = BoolArg(false, name: 'with icon');
  final compactArg = BoolArg(false, name: 'compact');
  return (
    args: [disabledArg, labelArg, withIconArg, compactArg],
    builder: (context) {
      final disabled = disabledArg.value;
      return _frame(
        context,
        BullButton.primary(
          label: labelArg.value,
          onPressed: disabled ? null : () {},
          iconData: withIconArg.value ? BullIcons.check : null,
          compact: compactArg.value,
        ),
      );
    },
  );
}

CataloguePreview bullButtonSecondaryUseCase() {
  final labelArg = StringArg('Cancel', name: 'label');
  final disabledArg = BoolArg(false, name: 'disabled');
  return (
    args: [labelArg, disabledArg],
    builder: (context) {
      return _frame(
        context,
        BullButton.secondary(
          size: BullButtonSize.small,
          label: labelArg.value,
          onPressed: disabledArg.value ? null : () {},
        ),
      );
    },
  );
}

CataloguePreview bullAdvancedOptionsLinkUseCase() {
  final labelArg = StringArg('Advanced options', name: 'label');
  final disabledArg = BoolArg(false, name: 'disabled');
  return (
    args: [labelArg, disabledArg],
    builder: (context) {
      return _frame(
        context,
        BullAdvancedOptionsLink(
          label: labelArg.value,
          onPressed: disabledArg.value ? null : () {},
        ),
      );
    },
  );
}

CataloguePreview bullButtonSecondaryInkUseCase() {
  final labelArg = StringArg('Secondary ink', name: 'label');
  final disabledArg = BoolArg(false, name: 'disabled');
  final compactArg = BoolArg(false, name: 'compact');
  final outlinedArg = BoolArg(false, name: 'outlined');
  return (
    args: [labelArg, disabledArg, compactArg, outlinedArg],
    builder: (context) {
      final label = labelArg.value;
      final onPressed = disabledArg.value ? null : () {};
      final compact = compactArg.value;
      return _frame(
        context,
        outlinedArg.value
            ? BullButton.secondary(
                size: BullButtonSize.small,
                label: label,
                onPressed: onPressed,
                compact: compact,
              )
            : BullButton.ink(
                size: BullButtonSize.small,
                label: label,
                onPressed: onPressed,
                compact: compact,
              ),
      );
    },
  );
}

CataloguePreview bullViewerActionButtonUseCase() {
  final labelArg = StringArg('Copy', name: 'label');
  return (
    args: [labelArg],
    builder: (context) {
      return _frame(
        context,
        BullViewerActionButton(
          icon: BullIcons.contentCopy,
          label: labelArg.value,
          onTap: () {},
        ),
      );
    },
  );
}

enum _SupportVariant { big, icon, text, tile }

CataloguePreview bullSupportButtonUseCase() {
  final variantArg = SingleArg<_SupportVariant>(
    _SupportVariant.values.first,
    name: 'variant',
    values: _SupportVariant.values,
    labelBuilder: (v) => v.name,
  );
  final labelArg = StringArg('Contact support', name: 'label');
  final messageArg = NullableStringArg(null, name: 'message');
  return (
    args: [variantArg, labelArg, messageArg],
    builder: (context) {
      final variant = variantArg.value;
      final label = labelArg.value;
      final message = messageArg.value;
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
        BullSupportScope(
          onContactSupport: (context, {message}) {},
          child: button,
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Chrome
// ---------------------------------------------------------------------------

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

CataloguePreview bullSuccessScreenUseCase() {
  final titleArg = StringArg('Sell', name: 'title');
  final headlineArg = StringArg('Order completed', name: 'headline');
  final amountArg = StringArg('100 000 sats for \$50.00', name: 'amount');
  return (
    args: [titleArg, headlineArg, amountArg],
    builder: (context) {
      return BullSuccessScreen(
        title: titleArg.value,
        headline: headlineArg.value,
        amountLine: amountArg.value,
        message: const m.Text('Your payment was completed successfully.'),
        onClose: () {},
      );
    },
  );
}

CataloguePreview bullTopBarUseCase() {
  final titleArg = StringArg('Coins', name: 'title');
  final actionBadgeArg = BoolArg(false, name: 'action badge');
  return (
    args: [titleArg, actionBadgeArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: BullTopBar(
            title: titleArg.value,
            onBack: () {},
            onAction: () {},
            actionIcon: BullIcons.tune,
            actionTooltip: 'Sort and filter',
            actionBadge: actionBadgeArg.value,
          ),
        ),
      );
    },
  );
}

CataloguePreview bullSelectionActionBarUseCase() {
  final summaryArg = StringArg('2 selected', name: 'summary');
  return (
    args: [summaryArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: BullSelectionActionBar(
            summary: summaryArg.value,
            actions: [
              BullButton.secondary(
                label: 'Freeze',
                size: BullButtonSize.small,
                iconData: BullIcons.acUnit,
                iconFirst: true,
                onPressed: () {},
              ),
              BullButton.secondary(
                label: 'Tag',
                size: BullButtonSize.small,
                iconData: BullIcons.sell,
                iconFirst: true,
                onPressed: () {},
              ),
            ],
          ),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Controls
// ---------------------------------------------------------------------------

m.Widget bullSegmentedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullSegmented(
        items: const {'All', 'Spendable', 'Frozen'},
        initialValue: 'All',
        onSelected: (_) {},
      ),
    ),
  );
}

m.Widget bullSegmentedDisabledUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullSegmented(
        items: const {'Bitcoin', 'Lightning', 'Liquid'},
        initialValue: 'Bitcoin',
        disabledItems: const {'Liquid'},
        onSelected: (_) {},
      ),
    ),
  );
}

m.Widget bullSwitchOnUseCase(m.BuildContext context) {
  return _frame(context, BullSwitch(value: true, onChanged: (_) {}));
}

CataloguePreview bullSwitchOffUseCase() {
  final enabledArg = BoolArg(true, name: 'enabled');
  return (
    args: [enabledArg],
    builder: (context) {
      final enabled = enabledArg.value;
      return _frame(
        context,
        BullSwitch(value: false, onChanged: enabled ? (_) {} : null),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Inputs
// ---------------------------------------------------------------------------

m.Widget bullCheckboxCheckedUseCase(m.BuildContext context) {
  return _frame(context, BullCheckbox(checked: true, onChanged: (_) {}));
}

CataloguePreview bullCheckboxUncheckedUseCase() {
  final disabledArg = BoolArg(false, name: 'disabled');
  return (
    args: [disabledArg],
    builder: (context) {
      return _frame(
        context,
        BullCheckbox(
          checked: false,
          disabled: disabledArg.value,
          onChanged: (_) {},
        ),
      );
    },
  );
}

const _mnemonicLanguages = [
  BullKeyboardLanguage(code: 'EN', name: 'English'),
  BullKeyboardLanguage(code: 'FR', name: 'French'),
  BullKeyboardLanguage(code: 'JA', name: 'Japanese'),
];

CataloguePreview bullMnemonicKeyboardUseCase() {
  final canAdvanceArg = BoolArg(false, name: 'can advance');
  final shuffleActiveArg = BoolArg(false, name: 'shuffle active');
  return (
    args: [canAdvanceArg, shuffleActiveArg],
    builder: (context) {
      // Resize the viewport to watch the panel keep 35% of its height.
      return m.Align(
        alignment: m.Alignment.bottomCenter,
        child: BullMnemonicKeyboard(
          enabledLetters: BullMnemonicKeyboard.qwerty.toSet().difference({'x'}),
          canBackspace: true,
          canAdvance: canAdvanceArg.value,
          onLetter: (_) {},
          onBackspace: () {},
          onEnter: () {},
          shuffleActive: shuffleActiveArg.value,
          onToggleShuffle: () {},
          shuffleHint: 'Scramble the keys and suggestions on every tap',
          suggestions: const ['able', 'about', 'above'],
          languages: _mnemonicLanguages,
          onLanguage: (_) {},
          languageHint: 'Recovery phrase language',
        ),
      );
    },
  );
}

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

CataloguePreview bullPinPadUseCase() {
  final enabledArg = BoolArg(true, name: 'enabled');
  return (
    args: [enabledArg],
    builder: (context) {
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
              enabled: enabledArg.value,
            ),
          ),
        ),
      );
    },
  );
}

m.Widget bullDropdownClosedUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullDropdown<String>(
        label: 'Network',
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

m.Widget bullDropdownOpenUseCase(m.BuildContext context) {
  return _frame(
    context,
    m.SizedBox(
      width: 320,
      child: BullDropdown<int>(
        label: 'Fee priority',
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

m.Widget bullFilterSheetUseCase(m.BuildContext context) => _frame(
  context,
  BullFilterSheet(
    groups: [
      BullFilterGroup<int>.multi(
        title: 'Type',
        showAll: true,
        selected: const {0, 2},
        options: const {0: 'Send', 1: 'Receive', 2: 'Swap', 3: 'Buy'},
        onChanged: (_) {},
      ),
      BullFilterGroup<int>.single(
        title: 'Status',
        selected: 0,
        options: const {0: 'All', 1: 'Frozen', 2: 'Unfrozen'},
        onChanged: (_) {},
      ),
    ],
    onReset: () {},
  ),
);

CataloguePreview bullFilterChipUseCase() {
  final labelArg = StringArg('Frozen', name: 'label');
  return (
    args: [labelArg],
    builder: (context) {
      return _frame(
        context,
        BullFilterChip(label: labelArg.value, onRemove: () {}),
      );
    },
  );
}

CataloguePreview bullInputTextUseCase() {
  final valueArg = StringArg('', name: 'value');
  final hintArg = StringArg('Enter label', name: 'hint');
  final disabledArg = BoolArg(false, name: 'disabled');
  final errorArg = BoolArg(false, name: 'error');
  return (
    args: [valueArg, hintArg, disabledArg, errorArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 320,
          child: BullInputText(
            label: 'Label',
            value: valueArg.value,
            hint: hintArg.value,
            disabled: disabledArg.value,
            error: errorArg.value ? 'Enter a valid label.' : null,
            onChanged: (_) {},
          ),
        ),
      );
    },
  );
}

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

CataloguePreview bullBackupOptionCardUseCase() {
  final titleArg = StringArg('Recovery phrase', name: 'title');
  final withTagArg = BoolArg(true, name: 'with tag');
  final choiceArg = BoolArg(false, name: 'choice');
  final selectedArg = BoolArg(true, name: 'selected');
  return (
    args: [titleArg, withTagArg, choiceArg, selectedArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: BullBackupOptionCard(
            icon: BullIcon(BullIcons.accountTree, color: context.bull.text),
            title: titleArg.value,
            description: 'Write down 12 words and store them safely.',
            tag: withTagArg.value ? 'Recommended' : null,
            selected: choiceArg.value ? selectedArg.value : null,
            onTap: () {},
          ),
        ),
      );
    },
  );
}

CataloguePreview bullBadgeUseCase() {
  final labelArg = StringArg('Frozen', name: 'label');
  final withIconArg = BoolArg(true, name: 'with icon');
  final uppercaseArg = BoolArg(false, name: 'uppercase');
  return (
    args: [labelArg, withIconArg, uppercaseArg],
    builder: (context) {
      return _frame(
        context,
        BullBadge(
          label: labelArg.value,
          background: context.bull.info.withValues(alpha: 0.15),
          foreground: context.bull.info,
          icon: withIconArg.value ? BullIcons.acUnit : null,
          uppercase: uppercaseArg.value,
        ),
      );
    },
  );
}

CataloguePreview bullServerTileUseCase() {
  final unencryptedArg = BoolArg(false, name: 'unencrypted');
  final dragHandleArg = BoolArg(false, name: 'drag handle');
  final disabledArg = BoolArg(false, name: 'disabled');
  final deletableArg = BoolArg(true, name: 'deletable');
  return (
    args: [unencryptedArg, dragHandleArg, disabledArg, deletableArg],
    builder: (context) {
      final unencrypted = unencryptedArg.value;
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
            showDragHandle: dragHandleArg.value,
            disabled: disabledArg.value,
            disabledLabel: 'Not used',
            onDelete: deletableArg.value ? () {} : null,
            deleteTooltip: 'Delete',
          ),
        ),
      );
    },
  );
}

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

CataloguePreview bullInfoBarUseCase() {
  final toneArg = SingleArg<BullInfoTone>(
    BullInfoTone.values.first,
    name: 'tone',
    values: BullInfoTone.values,
    labelBuilder: (t) => t.name,
  );
  final messageArg = StringArg(
    'This UTXO is frozen and will not be spent.',
    name: 'message',
  );
  return (
    args: [toneArg, messageArg],
    builder: (context) {
      final tone = toneArg.value;
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: BullInfoBar(message: messageArg.value, tone: tone),
        ),
      );
    },
  );
}

CataloguePreview bullInfoCardUseCase() {
  final titleArg = StringArg('Heads up', name: 'title');
  final boldDescriptionArg = BoolArg(false, name: 'bold description');
  return (
    args: [titleArg, boldDescriptionArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: m.Column(
            mainAxisSize: m.MainAxisSize.min,
            crossAxisAlignment: m.CrossAxisAlignment.stretch,
            children: [
              BullInfoCard(
                title: titleArg.value,
                description: 'Your change output stays on the same keychain.',
                tagColor: context.bull.info,
                bgColor: context.bull.surfaceContainer,
                boldDescription: boldDescriptionArg.value,
              ),
              const Gap(BullSpacing.md),
              BullInfoCard(
                description: 'Keep the payment reference for your records.',
                tagColor: context.bull.info,
                bgColor: context.bull.surfaceContainer,
              ),
              const Gap(BullSpacing.md),
              const BullNotice(body: 'You can come back to this step later.'),
            ],
          ),
        ),
      );
    },
  );
}

CataloguePreview bullCopyFieldUseCase() {
  final textArg = StringArg(
    '4a5e1e4baab89f3a32518a88c31bc87f618f76673e2cc77ab2127b7afdeda33b',
    name: 'text',
  );
  return (
    args: [textArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: BullCopyField(
            text: textArg.value,
            label: 'Reference',
            copiedMessage: 'Copied to clipboard',
          ),
        ),
      );
    },
  );
}

m.Widget bullSwitchFieldUseCase(m.BuildContext context) =>
    _frame(context, const _SwitchFieldStory());

class _SwitchFieldStory extends m.StatefulWidget {
  const _SwitchFieldStory();

  @override
  m.State<_SwitchFieldStory> createState() => _SwitchFieldStoryState();
}

class _SwitchFieldStoryState extends m.State<_SwitchFieldStory> {
  bool _enabled = false;

  @override
  m.Widget build(m.BuildContext context) => BullSwitchField(
    label: 'Corporate account',
    value: _enabled,
    onChanged: (value) => setState(() => _enabled = value),
  );
}

m.Widget bullValueLinkUseCase(m.BuildContext context) => _frame(
  context,
  const m.SizedBox(
    width: 280,
    child: BullValueLink(
      value: 'transfer-reference-D7P4K8M2X6C9Y3W5J1N0Q3F7',
      semanticsLabel: 'Transfer reference',
      copyLabel: 'Copy',
      copiedMessage: 'Copied to clipboard',
    ),
  ),
);

m.Widget bullInputActionUseCase(m.BuildContext context) {
  var hidden = true;
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: m.StatefulBuilder(
        builder: (context, setState) => BullTextFormField(
          labelText: 'Passphrase',
          initialValue: 'Demo passphrase',
          protectValue: true,
          obscureText: hidden,
          action: BullInputAction(
            icon: hidden ? BullIcons.visibility : BullIcons.visibilityOff,
            tooltip: hidden ? 'Show passphrase' : 'Hide passphrase',
            onPressed: () => setState(() => hidden = !hidden),
          ),
        ),
      ),
    ),
  );
}

m.Widget bullSelectorFieldUseCase(m.BuildContext context) {
  const options = [
    BullPickerItem(value: 'USD', label: 'US Dollar'),
    BullPickerItem(value: 'CAD', label: 'Canadian Dollar'),
  ];
  String? selected;
  return _frame(
    context,
    m.SizedBox(
      width: 360,
      child: m.StatefulBuilder(
        builder: (context, setState) => BullSelectorField(
          label: 'Currency',
          value: selected,
          hint: 'Choose a currency',
          onTap: () async {
            final index = await showBullPickerItemsSheet(
              context: context,
              title: 'Choose a currency',
              items: options,
              value: selected,
            );
            if (index != null && context.mounted) {
              setState(() => selected = options[index].value);
            }
          },
        ),
      ),
    ),
  );
}

CataloguePreview bullLabelChipUseCase() {
  final labelArg = StringArg('savings', name: 'label');
  final removableArg = BoolArg(true, name: 'removable');
  return (
    args: [labelArg, removableArg],
    builder: (context) {
      return _frame(
        context,
        BullLabelChip(
          label: labelArg.value,
          onRemove: removableArg.value ? () {} : null,
          removeTooltip: 'Remove',
        ),
      );
    },
  );
}

CataloguePreview bullOptionsTagUseCase() {
  final textArg = StringArg('NEW', name: 'text');
  return (
    args: [textArg],
    builder: (context) {
      return _frame(context, BullOptionsTag(text: textArg.value));
    },
  );
}

CataloguePreview bullSettingsEntryItemUseCase() {
  final titleArg = StringArg('Preferences', name: 'title');
  final superUserArg = BoolArg(false, name: 'super user');
  return (
    args: [titleArg, superUserArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 360,
          child: BullSettingsEntryItem(
            icon: BullIcons.tune,
            title: titleArg.value,
            isSuperUser: superUserArg.value,
            onTap: () {},
          ),
        ),
      );
    },
  );
}

CataloguePreview bullStatTileUseCase() {
  final labelArg = StringArg('Balance', name: 'label');
  final valueArg = StringArg('0.5421 BTC', name: 'value');
  return (
    args: [labelArg, valueArg],
    builder: (context) {
      return _frame(
        context,
        BullStatTile(
          label: labelArg.value,
          value: valueArg.value,
          sub: '\$53,210',
          accent: context.bull.success,
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Feedback
// ---------------------------------------------------------------------------

CataloguePreview bullCountdownUseCase() {
  final minutesArg = IntArg(
    10,
    name: 'minutes',
    style: SliderIntArgStyle(min: 1, max: 60, divisions: 60 - 1),
  );
  return (
    args: [minutesArg],
    builder: (context) {
      final minutes = minutesArg.value;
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
    },
  );
}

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

CataloguePreview bullFadingLinearProgressUseCase() {
  final triggerArg = BoolArg(true, name: 'trigger');
  return (
    args: [triggerArg],
    builder: (context) {
      return _frame(
        context,
        m.SizedBox(
          width: 320,
          child: BullFadingLinearProgress(trigger: triggerArg.value),
        ),
      );
    },
  );
}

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

CataloguePreview bullShimmerBoxUseCase() {
  final heightArg = DoubleArg(
    80,
    name: 'height',
    style: SliderDoubleArgStyle(min: 16, max: 200, divisions: (200 - 16) * 10),
  );
  return (
    args: [heightArg],
    builder: (context) {
      return _frame(
        context,
        BullShimmerBox(height: heightArg.value, width: 240),
      );
    },
  );
}

m.Widget bullShimmerLineUseCase(m.BuildContext context) {
  return _frame(
    context,
    const m.SizedBox(width: 280, child: BullShimmerLine()),
  );
}

CataloguePreview bullErrorStateUseCase() {
  final messageArg = StringArg(
    'Could not load your recipients.',
    name: 'message',
  );
  final enabledArg = BoolArg(true, name: 'enabled');
  return (
    args: [messageArg, enabledArg],
    builder: (context) {
      return _frame(
        context,
        BullErrorState(
          message: messageArg.value,
          retryLabel: 'Retry',
          onRetry: enabledArg.value ? () {} : null,
        ),
      );
    },
  );
}

CataloguePreview bullSnackBarUseCase() {
  final withActionArg = BoolArg(true, name: 'with action');
  return (
    args: [withActionArg],
    builder: (context) {
      final withAction = withActionArg.value;
      return _frame(
        context,
        BullButton.secondary(
          label: 'Show snack bar',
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
    },
  );
}

// ---------------------------------------------------------------------------
// Layout
// ---------------------------------------------------------------------------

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

CataloguePreview bullCarouselUseCase() {
  final pagesArg = IntArg(
    2,
    name: 'pages',
    style: SliderIntArgStyle(min: 1, max: 4, divisions: 4 - 1),
  );
  return (
    args: [pagesArg],
    builder: (context) {
      final count = pagesArg.value;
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
    },
  );
}

m.Widget bullStackedPageUseCase(m.BuildContext context) {
  return BullStackedPage(
    bottomChild: BullButton.primary(label: 'Confirm', onPressed: () {}),
    child: m.Center(
      child: BullText('Scrolling content', style: context.bullType.body),
    ),
  );
}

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

m.Widget bullPageShellUseCase(m.BuildContext context) => BullPageShell(
  collapsingTitle: 'Before you start',
  body: m.Column(
    crossAxisAlignment: m.CrossAxisAlignment.stretch,
    children: [
      const BullText('Scroll until the large heading leaves the page.'),
      for (var i = 1; i <= 20; i++)
        m.Padding(
          padding: const m.EdgeInsets.symmetric(vertical: BullSpacing.sm),
          child: BullText('Setup detail $i'),
        ),
    ],
  ),
  footerActions: [BullButton.primary(label: 'Continue', onPressed: () {})],
);

m.Widget bullPinnedActionsUseCase(m.BuildContext context) => BullScaffold(
  body: m.SafeArea(
    bottom: false,
    child: BullPinnedActions(
      actions: BullButton.primary(label: 'Continue', onPressed: () {}),
      child: m.ListView(
        padding: const m.EdgeInsets.all(BullSpacing.page),
        children: [
          for (var i = 1; i <= 24; i++)
            m.Padding(
              padding: const m.EdgeInsets.symmetric(vertical: BullSpacing.sm),
              child: BullText('Recipient detail $i'),
            ),
        ],
      ),
    ),
  ),
);

CataloguePreview bullGuidanceBlockUseCase() {
  final messageArg = StringArg(
    'Keep your backup somewhere safe.',
    name: 'Message',
  );
  return (
    args: [messageArg],
    builder: (context) {
      return _frame(
        context,
        BullGuidanceBlock(
          icon: m.Icons.shield_outlined,
          title: 'Have a backup?',
          message: messageArg.value,
        ),
      );
    },
  );
}

m.Widget bullSheetContentUseCase(m.BuildContext context) => _frame(
  context,
  BullButton.primary(
    label: 'Open sheet',
    onPressed: () => BullBottomSheet.show<void>(
      context: context,
      child: m.Builder(
        builder: (context) => BullSheetContent(
          title: 'Edit server',
          body: m.Column(
            crossAxisAlignment: m.CrossAxisAlignment.stretch,
            children: [
              const BullTextFormField(labelText: 'Server address'),
              for (var i = 1; i <= 12; i++)
                m.Padding(
                  padding: const m.EdgeInsets.all(BullSpacing.sm),
                  child: BullText('Connection detail $i'),
                ),
            ],
          ),
          footer: BullButton.primary(
            label: 'Save',
            onPressed: () => m.Navigator.pop(context),
          ),
        ),
      ),
    ),
  ),
);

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
          BullButton.primary(
            size: BullButtonSize.small,
            label: 'OK',
            onPressed: () {},
          ),
        ],
      ),
    ),
  );
}

CataloguePreview bullConfirmDialogUseCase() {
  final titleArg = StringArg('Delete custom server?', name: 'title');
  final messageArg = StringArg(
    'This server will no longer be used.',
    name: 'message',
  );
  return (
    args: [titleArg, messageArg],
    builder: (context) {
      return _frame(
        context,
        BullDialog(
          child: BullConfirmDialog(
            title: titleArg.value,
            message: messageArg.value,
            confirmLabel: 'Delete',
            cancelLabel: 'Cancel',
          ),
        ),
      );
    },
  );
}

CataloguePreview bullInstructionsSheetUseCase() {
  final titleArg = StringArg('Before you start', name: 'title');
  return (
    args: [titleArg],
    builder: (context) {
      return _frame(
        context,
        BullInstructionsSheet(
          title: titleArg.value,
          subtitle: 'Follow these steps carefully.',
          instructions: const [
            'Write down your recovery phrase.',
            'Store it somewhere safe and offline.',
            'Never share it with anyone.',
          ],
          onClose: () {},
        ),
      );
    },
  );
}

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
