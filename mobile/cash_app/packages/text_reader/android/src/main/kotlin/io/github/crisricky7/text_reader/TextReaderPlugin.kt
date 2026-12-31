package io.github.crisricky7.text_reader

import android.graphics.BitmapFactory
import android.media.ExifInterface
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.Executors

/** Reads the text in a photo with ML Kit, on the phone. */
class TextReaderPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "text_reader")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "read") return result.notImplemented()
        val path = call.argument<String>("path")!!
        // Opening a large photo takes long enough to freeze the screen.
        worker.execute {
            try {
                read(open(path), result)
            } catch (error: IOException) {
                main.post { result.error("read", error.message, null) }
            }
        }
    }

    private fun open(path: String): InputImage {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, options)
        // A photo of 50 megapixels may not fit in memory, and a quarter of them reads as well.
        options.inSampleSize = 1
        while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize > 4096) options.inSampleSize *= 2
        options.inJustDecodeBounds = false
        val photo = BitmapFactory.decodeFile(path, options) ?: throw IOException("It is not an image")
        // The file says how the phone was held.
        val degrees = when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 0)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
        return InputImage.fromBitmap(photo, degrees)
    }

    /** ML Kit gives its answer on the main thread, where Flutter expects it. */
    private fun read(image: InputImage, result: MethodChannel.Result) {
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        recognizer.process(image)
            .addOnSuccessListener { text ->
                result.success(
                    text.textBlocks.flatMap { it.lines }.mapNotNull { line ->
                        line.cornerPoints?.let { points ->
                            mapOf("text" to line.text, "corners" to points.flatMap { listOf(it.x, it.y) })
                        }
                    },
                )
            }
            .addOnFailureListener { result.error("read", it.message, null) }
            .addOnCompleteListener { recognizer.close() }
    }
}
