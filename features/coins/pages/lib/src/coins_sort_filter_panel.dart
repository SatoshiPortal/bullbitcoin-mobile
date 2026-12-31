import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/coins_localizations.dart';

typedef CoinsSortFilterChoice = ({
  int sort,
  int keychain,
  int frozen,
  Set<String> labels,
});

/// The sort order and the filters of the coin list, applied as they change.
abstract final class CoinsSortFilterSheet {
  static Future<void> show(
    BuildContext context, {
    required CoinsSortFilterChoice selection,
    required Set<String> allLabels,
    required ValueChanged<CoinsSortFilterChoice> onChanged,
    bool showKeychain = true,

    /// How a stored label is named; as written when null.
    String Function(String label)? labelName,
  }) {
    final loc = CoinsLocalizations.of(context);
    Map<int, String> indexed(List<String> labels) => labels.asMap();
    return BullFilterSheet.show<CoinsSortFilterChoice>(
      context: context,
      title: loc.coinsSortFilter,
      selection: selection,
      isActive: (choice) =>
          choice.keychain != 0 ||
          choice.frozen != 0 ||
          choice.labels.isNotEmpty,
      // The order is not a filter, so Reset keeps it.
      clear: (choice) =>
          (sort: choice.sort, keychain: 0, frozen: 0, labels: const <String>{}),
      onChanged: onChanged,
      groups: (choice, select) => [
        BullFilterGroup<int>.single(
          title: loc.coinsSort,
          selected: choice.sort,
          options: indexed([
            loc.coinsSortAmountDesc,
            loc.coinsSortAmountAsc,
            loc.coinsSortDateNew,
            loc.coinsSortDateOld,
          ]),
          onChanged: (sort) => select((
            sort: sort,
            keychain: choice.keychain,
            frozen: choice.frozen,
            labels: choice.labels,
          )),
        ),
        if (showKeychain)
          BullFilterGroup<int>.single(
            title: loc.coinsKeychain,
            selected: choice.keychain,
            options: indexed([
              loc.coinsKeychainAll,
              loc.coinsKeychainReceive,
              loc.coinsKeychainChange,
            ]),
            onChanged: (keychain) => select((
              sort: choice.sort,
              keychain: keychain,
              frozen: choice.frozen,
              labels: choice.labels,
            )),
          ),
        BullFilterGroup<int>.single(
          title: loc.coinsFrozenStatus,
          selected: choice.frozen,
          options: indexed([
            loc.coinsFrozenStatusAll,
            loc.coinsFrozenStatusUnfrozen,
            loc.coinsFrozenStatusFrozen,
          ]),
          onChanged: (frozen) => select((
            sort: choice.sort,
            keychain: choice.keychain,
            frozen: frozen,
            labels: choice.labels,
          )),
        ),
        if (allLabels.isNotEmpty)
          BullFilterGroup<String>.multi(
            title: loc.coinsLabels,
            selected: choice.labels,
            options: {
              for (final label in allLabels)
                label: labelName?.call(label) ?? label,
            },
            onChanged: (labels) => select((
              sort: choice.sort,
              keychain: choice.keychain,
              frozen: choice.frozen,
              labels: labels,
            )),
          ),
      ],
    );
  }
}
