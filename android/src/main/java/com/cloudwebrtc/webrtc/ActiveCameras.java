package com.cloudwebrtc.webrtc;

import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.Set;

/**
 * This app's cameras that are opening or open. A phone runs one camera at a time, so when the app opens another one
 * (a new size, the other camera) Android pushes the old one off with the same "disconnected" it uses when another
 * app takes the camera; this tells the two apart.
 */
final class ActiveCameras {
    private static final Set<Object> active = Collections.newSetFromMap(new IdentityHashMap<>());

    private ActiveCameras() {}

    static synchronized void opening(Object camera) {
        active.add(camera);
    }

    static synchronized void gone(Object camera) {
        active.remove(camera);
    }

    /** Another camera of this app is opening or open. */
    static synchronized boolean otherThan(Object camera) {
        for (Object other : active) {
            if (other != camera) return true;
        }
        return false;
    }
}
