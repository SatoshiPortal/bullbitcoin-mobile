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
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CharsetDecoder;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.Key;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.EnumMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.IvParameterSpec;

/**
 * Reads the previous installs' flutter_secure_storage files, and nothing else.
 *
 * No writer or initializer is reachable from this reader, it never repairs a
 * file and never creates a key. A store is legacy only on positive evidence:
 * entries under the EncryptedSharedPreferences layout, or raw entries that the
 * current GCM key does not authenticate. A store the current plugin owns is
 * recognised without opening it whenever the wrapped keys alone decide.
 */
final class LegacyKeystoreReader {
    static final String PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIHNlY3VyZSBzdG9yYWdlCg_";
    static final String KEYSET = "__androidx_security_crypto_encrypted_prefs_key_keyset__";
    static final String VALUESET = "__androidx_security_crypto_encrypted_prefs_value_keyset__";
    static final String CBC_KEY = "VGhpcyBpcyB0aGUga2V5IGZvciBhIHNlY3VyZSBzdG9yYWdlIEFFUyBLZXkK";
    static final String GCM_KEY = "AES" + CBC_KEY;
    static final String KEY_ALGORITHM = "FlutterSecureSAlgorithmKey";
    static final String STORAGE_ALGORITHM = "FlutterSecureSAlgorithmStorage";
    static final String BACKUP_SUFFIX = "_BACKUP";

    static final String PIN_KEY = "securityKey";
    static final String ATTEMPTS_KEY = "failedUnlockAttemptsKey";
    static final String LOCKED_UNTIL_KEY = "unlockLockedUntilKey";

    static final String LIBRARY_HINT = "flutter.seed_store_type";
    private static final Pattern HINTED_LIBRARY =
            Pattern.compile("\"storageLibrary\"\\s*:\\s*\"(fss9|fss10)\"");
    private static final String ESP_NULL = "__NULL__";

    interface ExistingKeys {
        Aead espMaster() throws GeneralSecurityException;
        Key unwrapGcm(byte[] wrapped) throws GeneralSecurityException;
        Key unwrapCbc(byte[] wrapped) throws GeneralSecurityException;
    }

    /** Precedence among copies of one entry: the layouts only old builds wrote come first. */
    private enum Generation { ESP, CBC, GCM }

    /** One stored value, or null when this value alone cannot be opened. */
    private interface Opener {
        String open() throws LegacyReadException;
    }

    private final Path directory;
    private final ExistingKeys keys;

    LegacyKeystoreReader(Path directory, ExistingKeys keys) {
        this.directory = directory;
        this.keys = keys;
    }

    /**
     * Classification only. No stored value leaves this call, and the keystore
     * is used only when both a CBC and a GCM wrapped key exist, which is the
     * one layout the files alone cannot decide.
     */
    LegacyInspection inspect() throws LegacyReadException {
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        Layout layout = survey(snapshot);
        snapshot.verifyUnchanged();
        boolean missing = layout.format == LegacyStoreFormat.EMPTY
                && !layout.espKeysets
                && expectsPriorSecrets();
        return new LegacyInspection(layout.format,
                snapshot.hasFile(LegacyPreferencesSnapshot.DATA), missing);
    }

    /**
     * Whether no install has left anything here yet: no stored entry, no key,
     * no recorded library and no application data. Only such a device may be
     * recorded as owned by the current plugin, so a preference file that cannot
     * be read is never one.
     */
    boolean isUnclaimed() throws LegacyReadException {
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        boolean untouched = snapshot.get(LegacyPreferencesSnapshot.DATA).isEmpty()
                && snapshot.get(LegacyPreferencesSnapshot.KEYS).isEmpty();
        snapshot.verifyUnchanged();
        if (!untouched) return false;
        Map<String, Object> hints;
        try {
            hints = LegacyPreferencesSnapshot.hint(directory);
        } catch (LegacyReadException e) {
            return false;
        }
        return !hints.containsKey(LIBRARY_HINT) && !hasPriorInstallData();
    }

