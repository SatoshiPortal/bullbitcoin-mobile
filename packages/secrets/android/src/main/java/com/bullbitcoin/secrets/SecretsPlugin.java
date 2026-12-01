package com.bullbitcoin.secrets;

import android.content.Context;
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
 * The private, read-only channel the terminal legacy rescue uses.
 *
 * No call selects or activates a writable store, and no stored value crosses
 * the channel except whitelisted seeds after this instance authorized the
 * PIN. The grant lives on this plugin object: a second engine, a detach or a
 * lock has its own (or no) grant, so nothing obtained in one engine can be
 * replayed in another. The historical PIN never leaves the device, is never
 * logged and is not retained after the comparison returns.
 */
public final class SecretsPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private static final String CHANNEL = "com.bullbitcoin.secrets/legacy_reader";
    private static final String THROTTLE_PREFERENCES = "legacy_rescue_throttle";

    /** A reader thread; it holds no authorization and no stored value. */
    private static final ExecutorService READER = Executors.newSingleThreadExecutor();

    private final Handler main = new Handler(Looper.getMainLooper());
    /** Per engine. Never static: that is the replay protection. */
    private final LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();

    private MethodChannel channel;
    private LegacyKeystoreReader reader;
    private LegacyPinThrottle.Store throttle;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        Context context = binding.getApplicationContext();
        reader = new LegacyKeystoreReader(
                context.getDataDir().toPath().resolve("shared_prefs"),
                new AndroidExistingKeys(context.getPackageName()));
        throttle = new LegacyPreferencesThrottleStore(new AndroidThrottlePreferences(
                context.getSharedPreferences(THROTTLE_PREFERENCES, Context.MODE_PRIVATE)));
        channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        authorization.revoke();
        channel.setMethodCallHandler(null);
        channel = null;
        reader = null;
        throttle = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        final LegacyKeystoreReader current = reader;
        final LegacyPinThrottle.Store store = throttle;
        if (current == null || store == null) {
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
                READER.execute(() -> deliver(result, () -> inspect(current)));
                return;
            case "prepare":
                if (arguments != null) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                // Taken here, on the caller's thread: a lock or a detach that
                // lands while the task waits in the reader's queue must deny it
                // before it reads the historical PIN or adopts its budget.
                final LegacyRescueTicket prepareTicket = new LegacyRescueTicket(authorization);
                READER.execute(() -> deliver(result, () -> prepare(current, store, prepareTicket),
                        prepareTicket::live));
                return;
            case "authorize":
                if (!(arguments instanceof String) || ((String) arguments).length() > 128) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                final String candidate = (String) arguments;
                // Taken here, on the caller's thread: a lock that lands before
                // this task runs must invalidate it.
                final LegacyRescueTicket authorizeTicket = new LegacyRescueTicket(authorization);
                READER.execute(() ->
                        deliver(result, () -> authorize(current, store, candidate, authorizeTicket)));
                return;
            case "readLegacy":
                if (!(arguments instanceof String)) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                final String grant = (String) arguments;
                final LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
                // The last check runs on the main thread, immediately before
                // result.success: a lock or a detach that landed while the
                // answer was queued still withholds it.
                READER.execute(() -> deliver(result,
                        () -> readLegacy(current, grant, guard), () -> guard.deliverable(grant)));
                return;
            case "lock":
                if (arguments != null) {
                    result.error("invalid", "Invalid arguments", null);
                    return;
                }
                authorization.revoke();
                READER.execute(() -> deliver(result, () -> null));
                return;
            default:
                result.notImplemented();
        }
    }

    private interface Work {
        Object run() throws LegacyReadException, LegacyThrottleException,
                LegacyRescueDeniedException;
    }

    /** Whether the completed work may still be handed to Dart, asked on main. */
    private interface Live {
        boolean get();
    }

    private void deliver(MethodChannel.Result result, Work work) {
        deliver(result, work, () -> true);
    }

    private void deliver(MethodChannel.Result result, Work work, Live live) {
        try {
            Object value = work.run();
            main.post(() -> {
                // A lock, a detach or a replacement can run on this thread while
                // the reader's answer is queued; this is the final word.
                if (!live.get()) {
                    result.error("denied", "Legacy store unavailable", null);
                    return;
                }
                result.success(value);
            });
        } catch (LegacyRescueDeniedException e) {
            main.post(() -> result.error("denied", "Legacy store unavailable", null));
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

    private Map<String, Object> prepare(LegacyKeystoreReader current, LegacyPinThrottle.Store store,
            LegacyRescueTicket ticket)
            throws LegacyReadException, LegacyThrottleException,
            LegacyRescueDeniedException {
        LegacyPinSession.Prepared prepared = session(current, store).prepare(ticket);
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("format", prepared.format.wireName());
        result.put("seedCount", prepared.seedCount);
        result.put("pinRequired", prepared.pinRequired);
        result.put("remainingMillis", prepared.remainingMillis);
        return result;
    }

    private Map<String, Object> authorize(LegacyKeystoreReader current,
            LegacyPinThrottle.Store store, String candidate, LegacyRescueTicket ticket)
            throws LegacyReadException, LegacyThrottleException,
            LegacyRescueDeniedException {
        LegacyPinGate.Outcome outcome = session(current, store).authorize(candidate, ticket);
        Map<String, Object> result = new LinkedHashMap<>();
        switch (outcome.status) {
            case AUTHORIZED:
                result.put("status", "authorized");
                result.put("grant", outcome.grant);
                return result;
            case LOCKED:
                result.put("status", "locked");
                result.put("remainingMillis", outcome.remainingMillis);
                return result;
            case REJECTED:
                result.put("status", "rejected");
                return result;
            case NOT_REQUIRED:
                result.put("status", "authorized");
                result.put("grant", outcome.grant);
                return result;
            case REVOKED:
                // A lock won the race. The comparison and its accounting stand,
                // but no grant is issued and the engine holds none.
                throw new LegacyRescueDeniedException();
            case FAILED:
            default:
                throw new LegacyThrottleException("throttle");
        }
    }

    /**
     * Reads the seeds behind the grant and its bound store stamp. The guard
     * refuses a grant that is not live at either check and a store that no
     * longer matches the one the PIN was authenticated against.
     */
    private Map<String, Object> readLegacy(LegacyKeystoreReader current, String grant,
            LegacyRescueReadGuard guard)
            throws LegacyReadException, LegacyRescueDeniedException {
        LegacyKeystoreReader.SeedInventory inventory = guard.read(grant, current::readSeeds);
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("seeds", inventory.seeds);
        // Seed-named entries this read could not open keep their fingerprint:
        // one damaged wallet is reported, never silently dropped or turned into
        // a store-wide refusal that would hide its readable siblings.
        result.put("unreadable", new ArrayList<>(inventory.unreadable));
        return result;
    }

    private LegacyPinSession session(LegacyKeystoreReader current, LegacyPinThrottle.Store store) {
        return new LegacyPinSession(current, store, System::currentTimeMillis);
    }

    /** Only fixed codes reach Dart; anything unrecognized becomes unreadable. */
    private static String readCode(String code) {
        switch (code) {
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
        public Key unwrapCbc(byte[] wrapped) throws GeneralSecurityException {
            return unwrap(wrapped, ".FlutterSecureStoragePluginKey", "RSA/ECB/PKCS1Padding", null);
        }

        @Override
        public Key unwrapGcm(byte[] wrapped) throws GeneralSecurityException {
            return unwrap(wrapped, ".FlutterSecureStoragePluginKeyOAEP", "RSA/ECB/OAEPPadding",
                    new OAEPParameterSpec("SHA-256", "MGF1", MGF1ParameterSpec.SHA1, PSource.PSpecified.DEFAULT));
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
