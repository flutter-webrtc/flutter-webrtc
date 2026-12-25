package com.cloudwebrtc.webrtc.video;

import androidx.annotation.Nullable;

import com.cloudwebrtc.webrtc.LocalTrack;

import org.webrtc.VideoFrame;
import org.webrtc.VideoProcessor;
import org.webrtc.VideoSink;
import org.webrtc.VideoTrack;

import java.util.ArrayList;
import java.util.List;

public class LocalVideoTrack extends LocalTrack implements VideoProcessor {
    public interface ExternalVideoFrameProcessing {
        /**
         * Process a video frame. Called on the capture thread.
         *
         * Do not release {@code frame}. To replace it, return a new frame:
         * the track releases that frame once it has been delivered.
         * @param frame
         * @return The processed video frame, or {@code frame} itself.
         */
        public abstract VideoFrame onFrame(VideoFrame frame);

        // The callbacks below tell a processor why frames start and stop
        // arriving. They may run on any thread and must not block. A processor
        // only receives the events that happen while it is added.

        /**
         * The capturer started, or with {@code success} false, an attempt to
         * open it failed. Opening a camera is retried, so a failed attempt can
         * be followed by a successful one.
         */
        default void onCapturerStarted(boolean success) {}

        /**
         * The capturer stopped, so no more frames arrive unless it is started
         * again.
         */
        default void onCapturerStopped() {}

        /**
         * The camera failed. It could not be opened, or it stopped with an
         * error. A camera that fails while being switched to reports this
         * without a call to {@link #onCapturerStopped()}.
         */
        default void onCameraError(String errorDescription) {}

        /**
         * The camera was disconnected, for example because another app took it.
         * As with {@link #onCameraError}, {@link #onCapturerStopped()} is not
         * guaranteed.
         */
        default void onCameraDisconnected() {}

        /**
         * The track was disposed. If another track shares its camera, frames
         * can still arrive after this.
         */
        default void onTrackDisposed() {}
    }

    public LocalVideoTrack(VideoTrack videoTrack) {
        super(videoTrack);
    }

    List<ExternalVideoFrameProcessing> processors = new ArrayList<>();

    public void addProcessor(ExternalVideoFrameProcessing processor) {
        synchronized (processors) {
            processors.add(processor);
        }
    }

    public void removeProcessor(ExternalVideoFrameProcessing processor) {
        synchronized (processors) {
            processors.remove(processor);
        }
    }

    private interface ProcessorEvent {
        void send(ExternalVideoFrameProcessing processor);
    }

    // Sends to a copy of the list, so a processor can remove itself while it
    // handles the event.
    private void notifyProcessors(ProcessorEvent event) {
        List<ExternalVideoFrameProcessing> current;
        synchronized (processors) {
            current = new ArrayList<>(processors);
        }
        for (ExternalVideoFrameProcessing processor : current) {
            event.send(processor);
        }
    }

    public void onCameraError(String errorDescription) {
        notifyProcessors(processor -> processor.onCameraError(errorDescription));
    }

    public void onCameraDisconnected() {
        notifyProcessors(ExternalVideoFrameProcessing::onCameraDisconnected);
    }

    public void onTrackDisposed() {
        notifyProcessors(ExternalVideoFrameProcessing::onTrackDisposed);
    }

    private VideoSink sink = null;

    @Override
    public void setSink(@Nullable VideoSink videoSink) {
        sink = videoSink;
    }

    @Override
    public void onCapturerStarted(boolean success) {
        notifyProcessors(processor -> processor.onCapturerStarted(success));
    }

    @Override
    public void onCapturerStopped() {
        notifyProcessors(ExternalVideoFrameProcessing::onCapturerStopped);
    }

    @Override
    public void onFrameCaptured(VideoFrame videoFrame) {
        if (sink != null) {
            VideoFrame frame = videoFrame;
            synchronized (processors) {
                for (ExternalVideoFrameProcessing processor : processors) {
                    VideoFrame processed = processor.onFrame(frame);
                    // Release a frame made by an earlier processor once it is
                    // replaced. The capturer releases the original frame.
                    if (processed != frame && frame != videoFrame) {
                        frame.release();
                    }
                    frame = processed;
                }
            }
            sink.onFrame(frame);
            if (frame != videoFrame) {
                frame.release();
            }
        }
    }
}
