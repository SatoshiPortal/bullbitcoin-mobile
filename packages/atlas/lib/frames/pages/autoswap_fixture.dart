/// The autoswap fields an edit can come from.
enum AutoswapDemoField { target, trigger, ceiling }

/// Keep numeric fixture entries, including the preset decimal fee, intact.
String autoswapFixtureFeeInput(String text) =>
    RegExp(r'^\d*(\.\d*)?$').hasMatch(text)
    ? text
    : text.replaceAll(RegExp(r'\D'), '');

/// What the target balance field holds. [input] is an entry no registered
/// value matches: the field keeps the typed text and shows no error.
enum AutoswapDemoTarget { normal, low, input }

/// What the trigger balance field holds.
enum AutoswapDemoTrigger { normal, low, input }

/// What the maximum fee field holds.
enum AutoswapDemoCeiling { normal, five, high, input }

/// The variant name of a form: the unit, the recipient and one state per
/// field, each listed only when it is not the default.
String autoswapDemoVariant({
  required bool btc,
  required bool reserve,
  required AutoswapDemoTarget target,
  required AutoswapDemoTrigger trigger,
  required AutoswapDemoCeiling ceiling,
}) {
  final parts = [
    if (btc) 'btc',
    if (reserve) 'wallet-reserve',
    switch (target) {
      AutoswapDemoTarget.normal => null,
      AutoswapDemoTarget.low => 'target-too-low',
      AutoswapDemoTarget.input => 'target-input',
    },
    switch (trigger) {
      AutoswapDemoTrigger.normal => null,
      AutoswapDemoTrigger.low => 'trigger-too-low',
      AutoswapDemoTrigger.input => 'trigger-input',
    },
    switch (ceiling) {
      AutoswapDemoCeiling.normal => null,
      AutoswapDemoCeiling.five => 'fee-5',
      AutoswapDemoCeiling.high => 'fee-too-high',
      AutoswapDemoCeiling.input => 'fee-input',
    },
  ].nonNulls;
  return parts.isEmpty ? 'sats' : parts.join('-');
}

/// The fixed state of the autoswap form for one viewer variant, with the
/// variant each control moves to. An edit keeps every other field, the unit
/// and the recipient.
typedef AutoswapDemoForm = ({
  bool btc,
  bool reserve,
  String targetText,
  bool targetTyped,
  int? targetMinimumSats,
  String triggerText,
  bool triggerTyped,
  bool triggerTooLow,
  String ceilingText,
  bool ceilingTyped,
  int? ceilingLimit,
  // The variant each registered entry selects, per field.
  Map<AutoswapDemoField, Map<String, String>> entries,
  // The variant an entry no registered one matches selects, per field.
  Map<AutoswapDemoField, String> unrecognized,
  String toggleUnit,
  String selectSavings,
  String selectReserve,
});

AutoswapDemoForm _form(
  bool btc,
  bool reserve,
  AutoswapDemoTarget target,
  AutoswapDemoTrigger trigger,
  AutoswapDemoCeiling ceiling,
) {
  String name({
    bool? inBtc,
    bool? toReserve,
    AutoswapDemoTarget? goal,
    AutoswapDemoTrigger? threshold,
    AutoswapDemoCeiling? cap,
  }) => autoswapDemoVariant(
    btc: inBtc ?? btc,
    reserve: toReserve ?? reserve,
    target: goal ?? target,
    trigger: threshold ?? trigger,
    ceiling: cap ?? ceiling,
  );
  return (
    btc: btc,
    reserve: reserve,
    targetText: switch (target) {
      AutoswapDemoTarget.normal => btc ? '0.0005' : '50000',
      AutoswapDemoTarget.low => btc ? '0.00049999' : '49999',
      AutoswapDemoTarget.input => '',
    },
    targetTyped: target == AutoswapDemoTarget.input,
    targetMinimumSats: target == AutoswapDemoTarget.low ? 50000 : null,
    triggerText: switch (trigger) {
      AutoswapDemoTrigger.normal => btc ? '0.0015' : '150000',
      AutoswapDemoTrigger.low => btc ? '0.00099999' : '99999',
      AutoswapDemoTrigger.input => '',
    },
    triggerTyped: trigger == AutoswapDemoTrigger.input,
    triggerTooLow: trigger == AutoswapDemoTrigger.low,
    ceilingText: switch (ceiling) {
      AutoswapDemoCeiling.normal => '1.5',
      AutoswapDemoCeiling.five => '5',
      AutoswapDemoCeiling.high => '11',
      AutoswapDemoCeiling.input => '',
    },
    ceilingTyped: ceiling == AutoswapDemoCeiling.input,
    ceilingLimit: ceiling == AutoswapDemoCeiling.high ? 10 : null,
    entries: {
      AutoswapDemoField.target: {
        (btc ? '0.0005' : '50000'): name(goal: AutoswapDemoTarget.normal),
        (btc ? '0.00049999' : '49999'): name(goal: AutoswapDemoTarget.low),
      },
      AutoswapDemoField.trigger: {
        (btc ? '0.0015' : '150000'): name(
          threshold: AutoswapDemoTrigger.normal,
        ),
        (btc ? '0.00099999' : '99999'): name(
          threshold: AutoswapDemoTrigger.low,
        ),
      },
      AutoswapDemoField.ceiling: {
        '1.5': name(cap: AutoswapDemoCeiling.normal),
        '5': name(cap: AutoswapDemoCeiling.five),
        '11': name(cap: AutoswapDemoCeiling.high),
      },
    },
    unrecognized: {
      AutoswapDemoField.target: name(goal: AutoswapDemoTarget.input),
      AutoswapDemoField.trigger: name(threshold: AutoswapDemoTrigger.input),
      AutoswapDemoField.ceiling: name(cap: AutoswapDemoCeiling.input),
    },
    toggleUnit: name(inBtc: !btc),
    selectSavings: name(toReserve: false),
    selectReserve: name(toReserve: true),
  );
}

/// Every combination of the autoswap fields, the unit and the recipient.
final autoswapDemoForms = <String, AutoswapDemoForm>{
  for (final btc in [false, true])
    for (final reserve in [false, true])
      for (final target in AutoswapDemoTarget.values)
        for (final trigger in AutoswapDemoTrigger.values)
          for (final ceiling in AutoswapDemoCeiling.values)
            autoswapDemoVariant(
              btc: btc,
              reserve: reserve,
              target: target,
              trigger: trigger,
              ceiling: ceiling,
            ): _form(
              btc,
              reserve,
              target,
              trigger,
              ceiling,
            ),
};

/// The form the frame shows for [variant].
AutoswapDemoForm autoswapDemoForm(String variant) =>
    autoswapDemoForms[variant] ?? autoswapDemoForms.values.first;