    /** Opens only the PIN entry, the attempt counter and the deadline. */
    LegacyPinState readPinState() throws LegacyReadException {
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        Layout layout = survey(snapshot);
        if (!layout.format.isLegacy()) {
            snapshot.verifyUnchanged();
            return new LegacyPinState(layout.format, 0, null, 0, 0, null);
        }
        try {
            Catalog catalog = catalog(snapshot, layout);
            List<String> pins = new ArrayList<>(new LinkedHashSet<>(texts(catalog, PIN_KEY)));
            if (pins.isEmpty() && catalog.incomplete) {
                throw new LegacyReadException("unreadable");
            }
            int attempts = 0;
            for (String value : texts(catalog, ATTEMPTS_KEY)) {
                attempts = Math.max(attempts, attempts(value));
            }
            long lockedUntil = 0;
            for (String value : texts(catalog, LOCKED_UNTIL_KEY)) {
                lockedUntil = Math.max(lockedUntil, lockedUntil(value));
            }
            int seedCount = catalog.seeds().size();
            snapshot.verifyUnchanged();
            return LegacyPinState.ofPins(layout.format, seedCount, pins, attempts, lockedUntil,
                    snapshot.stamp());
        } catch (LegacyReadException e) {
            throw e;
        } catch (Exception e) {
            throw failure(e);
        }
    }

    /**
     * The whitelisted seed entries of the exact store the PIN was compared on.
     *
     * Only seed values are opened. A seed whose every copy fails is reported as
     * unreadable, and a layout that cannot be opened at all marks the inventory
     * incomplete, so one damaged part never hides the wallets beside it.
     */
    SeedInventory readSeeds(String authorizedStamp) throws LegacyReadException {
        if (authorizedStamp == null || authorizedStamp.isEmpty()) {
            throw new LegacyReadException("inconsistent");
        }
        LegacyPreferencesSnapshot snapshot = new LegacyPreferencesSnapshot(directory);
        if (!sameStamp(authorizedStamp, snapshot.stamp())) {
            throw new LegacyReadException("changed");
        }
        Layout layout = survey(snapshot);
        if (!layout.format.isLegacy()) {
            throw new LegacyReadException("unsupported");
        }
        try {
            Catalog catalog = catalog(snapshot, layout);
            SeedInventory inventory = new SeedInventory();
            inventory.incomplete = catalog.incomplete;
            for (Map.Entry<String, List<Opener>> seed : catalog.seeds().entrySet()) {
                String value = null;
                for (Opener opener : seed.getValue()) {
                    value = opener.open();
                    if (ESP_NULL.equals(value)) value = null;
                    if (value != null) break;
                }
                if (value == null) {
                    inventory.unreadable.add(seed.getKey());
                } else {
                    inventory.seeds.put(seed.getKey(), value);
                }
            }
            snapshot.verifyUnchanged();
            if (inventory.isEmpty()) {
                throw new LegacyReadException(inventory.incomplete ? "unreadable" : "inconsistent");
            }
            return inventory;
        } catch (LegacyReadException e) {
            throw e;
        } catch (Exception e) {
            throw failure(e);
        }
    }

    /** The seeds this read could serve, and what it could not. */
    static final class SeedInventory {
        final Map<String, String> seeds = new LinkedHashMap<>();
        final Set<String> unreadable = new LinkedHashSet<>();
        /** A whole layout of the store could not be opened, so entries may be missing. */
        boolean incomplete;

        boolean isEmpty() {
            return seeds.isEmpty() && unreadable.isEmpty();
        }
    }

    private static boolean sameStamp(String expected, String actual) {
        return MessageDigest.isEqual(expected.getBytes(StandardCharsets.US_ASCII),
                actual.getBytes(StandardCharsets.US_ASCII));
    }

    /**
     * Whether an earlier build left evidence that this device held secrets.
     *
     * A build that selected the current plugin recorded it, and that record
     * outranks leftover files: such a device owns an empty current store. A
     * record that cannot be read beside leftover files decides nothing, and the
     * inspection fails so it can be retried.
     */
    private boolean expectsPriorSecrets() throws LegacyReadException {
        Map<String, Object> hints;
        try {
            hints = LegacyPreferencesSnapshot.hint(directory);
        } catch (LegacyReadException e) {
            if (hasPriorInstallData()) throw new LegacyReadException("unreadable");
            return false;
        }
        Object hint = hints.get(LIBRARY_HINT);
        if (hint instanceof String) {
            Matcher library = HINTED_LIBRARY.matcher((String) hint);
            if (library.find()) return "fss9".equals(library.group(1));
        }
        return hasPriorInstallData();
    }

