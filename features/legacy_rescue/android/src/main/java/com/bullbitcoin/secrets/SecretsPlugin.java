package com.bullbitcoin.secrets;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;

import com.google.crypto.tink.Aead;
import com.google.crypto.tink.integration.android.AndroidKeystoreKmsClient;

import java.security.GeneralSecurityException;
import java.security.Key;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.spec.AlgorithmParameterSpec;
import java.security.spec.MGF1ParameterSpec;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import javax.crypto.Cipher;
import javax.crypto.spec.OAEPParameterSpec;
import javax.crypto.spec.PSource;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * The private channel the terminal legacy rescue uses. It never writes a
 * secure store.
 *
 * It exposes exactly five calls on `com.bullbitcoin.secrets/legacy_reader`:
 * `inspect` classifies the previous install's storage, `claim` records the
 * current plugin in the app's own preferences on a device no install has
 * touched, so a first launch that stops half-way is not later mistaken for a
 * previous install whose store went missing, `prepare` reports
 * whether a PIN is required and how many seeds exist and returns an opaque
 * preparation handle, `reveal` takes that handle and the submitted PIN and
 * returns the whitelisted seed values, and `lock` ends one preparation. No call
 * selects or activates a writable store, and no stored value crosses the
 * channel except whitelisted seeds after the historical PIN was accepted.
 *
 * The historical PIN never leaves the device, is never logged and is not
 * retained after the comparison returns.
 */
