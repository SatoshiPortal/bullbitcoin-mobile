package com.bullbitcoin.secrets;

import com.google.crypto.tink.Aead;
import com.google.crypto.tink.DeterministicAead;
import com.google.crypto.tink.InsecureSecretKeyAccess;
import com.google.crypto.tink.KeysetHandle;
import com.google.crypto.tink.RegistryConfiguration;
import com.google.crypto.tink.TinkProtoKeysetFormat;
import com.google.crypto.tink.aead.AeadConfig;
import com.google.crypto.tink.daead.DeterministicAeadConfig;
import com.google.crypto.tink.subtle.Hex;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.Key;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;
import javax.crypto.BadPaddingException;
import javax.crypto.Cipher;
import javax.crypto.IllegalBlockSizeException;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.IvParameterSpec;

/**
 * Reads the previous install's flutter_secure_storage files, and nothing else.
 *
 * No writer or initializer is reachable from this reader, it never repairs a
 * file, and every returned value belongs to a fixed whitelist. Inspection
 * authenticates what it reports; a store that cannot be authenticated is a
 * failure, never an empty store.
 */
final class LegacyKeystoreReader {
    static final String PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIHNlY3VyZSBzdG9yYWdlCg_";
    static final String KEYSET = "__androidx_security_crypto_encrypted_prefs_key_keyset__";
    static final String VALUESET = "__androidx_security_crypto_encrypted_prefs_value_keyset__";
    static final String CBC_KEY = "VGhpcyBpcyB0aGUga2V5IGZvciBhIHNlY3VyZSBzdG9yYWdlIEFFUyBLZXkK";
    static final String GCM_KEY = "AES" + CBC_KEY;
    static final String KEY_ALGORITHM = "FlutterSecureSAlgorithmKey";
    static final String STORAGE_ALGORITHM = "FlutterSecureSAlgorithmStorage";

    /** The historical PIN entry. Only its presence and value-in-memory matter. */
    static final String PIN_KEY = "securityKey";
    /** The historical failed-attempt counter, written as the attempt count. */
    static final String ATTEMPTS_KEY = "failedUnlockAttemptsKey";
    /** An absolute deadline that later builds wrote; the 6.5.x build did not. */
    static final String LOCKED_UNTIL_KEY = "unlockLockedUntilKey";
    private static final Set<String> PIN_STATE_KEYS =
            Set.of(PIN_KEY, ATTEMPTS_KEY, LOCKED_UNTIL_KEY);

    interface ExistingKeys {
        Aead espMaster() throws GeneralSecurityException;
        Key unwrapCbc(byte[] wrapped) throws GeneralSecurityException;
        Key unwrapGcm(byte[] wrapped) throws GeneralSecurityException;
    }

    private final Path directory;
    private final ExistingKeys keys;

    LegacyKeystoreReader(Path directory, ExistingKeys keys) {
        this.directory = directory;
        this.keys = keys;
    }

    /**
     * Classification only; no historical value is decrypted.
     *
     * A current GCM store is authenticated value by value, with each temporary plaintext byte buffer cleared without conversion to text or delivery to Flutter.
     * A historical CBC store hidden under rewritten GCM markers is reported as its candidate format, not proven by opening a value: that proof belongs to the authorized preparation and read.
     */
    LegacyInspection inspect() throws LegacyReadException {
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        LegacyStoreFormat format = resolveFormat(snapshot);
        snapshot.verifyUnchanged();
        return new LegacyInspection(format, snapshot.hasFile(LegacyPreferencesSnapshot.DATA),
                priorStoreHint(snapshot));
    }

    /**
     * Decrypts only the PIN entry, the attempt counter and the deadline.
     *
     * Seed values are deliberately left encrypted: knowing whether a PIN
     * exists must not require unwrapping every recovery phrase.
     */
    LegacyPinState readPinState() throws LegacyReadException {
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        LegacyStoreFormat format = resolveFormat(snapshot);
        if (format != LegacyStoreFormat.ESP && format != LegacyStoreFormat.CBC) {
            snapshot.verifyUnchanged();
            // Nothing decryptable, so nothing a grant could be bound to.
            return new LegacyPinState(format, 0, null, 0, 0, null);
        }
        Selection selection;
        try {
            selection = format == LegacyStoreFormat.ESP
                    ? selectEsp(snapshot.get(LegacyPreferencesSnapshot.DATA), PIN_STATE_KEYS)
                    : selectCbc(snapshot.get(LegacyPreferencesSnapshot.KEYS),
                            snapshot.get(LegacyPreferencesSnapshot.DATA), PIN_STATE_KEYS);
            snapshot.verifyUnchanged();
        } catch (LegacyReadException e) {
            throw e;
        } catch (Exception e) {
            throw failure(e);
        }
        return new LegacyPinState(format, selection.seedCount,
                selection.values.get(PIN_KEY), attempts(selection.values.get(ATTEMPTS_KEY)),
                lockedUntil(selection.values.get(LOCKED_UNTIL_KEY)), snapshot.stamp());
    }

