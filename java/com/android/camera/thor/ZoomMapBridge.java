package com.android.camera.thor;

import android.graphics.ImageFormat;
import android.hardware.HardwareBuffer;
import android.media.Image;
import android.media.ImageReader;
import android.media.ImageWriter;
import android.os.Handler;
import android.os.HandlerThread;
import java.util.concurrent.atomic.AtomicBoolean;
import android.util.Log;
import android.util.Size;
import android.view.Surface;

/** Transfers camera buffers to the original zoom-map SurfaceTexture without CPU conversion. */
public final class ZoomMapBridge implements ImageReader.OnImageAvailableListener, Runnable {
    private final ImageReader reader;
    private final ImageWriter writer;
    private final HandlerThread worker = new HandlerThread("ThorZoomMap");
    private final Handler transfer;
    private final AtomicBoolean closed = new AtomicBoolean();
    private int frames;

    public ZoomMapBridge(Surface textureSurface, Size size, Handler unusedHandler) {
        writer = ImageWriter.newInstance(textureSurface, 3, ImageFormat.PRIVATE);
        try {
            // Legacy GRALLOC_USAGE_RENDERSCRIPT prevents flexible-consumer size
            // rounding without classifying this GPU stream as a video encoder.
            // Runtime coverage is recorded per audited Android 16/17 profile.
            reader = ImageReader.newInstance(size.getWidth(), size.getHeight(),
                    ImageFormat.PRIVATE, 4,
                    HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE | 0x100000L);
        } catch (RuntimeException error) {
            writer.close();
            throw error;
        }
        try {
            worker.start();
            transfer = new Handler(worker.getLooper());
            reader.setOnImageAvailableListener(this, transfer);
        } catch (RuntimeException error) {
            closed.set(true);
            worker.quit();
            reader.close();
            writer.close();
            throw error;
        }
        Log.i("ThorZoomMap", "Bridge created: " + size);
    }

    public Surface getSurface() {
        return reader.getSurface();
    }

    @Override
    public void onImageAvailable(ImageReader source) {
        if (closed.get()) return;
        Image image = null;
        try {
            // Drain stale frames on the worker without relying on release callbacks.
            image = source.acquireLatestImage();
            if (image == null || closed.get()) return;
            writer.queueInputImage(image);
            image = null;
            if (++frames == 1 || frames % 120 == 0) Log.i("ThorZoomMap", "Forwarded buffers: " + frames);
        } catch (RuntimeException error) {
            Log.e("ThorZoomMap", "Buffer transfer failed", error);
        } finally {
            if (image != null) image.close();
        }
    }

    public void close() {
        // The renderer may release its Surface only after this method returns.
        // Never wait on a worker blocked inside Surface.attachBuffer().
        if (closed.compareAndSet(false, true)) transfer.postAtFrontOfQueue(this);
    }

    @Override
    public void run() {
        try {
            reader.close();
        } finally {
            try {
                writer.close();
            } finally {
                worker.quit();
            }
        }
        Log.i("ThorZoomMap", "Bridge closed after " + frames + " buffers");
    }
}
