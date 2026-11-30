package com.bullbitcoin.secrets;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;

/** Real ciphertexts, synthetic values, and no Android provider mocks that bypass decryption. */
public class LegacyKeystoreReaderTest {
    private static final String GCM_KEY = "AES" + LegacyKeystoreReader.CBC_KEY;
    private static final String SEED = "seed_00112233";
    private static final String SEED_JSON = "{\"runtimeType\":\"mnemonic\",\"mnemonicWords\":[\"synthetic\"]}";

    private LegacyStoreFixture fixture;

    @Before
    public void setup() throws Exception {
        fixture = new LegacyStoreFixture();
    }

    @After
    public void cleanup() throws Exception {
        fixture.delete();
    }

    private LegacyKeystoreReader reader() {
        return fixture.reader();
    }

    /** The stamp of the store as it is on disk now, as authorization mints it. */
    private String stamp() throws Exception {
        return new LegacyPreferencesSnapshot(fixture.prefs).stamp();
    }

    /** The full inventory a read bound to the store on disk now returns. */
    private LegacyKeystoreReader.SeedInventory readInventory() throws Exception {
        return reader().readSeeds(stamp());
    }

    /** Only the seeds of that inventory, as most tests care about. */
    private Map<String, String> readSeeds() throws Exception {
        return readInventory().seeds;
    }

    @Test
    public void emptyPreferenceFileIsNotAFreshInstall() throws Exception {
        fixture.write(LegacyPreferencesSnapshot.DATA, Map.of());
        assertEquals(LegacyStoreFormat.UNKNOWN, reader().inspect().format);
    }

    @Test
    public void missingStoreWithPriorDatabaseIsNotAFreshInstall() throws Exception {
        fixture.writePriorDatabase();
        LegacyInspection inspection = reader().inspect();
        assertEquals(LegacyStoreFormat.EMPTY, inspection.format);
        assertTrue(inspection.priorStoreHint);
    }

    @Test
    public void anOrphanSqliteFamilyWitnessIsPriorInstallData() throws Exception {
        // The main database is gone; only a sidecar, a retirement marker or a
        // quarantined copy survives. The labels owner already refuses to call
        // that family fresh, and the admission runs before it, so the probe
        // must never classify this as a normal fresh install.
        String[] witnesses = {
                "bullbitcoin_sqlite.sqlite-wal",
                "bullbitcoin_sqlite.sqlite-shm",
                "bullbitcoin_sqlite.sqlite-journal",
                "bullbitcoin_sqlite.sqlite.retire-pending",
                "bullbitcoin_sqlite.sqlite.unreadable-1",
                "bullbitcoin_sqlite.sqlite-wal.unreadable-2",
                "bullbitcoin_sqlite.sqlite-shm.unreadable-1",
                "bullbitcoin_sqlite.sqlite-journal.unreadable-1",
                "bullbitcoin_sqlite.sqlite.retire-pending.unreadable-1",
                "legacy.hive",
        };
        for (String witness : witnesses) {
            fixture.writePriorFile(witness);
            try {
                LegacyInspection inspection = reader().inspect();
                assertEquals(witness, LegacyStoreFormat.EMPTY, inspection.format);
                assertTrue(witness, inspection.priorStoreHint);
            } finally {
                fixture.deletePriorFile(witness);
            }
        }

        // An unrelated document is not evidence of a previous install; the
        // witness list must not degrade into "the directory is not empty".
        fixture.writePriorFile("notes.txt");
        LegacyInspection unrelated = reader().inspect();
        assertEquals(LegacyStoreFormat.EMPTY, unrelated.format);
        assertFalse(unrelated.priorStoreHint);
    }

