import 'bull_picker_item.dart';

/// The data a page needs for a labelled picker option.
typedef PickerChoice<T> = ({T value, String label});

List<BullPickerItem<T>> pickerItemsOf<T>(Iterable<PickerChoice<T>> choices) => [
  for (final choice in choices)
    BullPickerItem(value: choice.value, label: choice.label),
];
