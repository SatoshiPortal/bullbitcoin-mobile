import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportHardwareListOption;

const _commonHardwareOptions = [
  ImportHardwareListOption.coldcardQ,
  ImportHardwareListOption.coldcardMk4,
  ImportHardwareListOption.seedSigner,
  ImportHardwareListOption.specter,
  ImportHardwareListOption.krux,
  ImportHardwareListOption.jade,
  ImportHardwareListOption.passport,
  ImportHardwareListOption.keystone,
  ImportHardwareListOption.ledger,
];

List<ImportHardwareListOption> importHardwareListOptions(String variant) =>
    switch (variant) {
      'android' => const [
        ..._commonHardwareOptions,
        ImportHardwareListOption.bitBox,
      ],
      _ => const [
        ..._commonHardwareOptions,
        ImportHardwareListOption.bitBoxNova,
      ],
    };

String importHardwareRoute(ImportHardwareListOption option) => switch (option) {
  ImportHardwareListOption.coldcardQ => 'import-coldcard-q',
  ImportHardwareListOption.coldcardMk4 => 'import-coldcard-mk4',
  ImportHardwareListOption.seedSigner => 'import-seedsigner',
  ImportHardwareListOption.specter => 'import-specter',
  ImportHardwareListOption.krux => 'import-krux',
  ImportHardwareListOption.jade => 'import-jade',
  ImportHardwareListOption.passport => 'import-passport',
  ImportHardwareListOption.keystone => 'import-keystone',
  ImportHardwareListOption.ledger => 'signers-ledger-import',
  ImportHardwareListOption.bitBox ||
  ImportHardwareListOption.bitBoxNova => 'signers-bitbox-import',
};
