package com.bullbitcoin.secrets;

/**
 * Raised when a read asks with a grant this engine does not hold, or holds no
 * longer. Package-private and carries only its fixed name: the fixed code
 * `denied` is the whole payload that reaches Dart.
 */
final class LegacyRescueDeniedException extends Exception {
    LegacyRescueDeniedException() {
        super("denied");
    }
}