    private static final String PRIOR_DATABASE = "bullbitcoin_sqlite.sqlite";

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

    private static boolean isPriorDatabaseFamily(String name) {
        for (String member : PRIOR_DATABASE_FAMILY) {
            if (name.equals(member) || name.startsWith(member + ".unreadable-")) return true;
        }
        return false;
    }

    private static LegacyReadException failure(Exception error) {
        if (error instanceof LegacyReadException) return (LegacyReadException) error;
        return new LegacyReadException(isLocked(error) ? "locked" : "unreadable");
    }

    /** A temporarily locked existing key is never evidence of absence. */
    private static boolean isLocked(Throwable error) {
        for (Throwable cause = error; cause != null; cause = cause.getCause()) {
            if (cause.getClass().getName().equals("android.security.keystore.UserNotAuthenticatedException")) {
                return true;
            }
        }
        return false;
    }

    /** What the files hold, and which cipher each raw entry belongs to. */
    private static final class Layout {
        final LegacyStoreFormat format;
        final boolean espKeysets;
        final boolean esp;
        final Set<String> gcm;
        final Set<String> cbc;
        /** Raw entries of a legacy store that neither key could place. */
        final Set<String> either;

        Layout(LegacyStoreFormat format, boolean espKeysets, boolean esp, Set<String> gcm, Set<String> cbc,
                Set<String> either) {
            this.format = format;
            this.espKeysets = espKeysets;
            this.esp = esp;
            this.gcm = gcm;
            this.cbc = cbc;
            this.either = either;
        }
    }

    private static boolean isStructural(String name) {
        return name.equals(KEYSET) || name.equals(VALUESET)
                || name.equals(KEY_ALGORITHM) || name.equals(STORAGE_ALGORITHM);
    }

    private static boolean hasKey(Map<String, Object> wrapped, String name) {
        return wrapped.containsKey(name) || wrapped.containsKey(name + BACKUP_SUFFIX);
    }

    /**
     * Algorithm markers are deliberately ignored: the current plugin writes its
     * own the first time it initialises, whatever the stored values are, so
     * current markers sit over historical values after one launch of a newer
     * build. Only the entries and the keys decide.
     */
    private Layout survey(LegacyPreferencesSnapshot snapshot) throws LegacyReadException {
        Map<String, Object> data = snapshot.get(LegacyPreferencesSnapshot.DATA);
        Map<String, Object> wrapped = snapshot.get(LegacyPreferencesSnapshot.KEYS);
        List<String> raw = new ArrayList<>();
        int encrypted = 0;
        for (String name : data.keySet()) {
            if (isStructural(name)) continue;
            if (name.startsWith(PREFIX)) raw.add(name); else encrypted++;
        }
        boolean keyset = data.containsKey(KEYSET) && data.containsKey(VALUESET);
        boolean cbcKey = hasKey(wrapped, CBC_KEY);
        boolean gcmKey = hasKey(wrapped, GCM_KEY);
        Set<String> gcm = new LinkedHashSet<>();
        Set<String> cbc = new LinkedHashSet<>();
        Set<String> either = new LinkedHashSet<>();
        boolean esp = encrypted > 0;
        if (!raw.isEmpty()) {
            if (gcmKey && !cbcKey) {
                gcm.addAll(raw);
            } else if (cbcKey && !gcmKey) {
                cbc.addAll(raw);
            } else if (cbcKey) {
                split(data, wrapped, raw, gcm, cbc, either);
                if (!either.isEmpty() && !esp && cbc.isEmpty()) {
                    throw new LegacyReadException("unreadable");
                }
            } else {
                cbc.addAll(raw);
            }
        }
        boolean rawOnlyCbc = gcm.isEmpty() && either.isEmpty();
        LegacyStoreFormat format;
        if (esp) {
            format = rawOnlyCbc && cbc.isEmpty() ? LegacyStoreFormat.ESP : LegacyStoreFormat.MIXED;
        } else if (!cbc.isEmpty()) {
            format = rawOnlyCbc ? LegacyStoreFormat.CBC : LegacyStoreFormat.MIXED;
        } else {
            format = gcm.isEmpty() ? LegacyStoreFormat.EMPTY : LegacyStoreFormat.GCM;
        }
        return new Layout(format, keyset, esp, gcm, cbc, either);
    }

