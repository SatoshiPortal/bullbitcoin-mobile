package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.fail;

import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.Test;

/**
 * The wire shape of the calls that carry a session.
 *
 * A malformed request is a denial, never a fallback: the plugin's reveal must
 * not be reachable without an integer preparation the engine issued, and a lock
 * must not be reachable with anything but one handle.
 */
public class LegacyChannelArgumentsTest {
    private static Map<String, Object> revealArgs(Object pin, Object preparation) {
        Map<String, Object> args = new LinkedHashMap<>();
        if (pin != null) args.put(LegacyChannelArguments.PIN, pin);
        if (preparation != null) args.put(LegacyChannelArguments.PREPARATION, preparation);
        return args;
    }

    private static void deniedReveal(Object arguments) {
        try {
            LegacyChannelArguments.reveal(arguments);
            fail("a malformed reveal must be denied");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
    }

    private static void deniedLock(Object arguments) {
        try {
            LegacyChannelArguments.preparation(arguments);
            fail("a malformed lock must be denied");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
    }

    @Test
    public void aRevealCarriesAPinAndAPositiveHandle() throws Exception {
        LegacyChannelArguments.Reveal narrow =
                LegacyChannelArguments.reveal(revealArgs("1234", 7));
        assertEquals("1234", narrow.pin);
        assertEquals(7L, narrow.preparation);

        LegacyChannelArguments.Reveal wide =
                LegacyChannelArguments.reveal(revealArgs("", 4_294_967_297L));
        assertEquals("", wide.pin);
        assertEquals(4_294_967_297L, wide.preparation);

        // The longest field the channel accepts, and the shortest.
        StringBuilder longest = new StringBuilder();
        for (int i = 0; i < LegacyChannelArguments.MAX_PIN_LENGTH; i++) longest.append('0');
        assertEquals(LegacyChannelArguments.MAX_PIN_LENGTH,
                LegacyChannelArguments.reveal(revealArgs(longest.toString(), 1)).pin.length());
    }

    @Test
    public void aRevealWithoutAPinOrAHandleIsDenied() {
        deniedReveal(null);
        deniedReveal("1234");
        deniedReveal(revealArgs(null, 7));
        deniedReveal(revealArgs("1234", null));
        deniedReveal(revealArgs(1234, 7));
        deniedReveal(revealArgs("1234", "7"));
        deniedReveal(revealArgs("1234", 7.5));
        deniedReveal(revealArgs("1234", 0));
        deniedReveal(revealArgs("1234", -1));
        deniedReveal(revealArgs("1234", 0L));
    }

    @Test
    public void aRevealWithAnOverlongPinIsDenied() {
        StringBuilder overlong = new StringBuilder();
        for (int i = 0; i <= LegacyChannelArguments.MAX_PIN_LENGTH; i++) overlong.append('0');
        deniedReveal(revealArgs(overlong.toString(), 1));
    }

    @Test
    public void aLockCarriesExactlyOnePositiveHandle() throws Exception {
        assertEquals(3L, LegacyChannelArguments.preparation(3));
        assertEquals(4_294_967_297L, LegacyChannelArguments.preparation(4_294_967_297L));
    }

    @Test
    public void aLockWithoutOnePositiveHandleIsDenied() {
        deniedLock(null);
        deniedLock("");
        deniedLock(revealArgs(null, 4));
        deniedLock(0);
        deniedLock(-4);
        deniedLock(0L);
        deniedLock(4.0);
        deniedLock("4");
        deniedLock(Boolean.TRUE);
    }
}