    /**
     * The whitelisted seed entries, keyed by their logical name, opened only
     * against the exact store the authorization was granted on.
     *
     * [authorizedStamp] is the stamp of the store the PIN was authenticated
     * against. This re-reads the files and compares before decrypting: a store
     * replaced after authorization is refused even when it holds the same
     * number of seeds, because it is not the inventory the user authorized.
     *
     * Only seed values are decrypted: a historical PIN, an attempt counter or
     * any other stored preference is recognised by its name and skipped
     * without touching its ciphertext. A seed-named entry whose own value
     * cannot be authenticated or decoded is reported as unreadable instead of
     * aborting the read, so a readable wallet beside it is still served. The
     * store-wide refusals stay global: a replaced store, an unusable key or
     * keyset, a mixed format, an undecryptable or duplicate entry name, and an
     * inventory with no seed entry at all.
     */
    SeedInventory readSeeds(String authorizedStamp) throws LegacyReadException {
        if (authorizedStamp == null || authorizedStamp.isEmpty()) {
            // No store was authenticated for this read: never serve one.
            throw new LegacyReadException("inconsistent");
        }
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        if (!sameStamp(authorizedStamp, snapshot.stamp())) {
            throw new LegacyReadException("changed");
        }
        LegacyStoreFormat format = resolveFormat(snapshot);
        if (format != LegacyStoreFormat.ESP && format != LegacyStoreFormat.CBC) {
            throw new LegacyReadException("unsupported");
        }
        try {
            SeedInventory inventory = format == LegacyStoreFormat.ESP
                    ? readEsp(snapshot.get(LegacyPreferencesSnapshot.DATA))
                    : readCbc(snapshot.get(LegacyPreferencesSnapshot.KEYS),
                            snapshot.get(LegacyPreferencesSnapshot.DATA));
            snapshot.verifyUnchanged();
            if (inventory.isEmpty()) {
                // A historical store with no seed is ambiguous, never an empty success.
                throw new LegacyReadException("inconsistent");
            }
            return inventory;
        } catch (LegacyReadException e) {
            throw e;
        } catch (Exception e) {
            throw failure(e);
        }
    }

    /** The seeds this read could serve, and the seed entries it could not. */
    static final class SeedInventory {
        final Map<String, String> seeds = new LinkedHashMap<>();
        final Set<String> unreadable = new LinkedHashSet<>();

        boolean isEmpty() {
            return seeds.isEmpty() && unreadable.isEmpty();
        }
    }

    /** Constant-time-enough for two digests; neither is secret. */
    private static boolean sameStamp(String expected, String actual) {
        return MessageDigest.isEqual(expected.getBytes(StandardCharsets.US_ASCII),
                actual.getBytes(StandardCharsets.US_ASCII));
    }

    private boolean priorStoreHint(LegacyPreferencesSnapshot snapshot) throws LegacyReadException {
        return snapshot.get(LegacyPreferencesSnapshot.HINT).containsKey("flutter.seed_store_type")
                || hasPriorInstallData();
    }

    /** The previous install's application database, and the family it leaves. */
    private static final String PRIOR_DATABASE = "bullbitcoin_sqlite.sqlite";

    /**
     * The members the labels owner treats as one SQLite family.
     *
     * A surviving sidecar, retirement marker or quarantined copy is evidence
     * of a previous install even when the main database is gone, exactly as
     * it is for the labels rescue. The admission runs before that rescue, so
     * this probe must not call such a device a fresh install.
     */
    private static final String[] PRIOR_DATABASE_FAMILY = {
            PRIOR_DATABASE,
            PRIOR_DATABASE + "-wal",
            PRIOR_DATABASE + "-shm",
            PRIOR_DATABASE + "-journal",
            PRIOR_DATABASE + ".retire-pending",
    };

