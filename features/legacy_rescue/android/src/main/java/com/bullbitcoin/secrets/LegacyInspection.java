package com.bullbitcoin.secrets;

/** Read-only classification of the previous install's encrypted store. */
final class LegacyInspection {
    final LegacyStoreFormat format;
    final boolean sourcePresent;
    final boolean priorStoreHint;

    LegacyInspection(LegacyStoreFormat format, boolean sourcePresent, boolean priorStoreHint) {
        this.format = format;
        this.sourcePresent = sourcePresent;
        this.priorStoreHint = priorStoreHint;
    }
}
