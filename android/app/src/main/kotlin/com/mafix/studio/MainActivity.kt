package com.mafix.studio

import android.content.ContentValues
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val MEDIA_CHANNEL = "com.mafix.studio/media_store"
    }

    private val mediaExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveVideoToGallery") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val sourcePath = call.argument<String>("path")
                if (sourcePath.isNullOrBlank()) {
                    result.error("INVALID_PATH", "A video file path is required.", null)
                    return@setMethodCallHandler
                }

                val source = File(sourcePath)
                if (!source.isFile || !source.canRead()) {
                    result.error("FILE_UNAVAILABLE", "The exported video cannot be read.", null)
                    return@setMethodCallHandler
                }

                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.error(
                        "ANDROID_VERSION_UNSUPPORTED",
                        "Saving directly to Gallery requires Android 10 or newer. The video remains in app storage.",
                        null
                    )
                    return@setMethodCallHandler
                }

                // Video files can be large. Copy off the Android UI thread so
                // Gallery saving does not freeze the editor or trigger an ANR.
                mediaExecutor.execute {
                    var destination: Uri? = null
                    try {
                        val displayName = "MAFIX_${System.currentTimeMillis()}.mp4"
                        val values = ContentValues().apply {
                            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                            put(MediaStore.MediaColumns.MIME_TYPE, "video/mp4")
                            put(
                                MediaStore.MediaColumns.RELATIVE_PATH,
                                "${Environment.DIRECTORY_MOVIES}/MAFIX Animation Studio"
                            )
                            put(MediaStore.MediaColumns.IS_PENDING, 1)
                        }

                        val uri = contentResolver.insert(
                            MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                            values
                        ) ?: throw IllegalStateException("Android could not create the Gallery entry.")
                        destination = uri

                        val output = contentResolver.openOutputStream(uri)
                            ?: throw IllegalStateException("Android could not open the Gallery file.")
                        output.use { target -> source.inputStream().use { input -> input.copyTo(target) } }

                        val completed = ContentValues().apply {
                            put(MediaStore.MediaColumns.IS_PENDING, 0)
                        }
                        contentResolver.update(uri, completed, null, null)
                        runOnUiThread { result.success(uri.toString()) }
                    } catch (error: Exception) {
                        destination?.let { contentResolver.delete(it, null, null) }
                        runOnUiThread {
                            result.error(
                                "GALLERY_SAVE_FAILED",
                                error.message ?: "Could not save video to Gallery.",
                                null
                            )
                        }
                    }
                }
            }
    }

    override fun onDestroy() {
        mediaExecutor.shutdown()
        super.onDestroy()
    }
}
