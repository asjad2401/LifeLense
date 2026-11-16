package com.blindassist.app

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.graphics.Bitmap
import androidx.exifinterface.media.ExifInterface
import com.googlecode.tesseract.android.TessBaseAPI
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Offline Urdu text recognition with Tesseract (tessdata_fast "urd" model,
 * bundled as a Flutter asset). ML Kit has no Arabic-script recognizer, so
 * this is what lets the reader handle Urdu signs, letters and books.
 */
class UrduOcr(private val context: Context, messenger: BinaryMessenger) {

    private val worker = Executors.newSingleThreadExecutor()
    private var api: TessBaseAPI? = null

    init {
        MethodChannel(messenger, "vision_assist/ocr").setMethodCallHandler { call, result ->
            when (call.method) {
                "urdu" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("bad_args", "path required", null)
                        return@setMethodCallHandler
                    }
                    worker.execute {
                        try {
                            val text = recognize(path)
                            postSuccess(result, text)
                        } catch (e: Throwable) {
                            postError(result, e.message ?: e.toString())
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        android.os.Handler(android.os.Looper.getMainLooper()).post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, msg: String) {
        android.os.Handler(android.os.Looper.getMainLooper()).post { result.error("ocr_failed", msg, null) }
    }

    /** Copies the bundled traineddata out of the APK once. */
    private fun ensureData(): File {
        val root = File(context.filesDir, "tess")
        val dir = File(root, "tessdata")
        val target = File(dir, "urd.traineddata")
        if (!target.exists() || target.length() == 0L) {
            dir.mkdirs()
            val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/tessdata/urd.traineddata")
            context.assets.open(key).use { input -> target.outputStream().use { input.copyTo(it) } }
        }
        return root
    }

    private fun engine(): TessBaseAPI {
        api?.let { return it }
        val root = ensureData()
        val t = TessBaseAPI()
        if (!t.init(root.absolutePath, "urd", TessBaseAPI.OEM_LSTM_ONLY)) {
            t.recycle()
            throw IllegalStateException("Tesseract init failed")
        }
        t.pageSegMode = TessBaseAPI.PageSegMode.PSM_AUTO
        api = t
        return t
    }

    private fun loadBitmap(path: String): Bitmap {
        // Downscale big photos: Tesseract is slow on 12 MP images and does
        // not need more than about 1800 px on the long side.
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 2000) sample *= 2
        val bmp = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: throw IllegalArgumentException("cannot decode image")
        val rotation = try {
            when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } catch (e: Exception) {
            0f
        }
        if (rotation == 0f) return bmp
        val m = Matrix().apply { postRotate(rotation) }
        return Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
    }

    private fun recognize(path: String): String {
        val bmp = loadBitmap(path)
        val t = engine()
        t.setImage(bmp)
        val text = t.utF8Text ?: ""
        t.clear()
        bmp.recycle()
        return text
    }
}
