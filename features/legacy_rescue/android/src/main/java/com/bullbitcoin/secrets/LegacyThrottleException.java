package com.bullbitcoin.secrets;

/**
 * The persistent attempt store could not be read or committed.
 *
 * Fixed codes only. A throttle that cannot be persisted refuses the attempt
 * rather than letting a guess through without being counted.
 */
final class LegacyThrottleException extends Exception {
    final String code;

    LegacyThrottleException(String code) {
        super(code);
        this.code = code;
    }
}