public final class SecretsPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private static final String CHANNEL = "com.bullbitcoin.secrets/legacy_reader";
    private static final String THROTTLE_PREFERENCES = "legacy_rescue_throttle";

    /** A reader thread; it holds no authorization and no stored value. */
    private static final ExecutorService READER = Executors.newSingleThreadExecutor();

    private final Handler main = new Handler(Looper.getMainLooper());

    /**
     * This attachment's state, touched on the platform thread only.
     *
     * The reader never reads these fields: every task captures what it needs
     * when it is submitted, so a detach that clears them cannot race the work.
     * A lock, a reveal and a detach meet inside {@link LegacyRevealSessions},
     * which is synchronized, rather than in a plugin monitor held across
     * keystore work.
     */
    private MethodChannel channel;
    private LegacyKeystoreReader reader;
    private LegacyRevealFlow flow;
    private LegacyRevealSessions sessions;
    private SharedPreferences hints;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        Context context = binding.getApplicationContext();
        reader = new LegacyKeystoreReader(
                context.getDataDir().toPath().resolve("shared_prefs"),
                new AndroidExistingKeys(context.getPackageName()));
        LegacyPinThrottle.Store throttle = new LegacyPreferencesThrottleStore(
                new AndroidThrottlePreferences(
                        context.getSharedPreferences(THROTTLE_PREFERENCES, Context.MODE_PRIVATE)));
        // One registry and one flow per attachment: a handle issued here is
        // meaningless in another engine, and a detach revokes every one.
        sessions = new LegacyRevealSessions();
        hints = context.getSharedPreferences(LegacyPreferencesSnapshot.HINT, Context.MODE_PRIVATE);
        flow = new LegacyRevealFlow(reader::readPinState, throttle, System::currentTimeMillis, sessions);
        channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        LegacyRevealSessions current = sessions;
        // Revoked before anything else: no handle this engine issued can be
        // used afterwards, and no queued answer may be delivered.
        if (current != null) current.revokeAll();
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
        reader = null;
        flow = null;
        sessions = null;
        hints = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        final LegacyKeystoreReader current = reader;
        final LegacyRevealFlow currentFlow = flow;
        final LegacyRevealSessions engine = sessions;
        final SharedPreferences currentHints = hints;
        if (current == null || currentFlow == null || engine == null || currentHints == null) {
            result.error("unavailable", "Legacy store unavailable", null);
            return;
        }
        final Object arguments = call.arguments;
        switch (call.method) {
            case "inspect":
                if (arguments != null) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                READER.execute(() -> deliver(result, () -> new Answer(inspect(current))));
                return;
            case "claim":
                if (arguments != null) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                READER.execute(() -> deliver(result, () -> new Answer(claim(current, currentHints))));
                return;
            case "prepare":
                if (arguments != null) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                // The captured registry is the one this attachment revoked on
                // detach; a task still queued when that happens registers
                // nothing.
                READER.execute(() -> deliver(result, () -> prepare(currentFlow, engine)));
                return;
            case "reveal": {
                final LegacyChannelArguments.Reveal request;
                try {
                    request = LegacyChannelArguments.reveal(arguments);
                } catch (LegacyReadException e) {
                    // A malformed request never becomes a reveal: no fallback
                    // to a preparation-less read.
                    result.error("denied", "Legacy store unavailable", null);
                    return;
                }
                READER.execute(() -> deliver(result,
                        () -> reveal(currentFlow, current, engine, request)));
                return;
            }
            case "lock": {
                final long preparation;
                try {
                    preparation = LegacyChannelArguments.preparation(arguments);
                } catch (LegacyReadException e) {
                    result.error("denied", "Legacy store unavailable", null);
                    return;
                }
                try {
                    // Synchronous on the platform thread, so the session is
                    // gone before the reply is queued behind the reader's work.
                    engine.close(preparation);
                } catch (LegacyReadException e) {
                    // Unknown or already-closed: a stale handle must never
                    // widen into another session's revocation.
                    result.error("denied", "Legacy store unavailable", null);
                    return;
                }
                // The reply is unbound on purpose: `close` has already removed
                // the session, and the lock's own success must not be turned
                // into a denial by that removal. It carries no value, so there
                // is nothing for the delivery gate to withhold.
                READER.execute(() -> deliver(result, () -> new Answer(null)));
                return;
            }
            default:
                result.notImplemented();
        }
    }

    /** An answer, and the session it may still be delivered under. */
    private static final class Answer {
        final Object value;
        /** The registry that issued [preparation], or null for an unbound answer. */
        final LegacyRevealSessions engine;
        final long preparation;

        Answer(Object value) {
            this(value, null, 0);
        }

        Answer(Object value, LegacyRevealSessions engine, long preparation) {
            this.value = value;
            this.engine = engine;
            this.preparation = preparation;
        }
    }

    private interface Work {
        Answer run() throws LegacyReadException, LegacyThrottleException;
    }

    private void deliver(MethodChannel.Result result, Work work) {
        try {
            Answer answer = work.run();
            main.post(() -> {
                // A lock, a detach or a replacement can run on this thread while
                // the reader's answer is queued; this is the final word. The
                // registry captured with the answer is asked, never the current
                // field, so a re-attached engine cannot adopt an old handle.
                if (answer.engine != null && !answer.engine.deliverable(answer.preparation)) {
                    result.error("denied", "Legacy store unavailable", null);
                    return;
                }
                result.success(answer.value);
            });
        } catch (LegacyThrottleException e) {
            main.post(() -> result.error("throttle", "Legacy store unavailable", null));
        } catch (LegacyReadException e) {
            main.post(() -> result.error(readCode(e.code), "Legacy store unavailable", null));
        } catch (Exception e) {
            main.post(() -> result.error("unreadable", "Legacy store unavailable", null));
        }
    }

    private Map<String, Object> inspect(LegacyKeystoreReader current) throws LegacyReadException {
        LegacyInspection inspection = current.inspect();
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("format", inspection.format.wireName());
        result.put("sourcePresent", inspection.sourcePresent);
        result.put("priorStoreHint", inspection.priorStoreHint);
        return result;
    }

    private boolean claim(LegacyKeystoreReader current, SharedPreferences hints)
            throws LegacyReadException {
        if (!current.isUnclaimed()) return false;
        boolean recorded = hints.edit()
                .putString(LegacyKeystoreReader.LIBRARY_HINT, LegacyKeystoreReader.CURRENT_LIBRARY)
                .commit();
        if (!recorded) throw new LegacyReadException("unreadable");
        return true;
    }

    private Answer prepare(LegacyRevealFlow flow, LegacyRevealSessions engine)
            throws LegacyReadException, LegacyThrottleException {
        LegacyRevealFlow.Prepared prepared = flow.prepare();
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("format", prepared.format.wireName());
        result.put("seedCount", prepared.seedCount);
        result.put("pinRequired", prepared.pinRequired);
        result.put("remainingMillis", prepared.remainingMillis);
        // The handle is the only thing that binds the reveal that follows to
        // this store; it carries no value of its own and is never logged.
        result.put(LegacyChannelArguments.PREPARATION, prepared.handle);
        return new Answer(result, engine, prepared.handle);
    }

    private Answer reveal(LegacyRevealFlow flow, LegacyKeystoreReader current,
            LegacyRevealSessions engine, LegacyChannelArguments.Reveal request)
            throws LegacyReadException, LegacyThrottleException {
        LegacyRevealFlow.Revealed revealed =
                flow.reveal(request.preparation, request.pin, current::readSeeds);
        Map<String, Object> result = new LinkedHashMap<>();
        switch (revealed.status) {
            case AUTHORIZED:
            case NOT_REQUIRED:
                result.put("status", "authorized");
                result.put("seeds", revealed.inventory.seeds);
                // Seed-named entries this read could not open keep their
                // fingerprint: one damaged wallet is reported, never silently
                // dropped or turned into a store-wide refusal that would hide
                // its readable siblings.
                result.put("unreadable", new ArrayList<>(revealed.inventory.unreadable));
                result.put("incomplete", revealed.inventory.incomplete);
                return new Answer(result, engine, request.preparation);
            case LOCKED:
                result.put("status", "locked");
                result.put("remainingMillis", revealed.remainingMillis);
                return new Answer(result, engine, request.preparation);
            case REJECTED:
                result.put("status", "rejected");
                return new Answer(result, engine, request.preparation);
            case FAILED:
            default:
                throw new LegacyThrottleException("throttle");
        }
    }

    /** Only fixed codes reach Dart; anything unrecognized becomes unreadable. */
    private static String readCode(String code) {
        switch (code) {
            case "denied":
                return "denied";
            case "changed":
                return "changed";
            case "inconsistent":
                return "inconsistent";
            case "locked":
                return "locked";
            case "unsupported":
                return "unsupported";
            default:
                return "unreadable";
        }
    }

    private static final class AndroidExistingKeys implements LegacyKeystoreReader.ExistingKeys {
        private final String packageName;

        AndroidExistingKeys(String packageName) {
            this.packageName = packageName;
        }

        @Override
        public Aead espMaster() throws GeneralSecurityException {
            return new AndroidKeystoreKmsClient().getAead("android-keystore://_androidx_security_master_key_");
        }

        @Override
        public Key unwrapGcm(byte[] wrapped) throws GeneralSecurityException {
            return unwrap(wrapped, ".FlutterSecureStoragePluginKeyOAEP", "RSA/ECB/OAEPPadding",
                    new OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT));
        }

        @Override
        public Key unwrapCbc(byte[] wrapped) throws GeneralSecurityException {
            return unwrap(wrapped, ".FlutterSecureStoragePluginKey", "RSA/ECB/PKCS1Padding", null);
        }

        private Key unwrap(byte[] wrapped, String aliasSuffix, String transformation,
                AlgorithmParameterSpec parameters) throws GeneralSecurityException {
            try {
                KeyStore store = KeyStore.getInstance("AndroidKeyStore");
                store.load(null);
                Key key = store.getKey(packageName + aliasSuffix, null);
                if (!(key instanceof PrivateKey)) throw new GeneralSecurityException("Existing key unavailable");
                Cipher cipher = Cipher.getInstance(transformation, "AndroidKeyStoreBCWorkaround");
                cipher.init(Cipher.UNWRAP_MODE, (PrivateKey) key, parameters);
                return cipher.unwrap(wrapped, "AES", Cipher.SECRET_KEY);
            } catch (GeneralSecurityException e) {
                throw e;
            } catch (Exception e) {
                throw new GeneralSecurityException("Existing key unavailable");
            }
        }
    }
}
