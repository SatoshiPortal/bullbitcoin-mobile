package com.bullbitcoin.secrets;

import java.util.Locale;

/**
 * What is physically on disk, as far as a read-only inspection can prove.
 *
 * [EMPTY] means no flutter_secure_storage file at all; every other value is
 * evidence that a previous install wrote a store. Ambiguity is never an
 * absence: [MIXED] and [UNKNOWN] exist so no caller has to guess.
 */
enum LegacyStoreFormat {
    EMPTY,
    GCM,
    ESP,
    CBC,
    MIXED,
    UNKNOWN;

    /** The name the Dart side compares; fixed, never derived from stored data. */
    String wireName() {
        return name().toLowerCase(Locale.ROOT);
    }
}
