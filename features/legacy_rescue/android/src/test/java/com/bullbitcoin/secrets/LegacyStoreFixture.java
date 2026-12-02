package com.bullbitcoin.secrets;

import com.google.crypto.tink.Aead;
import com.google.crypto.tink.DeterministicAead;
import com.google.crypto.tink.InsecureSecretKeyAccess;
import com.google.crypto.tink.KeysetHandle;
import com.google.crypto.tink.RegistryConfiguration;
import com.google.crypto.tink.TinkProtoKeysetFormat;
import com.google.crypto.tink.aead.AeadConfig;
import com.google.crypto.tink.aead.AeadKeyTemplates;
import com.google.crypto.tink.daead.DeterministicAeadConfig;
import com.google.crypto.tink.daead.DeterministicAeadKeyTemplates;
import com.google.crypto.tink.subtle.Hex;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.Key;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.spec.MGF1ParameterSpec;
import java.util.Base64;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import android.security.keystore.UserNotAuthenticatedException;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.OAEPParameterSpec;
import javax.crypto.spec.PSource;

/**
 * A real previous-install store on disk: genuine ciphertexts, synthetic values.
 *
 * The Android Keystore is replaced by an in-memory AES key (ESP master) and a
 * throwaway RSA key pair per wrapping scheme (OAEP for GCM, PKCS1 for CBC), so
 * the reader exercises the same decryption paths it does on a device without
 * mocking the crypto. CBC values are encoded as Android's Base64.DEFAULT does,
 * with line breaks.
 */