    private boolean hasPriorInstallData() throws LegacyReadException {
        Path documents = directory.getParent().resolve("app_flutter");
        if (Files.notExists(documents, LinkOption.NOFOLLOW_LINKS)) return false;
        if (Files.isSymbolicLink(documents)) throw new LegacyReadException("inconsistent");
        try (DirectoryStream<Path> files = Files.newDirectoryStream(documents)) {
            for (Path file : files) {
                String name = file.getFileName().toString();
                if (name.endsWith(".hive") || isPriorDatabaseFamily(name)) return true;
            }
            return false;
        } catch (IOException | SecurityException e) {
            throw new LegacyReadException("unreadable");
        }
    }

    /** A member of the historical database's family, or a quarantined copy of one. */
    private static boolean isPriorDatabaseFamily(String name) {
        for (String member : PRIOR_DATABASE_FAMILY) {
            // The owner repair path renames what it cannot read to
            // `<name>.unreadable-N`, so the copy may be the only witness left.
            if (name.equals(member) || name.startsWith(member + ".unreadable-")) return true;
        }
        return false;
    }

    private LegacyStoreFormat resolveFormat(LegacyPreferencesSnapshot snapshot)
            throws LegacyReadException {
        LegacyStoreFormat format = classify(snapshot);
        if (format == LegacyStoreFormat.GCM) {
            try {
                authenticateGcm(snapshot);
            } catch (Exception e) {
                // develop's markerless probe can create a GCM key and markers
                // before refusing CBC. Never permit normal storage on that
                // evidence. A CBC key beside unauthenticated GCM markers makes
                // the store a CBC candidate only: decrypting a value here would
                // be an unauthorized read, so the authorized preparation and
                // read own the actual values.
                if (!snapshot.get(LegacyPreferencesSnapshot.KEYS).containsKey(CBC_KEY)) throw failure(e);
                return LegacyStoreFormat.CBC;
            }
        }
        return format;
    }

    private static LegacyReadException failure(Exception error) {
        if (error instanceof LegacyReadException) return (LegacyReadException) error;
        // A temporarily locked existing key is never evidence of absence.
        for (Throwable cause = error; cause != null; cause = cause.getCause()) {
            if (cause.getClass().getName().equals("android.security.keystore.UserNotAuthenticatedException")) {
                return new LegacyReadException("locked");
            }
        }
        return new LegacyReadException("unreadable");
    }

    private static LegacyStoreFormat classify(LegacyPreferencesSnapshot snapshot)
            throws LegacyReadException {
        Map<String, Object> data = snapshot.get(LegacyPreferencesSnapshot.DATA);
        int raw = 0;
        int encrypted = 0;
        for (Map.Entry<String, Object> entry : data.entrySet()) {
            String name = entry.getKey();
            if (name.equals(KEYSET) || name.equals(VALUESET)
                    || name.equals(KEY_ALGORITHM) || name.equals(STORAGE_ALGORITHM)) continue;
            // A value's XML type is not classified here: in ESP the name is
            // encrypted, so the entry's role is only known after decryption.
            // Value-type control belongs there, where a seed-named entry is one
            // unreadable wallet rather than a store-wide refusal. Keysets and
            // wrapped keys fail when they are used, and PIN state fails in the
            // reader wherever its name is resolved.
            if (name.startsWith(PREFIX)) raw++; else encrypted++;
        }
        boolean keyset = data.containsKey(KEYSET);
        boolean valueset = data.containsKey(VALUESET);
        if (keyset != valueset) return LegacyStoreFormat.UNKNOWN;
        if (raw > 0 && encrypted > 0) return LegacyStoreFormat.MIXED;
        if (encrypted > 0) return keyset ? LegacyStoreFormat.ESP : LegacyStoreFormat.UNKNOWN;
        Object keyAlgorithm = marker(snapshot, KEY_ALGORITHM);
        Object storageAlgorithm = marker(snapshot, STORAGE_ALGORITHM);
        boolean currentMarkers = "RSA_ECB_OAEPwithSHA_256andMGF1Padding".equals(keyAlgorithm)
                && "AES_GCM_NoPadding".equals(storageAlgorithm);
        if (currentMarkers
                && snapshot.hasFile(LegacyPreferencesSnapshot.DATA)
                && snapshot.get(LegacyPreferencesSnapshot.KEYS).containsKey(GCM_KEY)) {
            // Only inspect(), after authenticating every entry, may publish this format.
            // Markers and a wrapped key without the data file are not a current
            // store: no value was ever written under them, so they can never be
            // classified as one.
            return LegacyStoreFormat.GCM;
        }
        if (raw == 0) {
            // Existing keysets/config/keys are evidence, not proof of a fresh installation.
            return !snapshot.hasFile(LegacyPreferencesSnapshot.DATA)
                    && !snapshot.hasFile(LegacyPreferencesSnapshot.KEYS)
                    && !snapshot.hasFile(LegacyPreferencesSnapshot.CONFIG)
                    && !snapshot.hasFile(LegacyPreferencesSnapshot.NAMED_CONFIG)
                    ? LegacyStoreFormat.EMPTY
                    : LegacyStoreFormat.UNKNOWN;
        }
        boolean legacyMarkers = (keyAlgorithm == null && storageAlgorithm == null)
                || ("RSA_ECB_PKCS1Padding".equals(keyAlgorithm) && "AES_CBC_PKCS7Padding".equals(storageAlgorithm));
        if ((legacyMarkers || currentMarkers) && snapshot.get(LegacyPreferencesSnapshot.KEYS).containsKey(CBC_KEY)) {
            return LegacyStoreFormat.CBC;
        }
        // Rewritten markers and mixed historical cipher states require a separate recovery decision.
        return LegacyStoreFormat.UNKNOWN;
    }

