package io.github.crisricky7.text_reader

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** Reads the text in a photo with ML Kit, on the phone. */
class TextReaderPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "text_reader")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "read") return result.notImplemented()
        val photo = Uri.fromFile(File(call.argument<String>("path")!!))
        // Opening a large photo takes long enough to freeze the screen.
        worker.execute {
            try {
                // The file says how the phone was held, and this turns the photo accordingly.
                read(InputImage.fromFilePath(context, photo), result)
            } catch (error: IOException) {
                main.post { result.error("read", error.message, null) }
            }
        }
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
