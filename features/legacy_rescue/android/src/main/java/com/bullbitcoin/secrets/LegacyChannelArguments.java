package com.bullbitcoin.secrets;

import java.util.Map;

/**
 * The wire shape of the calls that carry a session.
 *
 * Dart is the only caller, and a malformed request is never guessed at: a shape
 * this class does not recognise is a denial, not a fallback, so a reveal can
 * never proceed without the integer preparation the engine issued. A handle
 * this engine never issued is not distinguishable here from a malformed one,
 * and both are refused by the registry before anything is read.
 */
final class LegacyChannelArguments {
    /** The submitted PIN, possibly empty for a store that never had one. */
    static final String PIN = "pin";
    /** The opaque handle a preparation returned. */
    static final String PREPARATION = "preparation";
    /** Longer than any historical PIN: a longer field is not a PIN. */
    static final int MAX_PIN_LENGTH = 128;

    /** One reveal request, exactly as the channel received it. */
    static final class Reveal {
        final String pin;
        final long preparation;

        Reveal(String pin, long preparation) {
            this.pin = pin;
            this.preparation = preparation;
        }
    }

    private LegacyChannelArguments() {}

    /** The reveal call's arguments, or a denial for any other shape. */
    static Reveal reveal(Object arguments) throws LegacyReadException {
        if (!(arguments instanceof Map)) throw denied();
        Map<?, ?> map = (Map<?, ?>) arguments;
        Object pin = map.get(PIN);
        if (!(pin instanceof String)) throw denied();
        String candidate = (String) pin;
        if (candidate.length() > MAX_PIN_LENGTH) throw denied();
        return new Reveal(candidate, handle(map.get(PREPARATION)));
    }

    /** The lock call's single handle, or a denial for any other shape. */
    static long preparation(Object arguments) throws LegacyReadException {
        return handle(arguments);
    }

    /** A handle this engine could have issued: a positive whole number, no other type. */
    private static long handle(Object value) throws LegacyReadException {
        if (value instanceof Integer) {
            int narrow = (Integer) value;
            if (narrow <= 0) throw denied();
            return narrow;
        }
        if (value instanceof Long) {
            long wide = (Long) value;
            if (wide <= 0) throw denied();
            return wide;
        }
        throw denied();
    }

    private static LegacyReadException denied() {
        return new LegacyReadException("denied");
    }
}
