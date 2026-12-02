package com.bullbitcoin.secrets;

import com.google.crypto.tink.subtle.Hex;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.SeekableByteChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.NoSuchFileException;
import java.nio.file.attribute.BasicFileAttributes;
import java.nio.file.StandardOpenOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import org.xmlpull.v1.XmlPullParser;
import org.xmlpull.v1.XmlPullParserFactory;

/**
 * Reads fixed source files without SharedPreferences, whose load can restore a .bak.
 * A snapshot never repairs a file. Unexpected state is unavailable, not empty.
 *
 * A `.xml.bak` beside a file is the last committed version: Android writes it
 * before replacing the file and, on the next load, deletes the file and renames
 * the backup over it. The snapshot therefore reads the backup when one exists,
 * which is what every SharedPreferences reader would see, and leaves both
 * files as they are.
 */
final class LegacyPreferencesSnapshot {
    static final String DATA = "FlutterSecureStorage";
    static final String KEYS = "FlutterSecureKeyStorage";
    static final String CONFIG = "FlutterSecureStorageConfiguration";
    static final String NAMED_CONFIG = CONFIG + ":" + DATA;
    static final String HINT = "FlutterSharedPreferences";
    /**
     * The files that hold the entries and their wrapped keys, in the fixed
     * order a stamp hashes them.
     *
     * Nothing else decides what a store is or what it yields. The plugin's
     * configuration files and the app's own preference file are neither parsed
     * nor stamped, so damage to a file no read depends on never blocks one.
     */
    private static final String[] NAMES = {DATA, KEYS};
    // A limit is a safe refusal, never a truncated inventory.
    private static final int MAX_FILE_BYTES = 16 * 1024 * 1024;

    private final Path directory;
    private final Map<String, byte[]> bytes = new LinkedHashMap<>();
    private final Map<String, Map<String, Object>> values = new HashMap<>();

    LegacyPreferencesSnapshot(Path directory) throws LegacyReadException {
        this.directory = directory;
        for (String name : NAMES) {
            byte[] content = readFile(directory, name);
            bytes.put(name, content);
            values.put(name, content == null ? Collections.emptyMap() : parse(content));
        }
        verifyUnchanged();
    }

    Map<String, Object> get(String name) {
        return values.get(name);
    }

    boolean hasFile(String name) {
        return bytes.get(name) != null;
    }

