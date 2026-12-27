package io.dejavu.reader

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.ColorSpace
import android.graphics.Rect
import android.media.ExifInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.IOException
import java.nio.ByteBuffer

/**
 * Decodes a few rows of a long picture. Dart falls back to decoding the whole
 * file when a call fails.
 */
internal fun registerImageRegionChannel(messenger: BinaryMessenger) {
    MethodChannel(
        messenger, "dejavu/image_region", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue()
    ).setMethodCallHandler { call, result ->
        if (call.method != "decode") {
            result.notImplemented()
            return@setMethodCallHandler
        }
        try {
            result.success(decodeRegion(call))
        } catch (error: Exception) {
            result.error("region_decode_failed", error.javaClass.simpleName, null)
        } catch (_: OutOfMemoryError) {
            result.error("region_out_of_memory", null, null)
        }
    }
}

private fun decodeRegion(call: MethodCall): Map<String, Any> {
    val path = requireNotNull(call.argument<String>("path"))
    val width = requireNotNull(call.argument<Int>("width"))
    val height = requireNotNull(call.argument<Int>("height"))
    val top = requireNotNull(call.argument<Int>("top"))
    val bottom = requireNotNull(call.argument<Int>("bottom"))
    val sample = requireNotNull(call.argument<Int>("sample"))
    require(top in 0 until bottom && bottom <= height && sample > 0)
    // Region decoding ignores EXIF rotation, which Flutter applies.
    require(isUpright(path))

    @Suppress("DEPRECATION") // The replacement needs API 31.
    val decoder = checkNotNull(BitmapRegionDecoder.newInstance(path, false))
    val bitmap = try {
        require(decoder.width == width && decoder.height == height)
        checkNotNull(decoder.decodeRegion(Rect(0, top, width, bottom), BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
        }))
    } finally {
        decoder.recycle()
    }
    try {
        // ARGB_8888 is stored as premultiplied RGBA bytes.
        check(bitmap.config == Bitmap.Config.ARGB_8888 && bitmap.rowBytes == bitmap.width * 4)
        val pixels = ByteBuffer.allocate(bitmap.byteCount)
        bitmap.copyPixelsToBuffer(pixels)
        return mapOf("rgba" to pixels.array(), "width" to bitmap.width, "height" to bitmap.height)
    } finally {
        bitmap.recycle()
    }
}

private fun isUpright(path: String): Boolean = try {
    when (ExifInterface(path).getAttributeInt(
        ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_UNDEFINED
    )) {
        ExifInterface.ORIENTATION_UNDEFINED, ExifInterface.ORIENTATION_NORMAL -> true
        else -> false
    }
} catch (_: IOException) {
    true // Formats without EXIF support carry no rotation.
}