    /**
     * With both wrapped keys present, only the GCM tag tells a current value
     * from a historical one.
     *
     * A current key that cannot be used right now proves nothing about the
     * values: only one the historical key opens is then historical, and the
     * rest stay undecided, so a keystore failure never turns a store the
     * current plugin owns into a legacy one.
     */
    private void split(Map<String, Object> data, Map<String, Object> wrapped, List<String> raw,
            Set<String> gcm, Set<String> cbc, Set<String> either) throws LegacyReadException {
        RawKeys rawKeys = new RawKeys(wrapped);
        List<Key> current = rawKeys.gcm();
        for (String name : raw) {
            Object stored = data.get(name);
            if (!current.isEmpty()) {
                (authenticates(current, stored) ? gcm : cbc).add(name);
            } else if (opensAsText(rawKeys.cbc(), stored)) {
                cbc.add(name);
            } else {
                either.add(name);
            }
        }
    }

    private static boolean authenticates(List<Key> keys, Object stored) {
        for (Key key : keys) {
            byte[] clear = gcmOpen(key, stored);
            if (clear == null) continue;
            Arrays.fill(clear, (byte) 0);
            return true;
        }
        return false;
    }

    private static boolean opensAsText(List<Key> keys, Object stored) {
        for (Key key : keys) {
            byte[] clear = cbcOpen(key, stored);
            if (clear == null) continue;
            try {
                CharBuffer chars = strictUtf8().decode(ByteBuffer.wrap(clear));
                Arrays.fill(chars.array(), '\0');
                return true;
            } catch (CharacterCodingException e) {
                continue;
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        }
        return false;
    }

    /**
     * The wrapped AES keys, unwrapped once and only when a value needs them.
     *
     * A migration of the current plugin sets the previous key aside under a
     * backup name, and an older build can have generated a new key over a
     * missing one, so every stored candidate is kept and tried per value. A
     * locked keystore stops the read so a retry can serve it.
     */
    private final class RawKeys {
        private final Map<String, Object> wrapped;
        private List<Key> cbc;
        private List<Key> gcm;

        RawKeys(Map<String, Object> wrapped) {
            this.wrapped = wrapped;
        }

        List<Key> cbc() throws LegacyReadException {
            if (cbc == null) cbc = unwrap(CBC_KEY, false);
            return cbc;
        }

        List<Key> gcm() throws LegacyReadException {
            if (gcm == null) gcm = unwrap(GCM_KEY, true);
            return gcm;
        }

        private List<Key> unwrap(String name, boolean current) throws LegacyReadException {
            List<Key> usable = new ArrayList<>();
            for (String candidate : new String[] {name, name + BACKUP_SUFFIX}) {
                Object value = wrapped.get(candidate);
                if (!(value instanceof String)) continue;
                try {
                    byte[] bytes = base64((String) value);
                    Key key = current ? keys.unwrapGcm(bytes) : keys.unwrapCbc(bytes);
                    if (key != null) usable.add(key);
                } catch (Exception e) {
                    if (isLocked(e)) throw new LegacyReadException("locked");
                }
            }
            return usable;
        }
    }

    /** Every entry by logical name, with one opener per layout that holds a copy. */
    private static final class Catalog {
        final Map<String, EnumMap<Generation, Opener>> entries = new LinkedHashMap<>();
        boolean incomplete;

        void add(String name, Generation generation, Opener opener) throws LegacyReadException {
            EnumMap<Generation, Opener> copies = entries.get(name);
            if (copies == null) {
                copies = new EnumMap<>(Generation.class);
                entries.put(name, copies);
            }
            if (copies.put(generation, opener) != null) {
                throw new LegacyReadException("unreadable");
            }
        }

        /**
         * Seed entries by the name they are reported under. A copy the current
         * plugin's migration set aside is tried after the entry itself.
         */
        Map<String, List<Opener>> seeds() throws LegacyReadException {
            Map<String, List<Opener>> seeds = new LinkedHashMap<>();
            for (boolean backups : new boolean[] {false, true}) {
                for (Map.Entry<String, EnumMap<Generation, Opener>> entry : entries.entrySet()) {
                    String name = entry.getKey();
                    String seed = LegacySeedWhitelist.seedName(name);
                    if (seed == null || seed.equals(name) == backups) continue;
                    List<Opener> openers = seeds.get(seed);
                    if (openers == null) {
                        openers = new ArrayList<>();
                        seeds.put(seed, openers);
                    }
                    openers.addAll(entry.getValue().values());
                }
            }
            return seeds;
        }
    }

    private Catalog catalog(LegacyPreferencesSnapshot snapshot, Layout layout) throws LegacyReadException {
        Map<String, Object> data = snapshot.get(LegacyPreferencesSnapshot.DATA);
        Catalog catalog = new Catalog();
        if (layout.esp) addEsp(catalog, data);
        RawKeys rawKeys = new RawKeys(snapshot.get(LegacyPreferencesSnapshot.KEYS));
        for (String name : layout.cbc) addRaw(catalog, rawKeys, data, name, true, false);
        for (String name : layout.gcm) addRaw(catalog, rawKeys, data, name, false, true);
        for (String name : layout.either) addRaw(catalog, rawKeys, data, name, true, true);
        return catalog;
    }

    private void addRaw(Catalog catalog, RawKeys rawKeys, Map<String, Object> data, String name,
            boolean cbc, boolean gcm) throws LegacyReadException {
        if (name.length() == PREFIX.length()) return;
        String logical = name.substring(PREFIX.length());
        Object stored = data.get(name);
        if (cbc) {
            catalog.add(logical, Generation.CBC, () -> {
                for (Key key : rawKeys.cbc()) {
                    String value = text(cbcOpen(key, stored));
                    if (value != null) return value;
                }
                return null;
            });
        }
        if (gcm) {
            catalog.add(logical, Generation.GCM, () -> {
                for (Key key : rawKeys.gcm()) {
                    String value = text(gcmOpen(key, stored));
                    if (value != null) return value;
                }
                return null;
            });
        }
    }

    /**
     * Names are decrypted to place every entry; a value only when it is asked
     * for. Keysets that cannot be opened leave the rest of the store readable
     * and mark the catalog incomplete.
     */
    private void addEsp(Catalog catalog, Map<String, Object> data) throws LegacyReadException {
        DeterministicAead names;
        Aead values;
        try {
            AeadConfig.register();
            DeterministicAeadConfig.register();
            Aead master = null;
            GeneralSecurityException masterFailure = null;
            try {
                master = keys.espMaster();
            } catch (GeneralSecurityException e) {
                if (isLocked(e)) throw new LegacyReadException("locked");
                masterFailure = e;
            }
            names = keyset(stringValue(data, KEYSET), master, masterFailure)
                    .getPrimitive(RegistryConfiguration.get(), DeterministicAead.class);
            values = keyset(stringValue(data, VALUESET), master, masterFailure)
                    .getPrimitive(RegistryConfiguration.get(), Aead.class);
        } catch (LegacyReadException e) {
            if ("locked".equals(e.code)) throw e;
            catalog.incomplete = true;
            return;
        } catch (Exception e) {
            if (isLocked(e)) throw new LegacyReadException("locked");
            catalog.incomplete = true;
            return;
        }
        Set<String> seen = new HashSet<>();
        for (String encryptedName : data.keySet()) {
            if (isStructural(encryptedName) || encryptedName.startsWith(PREFIX)) continue;
            String name;
            try {
                byte[] nameBytes = names.decryptDeterministically(base64(encryptedName),
                        LegacyPreferencesSnapshot.DATA.getBytes(StandardCharsets.UTF_8));
                try {
                    name = utf8(nameBytes);
                } finally {
                    Arrays.fill(nameBytes, (byte) 0);
                }
            } catch (LegacyReadException | GeneralSecurityException | IllegalArgumentException e) {
                catalog.incomplete = true;
                continue;
            }
            if (!name.startsWith(PREFIX) || name.length() == PREFIX.length()) {
                catalog.incomplete = true;
                continue;
            }
            if (!seen.add(name)) throw new LegacyReadException("unreadable");
            catalog.add(name.substring(PREFIX.length()), Generation.ESP,
                    () -> espOpen(values, data.get(encryptedName), encryptedName));
        }
    }

    private static String espOpen(Aead values, Object stored, String encryptedName) {
        if (!(stored instanceof String)) return null;
        try {
            byte[] clear = values.decrypt(base64((String) stored),
                    encryptedName.getBytes(StandardCharsets.UTF_8));
            try {
                return decodeEnvelope(clear);
            } finally {
                Arrays.fill(clear, (byte) 0);
            }
        } catch (LegacyReadException | GeneralSecurityException | IllegalArgumentException e) {
            return null;
        }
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

    /** The plaintext of one current-layout value, or null when it does not authenticate. */
    private static byte[] gcmOpen(Key aes, Object stored) {
        if (!(stored instanceof String)) return null;
        try {
            byte[] ciphertext = base64((String) stored);
            if (ciphertext.length < 28) return null;
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, aes, new GCMParameterSpec(128, ciphertext, 0, 12));
            return cipher.doFinal(ciphertext, 12, ciphertext.length - 12);
        } catch (GeneralSecurityException | IllegalArgumentException e) {
            return null;
        }
    }

    /** The plaintext of one historical CBC value, or null when it cannot be opened. */
    private static byte[] cbcOpen(Key aes, Object stored) {
        if (!(stored instanceof String)) return null;
        try {
            byte[] ciphertext = base64((String) stored);
            if (ciphertext.length < 32 || ciphertext.length % 16 != 0) return null;
            Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
            cipher.init(Cipher.DECRYPT_MODE, aes, new IvParameterSpec(ciphertext, 0, 16));
            return cipher.doFinal(ciphertext, 16, ciphertext.length - 16);
        } catch (GeneralSecurityException | IllegalArgumentException e) {
            return null;
        }
    }

    private static String text(byte[] clear) {
        if (clear == null) return null;
        try {
            return utf8(clear);
        } catch (LegacyReadException e) {
            return null;
        } finally {
            Arrays.fill(clear, (byte) 0);
        }
    }

    /**
     * Every readable copy of one PIN-state entry, including the copy a
     * migration of the current plugin set aside.
     *
     * An entry that exists but has no readable copy is store-wide damage: the
     * PIN and its budget must never be read as absent.
     */
    private static List<String> texts(Catalog catalog, String name) throws LegacyReadException {
        List<String> result = new ArrayList<>();
        boolean present = false;
        boolean readable = false;
        for (String candidate : new String[] {name, name + BACKUP_SUFFIX}) {
            EnumMap<Generation, Opener> copies = catalog.entries.get(candidate);
            if (copies == null) continue;
            present = true;
            for (Opener opener : copies.values()) {
                String value = opener.open();
                if (value == null) continue;
                readable = true;
                if (!ESP_NULL.equals(value)) result.add(value);
            }
        }
        if (present && !readable) throw new LegacyReadException("unreadable");
        return result;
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

    /**
     * Absent means zero. Present but unparseable or negative is damage, never
     * a budget: reading it as zero would hand out more guesses than the
     * previous app allowed.
     */
    private static int attempts(String value) throws LegacyReadException {
        try {
            int attempts = Integer.parseInt(value.trim());
            if (attempts < 0) throw new LegacyReadException("unreadable");
            return attempts;
        } catch (NumberFormatException e) {
            throw new LegacyReadException("unreadable");
        }
    }

    private static long lockedUntil(String value) throws LegacyReadException {
        try {
            long millis = Long.parseLong(value.trim());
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

    private static CharsetDecoder strictUtf8() {
        return StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT);
    }

    private static String utf8(byte[] value) throws LegacyReadException {
        try {
            return strictUtf8().decode(ByteBuffer.wrap(value)).toString();
        } catch (CharacterCodingException e) {
            throw new LegacyReadException("unreadable");
        }
    }
}
