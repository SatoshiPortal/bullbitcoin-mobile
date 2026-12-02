package com.bullbitcoin.secrets;

import java.util.Locale;

/**
 * What is physically on disk, as far as a read-only inspection can prove.
 *
 * [EMPTY] holds no entry. [GCM] holds only entries of the current plugin.
 * [ESP] and [CBC] are the two layouts only previous builds wrote, and [MIXED]
 * is a store holding one of them beside another layout. [UNKNOWN] is kept for
 * the wire contract; the reader no longer produces it, because entries nothing
 * can open are reported per entry by the read instead.
 */
enum LegacyStoreFormat {
    EMPTY,
    GCM,
    ESP,
    CBC,
    MIXED,
    UNKNOWN;

    /** Whether a previous build's layout is present, so the rescue applies. */
    boolean isLegacy() {
        return this == ESP || this == CBC || this == MIXED;
    }

    /** The name the Dart side compares; fixed, never derived from stored data. */
    String wireName() {
        return name().toLowerCase(Locale.ROOT);
    }
}