    @Test
    public void aDamagedEspValueDoesNotHideItsReadableSibling() throws Exception {
        // Two valid seed names. The second value cannot authenticate; the
        // first wallet is intact and the user's only copy of it may live here.
        fixture.writeEspCorrupting("seed_44556677",
                Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON));
        assertEquals(LegacyStoreFormat.ESP, reader().inspect().format);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
    }

    @Test
    public void anUndecodableCbcValueDoesNotHideItsReadableSibling() throws Exception {
        // The same rule on the historical CBC path: one entry whose ciphertext
        // is not even a well-formed AES-CBC value is that wallet's failure.
        fixture.writeCbc(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        raw.put(LegacyKeystoreReader.PREFIX + "seed_44556677", "AAAA");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
    }

    @Test
    public void aNonTextualEspSeedValueDoesNotHideItsReadableSibling() throws Exception {
        // The typed entry keeps its encrypted name, so the reader can still
        // learn that this is a seed. Only its stored value is the wrong type;
        // that is one unreadable wallet, not the whole store.
        fixture.writeEspTyped("seed_44556677",
                Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON));
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        assertEquals(LegacyStoreFormat.ESP, reader().inspect().format);
        // Preparation reads the seed count without opening any seed value, so
        // the PIN budget is unchanged by the damaged sibling.
        LegacyPinState pinState = reader().readPinState();
        assertEquals(LegacyStoreFormat.ESP, pinState.format);
        assertEquals(2, pinState.seedCount);
        assertFalse(pinState.pinRequired);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        try (var paths = Files.list(fixture.prefs)) {
            assertEquals(1, paths.count());
        }
    }

    @Test
    public void aNonTextualCbcSeedValueDoesNotHideItsReadableSibling() throws Exception {
        // The same damaged shape on the historical CBC path: the raw name is
        // intact, the ciphertext position holds an integer instead.
        fixture.writeCbcTyped("seed_44556677",
                Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON));
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        byte[] keys = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        LegacyPinState pinState = reader().readPinState();
        assertEquals(LegacyStoreFormat.CBC, pinState.format);
        assertEquals(2, pinState.seedCount);
        assertFalse(pinState.pinRequired);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(keys, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
    }

    @Test
    public void nonTextualPinStateStillRejectsTheWholeReadInBothFormats() throws Exception {
        // Deferring the value-type check must not loosen the PIN budget: the
        // PIN, the counter and the deadline stay store-wide failures.
        for (String pinState : new String[] {LegacyKeystoreReader.PIN_KEY,
                LegacyKeystoreReader.ATTEMPTS_KEY, LegacyKeystoreReader.LOCKED_UNTIL_KEY}) {
            fixture.writeEspTyped(pinState, Map.of(SEED, SEED_JSON, pinState, "1234"));
            fails("unreadable", () -> readSeeds());
            fails("unreadable", () -> reader().readPinState());

            fixture.writeCbcTyped(pinState, Map.of(SEED, SEED_JSON, pinState, "1234"));
            fails("unreadable", () -> readSeeds());
            fails("unreadable", () -> reader().readPinState());
        }
    }

    @Test
    public void nonTextualKeysetsAndWrappedKeysStillRejectTheWholeRead() throws Exception {
        // A keyset or wrapped key that is not text is the store's identity
        // failing, never one wallet's value.
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        fixture.replaceStringWithInt(LegacyPreferencesSnapshot.DATA, LegacyKeystoreReader.KEYSET, 7);
        fails("unreadable", () -> readSeeds());
        fails("unreadable", () -> reader().readPinState());

        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        fixture.replaceStringWithInt(LegacyPreferencesSnapshot.KEYS, LegacyKeystoreReader.CBC_KEY, 7);
        fails("unreadable", () -> readSeeds());
        fails("unreadable", () -> reader().readPinState());
    }

    @Test
    public void espReadsAuthenticatedSeedsAndPreservesEverySourceByte() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON, "pin_code", "synthetic"), false);
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        assertEquals(LegacyStoreFormat.ESP, reader().inspect().format);
        // The whitelist is the contract: the non-seed entry never crosses.
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        try (var paths = Files.list(fixture.prefs)) {
            assertEquals(1, paths.count());
        }
    }

    @Test
    public void anAuthenticatedSeedlessStoreIsNeverACompletedRead() throws Exception {
        fixture.writeEsp(Map.of("pin_code", "synthetic"), false);
        // An empty inventory is ambiguous, never a successful read.
        fails("inconsistent", () -> readSeeds());

        fixture.writeCbc(Map.of(LegacyKeystoreReader.PIN_KEY, "1234"));
        fails("inconsistent", () -> readSeeds());
    }

    @Test
    public void aStoreReplacedAfterAuthorizationIsRefusedEvenWithTheSameSeedCount() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON, "securityKey", "1234"));
        // The stamp an authorization mints from the PIN state.
        String authorized = reader().readPinState().stamp;

        // Another store: same one seed, new wrapped key and ciphertext.
        fixture.writeCbc(Map.of(SEED, SEED_JSON, "securityKey", "1234"));

        fails("changed", () -> reader().readSeeds(authorized));
    }

    @Test
    public void aReadWithoutAnAuthorizedStoreStampNeverDecrypts() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));

        for (String absent : new String[] {null, ""}) {
            fails("inconsistent", () -> reader().readSeeds(absent));
        }
    }

    @Test
    public void theStampOfTheAuthenticatedPinStateOpensTheSameStore() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"));

        String authorized = reader().readPinState().stamp;

        assertEquals(Map.of(SEED, SEED_JSON), reader().readSeeds(authorized).seeds);
    }

    @Test
    public void theStoreStampFollowsTheEncryptedStoreOnly() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        String before = stamp();

        // The app's own preference hint is not part of the store a grant binds.
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of("flutter.seed_store_type", "{\"storageLibrary\":\"fss9\"}"));
        assertEquals(before, stamp());

        // Any change to a stored file changes it.
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        assertFalse(before.equals(stamp()));
    }

    @Test
    public void existingCleartextKeysetsNeedNoMasterKey() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), true);
        fixture.master = null;
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
    }

    @Test
    public void wrongMasterNeverLooksEmptyOrRewritesKeysets() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        fixture.master = fixture.newMaster();
        fails("unreadable", () -> readSeeds());
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
    }

    @Test
    public void changedEspCiphertextIsUnreadableWithoutHidingTheOtherSeed() throws Exception {
        // Two seeds, one of them tampered. The damaged entry is reported by
        // fingerprint so the sibling the user may still need is rescued.
        fixture.writeEsp(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON), false);
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        String name = raw.keySet().stream().filter(key -> !key.equals(LegacyKeystoreReader.KEYSET)
                && !key.equals(LegacyKeystoreReader.VALUESET)).findFirst().orElseThrow();
        byte[] ciphertext = Base64.getDecoder().decode(raw.get(name));
        ciphertext[ciphertext.length - 1] ^= 1;
        raw.put(name, Base64.getEncoder().encodeToString(ciphertext));
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(1, inventory.seeds.size());
        assertEquals(SEED_JSON, inventory.seeds.values().iterator().next());
        assertEquals(1, inventory.unreadable.size());
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
    }

    @Test
    public void sourceSymlinkIsRefusedWithoutFollowingIt() throws Exception {
        Path actual = fixture.prefs.resolve("synthetic.xml");
        fixture.writeText(actual, "<map/>");
        Files.createSymbolicLink(fixture.file(LegacyPreferencesSnapshot.DATA), actual);
        fails("inconsistent", () -> reader().inspect());
        assertEquals("<map/>", fixture.readText(actual));
        assertTrue(Files.isSymbolicLink(fixture.file(LegacyPreferencesSnapshot.DATA)));
    }

    @Test
    public void cbcUsesExistingWrappedKeyAndDoesNotWriteMarkers() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON, "securityKey", "1234"));
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        byte[] keys = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(keys, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
        assertFalse(Files.exists(fixture.file(LegacyPreferencesSnapshot.NAMED_CONFIG)));
    }

    @Test
    public void wrongCbcPrivateKeyCannotReplaceWrappedKey() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        fixture.rsa = LegacyStoreFixture.newRsa();
        fails("unreadable", () -> readSeeds());
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
    }

    @Test
    public void mixedAndRewrittenMarkersAreNotFreshStores() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        String xml = fixture.readText(fixture.file(LegacyPreferencesSnapshot.DATA));
        fixture.writeText(fixture.file(LegacyPreferencesSnapshot.DATA), xml.replace("</map>",
                "<string name=\"" + LegacyKeystoreReader.PREFIX + "other\">unreadable</string></map>"));
        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        fails("unsupported", () -> readSeeds());

        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        fixture.write(LegacyPreferencesSnapshot.NAMED_CONFIG, Map.of(
                LegacyKeystoreReader.KEY_ALGORITHM, "RSA_ECB_OAEPwithSHA_256andMGF1Padding",
                LegacyKeystoreReader.STORAGE_ALGORITHM, "AES_GCM_NoPadding"));
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
    }

    @Test
    public void nonSeedEspValueIsNeverDecrypted() throws Exception {
        // The PIN's ciphertext cannot authenticate. A reader that decrypts it
        // aborts the rescue; the rescue must not even try, and the seed beside
        // it still reads.
        fixture.writeEspCorrupting("pin_code", Map.of(SEED, SEED_JSON, "pin_code", "synthetic"));
        assertEquals(LegacyStoreFormat.ESP, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
    }

    @Test
    public void corruptNonSeedCbcValueCannotBlockTheSeedRead() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON, "securityKey", "1234"));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        // Not even a well-formed ciphertext: a value the rescue would have
        // failed to open had it tried.
        raw.put(LegacyKeystoreReader.PREFIX + "securityKey", "AAAA");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
    }

    @Test
    public void backupAndCorruptXmlAreRefusedWithoutRepair() throws Exception {
        Path file = fixture.file(LegacyPreferencesSnapshot.DATA);
        fixture.writeText(file, "<map/>");
        Path backup = fixture.prefs.resolve(LegacyPreferencesSnapshot.DATA + ".xml.bak");
        fixture.writeText(backup, "<map/>");
        fails("inconsistent", () -> reader().inspect());
        assertTrue(Files.exists(backup));
        Files.delete(backup);
        for (String malformed : new String[] {"", "<map>", "<map/><map/>",
                "<map><string name=\"same\">a</string><string name=\"same\">b</string></map>",
                "<!DOCTYPE map [<!ENTITY x SYSTEM \"file:///unreadable\">]><map><string name=\"x\">&x;</string></map>"}) {
            fixture.writeText(file, malformed);
            fails("unreadable", () -> reader().inspect());
            assertEquals(malformed, fixture.readText(file));
        }
    }

    @Test
    public void snapshotDetectsChangeAndBackupAppearingLater() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(fixture.prefs);
        fixture.writeText(fixture.file(LegacyPreferencesSnapshot.DATA), "<map/>");
        fails("changed", snapshot::verifyUnchanged);
        snapshot = new LegacyPreferencesSnapshot(fixture.prefs);
        fixture.writeText(fixture.prefs.resolve(LegacyPreferencesSnapshot.DATA + ".xml.bak"), "<map/>");
        fails("inconsistent", snapshot::verifyUnchanged);
    }

    @Test
    public void emptyInventoryIsNotAReadableLegacySnapshot() throws Exception {
        assertEquals(LegacyStoreFormat.EMPTY, reader().inspect().format);
        fails("unsupported", () -> readSeeds());
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of("flutter.seed_store_type", "{\"storageLibrary\":\"fss9\"}"));
        assertTrue(reader().inspect().priorStoreHint);
        fails("unsupported", () -> readSeeds());
    }

    @Test
    public void currentGcmIsAuthenticatedWithoutOpeningEspOrWritingSource() throws Exception {
        fixture.writeGcm(Map.of(SEED, SEED_JSON, "second", "synthetic"));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        raw.put(LegacyKeystoreReader.KEYSET, "unused-keyset");
        raw.put(LegacyKeystoreReader.VALUESET, "unused-keyset");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        byte[] wrapped = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        byte[] config = fixture.read(fixture.file(LegacyPreferencesSnapshot.CONFIG));
        // A valid current store does not need or initialize the ESP master key.
        fixture.master = null;
        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);
        fails("unsupported", () -> readSeeds());
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(wrapped, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
        assertArrayEquals(config, fixture.read(fixture.file(LegacyPreferencesSnapshot.CONFIG)));
    }

    @Test
    public void rewrittenCbcMarkersAndNewGcmKeyDoNotAuthorizeStandard() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        byte[] cbcData = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        fixture.writeGcm(Map.of("placeholder", "synthetic"));
        Files.write(fixture.file(LegacyPreferencesSnapshot.DATA), cbcData);
        fails("unreadable", () -> reader().inspect());
        assertArrayEquals(cbcData, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
    }

    @Test
    public void developProbeMarkersStillPermitReadOnlyCbcBackup() throws Exception {
        Map<String, String> expected = Map.of(SEED, SEED_JSON);
        fixture.writeCbc(expected);
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        Map<String, String> legacyKeys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        fixture.writeGcm(Map.of("placeholder", "synthetic"));
        Map<String, String> bothKeys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        bothKeys.putAll(legacyKeys);
        fixture.write(LegacyPreferencesSnapshot.KEYS, bothKeys);
        Files.write(fixture.file(LegacyPreferencesSnapshot.DATA), data);
        byte[] keysBefore = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        byte[] configBefore = fixture.read(fixture.file(LegacyPreferencesSnapshot.CONFIG));
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(expected, readSeeds());
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(keysBefore, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
        assertArrayEquals(configBefore, fixture.read(fixture.file(LegacyPreferencesSnapshot.CONFIG)));
    }

    @Test
    public void inspectDoesNotDecryptCbcValuesBehindRewrittenGcmMarkers() throws Exception {
        // develop's probe wrote GCM markers and a key, then refused CBC: the
        // data is CBC. Classification is a candidate, and the value here is not
        // even a well-formed ciphertext, so an inspection that tried to open it
        // would fail. Opening it belongs to the authorized read.
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        Map<String, String> legacyKeys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        fixture.writeGcm(Map.of("placeholder", "synthetic"));
        Map<String, String> bothKeys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        bothKeys.putAll(legacyKeys);
        fixture.write(LegacyPreferencesSnapshot.KEYS, bothKeys);
        Map<String, String> broken = new LinkedHashMap<>();
        broken.put(LegacyKeystoreReader.PREFIX + SEED, "AAAA");
        fixture.write(LegacyPreferencesSnapshot.DATA, broken);

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        // The authorized read owns the values, and this one cannot be opened:
        // it is reported as one unreadable seed, not a store-wide refusal.
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertTrue(inventory.seeds.isEmpty());
        assertEquals(Set.of(SEED), inventory.unreadable);
    }

    @Test
    public void gcmMarkersAndKeyWithoutTheDataFileAreNeverAModernStore() throws Exception {
        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        Files.delete(fixture.file(LegacyPreferencesSnapshot.DATA));

        // No data file means no current store was ever written: never let the
        // surviving markers classify the rescue as not applicable.
        assertEquals(LegacyStoreFormat.UNKNOWN, reader().inspect().format);
    }

    @Test
    public void anAuthenticatedNonUtf8CurrentValueIsStillTheModernStore() throws Exception {
        // A current store authenticates its values; inspection must not turn
        // them into text to decide that. These bytes authenticate under the
        // current key but are not UTF-8, so a reader that decoded the value as
        // a String would reject the store.
        fixture.writeGcmBytes(Map.of(SEED, new byte[] {(byte) 0xC3, 0x28, (byte) 0xFF, 0x00}));

        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);
    }

    @Test
    public void oneUnauthenticatedGcmEntryRejectsTheWholeInventory() throws Exception {
        fixture.writeGcm(Map.of("first", "synthetic-a", "second", "synthetic-b"));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        String name = LegacyKeystoreReader.PREFIX + "second";
        byte[] ciphertext = Base64.getDecoder().decode(raw.get(name));
        ciphertext[ciphertext.length - 1] ^= 1;
        raw.put(name, Base64.getEncoder().encodeToString(ciphertext));
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);
        fails("unreadable", () -> reader().inspect());
    }

    @Test
    public void emptyCurrentStoreStillRequiresItsExistingOaepKey() throws Exception {
        fixture.writeGcm(Map.of());
        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);
        fixture.rsa = LegacyStoreFixture.newRsa();
        fails("unreadable", () -> reader().inspect());
    }

    @Test
    public void missingCanonicalGcmKeyIsUnknownAndNotGenerated() throws Exception {
        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        fixture.write(LegacyPreferencesSnapshot.KEYS, Map.of());
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        assertEquals(LegacyStoreFormat.UNKNOWN, reader().inspect().format);
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
    }

    @Test
    public void wrongOaepPrivateKeyCannotAuthorizeCurrentGcm() throws Exception {
        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        fixture.rsa = LegacyStoreFixture.newRsa();
        fails("unreadable", () -> reader().inspect());
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
    }

    @Test
    public void xmlEntitiesAndTypedConfigurationAreParsedWithoutExternalResolution() throws Exception {
        String xml = "<map><string name=\"a\">x&amp;y&lt;z</string><boolean name=\"b\" value=\"false\"/>"
                + "<long name=\"n\" value=\"123\"/><set name=\"s\"><string>one</string></set></map>";
        Map<String, Object> parsed = LegacyPreferencesSnapshot.parse(xml.getBytes(StandardCharsets.UTF_8));
        assertEquals("x&y<z", parsed.get("a"));
        assertEquals(false, parsed.get("b"));
        assertEquals(123L, parsed.get("n"));
    }

    // --- preparation: only the PIN state is decrypted -------------------------

    @Test
    public void prepareReadsOnlyThePinState() throws Exception {
        fixture.writeEsp(Map.of(
                LegacyKeystoreReader.PIN_KEY, "1234",
                LegacyKeystoreReader.ATTEMPTS_KEY, "5",
                SEED, SEED_JSON), false);
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        LegacyPinState state = reader().readPinState();
        assertEquals(LegacyStoreFormat.ESP, state.format);
        assertTrue(state.pinRequired);
        assertEquals("1234", state.storedPin);
        assertEquals(1, state.seedCount);
        assertEquals(5, state.failedAttempts);
        assertEquals(0, state.lockedUntilMillis);
        assertArrayEquals(before, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
    }

    @Test
    public void prepareDoesNotNeedToDecryptSeedValues() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        String encryptedName = raw.keySet().stream()
                .filter(key -> !key.equals(LegacyKeystoreReader.KEYSET)
                        && !key.equals(LegacyKeystoreReader.VALUESET))
                .findFirst()
                .orElseThrow();
        byte[] ciphertext = Base64.getDecoder().decode(raw.get(encryptedName));
        ciphertext[ciphertext.length - 1] ^= 1;
        raw.put(encryptedName, Base64.getEncoder().encodeToString(ciphertext));
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);

        // The seed value is never decrypted to learn that there is no PIN...
        LegacyPinState state = reader().readPinState();
        assertFalse(state.pinRequired);
        assertEquals(1, state.seedCount);
        // ...while a full read reports that one damaged seed by fingerprint,
        // so a readable sibling beside it would still be rescued.
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertTrue(inventory.seeds.isEmpty());
        assertEquals(Set.of(SEED), inventory.unreadable);
    }

    @Test
    public void prepareWithoutAPinReportsNoPinAndNoStoredValue() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        LegacyPinState state = reader().readPinState();
        assertEquals(LegacyStoreFormat.CBC, state.format);
        assertFalse(state.pinRequired);
        assertNull(state.storedPin);
        assertEquals(1, state.seedCount);
    }

    @Test
    public void malformedSeedKeysFailClosedInsteadOfBeingSkipped() throws Exception {
        fixture.writeEsp(Map.of("seed_nothex", SEED_JSON), false);
        fails("unreadable", () -> readSeeds());
        fails("unreadable", () -> reader().readPinState());
    }

    @Test
    public void unresolvablePinStateIsNeverReportedAsNoPin() throws Exception {
        fixture.writeEsp(Map.of(LegacyKeystoreReader.PIN_KEY, "1234"), false);
        fixture.master = fixture.newMaster();
        fails("unreadable", () -> reader().readPinState());
    }

    @Test
    public void absentCounterAndDeadlineStillMeanTheFreeBudget() throws Exception {
        fixture.writeCbc(Map.of(LegacyKeystoreReader.PIN_KEY, "1234"));
        LegacyPinState state = reader().readPinState();
        assertEquals(0, state.failedAttempts);
        assertEquals(0, state.lockedUntilMillis);
    }

    @Test
    public void damagedCountersAndDeadlinesAreUnreadableNeverAZeroBudget() throws Exception {
        String[][] damaged = {
                {LegacyKeystoreReader.ATTEMPTS_KEY, "x"},
                {LegacyKeystoreReader.ATTEMPTS_KEY, "-1"},
                {LegacyKeystoreReader.ATTEMPTS_KEY, ""},
                {LegacyKeystoreReader.ATTEMPTS_KEY, "99999999999"},
                {LegacyKeystoreReader.LOCKED_UNTIL_KEY, "soon"},
                {LegacyKeystoreReader.LOCKED_UNTIL_KEY, "-1000"},
                {LegacyKeystoreReader.LOCKED_UNTIL_KEY, ""},
                {LegacyKeystoreReader.LOCKED_UNTIL_KEY, "99999999999999999999999"},
        };
        for (String[] entry : damaged) {
            fixture.writeCbc(Map.of(
                    LegacyKeystoreReader.PIN_KEY, "1234", entry[0], entry[1]));
            try {
                reader().readPinState();
                fail("damaged " + entry[0] + "=" + entry[1] + " must not read as zero");
            } catch (LegacyReadException e) {
                assertEquals("unreadable", e.code);
            }
        }
    }

    private interface Checked {
        void run() throws Exception;
    }

    private static void fails(String code, Checked action) throws Exception {
        try {
            action.run();
            fail("Expected fixed failure code " + code);
        } catch (LegacyReadException e) {
            assertEquals(code, e.code);
            assertEquals(code, e.getMessage());
        }
    }
}
