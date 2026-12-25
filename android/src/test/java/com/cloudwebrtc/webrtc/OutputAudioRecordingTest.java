package com.cloudwebrtc.webrtc;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;

import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;

import com.cloudwebrtc.webrtc.record.AudioChannel;
import com.cloudwebrtc.webrtc.record.AudioTrackInterceptor;

import java.io.File;
import java.lang.reflect.Constructor;
import java.lang.reflect.Field;

import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import org.webrtc.audio.JavaAudioDeviceModule;
import org.webrtc.audio.WebRtcAudioTrackUtils;

public class OutputAudioRecordingTest {
  @Rule
  public final TemporaryFolder folder = new TemporaryFolder();

  private final GetUserMediaImpl getUserMedia = new GetUserMediaImpl(null, null);
  private Object audioOutput;
  private Field audioTrack;
  private File file;

  @Before
  public void setUp() throws Exception {
    Class<?> outputClass = Class.forName("org.webrtc.audio.WebRtcAudioTrack");
    audioOutput = newInstance(outputClass, null, null, null, null, null, null, false, false);
    audioTrack = outputClass.getDeclaredField("audioTrack");
    audioTrack.setAccessible(true);
    getUserMedia.audioDeviceModule = (JavaAudioDeviceModule) newInstance(
        JavaAudioDeviceModule.class, null, null, null, audioOutput, 48000, 48000, false, false);
    file = new File(folder.getRoot(), "recordings/output.mp4");
  }

  private static Object newInstance(Class<?> type, Object... args) throws Exception {
    for (Constructor<?> constructor : type.getDeclaredConstructors()) {
      if (constructor.getParameterCount() == args.length) {
        constructor.setAccessible(true);
        return constructor.newInstance(args);
      }
    }
    throw new NoSuchMethodException(type.getName());
  }

  @Test
  public void failsWhenNothingIsPlaying() throws Exception {
    assertThrows(IllegalStateException.class,
        () -> getUserMedia.startRecordingToFile(file.getPath(), 1, null, AudioChannel.OUTPUT));
    assertNull(audioTrack.get(audioOutput));
    assertFalse(file.getParentFile().exists());
  }

  @Test
  public void neverWrapsAMissingTrack() throws Exception {
    assertThrows(IllegalStateException.class,
        () -> WebRtcAudioTrackUtils.attachOutputCallback(samples -> {}, getUserMedia.audioDeviceModule));
    assertNull(audioTrack.get(audioOutput));
  }

  @Test
  public void interceptsThePlayingTrack() throws Exception {
    AudioTrack playing = new AudioTrack(AudioManager.STREAM_VOICE_CALL, 48000,
        AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT, 960, AudioTrack.MODE_STREAM);
    audioTrack.set(audioOutput, playing);

    getUserMedia.startRecordingToFile(file.getPath(), 1, null, AudioChannel.OUTPUT);

    Object intercepted = audioTrack.get(audioOutput);
    assertTrue(intercepted instanceof AudioTrackInterceptor);
    assertSame(playing, ((AudioTrackInterceptor) intercepted).originalTrack);
  }
}
