package android.security.keystore;

import java.security.InvalidKeyException;

/** The platform class the reader recognises by name, for the JVM host tests only. */
public class UserNotAuthenticatedException extends InvalidKeyException {
    public UserNotAuthenticatedException() {
        super("User not authenticated");
    }
}