    private static Object marker(LegacyPreferencesSnapshot snapshot, String name) {
        for (String source : new String[] {LegacyPreferencesSnapshot.NAMED_CONFIG,
                LegacyPreferencesSnapshot.CONFIG, LegacyPreferencesSnapshot.DATA}) {
            Map<String, Object> values = snapshot.get(source);
            if (values.containsKey(name)) return values.get(name);
        }
        return null;
    }

    /** The entries this selection decrypted, plus how many seed keys exist. */
    private static final class Selection {
        final Map<String, String> values = new LinkedHashMap<>();
        int seedCount;
    }

    private Selection selectEsp(Map<String, Object> data, Set<String> wanted) throws Exception {
        AeadConfig.register();
        DeterministicAeadConfig.register();
        Aead master = null;
        GeneralSecurityException masterFailure = null;
        try {
            master = keys.espMaster();
        } catch (GeneralSecurityException e) {
            masterFailure = e;
        }
        DeterministicAead names = keyset(stringValue(data, KEYSET), master, masterFailure)
                .getPrimitive(RegistryConfiguration.get(), DeterministicAead.class);
        Aead values = keyset(stringValue(data, VALUESET), master, masterFailure)
                .getPrimitive(RegistryConfiguration.get(), Aead.class);
        Selection selection = new Selection();
        Set<String> seen = new HashSet<>();
        for (Map.Entry<String, Object> entry : data.entrySet()) {
            String encryptedName = entry.getKey();
            if (encryptedName.equals(KEYSET) || encryptedName.equals(VALUESET)) continue;
            byte[] nameBytes = names.decryptDeterministically(
                    base64(encryptedName), LegacyPreferencesSnapshot.DATA.getBytes(StandardCharsets.UTF_8));
            try {
                String name = logicalName(utf8(nameBytes));
                if (!seen.add(name)) throw new LegacyReadException("unreadable");
                countSeed(name, selection);
                if (!wanted.contains(name)) continue;
                byte[] clear = values.decrypt(base64(stringValue(data, encryptedName)),
                        encryptedName.getBytes(StandardCharsets.UTF_8));
                try {
                    selection.values.put(name, decodeEnvelope(clear));
                } finally {
                    Arrays.fill(clear, (byte) 0);
                }
            } finally {
                Arrays.fill(nameBytes, (byte) 0);
            }
        }
        return selection;
    }

