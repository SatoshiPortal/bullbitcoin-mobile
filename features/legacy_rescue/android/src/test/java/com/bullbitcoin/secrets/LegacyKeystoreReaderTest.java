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
import java.security.KeyPair;
import java.util.LinkedHashMap;
import java.util.List;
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

    /** The stamp of the store as it is on disk now, as the snapshot computes it. */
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
    public void anEmptyStoreFileIsFreshUnlessAnOlderBuildLeftEvidence() throws Exception {
        // The 6.10+ first-launch probe writes and deletes one entry, which
        // leaves exactly this file behind on an install with no wallet yet.
        fixture.write(LegacyPreferencesSnapshot.DATA, Map.of());
        LegacyInspection fresh = reader().inspect();
        assertEquals(LegacyStoreFormat.EMPTY, fresh.format);
        assertFalse(fresh.priorStoreHint);

        fixture.writePriorFile("wallets.hive");
        assertTrue(reader().inspect().priorStoreHint);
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
        // quarantined copy survives. Each one is sufficient evidence of the
        // historical family, so the probe must never classify this as a normal
        // fresh install.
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
    public void nonTextualPinStateRejectsThePreparation() throws Exception {
        // The PIN, the counter and the deadline are the store's budget: one
        // that cannot be read refuses the preparation every reveal goes through.
        for (String pinState : new String[] {LegacyKeystoreReader.PIN_KEY,
                LegacyKeystoreReader.ATTEMPTS_KEY, LegacyKeystoreReader.LOCKED_UNTIL_KEY}) {
            fixture.writeEspTyped(pinState, Map.of(SEED, SEED_JSON, pinState, "1234"));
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
    }

    @Test
    public void aStoreReplacedAfterAuthorizationIsRefusedEvenWithTheSameSeedCount() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON, "securityKey", "1234"), false);
        // The stamp a preparation reads from the PIN state.
        String authorized = reader().readPinState().stamp;

        // Another store: same one seed, new keysets and ciphertext.
        fixture.writeEsp(Map.of(SEED, SEED_JSON, "securityKey", "1234"), false);

        fails("changed", () -> reader().readSeeds(authorized));
    }

    @Test
    public void aReadWithoutAnAuthorizedStoreStampNeverDecrypts() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);

        for (String absent : new String[] {null, ""}) {
            fails("inconsistent", () -> reader().readSeeds(absent));
        }
    }

    @Test
    public void theStampOfTheAuthenticatedPinStateOpensTheSameStore() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"), false);

        String authorized = reader().readPinState().stamp;

        assertEquals(Map.of(SEED, SEED_JSON), reader().readSeeds(authorized).seeds);
    }

    @Test
    public void theStoreStampFollowsTheEncryptedStoreOnly() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        String before = stamp();

        // The app's own preference hint is not part of the store a reveal binds.
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of("flutter.seed_store_type", "{\"storageLibrary\":\"fss9\"}"));
        assertEquals(before, stamp());

        // Any change to a stored file changes it.
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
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
    public void aCbcStoreIsReadWithoutWriting() throws Exception {
        // 5.0.0 to 5.3.1: the plugin's default RSA-wrapped AES-CBC layout.
        fixture.writeCbc(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234",
                LegacyKeystoreReader.ATTEMPTS_KEY, "2", "exchange_api_key", "synthetic"));
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        byte[] keys = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        // Neither the current key nor the encrypted-preferences master exists.
        fixture.rsa = null;
        fixture.master = null;

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        LegacyPinState state = reader().readPinState();
        assertEquals(LegacyStoreFormat.CBC, state.format);
        assertEquals(List.of("1234"), state.storedPins);
        assertEquals(2, state.failedAttempts);
        assertEquals(1, state.seedCount);
        LegacyKeystoreReader.SeedInventory inventory = reader().readSeeds(state.stamp);
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertTrue(inventory.unreadable.isEmpty());
        assertFalse(inventory.incomplete);

        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(keys, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
        try (var paths = Files.list(fixture.prefs)) {
            assertEquals(2, paths.count());
        }
    }

    @Test
    public void theOldestWalletRecordsAreServedUnderTheirOwnNames() throws Exception {
        // 0.1.9 to 0.4.4 kept one record under the bare fingerprint; before
        // that the whole wallet record sat under `<fingerprint>_<type>`.
        String record = "{\"mnemonic\":\"synthetic words\",\"mnemonicFingerprint\":\"00112233\","
                + "\"network\":\"Mainnet\",\"passphrases\":[]}";
        Map<String, String> stored = new LinkedHashMap<>();
        stored.put("00112233", record);
        stored.put("aabbccdd_bip84", record);
        stored.put("tn::aabbccdd_bip84", record);
        stored.put("seeds", "{\"seeds\":[\"00112233\"]}");
        stored.put("hiveEncryptionKey", "synthetic");
        stored.put("version", "0.4.4");
        fixture.writeCbc(stored);

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(3, reader().readPinState().seedCount);
        assertEquals(Map.of("00112233", record, "aabbccdd_bip84", record,
                "tn::aabbccdd_bip84", record), readSeeds());
    }

    @Test
    public void aCbcSeedThatCannotBeOpenedIsReportedBesideItsSibling() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        raw.put(LegacyKeystoreReader.PREFIX + "seed_44556677", "AAAA");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);

        LegacyKeystoreReader.SeedInventory inventory = readInventory();

        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
    }

    @Test
    public void aLockedKeystoreStopsTheReadInsteadOfReportingUnreadableSeeds() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"));
        String authorized = stamp();
        fixture.cbcLocked = true;

        fails("locked", () -> reader().readPinState());
        fails("locked", () -> reader().readSeeds(authorized));
    }

    @Test
    public void aCbcStoreWhoseWrappingKeyIsGoneReportsEverySeedUnreadable() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        fixture.cbcRsa = LegacyStoreFixture.newRsa();

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertTrue(inventory.seeds.isEmpty());
        assertEquals(Set.of(SEED), inventory.unreadable);
    }

    @Test
    public void anInterruptedMoveToEncryptedPreferencesServesBothLayouts() throws Exception {
        // The historical plugin moved CBC entries one by one and stopped at the
        // first failure, leaving both layouts in the same file.
        fixture.writeCbc(Map.of("seed_44556677", SEED_JSON, SEED, "stale",
                LegacyKeystoreReader.PIN_KEY, "0000", LegacyKeystoreReader.ATTEMPTS_KEY, "3"));
        fixture.append = true;
        fixture.writeEsp(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234",
                LegacyKeystoreReader.ATTEMPTS_KEY, "1"), false);
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));

        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        LegacyPinState state = reader().readPinState();
        assertEquals(LegacyStoreFormat.MIXED, state.format);
        // Either PIN opens the rescue, and the larger spent budget is honoured.
        assertEquals(List.of("1234", "0000"), state.storedPins);
        assertEquals(3, state.failedAttempts);
        assertEquals(2, state.seedCount);
        LegacyKeystoreReader.SeedInventory inventory = reader().readSeeds(state.stamp);
        // The copy in the layout the old build was moving to wins.
        assertEquals(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON), inventory.seeds);
        assertTrue(inventory.unreadable.isEmpty());
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
    }

    @Test
    public void aDeadLayoutNeverHidesTheWalletsOfTheOther() throws Exception {
        fixture.writeCbc(Map.of("seed_44556677", SEED_JSON, LegacyKeystoreReader.PIN_KEY, "0000"));
        fixture.append = true;
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);

        // The CBC wrapping key is gone: the encrypted-preferences wallet is
        // served, and the PIN that can no longer be read refuses the rest.
        KeyPair cbc = fixture.cbcRsa;
        fixture.cbcRsa = LegacyStoreFixture.newRsa();
        fails("unreadable", () -> reader().readPinState());
        LegacyKeystoreReader.SeedInventory withoutCbc = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), withoutCbc.seeds);
        assertEquals(Set.of("seed_44556677"), withoutCbc.unreadable);

        // The keysets cannot be opened: the CBC wallet is served under its own
        // PIN, and the inventory says it may be missing entries.
        fixture.cbcRsa = cbc;
        fixture.master = fixture.newMaster();
        assertEquals(List.of("0000"), reader().readPinState().storedPins);
        LegacyKeystoreReader.SeedInventory withoutEsp = readInventory();
        assertEquals(Map.of("seed_44556677", SEED_JSON), withoutEsp.seeds);
        assertTrue(withoutEsp.incomplete);
    }

    @Test
    public void entriesNoKeyCanOpenNeverHideAReadableWallet() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        String xml = fixture.readText(fixture.file(LegacyPreferencesSnapshot.DATA));
        fixture.writeText(fixture.file(LegacyPreferencesSnapshot.DATA), xml.replace("</map>",
                "<string name=\"" + LegacyKeystoreReader.PREFIX + "seed_44556677\">unreadable</string></map>"));

        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
    }

    @Test
    public void currentEntriesBesideAHistoricalLayoutAreServedToo() throws Exception {
        // A build on the current plugin could not see the encrypted-preferences
        // wallets and let the user create another one beside them.
        fixture.markers = false;
        fixture.writeGcm(Map.of("seed_44556677", SEED_JSON, "database_key_main", "synthetic",
                LegacyKeystoreReader.PIN_KEY, "9999"));
        fixture.append = true;
        fixture.writeEsp(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"), false);

        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        LegacyPinState state = reader().readPinState();
        assertEquals(List.of("1234", "9999"), state.storedPins);
        assertEquals(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON),
                reader().readSeeds(state.stamp).seeds);
    }

    @Test
    public void bothWrappedKeysAreDecidedByWhatTheCurrentKeyAuthenticates() throws Exception {
        // An upgraded install keeps the historical wrapped key beside the
        // current one, so the keys alone decide nothing.
        fixture.writeCbc(Map.of("unused", "synthetic"));
        Map<String, String> bothKeys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        fixture.markers = false;
        fixture.writeGcm(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"));
        bothKeys.putAll(fixture.strings(LegacyPreferencesSnapshot.KEYS));
        fixture.write(LegacyPreferencesSnapshot.KEYS, bothKeys);
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));

        // Every value authenticates under the current key: a modern store.
        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);
        fails("unsupported", () -> readSeeds());
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));

        // One historical value beside them: an interrupted migration.
        fixture.append = true;
        fixture.writeCbc(Map.of("seed_44556677", SEED_JSON));
        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON), readSeeds());
    }

    @Test
    public void rewrittenMarkersNeverTurnAHistoricalStoreIntoACurrentOne() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        fixture.write(LegacyPreferencesSnapshot.NAMED_CONFIG, Map.of(
                LegacyKeystoreReader.KEY_ALGORITHM, "RSA_ECB_OAEPwithSHA_256andMGF1Padding",
                LegacyKeystoreReader.STORAGE_ALGORITHM, "AES_GCM_NoPadding"));
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
    }

    @Test
    public void aCopySetAsideByAMigrationIsReadWhenTheEntryIsGone() throws Exception {
        // The 6.9 builds copied every entry and wrapped key to `<name>_BACKUP`
        // before migrating. A migration that stopped can leave only the copy.
        fixture.writeCbc(Map.of(SEED + "_BACKUP", SEED_JSON, "seed_44556677_BACKUP", SEED_JSON));
        Map<String, String> keys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        fixture.write(LegacyPreferencesSnapshot.KEYS, Map.of(
                LegacyKeystoreReader.CBC_KEY + "_BACKUP", keys.get(LegacyKeystoreReader.CBC_KEY)));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        raw.put(LegacyKeystoreReader.PREFIX + "seed_44556677_BACKUP", "AAAA");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(2, reader().readPinState().seedCount);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of(SEED, SEED_JSON), inventory.seeds);
        assertEquals(Set.of("seed_44556677"), inventory.unreadable);
    }

    @Test
    public void aPinThatSurvivesOnlyAsAMigrationCopyStillGuardsTheSeeds() throws Exception {
        fixture.writeCbc(Map.of(
                SEED + "_BACKUP", SEED_JSON,
                LegacyKeystoreReader.PIN_KEY + "_BACKUP", "1234",
                LegacyKeystoreReader.ATTEMPTS_KEY + "_BACKUP", "9",
                LegacyKeystoreReader.LOCKED_UNTIL_KEY + "_BACKUP", "77"));
        Map<String, String> keys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        fixture.write(LegacyPreferencesSnapshot.KEYS, Map.of(
                LegacyKeystoreReader.CBC_KEY + "_BACKUP", keys.get(LegacyKeystoreReader.CBC_KEY)));

        LegacyPinState state = reader().readPinState();
        assertTrue(state.pinRequired);
        assertEquals(List.of("1234"), state.storedPins);
        assertEquals(9, state.failedAttempts);
        assertEquals(77, state.lockedUntilMillis);
        assertEquals(1, state.seedCount);

        fixture.append = true;
        fixture.writeGcm(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "4321"));
        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        assertEquals(List.of("4321", "1234"), reader().readPinState().storedPins);
    }

    @Test
    public void aMigrationCopyOfThePinThatCannotBeOpenedIsNeverNoPin() throws Exception {
        fixture.writeCbc(Map.of(SEED + "_BACKUP", SEED_JSON));
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        raw.put(LegacyKeystoreReader.PREFIX + LegacyKeystoreReader.PIN_KEY + "_BACKUP", "AAAA");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);

        fails("unreadable", () -> reader().readPinState());
    }

    @Test
    public void aCurrentKeyThatFailsToUnwrapNeverTurnsAModernStoreIntoALegacyOne() throws Exception {
        fixture.writeCbc(Map.of("unused", "synthetic"));
        Map<String, String> bothKeys = fixture.strings(LegacyPreferencesSnapshot.KEYS);
        fixture.writeGcm(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"));
        bothKeys.putAll(fixture.strings(LegacyPreferencesSnapshot.KEYS));
        fixture.write(LegacyPreferencesSnapshot.KEYS, bothKeys);
        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);

        KeyPair working = fixture.rsa;
        fixture.rsa = LegacyStoreFixture.newRsa();
        fails("unreadable", () -> reader().inspect());
        fails("unreadable", () -> reader().readPinState());

        fixture.rsa = working;
        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);
    }

    @Test
    public void undecidedEntriesBesideHistoricalOnesAreReadOnceTheCurrentKeyAnswers() throws Exception {
        fixture.writeCbc(Map.of("seed_44556677", SEED_JSON));
        fixture.append = true;
        fixture.writeGcm(Map.of(SEED, SEED_JSON));

        KeyPair working = fixture.rsa;
        fixture.rsa = LegacyStoreFixture.newRsa();
        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertEquals(Map.of("seed_44556677", SEED_JSON), inventory.seeds);
        assertEquals(Set.of(SEED), inventory.unreadable);

        fixture.rsa = working;
        assertEquals(LegacyStoreFormat.MIXED, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON, "seed_44556677", SEED_JSON), readSeeds());
    }

    @Test
    public void aKeyGeneratedOverTheOneAMigrationSetAsideDoesNotHideTheSeeds() throws Exception {
        fixture.writeCbc(Map.of(SEED + "_BACKUP", SEED_JSON, LegacyKeystoreReader.PIN_KEY + "_BACKUP", "1234"));
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        String original = fixture.strings(LegacyPreferencesSnapshot.KEYS).get(LegacyKeystoreReader.CBC_KEY);
        fixture.writeCbc(Map.of("unused", "synthetic"));
        String regenerated = fixture.strings(LegacyPreferencesSnapshot.KEYS).get(LegacyKeystoreReader.CBC_KEY);
        fixture.write(LegacyPreferencesSnapshot.KEYS, Map.of(
                LegacyKeystoreReader.CBC_KEY, regenerated,
                LegacyKeystoreReader.CBC_KEY + "_BACKUP", original));
        Files.write(fixture.file(LegacyPreferencesSnapshot.DATA), data);

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(List.of("1234"), reader().readPinState().storedPins);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
    }

    @Test
    public void damagedConfigurationFilesNeverStopAClassification() throws Exception {
        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        Files.write(fixture.file(LegacyPreferencesSnapshot.CONFIG), new byte[0]);
        fixture.writeText(fixture.file(LegacyPreferencesSnapshot.NAMED_CONFIG), "<map><unknown/>");
        assertEquals(LegacyStoreFormat.GCM, reader().inspect().format);

        fixture.writeCbc(Map.of(SEED, SEED_JSON));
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
    public void aPendingBackupFileIsTheStoreAndNothingIsRepaired() throws Exception {
        // Android keeps the last committed version as `.xml.bak` while it
        // rewrites a file, and restores it on the next load. A process killed
        // in between leaves both: the backup is what every reader would see.
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        Path file = fixture.file(LegacyPreferencesSnapshot.DATA);
        Path backup = LegacyStoreFixture.backup(file);
        Files.copy(file, backup);
        fixture.writeText(file, "<map>");
        byte[] committed = fixture.read(backup);

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
        assertArrayEquals(committed, fixture.read(backup));
        assertEquals("<map>", fixture.readText(file));

        // The backup alone, with the file already gone, is the same store.
        Files.delete(file);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());
        assertFalse(Files.exists(file));
    }

    @Test
    public void corruptXmlIsRefusedWithoutRepair() throws Exception {
        Path file = fixture.file(LegacyPreferencesSnapshot.DATA);
        for (String malformed : new String[] {"", "<map>", "<map/><map/>",
                "<map><string name=\"same\">a</string><string name=\"same\">b</string></map>",
                "<!DOCTYPE map [<!ENTITY x SYSTEM \"file:///unreadable\">]><map><string name=\"x\">&x;</string></map>"}) {
            fixture.writeText(file, malformed);
            fails("unreadable", () -> reader().inspect());
            assertEquals(malformed, fixture.readText(file));
        }
    }

    @Test
    public void theAppsOwnPreferenceFileNeverStopsTheClassification() throws Exception {
        // The running app rewrites this file at any time. It only carries a
        // hint, so one that is mid-write or damaged is simply no hint.
        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        Path hint = fixture.file(LegacyPreferencesSnapshot.HINT);
        fixture.writeText(hint, "<map>");
        fixture.writeText(LegacyStoreFixture.backup(hint), "");
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());

        Files.delete(fixture.file(LegacyPreferencesSnapshot.DATA));
        Files.delete(fixture.file(LegacyPreferencesSnapshot.KEYS));
        assertFalse(reader().inspect().priorStoreHint);
    }

    @Test
    public void aBuildThatSelectedTheCurrentPluginOwnsItsEmptyStore() throws Exception {
        // 6.10 to 6.15 created the application database on every install. With
        // the current plugin recorded and no entry stored, that is an install
        // with no wallet, not a store that went missing.
        fixture.writePriorDatabase();
        assertTrue(reader().inspect().priorStoreHint);

        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of("flutter.seed_store_type", "{\"storageLibrary\":\"fss10\"}"));
        LegacyInspection inspection = reader().inspect();
        assertEquals(LegacyStoreFormat.EMPTY, inspection.format);
        assertFalse(inspection.priorStoreHint);
    }

    @Test
    public void aFirstLaunchThatStoppedHalfWayIsNotAMissingStore() throws Exception {
        assertTrue(reader().isUnclaimed());
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of(LegacyKeystoreReader.LIBRARY_HINT, "{\"storageLibrary\":\"fss10\"}"));
        fixture.writePriorDatabase();

        LegacyInspection inspection = reader().inspect();
        assertEquals(LegacyStoreFormat.EMPTY, inspection.format);
        assertFalse(inspection.priorStoreHint);
        assertFalse(reader().isUnclaimed());
    }

    @Test
    public void aRecordThatCannotBeReadIsNeverAbsent() throws Exception {
        Path hint = fixture.file(LegacyPreferencesSnapshot.HINT);
        for (String damaged : new String[] {"<map>", ""}) {
            fixture.writeText(hint, damaged);
            assertFalse(reader().isUnclaimed());
            assertFalse(reader().inspect().priorStoreHint);
        }
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of(LegacyKeystoreReader.LIBRARY_HINT, "{\"storageLibrary\":\"fss10\"}"));
        fixture.writeText(LegacyStoreFixture.backup(hint), "");
        assertFalse(reader().isUnclaimed());

        fixture.writePriorDatabase();
        fails("unreadable", () -> reader().inspect());
        Files.delete(LegacyStoreFixture.backup(hint));
        assertFalse(reader().inspect().priorStoreHint);
        fixture.writeText(hint, "<map>");
        fails("unreadable", () -> reader().inspect());

        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
    }

    @Test
    public void unrelatedPreferencesLeaveADeviceUnclaimed() throws Exception {
        fixture.write(LegacyPreferencesSnapshot.HINT, Map.of("flutter.wizard_version", 1));
        assertTrue(reader().isUnclaimed());
    }

    @Test
    public void anyTraceOfAnInstallIsNeverUnclaimed() throws Exception {
        fixture.writePriorDatabase();
        assertFalse(reader().isUnclaimed());
        fixture.deletePriorFile("bullbitcoin_sqlite.sqlite");
        assertTrue(reader().isUnclaimed());

        fixture.writePriorFile("storage.hive");
        assertFalse(reader().isUnclaimed());
        fixture.deletePriorFile("storage.hive");

        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of(LegacyKeystoreReader.LIBRARY_HINT, "{\"storageLibrary\":\"fss9\"}"));
        assertFalse(reader().isUnclaimed());
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of(LegacyKeystoreReader.LIBRARY_HINT, "damaged"));
        assertFalse(reader().isUnclaimed());
        Files.delete(fixture.file(LegacyPreferencesSnapshot.HINT));
        assertTrue(reader().isUnclaimed());

        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        assertFalse(reader().isUnclaimed());
        Files.delete(fixture.file(LegacyPreferencesSnapshot.DATA));
        assertFalse(reader().isUnclaimed());
        Files.delete(fixture.file(LegacyPreferencesSnapshot.KEYS));
        assertTrue(reader().isUnclaimed());

        fixture.writeCbc(Map.of(SEED, SEED_JSON));
        assertFalse(reader().isUnclaimed());
    }

    @Test
    public void snapshotDetectsChangeAndBackupAppearingLater() throws Exception {
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(fixture.prefs);
        fixture.writeText(fixture.file(LegacyPreferencesSnapshot.DATA), "<map/>");
        fails("changed", snapshot::verifyUnchanged);
        snapshot = new LegacyPreferencesSnapshot(fixture.prefs);
        fixture.writeText(fixture.prefs.resolve(LegacyPreferencesSnapshot.DATA + ".xml.bak"),
                "<map><string name=\"other\">value</string></map>");
        fails("changed", snapshot::verifyUnchanged);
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
    public void leftoverEspKeysetsWithoutAnyEntryHoldNothingToRescue() throws Exception {
        // Every entry of an encrypted-preferences store lives in this one file.
        // Keysets with no entry beside them are a store that was emptied, and
        // that is conclusive even when an older database is still on disk.
        fixture.writeGcm(Map.of());
        Map<String, String> raw = fixture.strings(LegacyPreferencesSnapshot.DATA);
        raw.put(LegacyKeystoreReader.KEYSET, "unused-keyset");
        raw.put(LegacyKeystoreReader.VALUESET, "unused-keyset");
        fixture.write(LegacyPreferencesSnapshot.DATA, raw);
        fixture.writePriorDatabase();
        byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
        byte[] keys = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
        fixture.rsa = null;
        fixture.master = null;

        LegacyInspection inspection = reader().inspect();

        assertEquals(LegacyStoreFormat.EMPTY, inspection.format);
        assertFalse(inspection.priorStoreHint);
        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(keys, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
    }

    @Test
    public void aCbcStoreTheCurrentPluginProbedIsStillReadAsCbc() throws Exception {
        // The current plugin creates its key and can write its markers before
        // it refuses a CBC store, so both keys and current markers sit over
        // values only the historical key opens.
        fixture.writeCbc(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"));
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
        assertEquals(List.of("1234"), reader().readPinState().storedPins);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());

        // The current wrapping key was never created in the keystore: no
        // current reader can own these values either.
        fixture.rsa = LegacyStoreFixture.newRsa();
        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        assertEquals(Map.of(SEED, SEED_JSON), readSeeds());

        assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
        assertArrayEquals(keysBefore, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
        assertArrayEquals(configBefore, fixture.read(fixture.file(LegacyPreferencesSnapshot.CONFIG)));
    }

    @Test
    public void aWrappedKeyWithoutAnyEntryIsAFreshCurrentStore() throws Exception {
        // The current plugin creates its key on first use, before anything is
        // written. That alone is an install with no wallet, not a lost store.
        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        Files.delete(fixture.file(LegacyPreferencesSnapshot.DATA));
        fixture.rsa = null;

        LegacyInspection inspection = reader().inspect();
        assertEquals(LegacyStoreFormat.EMPTY, inspection.format);
        assertFalse(inspection.priorStoreHint);

        // A build that recorded the historical library expected secrets here.
        fixture.write(LegacyPreferencesSnapshot.HINT,
                Map.of("flutter.seed_store_type", "{\"storageLibrary\":\"fss9\"}"));
        assertTrue(reader().inspect().priorStoreHint);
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
    public void aStoreUnderOnlyTheCurrentKeyIsModernWithoutTouchingTheKeystore() throws Exception {
        // Every install created on the current plugin is this store. The
        // wrapped keys decide, with or without the algorithm markers, and
        // nothing is unwrapped or opened.
        for (boolean markers : new boolean[] {false, true}) {
            fixture.markers = markers;
            fixture.writeGcm(Map.of(SEED, SEED_JSON, "database_key_main", "synthetic",
                    LegacyKeystoreReader.PIN_KEY, "1234"));
            if (!markers) Files.deleteIfExists(fixture.file(LegacyPreferencesSnapshot.CONFIG));
            byte[] data = fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA));
            byte[] keys = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));
            KeyPair usable = fixture.rsa;
            fixture.rsa = null;
            fixture.cbcRsa = null;
            fixture.master = null;

            LegacyInspection inspection = reader().inspect();

            assertEquals(LegacyStoreFormat.GCM, inspection.format);
            assertFalse(inspection.priorStoreHint);
            fails("unsupported", () -> readSeeds());
            assertNull(reader().readPinState().stamp);
            assertArrayEquals(data, fixture.read(fixture.file(LegacyPreferencesSnapshot.DATA)));
            assertArrayEquals(keys, fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS)));
            fixture.rsa = usable;
        }
    }

    @Test
    public void entriesWithoutAnyWrappedKeyAreReportedUnreadableAndNoKeyIsGenerated() throws Exception {
        // No reader, current or historical, can open these values. That is a
        // store to take to support, never a modern one to start normally on.
        fixture.writeGcm(Map.of(SEED, SEED_JSON));
        fixture.write(LegacyPreferencesSnapshot.KEYS, Map.of());
        byte[] before = fixture.read(fixture.file(LegacyPreferencesSnapshot.KEYS));

        assertEquals(LegacyStoreFormat.CBC, reader().inspect().format);
        LegacyKeystoreReader.SeedInventory inventory = readInventory();
        assertTrue(inventory.seeds.isEmpty());
        assertEquals(Set.of(SEED), inventory.unreadable);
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
        fixture.writeEsp(Map.of(SEED, SEED_JSON), false);
        LegacyPinState state = reader().readPinState();
        assertEquals(LegacyStoreFormat.ESP, state.format);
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
        fixture.writeEsp(Map.of(SEED, SEED_JSON, LegacyKeystoreReader.PIN_KEY, "1234"), false);
        fixture.master = fixture.newMaster();
        fails("unreadable", () -> reader().readPinState());
        fails("unreadable", () -> readSeeds());
    }

    @Test
    public void absentCounterAndDeadlineStillMeanTheFreeBudget() throws Exception {
        fixture.writeEsp(Map.of(LegacyKeystoreReader.PIN_KEY, "1234"), false);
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
            fixture.writeEsp(Map.of(
                    LegacyKeystoreReader.PIN_KEY, "1234", entry[0], entry[1]), false);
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
