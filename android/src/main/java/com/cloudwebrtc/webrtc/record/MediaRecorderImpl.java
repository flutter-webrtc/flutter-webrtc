package com.cloudwebrtc.webrtc.record;

import androidx.annotation.Nullable;

import com.cloudwebrtc.webrtc.utils.EglUtils;

import org.webrtc.VideoTrack;
import org.webrtc.audio.JavaAudioDeviceModule.SamplesReadyCallback;

import java.io.File;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MediaRecorderImpl {

    private final Integer id;
    private final VideoTrack videoTrack;
    private final AudioSamplesInterceptor audioInterceptor;
    private VideoFileRenderer videoFileRenderer;
    private AudioFileRenderer audioFileRenderer;
    private volatile SamplesReadyCallback audioSink;
    private boolean isRunning = false;
    private File recordFile;

    public MediaRecorderImpl(Integer id, @Nullable VideoTrack videoTrack,
            @Nullable AudioSamplesInterceptor audioInterceptor) {
        this.id = id;
        this.videoTrack = videoTrack;
        this.audioInterceptor = audioInterceptor;
    }

    public void startRecording(File file) throws Exception {
        if (isRunning) return;
        if (videoTrack == null && audioInterceptor == null) {
            throw new IllegalStateException("No audio or video track to record");
        }

        // Attach before opening the file, starting render threads or registering a video sink.
        // Ignore samples until the renderer is fully constructed.
        if (audioInterceptor != null) {
            audioInterceptor.attachCallback(id, samples -> {
                SamplesReadyCallback sink = audioSink;
                if (sink != null) sink.onWebRtcAudioRecordSamplesReady(samples);
            });
        }
        try {
            File parent = file.getParentFile();
            if (parent != null && !parent.isDirectory() && !parent.mkdirs() && !parent.isDirectory()) {
                throw new IOException("Cannot create recording directory: " + parent);
            }
            if (videoTrack != null) {
                videoFileRenderer = new VideoFileRenderer(
                        file.getAbsolutePath(), EglUtils.getRootEglBaseContext(), audioInterceptor != null);
                videoTrack.addSink(videoFileRenderer);
                audioSink = videoFileRenderer;
            } else {
                audioFileRenderer = new AudioFileRenderer(file.getAbsolutePath());
                audioSink = audioFileRenderer;
            }
            recordFile = file;
            isRunning = true;
        } catch (Exception error) {
            if (audioInterceptor != null) audioInterceptor.detachCallback(id);
            if (videoFileRenderer != null) {
                videoFileRenderer.release();
                videoFileRenderer = null;
            }
            throw error;
        }
    }

    public File getRecordFile() {
        return recordFile;
    }

    private final ExecutorService releaseExecutor = Executors.newSingleThreadExecutor();

    public void stopRecording(Runnable onStopped) {
        isRunning = false;
        audioSink = null;
        if (audioInterceptor != null)
            audioInterceptor.detachCallback(id);
        if (videoTrack != null && videoFileRenderer != null) {
            videoTrack.removeSink(videoFileRenderer);
            releaseExecutor.submit(() -> {
                videoFileRenderer.release();
                videoFileRenderer = null;
                if (onStopped != null)
                    onStopped.run();
                releaseExecutor.shutdown(); // libera o executor
            });
        } else {
            if (onStopped != null)
                onStopped.run();
            releaseExecutor.shutdown();
        }
        if (audioFileRenderer != null) {
            audioFileRenderer.release();
            audioFileRenderer = null;
        }
    }

}
