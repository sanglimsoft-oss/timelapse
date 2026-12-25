package app.timelapse

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.media.ExifInterface
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.nio.ByteBuffer

/** Turns JPEG pictures into H.264 files and joins them. */
object VideoWriter {
    private const val TIMEOUT_US = 10_000L

    private fun rotation(path: String): Float =
        when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }

    private fun bounds(path: String): BitmapFactory.Options {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        return options
    }

    /** Draws the picture so that it fills [target], cropping what sticks out. */
    private fun draw(path: String, target: Bitmap): Boolean {
        val size = bounds(path)
        if (size.outWidth <= 0) return false
        val long = maxOf(target.width, target.height)
        var sample = 1
        while (maxOf(size.outWidth, size.outHeight) / (sample * 2) >= long) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        val source = BitmapFactory.decodeFile(path, options) ?: return false
        val matrix = Matrix()
        matrix.postTranslate(-source.width / 2f, -source.height / 2f)
        val degrees = rotation(path)
        matrix.postRotate(degrees)
        val turned = degrees == 90f || degrees == 270f
        val width = if (turned) source.height else source.width
        val height = if (turned) source.width else source.height
        val scale = maxOf(target.width / width.toFloat(), target.height / height.toFloat())
        matrix.postScale(scale, scale)
        matrix.postTranslate(target.width / 2f, target.height / 2f)
        Canvas(target).drawBitmap(source, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
        source.recycle()
        return true
    }

    private fun fill(image: Image, pixels: IntArray, width: Int, height: Int) {
        val (yPlane, uPlane, vPlane) = image.planes
        val row = ByteArray(width)
        for (y in 0 until height) {
            for (x in 0 until width) {
                val p = pixels[y * width + x]
                val r = p shr 16 and 0xff
                val g = p shr 8 and 0xff
                val b = p and 0xff
                row[x] = (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16).toByte()
            }
            yPlane.buffer.position(y * yPlane.rowStride)
            yPlane.buffer.put(row)
        }
        for (y in 0 until height / 2) {
            for (x in 0 until width / 2) {
                val p = pixels[y * 2 * width + x * 2]
                val r = p shr 16 and 0xff
                val g = p shr 8 and 0xff
                val b = p and 0xff
                val u = ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                val v = ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                uPlane.buffer.put(y * uPlane.rowStride + x * uPlane.pixelStride, u.toByte())
                vPlane.buffer.put(y * vPlane.rowStride + x * vPlane.pixelStride, v.toByte())
            }
        }
    }

    fun encode(
        frames: List<String>,
        output: String,
        fixedWidth: Int,
        fixedHeight: Int,
        shortSide: Int,
        fps: Int,
        bitrate: Int,
    ): Pair<Int, Int> {
        var width = fixedWidth
        var height = fixedHeight
        if (width == 0) {
            val first = frames.firstOrNull { bounds(it).outWidth > 0 }
                ?: throw IllegalStateException("No readable picture.")
            val size = bounds(first)
            val turned = rotation(first).let { it == 90f || it == 270f }
            val portrait =
                if (turned) size.outWidth > size.outHeight else size.outHeight > size.outWidth
            val long = shortSide * 16 / 9
            width = if (portrait) shortSide else long
            height = if (portrait) long else shortSide
        }
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height)
        format.setInteger(
            MediaFormat.KEY_COLOR_FORMAT,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
        )
        format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
        format.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        var muxer: MediaMuxer? = null
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            muxer = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val info = MediaCodec.BufferInfo()
            val pixels = IntArray(width * height)
            var track = -1
            var next = 0
            var written = 0
            var inputDone = false
            var outputDone = false
            while (!outputDone) {
                if (!inputDone) {
                    val index = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        var drawn = false
                        while (!drawn && next < frames.size) {
                            drawn = draw(frames[next++], bitmap)
                        }
                        val time = written * 1_000_000L / fps
                        if (drawn) {
                            bitmap.getPixels(pixels, 0, width, 0, 0, width, height)
                            fill(codec.getInputImage(index)!!, pixels, width, height)
                            codec.queueInputBuffer(index, 0, width * height * 3 / 2, time, 0)
                            written++
                        } else {
                            codec.queueInputBuffer(
                                index, 0, 0, time, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        }
                    }
                }
                val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                } else if (index >= 0) {
                    val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (!config && info.size > 0) {
                        muxer.writeSampleData(track, codec.getOutputBuffer(index)!!, info)
                    }
                    outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                    codec.releaseOutputBuffer(index, false)
                }
            }
            muxer.stop()
        } finally {
            bitmap.recycle()
            codec.release()
            muxer?.release()
        }
        return width to height
    }

    fun join(inputs: List<String>, output: String) {
        val muxer = MediaMuxer(output, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            var track = -1
            var offset = 0L
            val buffer = ByteBuffer.allocate(8 * 1024 * 1024)
            val info = MediaCodec.BufferInfo()
            for (input in inputs) {
                val extractor = MediaExtractor()
                try {
                    extractor.setDataSource(input)
                    val source = (0 until extractor.trackCount).first {
                        extractor.getTrackFormat(it)
                            .getString(MediaFormat.KEY_MIME)!!.startsWith("video/")
                    }
                    extractor.selectTrack(source)
                    if (track < 0) {
                        track = muxer.addTrack(extractor.getTrackFormat(source))
                        muxer.start()
                    }
                    var last = 0L
                    var count = 0
                    while (true) {
                        val size = extractor.readSampleData(buffer, 0)
                        if (size < 0) break
                        val key = extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
                        info.set(
                            0,
                            size,
                            offset + extractor.sampleTime,
                            if (key) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0,
                        )
                        muxer.writeSampleData(track, buffer, info)
                        last = maxOf(last, extractor.sampleTime)
                        count++
                        extractor.advance()
                    }
                    offset += last + if (count > 1) last / (count - 1) else 33_333L
                } finally {
                    extractor.release()
                }
            }
            muxer.stop()
        } finally {
            muxer.release()
        }
    }
}