    private Selection selectCbc(Map<String, Object> keysMap, Map<String, Object> data,
            Set<String> wanted) throws Exception {
        Key aes = keys.unwrapCbc(base64(stringValue(keysMap, CBC_KEY)));
        Selection selection = new Selection();
        Set<String> seen = new HashSet<>();
        for (Map.Entry<String, Object> entry : data.entrySet()) {
            String rawName = entry.getKey();
            if (rawName.equals(KEYSET) || rawName.equals(VALUESET)
                    || rawName.equals(KEY_ALGORITHM) || rawName.equals(STORAGE_ALGORITHM)) continue;
            String name = logicalName(rawName);
            if (!seen.add(name)) throw new LegacyReadException("unreadable");
            countSeed(name, selection);
            if (!wanted.contains(name)) continue;
            byte[] ciphertext = base64(stringValue(data, rawName));
            if (ciphertext.length < 32 || ciphertext.length % 16 != 0) throw new LegacyReadException("unreadable");
            // PKCS5Padding is the JCA spelling of PKCS7 padding for AES's 16-byte blocks.
            Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
            cipher.init(Cipher.DECRYPT_MODE, aes, new IvParameterSpec(ciphertext, 0, 16));
            byte[] clear = cipher.doFinal(ciphertext, 16, ciphertext.length - 16);
            try {
                selection.values.put(name, utf8(clear));
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        }
        return selection;
    }

    private static void countSeed(String name, Selection selection) throws LegacyReadException {
        if (!LegacySeedWhitelist.isSeedKey(name)) return;
        if (!LegacySeedWhitelist.isWellFormedSeedKey(name)) throw new LegacyReadException("unreadable");
        selection.seedCount++;
    }

    /**
     * A PIN-state entry whose stored XML value is not text is store-wide damage.
     *
     * The PIN, the attempt counter and the deadline govern the attempt budget,
     * so they keep the global refusal that a seed value no longer triggers.
     * Only the XML type is inspected: the ciphertext is never opened here.
     */
    private static void requireTextValue(String name, Object value) throws LegacyReadException {
        if (PIN_STATE_KEYS.contains(name) && !(value instanceof String)) {
            throw new LegacyReadException("unreadable");
        }
    }

    private SeedInventory readEsp(Map<String, Object> data) throws Exception {
        AeadConfig.register();
        DeterministicAeadConfig.register();
        Aead master = null;
        GeneralSecurityException masterFailure = null;
        try {
            master = keys.espMaster();
        } catch (GeneralSecurityException e) {
            masterFailure = e;
        }
        DeterministicAead names = keyset(stringValue(data, KEYSET), master, masterFailure)
                .getPrimitive(RegistryConfiguration.get(), DeterministicAead.class);
        Aead values = keyset(stringValue(data, VALUESET), master, masterFailure)
                .getPrimitive(RegistryConfiguration.get(), Aead.class);
        SeedInventory inventory = new SeedInventory();
        Set<String> seen = new HashSet<>();
        for (Map.Entry<String, Object> entry : data.entrySet()) {
            String encryptedName = entry.getKey();
            if (encryptedName.equals(KEYSET) || encryptedName.equals(VALUESET)) continue;
            // A name that cannot be decrypted is the store's identity failing,
            // not one wallet's value: the read stops here.
            byte[] nameBytes = names.decryptDeterministically(
                    base64(encryptedName), LegacyPreferencesSnapshot.DATA.getBytes(StandardCharsets.UTF_8));
            try {
                String name = logicalName(utf8(nameBytes));
                if (!seen.add(name)) throw new LegacyReadException("unreadable");
                // The PIN state is the store's budget, not one wallet: a
                // non-string value there is damage the whole read refuses.
                // Its ciphertext is never opened to learn that.
                requireTextValue(name, entry.getValue());
                // Names are decrypted to classify every entry; only a seed's
                // value is. The historical PIN and every other preference stay
                // encrypted and never enter this inventory.
                if (!seedValueWanted(name)) continue;
                String value = espValue(values, data, encryptedName);
                if (value == null) {
                    // This entry's ciphertext or envelope failed: one wallet is
                    // unreadable, and a readable sibling is still served.
                    inventory.unreadable.add(name);
                    continue;
                }
                put(inventory.seeds, name, value);
            } finally {
                Arrays.fill(nameBytes, (byte) 0);
            }
        }
        return inventory;
    }

    /**
     * One ESP seed value, or null when this entry alone cannot be opened.
     *
     * Authentication and envelope decoding are per value. An unusable keyset
     * or key is not: those are read before the loop and fail it there.
     */
    private static String espValue(Aead values, Map<String, Object> data, String encryptedName) {
        try {
            byte[] clear = values.decrypt(base64(stringValue(data, encryptedName)),
                    encryptedName.getBytes(StandardCharsets.UTF_8));
            try {
                String text = decodeEnvelope(clear);
                return "__NULL__".equals(text) ? null : text;
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        } catch (LegacyReadException | GeneralSecurityException | IllegalArgumentException e) {
            return null;
        }
    }

    private SeedInventory readCbc(Map<String, Object> keysMap, Map<String, Object> data)
            throws Exception {
        // An unusable wrapped key is the store's, not one entry's.
        Key aes = keys.unwrapCbc(base64(stringValue(keysMap, CBC_KEY)));
        SeedInventory inventory = new SeedInventory();
        for (Map.Entry<String, Object> entry : data.entrySet()) {
            String rawName = entry.getKey();
            if (rawName.equals(KEYSET) || rawName.equals(VALUESET)
                    || rawName.equals(KEY_ALGORITHM) || rawName.equals(STORAGE_ALGORITHM)) continue;
            String name = logicalName(rawName);
            // Same rule as ESP: the PIN state stays a global refusal, while a
            // non-textual seed value below is one unreadable wallet.
            requireTextValue(name, entry.getValue());
            // A non-seed ciphertext is never decoded: its shape must not be able
            // to abort a rescue of the seeds beside it.
            if (!seedValueWanted(name)) continue;
            String value = cbcValue(aes, data, rawName);
            if (value == null) {
                inventory.unreadable.add(name);
                continue;
            }
            put(inventory.seeds, name, value);
        }
        return inventory;
    }

    /**
     * One CBC seed value, or null when this entry alone cannot be opened.
     *
     * A malformed ciphertext, a wrong padding or text that is not UTF-8 is this
     * value's failure, so its wallet is unreadable and the others still read.
     * An unusable key is store-wide and is thrown instead.
     */
    private static String cbcValue(Key aes, Map<String, Object> data, String rawName)
            throws LegacyReadException {
        byte[] ciphertext;
        try {
            ciphertext = base64(stringValue(data, rawName));
        } catch (LegacyReadException | IllegalArgumentException e) {
            return null;
        }
        if (ciphertext.length < 32 || ciphertext.length % 16 != 0) return null;
        try {
            // PKCS5Padding is the JCA spelling of PKCS7 padding for AES's 16-byte blocks.
            Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
            cipher.init(Cipher.DECRYPT_MODE, aes, new IvParameterSpec(ciphertext, 0, 16));
            byte[] clear = cipher.doFinal(ciphertext, 16, ciphertext.length - 16);
            try {
                String text = utf8(clear);
                return "__NULL__".equals(text) ? null : text;
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        } catch (BadPaddingException | IllegalBlockSizeException | LegacyReadException e) {
            return null;
        } catch (GeneralSecurityException e) {
            throw new LegacyReadException("unreadable");
        }
    }

    /**
     * Whether this entry's value is one the rescue decrypts.
     *
     * A `seed_` name the whitelist cannot represent aborts the read here, with
     * the ciphertext untouched: a seed-shaped entry that is skipped would make
     * a partial inventory look complete.
     */
    private static boolean seedValueWanted(String name) throws LegacyReadException {
        if (!LegacySeedWhitelist.isSeedKey(name)) return false;
        if (!LegacySeedWhitelist.isWellFormedSeedKey(name)) {
            throw new LegacyReadException("unreadable");
        }
        return true;
    }

    private static KeysetHandle keyset(String hex, Aead master, GeneralSecurityException masterFailure)
            throws GeneralSecurityException {
        byte[] bytes = Hex.decode(hex);
        try {
            GeneralSecurityException failure = masterFailure;
            if (master != null) {
                try {
                    return TinkProtoKeysetFormat.parseEncryptedKeyset(bytes, master, new byte[0]);
                } catch (GeneralSecurityException e) {
                    failure = e;
                }
            }
            try {
                // AndroidKeysetManager historically supported existing cleartext keysets.
                return TinkProtoKeysetFormat.parseKeyset(bytes, InsecureSecretKeyAccess.get());
            } catch (GeneralSecurityException e) {
                throw failure == null ? e : failure;
            }
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
    }

    private void authenticateGcm(LegacyPreferencesSnapshot snapshot) throws Exception {
        Key aes = keys.unwrapGcm(base64(stringValue(snapshot.get(LegacyPreferencesSnapshot.KEYS), GCM_KEY)));
        // Even an empty current store must have a usable existing wrapped key.
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, aes, new GCMParameterSpec(128, new byte[12]));
        for (Map.Entry<String, Object> entry : snapshot.get(LegacyPreferencesSnapshot.DATA).entrySet()) {
            String name = entry.getKey();
            if (name.equals(KEYSET) || name.equals(VALUESET)
                    || name.equals(KEY_ALGORITHM) || name.equals(STORAGE_ALGORITHM)) continue;
            if (!name.startsWith(PREFIX) || name.length() == PREFIX.length()) {
                throw new LegacyReadException("unsupported");
            }
            byte[] ciphertext = base64(stringValue(snapshot.get(LegacyPreferencesSnapshot.DATA), name));
            if (ciphertext.length < 28) throw new LegacyReadException("unreadable");
            cipher.init(Cipher.DECRYPT_MODE, aes, new GCMParameterSpec(128, ciphertext, 0, 12));
            byte[] clear = cipher.doFinal(ciphertext, 12, ciphertext.length - 12);
            try {
                // Authentication is the whole check: inspection never reads,
                // converts or retains a value, so it makes no String from this
                // plaintext. Only an authorized preparation or read does.
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        }
    }

    /** Unwraps the encrypted-prefs value envelope and returns its UTF-8 text. */
    private static String decodeEnvelope(byte[] clear) throws LegacyReadException {
        if (clear.length < 8) throw new LegacyReadException("unreadable");
        ByteBuffer buffer = ByteBuffer.wrap(clear);
        if (buffer.getInt() != 0) throw new LegacyReadException("unsupported");
        int length = buffer.getInt();
        if (length != buffer.remaining()) throw new LegacyReadException("unreadable");
        byte[] text = new byte[length];
        buffer.get(text);
        try {
            return utf8(text);
        } finally {
            Arrays.fill(text, (byte) 0);
        }
    }

    private static void put(Map<String, String> entries, String name, String value)
            throws LegacyReadException {
        if (entries.putIfAbsent(name, value) != null) {
            // Two entries resolved to one seed: that is the store's identity
            // failing, never a value to skip.
            throw new LegacyReadException("unreadable");
        }
    }

    private static String logicalName(String prefixed) throws LegacyReadException {
        if (!prefixed.startsWith(PREFIX) || prefixed.length() == PREFIX.length()) {
            throw new LegacyReadException("unreadable");
        }
        return prefixed.substring(PREFIX.length());
    }

    /**
     * The historical counter, or an unreadable store.
     *
     * A description without a counter is a store from before the rate limit
     * and means zero. Anything present but unparseable, negative or outside
     * `int` is damage, not a budget: reading it as zero would hand the user
     * more guesses than the previous app would have.
     */
    private static int attempts(Object value) throws LegacyReadException {
        if (value == null) return 0;
        try {
            int attempts = Integer.parseInt(value.toString().trim());
            if (attempts < 0) throw new LegacyReadException("unreadable");
            return attempts;
        } catch (NumberFormatException e) {
            throw new LegacyReadException("unreadable");
        }
    }

    /**
     * The historical deadline, or an unreadable store.
     *
     * Absent means no deadline of its own (the previous app persisted none on
     * some versions); present but malformed, negative or outside `long` is a
     * damaged clock record, and ignoring it would clear a wait the old build
     * still owed.
     */
    private static long lockedUntil(Object value) throws LegacyReadException {
        if (value == null) return 0;
        try {
            long millis = Long.parseLong(value.toString().trim());
            if (millis < 0) throw new LegacyReadException("unreadable");
            return millis;
        } catch (NumberFormatException e) {
            throw new LegacyReadException("unreadable");
        }
    }

    private static String stringValue(Map<String, Object> entries, String name)
            throws LegacyReadException {
        Object value = entries.get(name);
        if (value instanceof String) return (String) value;
        throw new LegacyReadException("unreadable");
    }

    private static byte[] base64(String value) {
        // Android DEFAULT permits line wrapping, not arbitrary non-alphabet characters.
        return Base64.getDecoder().decode(value.replaceAll("[\\t\\n\\r ]", ""));
    }

    private static String utf8(byte[] value) throws LegacyReadException {
        try {
            return StandardCharsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(value)).toString();
        } catch (java.nio.charset.CharacterCodingException e) {
            throw new LegacyReadException("unreadable");
        }
    }
}
