import 'package:bull_ui/pages.dart';

const importHomeGenericOptions = [
  ImportHomeOption.mnemonic,
  ImportHomeOption.watchOnly,
];

const _commonHardwareOptions = [
  ImportHomeOption.coldcardQ,
  ImportHomeOption.coldcardMk4,
  ImportHomeOption.seedSigner,
  ImportHomeOption.specter,
  ImportHomeOption.krux,
  ImportHomeOption.jade,
  ImportHomeOption.passport,
  ImportHomeOption.keystone,
  ImportHomeOption.ledger,
];

List<ImportHomeOption> importHomeHardwareOptions(String variant) =>
    switch (variant) {
      'android' => const [..._commonHardwareOptions, ImportHomeOption.bitBox],
      'no-hardware' => const [],
      _ => const [..._commonHardwareOptions, ImportHomeOption.bitBoxNova],
    };

String importHomeRoute(ImportHomeOption option) => switch (option) {
  ImportHomeOption.mnemonic => 'import-mnemonic',
  ImportHomeOption.watchOnly => 'import-watch-only',
  ImportHomeOption.coldcardQ => 'import-coldcard-q',
  ImportHomeOption.coldcardMk4 => 'import-coldcard-mk4',
  ImportHomeOption.seedSigner => 'import-seedsigner',
  ImportHomeOption.specter => 'import-specter',
  ImportHomeOption.krux => 'import-krux',
  ImportHomeOption.jade => 'import-jade',
  ImportHomeOption.passport => 'import-passport',
  ImportHomeOption.keystone => 'import-keystone',
  ImportHomeOption.ledger => 'signers-ledger-import',
  ImportHomeOption.bitBox ||
  ImportHomeOption.bitBoxNova => 'signers-bitbox-import',
};