    /**
     * A digest of the exact store bytes this snapshot read.
     *
     * It binds the store authenticated during preparation to what a later
     * reveal opens: a store replaced between the two has a different stamp even
     * when it holds the same number of seeds. It is derived from the ciphertext
     * files and never from a decrypted value, and it never leaves this package.
     * A missing file is part of the digest too, so deleting one is a change.
     */
    String stamp() {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            digest.update("bullbitcoin-legacy-store-v1".getBytes(StandardCharsets.US_ASCII));
            for (String name : NAMES) {
                byte[] nameBytes = name.getBytes(StandardCharsets.US_ASCII);
                digest.update((byte) nameBytes.length);
                digest.update(nameBytes);
                byte[] content = bytes.get(name);
                if (content == null) {
                    digest.update((byte) 0);
                    continue;
                }
                digest.update((byte) 1);
                digest.update(ByteBuffer.allocate(8).putLong(content.length).array());
                digest.update(content);
            }
            byte[] value = digest.digest();
            try {
                return Hex.encode(value);
            } finally {
                Arrays.fill(value, (byte) 0);
            }
        } catch (NoSuchAlgorithmException e) {
            // Every supported platform requires SHA-256; its absence is a broken
            // runtime, never a property of the store.
            throw new IllegalStateException("SHA-256 unavailable");
        }
    }

    void verifyUnchanged() throws LegacyReadException {
        for (String name : NAMES) {
            if (!Arrays.equals(bytes.get(name), readFile(directory, name))) {
                throw new LegacyReadException("changed");
            }
        }
    }

    /**
     * The app's own preference file, or nothing when it cannot be read.
     *
     * It only ever supplies a hint about which library a previous build
     * selected. A file that is missing, mid-write or malformed is no hint at
     * all, and must never stop the secure store from being classified.
     */
    static Map<String, Object> hint(Path directory) {
        try {
            byte[] content = readFile(directory, HINT);
            return content == null ? Collections.emptyMap() : parse(content);
        } catch (LegacyReadException e) {
            return Collections.emptyMap();
        }
    }

    private static byte[] readFile(Path directory, String name) throws LegacyReadException {
        Path current = directory.resolve(name + ".xml");
        Path backup = directory.resolve(name + ".xml.bak");
        try {
            if (Files.isSymbolicLink(directory)) {
                throw new LegacyReadException("inconsistent");
            }
            boolean restored = exists(backup);
            Path file = restored ? backup : current;
            if (!exists(file)) return null;
            if (!Files.isRegularFile(file, LinkOption.NOFOLLOW_LINKS)) {
                throw new LegacyReadException("inconsistent");
            }
            byte[] result;
            try (SeekableByteChannel input = Files.newByteChannel(
                    file, StandardOpenOption.READ, LinkOption.NOFOLLOW_LINKS)) {
                long size = input.size();
                if (size <= 0 || size > MAX_FILE_BYTES) throw new LegacyReadException("unreadable");
                ByteBuffer buffer = ByteBuffer.allocate((int) size);
                while (buffer.hasRemaining()) {
                    if (input.read(buffer) < 0) throw new LegacyReadException("changed");
                }
                if (input.read(ByteBuffer.allocate(1)) != -1) throw new LegacyReadException("changed");
                result = buffer.array();
            }
            if (exists(backup) != restored) {
                throw new LegacyReadException("changed");
            }
            return result;
        } catch (IOException | SecurityException e) {
            throw new LegacyReadException("unreadable");
        }
    }

    private static boolean exists(Path file) throws IOException {
        try {
            Files.readAttributes(file, BasicFileAttributes.class, LinkOption.NOFOLLOW_LINKS);
            return true;
        } catch (NoSuchFileException e) {
            return false;
        }
    }

    static Map<String, Object> parse(byte[] content) throws LegacyReadException {
        try {
            XmlPullParserFactory factory = XmlPullParserFactory.newInstance();
            factory.setNamespaceAware(true);
            XmlPullParser parser = factory.newPullParser();
            // Some Android-compatible parsers reject this feature even when set false.
            // Never proceed with declaration processing enabled; nextToken rejects the declaration itself.
            if (parser.getFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL)) {
                throw new LegacyReadException("unreadable");
            }
            parser.setInput(new ByteArrayInputStream(content), "UTF-8");
            if (structural(parser) != XmlPullParser.START_TAG || !"map".equals(parser.getName())
                    || parser.getAttributeCount() != 0 || !parser.getNamespace().isEmpty()) {
                throw new LegacyReadException("unreadable");
            }
            Map<String, Object> result = new LinkedHashMap<>();
            int token;
            while ((token = structural(parser)) == XmlPullParser.START_TAG) {
                String type = parser.getName();
                String name = parser.getAttributeValue(null, "name");
                if (name == null || result.containsKey(name) || !parser.getNamespace().isEmpty()) {
                    throw new LegacyReadException("unreadable");
                }
                Object value;
                if ("string".equals(type)) {
                    attributes(parser, Collections.singleton("name"));
                    value = string(parser);
                } else if ("set".equals(type)) {
                    attributes(parser, Collections.singleton("name"));
                    Set<String> set = new HashSet<>();
                    while ((token = structural(parser)) == XmlPullParser.START_TAG) {
                        if (!"string".equals(parser.getName()) || parser.getAttributeCount() != 0
                                || !parser.getNamespace().isEmpty()) {
                            throw new LegacyReadException("unreadable");
                        }
                        if (!set.add(string(parser))) throw new LegacyReadException("unreadable");
                    }
                    if (token != XmlPullParser.END_TAG || !"set".equals(parser.getName())) {
                        throw new LegacyReadException("unreadable");
                    }
                    value = Collections.unmodifiableSet(set);
                } else {
                    attributes(parser, new HashSet<>(Arrays.asList("name", "value")));
                    String raw = parser.getAttributeValue(null, "value");
                    if (raw == null) throw new LegacyReadException("unreadable");
                    switch (type) {
                        case "boolean":
                            if (!raw.equals("true") && !raw.equals("false")) {
                                throw new LegacyReadException("unreadable");
                            }
                            value = Boolean.valueOf(raw);
                            break;
                        case "int": value = Integer.valueOf(raw); break;
                        case "long": value = Long.valueOf(raw); break;
                        case "float": value = Float.valueOf(raw); break;
                        default: throw new LegacyReadException("unsupported");
                    }
                    if (structural(parser) != XmlPullParser.END_TAG || !type.equals(parser.getName())) {
                        throw new LegacyReadException("unreadable");
                    }
                }
                result.put(name, value);
            }
            if (token != XmlPullParser.END_TAG || !"map".equals(parser.getName())
                    || structural(parser) != XmlPullParser.END_DOCUMENT) {
                throw new LegacyReadException("unreadable");
            }
            return Collections.unmodifiableMap(result);
        } catch (LegacyReadException e) {
            throw e;
        } catch (Exception e) {
            throw new LegacyReadException("unreadable");
        }
    }

    private static void attributes(XmlPullParser parser, Set<String> expected) throws LegacyReadException {
        if (parser.getAttributeCount() != expected.size()) throw new LegacyReadException("unreadable");
        for (int i = 0; i < parser.getAttributeCount(); i++) {
            if (!expected.contains(parser.getAttributeName(i))
                    || !parser.getAttributeNamespace(i).isEmpty()) {
                throw new LegacyReadException("unreadable");
            }
        }
    }

    private static int structural(XmlPullParser parser) throws Exception {
        while (true) {
            int token = parser.nextToken();
            if (token == XmlPullParser.COMMENT || token == XmlPullParser.IGNORABLE_WHITESPACE) continue;
            if (token == XmlPullParser.TEXT && parser.isWhitespace()) continue;
            if (token == XmlPullParser.START_TAG || token == XmlPullParser.END_TAG
                    || token == XmlPullParser.END_DOCUMENT) return token;
            throw new LegacyReadException("unreadable");
        }
    }

    private static String string(XmlPullParser parser) throws Exception {
        StringBuilder text = new StringBuilder();
        while (true) {
            int token = parser.nextToken();
            if (token == XmlPullParser.END_TAG && "string".equals(parser.getName())) return text.toString();
            if (token == XmlPullParser.TEXT || token == XmlPullParser.CDSECT
                    || token == XmlPullParser.IGNORABLE_WHITESPACE) {
                text.append(parser.getText());
            } else if (token == XmlPullParser.ENTITY_REF && parser.getText() != null) {
                String entity = parser.getName();
                if (!Arrays.asList("amp", "lt", "gt", "apos", "quot").contains(entity) && !entity.startsWith("#")) {
                    throw new LegacyReadException("unreadable");
                }
                text.append(parser.getText());
            } else {
                throw new LegacyReadException("unreadable");
            }
        }
    }
}