final class LegacyStoreFixture {
    private static final OAEPParameterSpec OAEP =
            new OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT);

    final Path dataDir;
    final Path prefs;

    Aead master;
    KeyPair rsa;

    final LegacyKeystoreReader.ExistingKeys keys = new LegacyKeystoreReader.ExistingKeys() {
        @Override
        public Aead espMaster() {
            return master;
        }

        @Override
        public Key unwrapGcm(byte[] wrapped) throws GeneralSecurityException {
            Cipher cipher = Cipher.getInstance("RSA/ECB/OAEPPadding");
            cipher.init(Cipher.UNWRAP_MODE, rsa.getPrivate(), OAEP);
            return cipher.unwrap(wrapped, "AES", Cipher.SECRET_KEY);
        }

        @Override
        public Key unwrapCbc(byte[] wrapped) throws GeneralSecurityException {
            if (cbcLocked) throw new GeneralSecurityException(new UserNotAuthenticatedException());
            Cipher cipher = Cipher.getInstance("RSA/ECB/PKCS1Padding");
            cipher.init(Cipher.UNWRAP_MODE, cbcRsa.getPrivate());
            return cipher.unwrap(wrapped, "AES", Cipher.SECRET_KEY);
        }
    };

    /** The historical PKCS1 wrapping key; a different alias from the OAEP one. */
    KeyPair cbcRsa;
    boolean cbcLocked;
    /** When set, a writer adds to the files on disk instead of replacing them. */
    boolean append;
    /** Whether a current store is written with its algorithm markers. */
    boolean markers = true;

    LegacyStoreFixture() throws Exception {
        dataDir = Files.createTempDirectory("legacy-rescue-test");
        prefs = dataDir.resolve("shared_prefs");
        Files.createDirectory(prefs);
        AeadConfig.register();
        DeterministicAeadConfig.register();
        master = newMaster();
        rsa = newRsa();
        cbcRsa = newRsa();
    }

    private void put(String name, Map<String, ?> entries) throws Exception {
        if (!append || !Files.exists(file(name))) {
            write(name, entries);
            return;
        }
        Map<String, Object> merged =
                new LinkedHashMap<>(LegacyPreferencesSnapshot.parse(Files.readAllBytes(file(name))));
        merged.putAll(entries);
        write(name, merged);
    }

    LegacyKeystoreReader reader() {
        return new LegacyKeystoreReader(prefs, keys);
    }

    Aead newMaster() throws Exception {
        return KeysetHandle.generateNew(AeadKeyTemplates.AES256_GCM)
                .getPrimitive(RegistryConfiguration.get(), Aead.class);
    }

    static KeyPair newRsa() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        return generator.generateKeyPair();
    }

    void writePriorDatabase() throws Exception {
        writePriorFile("bullbitcoin_sqlite.sqlite");
    }

    /** One surviving file of the previous install, beside the secure storage. */
    void writePriorFile(String name) throws Exception {
        Path documents = dataDir.resolve("app_flutter");
        Files.createDirectories(documents);
        Files.write(documents.resolve(name), new byte[] {1});
    }

    void deletePriorFile(String name) throws Exception {
        Files.delete(dataDir.resolve("app_flutter").resolve(name));
    }

    void writeEsp(Map<String, String> values, boolean cleartext) throws Exception {
        writeEsp(values, cleartext, Set.of(), Set.of());
    }

    /**
     * A real ESP store whose value for [corrupt] cannot authenticate.
     *
     * The name is encrypted like every other one and the store is otherwise
     * genuine, so a reader that decrypts this value fails and a reader that
     * skips it succeeds.
     */
    void writeEspCorrupting(String corrupt, Map<String, String> values) throws Exception {
        writeEsp(values, false, Set.of(corrupt), Set.of());
    }

    /**
     * A real ESP store where [typed] keeps its encrypted name but its value is
     * stored as an integer instead of ciphertext.
     *
     * The name is intact, so the entry's seed role is discoverable; only its
     * value is the wrong XML type. Every other entry is genuine.
     */
    void writeEspTyped(String typed, Map<String, String> values) throws Exception {
        writeEsp(values, false, Set.of(), Set.of(typed));
    }

    private void writeEsp(Map<String, String> values, boolean cleartext, Set<String> corrupt,
            Set<String> typed) throws Exception {
        KeysetHandle namesHandle = KeysetHandle.generateNew(DeterministicAeadKeyTemplates.AES256_SIV);
        KeysetHandle valuesHandle = KeysetHandle.generateNew(AeadKeyTemplates.AES256_GCM);
        DeterministicAead names = namesHandle.getPrimitive(RegistryConfiguration.get(), DeterministicAead.class);
        Aead aead = valuesHandle.getPrimitive(RegistryConfiguration.get(), Aead.class);
        Map<String, Object> raw = new LinkedHashMap<>();
        raw.put(LegacyKeystoreReader.KEYSET, Hex.encode(cleartext
                ? TinkProtoKeysetFormat.serializeKeyset(namesHandle, InsecureSecretKeyAccess.get())
                : TinkProtoKeysetFormat.serializeEncryptedKeyset(namesHandle, master, new byte[0])));
        raw.put(LegacyKeystoreReader.VALUESET, Hex.encode(cleartext
                ? TinkProtoKeysetFormat.serializeKeyset(valuesHandle, InsecureSecretKeyAccess.get())
                : TinkProtoKeysetFormat.serializeEncryptedKeyset(valuesHandle, master, new byte[0])));
        for (Map.Entry<String, String> entry : values.entrySet()) {
            String encryptedName = Base64.getEncoder().encodeToString(names.encryptDeterministically(
                    (LegacyKeystoreReader.PREFIX + entry.getKey()).getBytes(StandardCharsets.UTF_8),
                    LegacyPreferencesSnapshot.DATA.getBytes(StandardCharsets.UTF_8)));
            if (typed.contains(entry.getKey())) {
                raw.put(encryptedName, 7);
                continue;
            }
            byte[] text = entry.getValue().getBytes(StandardCharsets.UTF_8);
            byte[] envelope = ByteBuffer.allocate(8 + text.length).putInt(0).putInt(text.length).put(text).array();
            byte[] encrypted = aead.encrypt(envelope,
                    encryptedName.getBytes(StandardCharsets.UTF_8));
            if (corrupt.contains(entry.getKey())) {
                encrypted[encrypted.length - 1] ^= 1;
            }
            raw.put(encryptedName, Base64.getEncoder().encodeToString(encrypted));
        }
        put(LegacyPreferencesSnapshot.DATA, raw);
    }

    void writeCbc(Map<String, String> values) throws Exception {
        writeCbc(values, Set.of());
    }

    /**
     * A real CBC store where [typed] keeps its raw name but its value is an
     * integer instead of a ciphertext.
     */
    void writeCbcTyped(String typed, Map<String, String> values) throws Exception {
        writeCbc(values, Set.of(typed));
    }

    private void writeCbc(Map<String, String> values, Set<String> typed) throws Exception {
        KeyGenerator generator = KeyGenerator.getInstance("AES");
        generator.init(128);
        Key aes = generator.generateKey();
        Cipher wrapper = Cipher.getInstance("RSA/ECB/PKCS1Padding");
        wrapper.init(Cipher.WRAP_MODE, cbcRsa.getPublic());
        put(LegacyPreferencesSnapshot.KEYS,
                Map.of(LegacyKeystoreReader.CBC_KEY, Base64.getMimeEncoder().encodeToString(wrapper.wrap(aes))));
        Map<String, Object> raw = new LinkedHashMap<>();
        for (Map.Entry<String, String> entry : values.entrySet()) {
            if (typed.contains(entry.getKey())) {
                raw.put(LegacyKeystoreReader.PREFIX + entry.getKey(), 7);
                continue;
            }
            Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
            cipher.init(Cipher.ENCRYPT_MODE, aes);
            byte[] encrypted = cipher.doFinal(entry.getValue().getBytes(StandardCharsets.UTF_8));
            raw.put(LegacyKeystoreReader.PREFIX + entry.getKey(), Base64.getMimeEncoder().encodeToString(
                    ByteBuffer.allocate(16 + encrypted.length).put(cipher.getIV()).put(encrypted).array()) + "\n");
        }
        put(LegacyPreferencesSnapshot.DATA, raw);
    }

    void writeGcm(Map<String, String> values) throws Exception {
        Map<String, byte[]> raw = new LinkedHashMap<>();
        for (Map.Entry<String, String> entry : values.entrySet()) {
            raw.put(entry.getKey(), entry.getValue().getBytes(StandardCharsets.UTF_8));
        }
        writeGcmBytes(raw);
    }

    /**
     * A current store whose values are encrypted from raw bytes.
     *
     * The GCM path authenticates whatever it is given; a value that is not
     * UTF-8 text is still genuine current-store ciphertext, which is what lets
     * a test prove inspection does not decode values.
     */
    void writeGcmBytes(Map<String, byte[]> values) throws Exception {
        KeyGenerator generator = KeyGenerator.getInstance("AES");
        generator.init(128);
        Key aes = generator.generateKey();
        Cipher wrapper = Cipher.getInstance("RSA/ECB/OAEPPadding");
        wrapper.init(Cipher.WRAP_MODE, rsa.getPublic(), OAEP);
        put(LegacyPreferencesSnapshot.KEYS,
                Map.of(LegacyKeystoreReader.GCM_KEY, Base64.getEncoder().encodeToString(wrapper.wrap(aes))));
        if (markers) {
            write(LegacyPreferencesSnapshot.CONFIG, Map.of(
                    LegacyKeystoreReader.KEY_ALGORITHM, "RSA_ECB_OAEPwithSHA_256andMGF1Padding",
                    LegacyKeystoreReader.STORAGE_ALGORITHM, "AES_GCM_NoPadding"));
        }
        Map<String, String> raw = new LinkedHashMap<>();
        for (Map.Entry<String, byte[]> entry : values.entrySet()) {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, aes);
            byte[] encrypted = cipher.doFinal(entry.getValue());
            raw.put(LegacyKeystoreReader.PREFIX + entry.getKey(), Base64.getEncoder().encodeToString(
                    ByteBuffer.allocate(12 + encrypted.length).put(cipher.getIV()).put(encrypted).array()));
        }
        put(LegacyPreferencesSnapshot.DATA, raw);
    }

    Map<String, String> strings(String name) throws Exception {
        Map<String, String> result = new LinkedHashMap<>();
        for (Map.Entry<String, Object> entry :
                LegacyPreferencesSnapshot.parse(Files.readAllBytes(file(name))).entrySet()) {
            result.put(entry.getKey(), (String) entry.getValue());
        }
        return result;
    }

    Path file(String name) {
        return prefs.resolve(name + ".xml");
    }

    String readText(Path path) throws Exception {
        return new String(Files.readAllBytes(path), StandardCharsets.UTF_8);
    }

    void writeText(Path path, String text) throws Exception {
        Files.write(path, text.getBytes(StandardCharsets.UTF_8));
    }

    byte[] read(Path path) throws Exception {
        return Files.readAllBytes(path);
    }

    /**
     * Writes one preference file. A String value becomes normal secure-storage
     * text; an Integer is deliberately written as the wrong XML type.
     */
    void write(String name, Map<String, ?> entries) throws Exception {
        StringBuilder xml = new StringBuilder(
                "<?xml version=\"1.0\" encoding=\"utf-8\" standalone=\"yes\"?><map>");
        for (Map.Entry<String, ?> entry : entries.entrySet()) {
            if (entry.getValue() instanceof Integer) {
                xml.append("<int name=\"").append(escape(entry.getKey())).append("\" value=\"")
                        .append(entry.getValue()).append("\"/>");
                continue;
            }
            xml.append("<string name=\"").append(escape(entry.getKey())).append("\">")
                    .append(escape((String) entry.getValue())).append("</string>");
        }
        writeText(file(name), xml.append("</map>").toString());
    }

    /** Retags one existing string entry as an integer, leaving the rest as is. */
    void replaceStringWithInt(String name, String key, int value) throws Exception {
        Path file = file(name);
        String xml = readText(file);
        String open = "<string name=\"" + escape(key) + "\">";
        int start = xml.indexOf(open);
        if (start < 0) throw new IllegalArgumentException("missing entry " + key);
        int end = xml.indexOf("</string>", start) + "</string>".length();
        writeText(file, xml.substring(0, start)
                + "<int name=\"" + escape(key) + "\" value=\"" + value + "\"/>"
                + xml.substring(end));
    }

    void delete() throws Exception {
        try (var paths = Files.walk(dataDir)) {
            for (Path path : paths.sorted(Comparator.reverseOrder()).toList()) Files.delete(path);
        }
    }

    static Path backup(Path file) {
        return file.resolveSibling(file.getFileName() + ".bak");
    }

    private static String escape(String value) {
        return value.replace("&", "&amp;").replace("<", "&lt;").replace("\"", "&quot;");
    }
}
