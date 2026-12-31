package nl.kefke.velletje

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pending: Intent? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Scherm blijft aan: tijdens een pauze ben je papier aan het scheuren.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (savedInstanceState == null) pending = intent
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "velletje/files").also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "take") return@setMethodCallHandler result.notImplemented()
                val i = pending
                pending = null
                thread {
                    val files = i?.let(::copy) ?: emptyList()
                    runOnUiThread { result.success(files) }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        thread {
            val files = copy(intent)
            if (files.isNotEmpty()) runOnUiThread { channel?.invokeMethod("open", files) }
        }
    }

    @Suppress("DEPRECATION")
    private fun uris(i: Intent): List<Uri> = when (i.action) {
        Intent.ACTION_VIEW -> listOfNotNull(i.data)
        Intent.ACTION_SEND -> listOfNotNull(
            if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else i.getParcelableExtra(Intent.EXTRA_STREAM)
        )
        Intent.ACTION_SEND_MULTIPLE -> (
            if (Build.VERSION.SDK_INT >= 33) i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else i.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
        ) ?: emptyList()
        else -> emptyList()
    }

    /** Kopieert gedeelde bestanden naar de tijdelijke map van de app. */
    private fun copy(i: Intent): List<String> {
        val dir = File(cacheDir, "gedeeld").apply { mkdirs() }
        val out = uris(i).filter { it.scheme == "content" }.mapIndexedNotNull { n, uri ->
            try {
                var name = "bestand"
                contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) name = it.getString(0) ?: name
                }
                val folder = File(dir, "${System.currentTimeMillis()}-$n").apply { mkdirs() }
                val file = File(folder, File(name).name)
                contentResolver.openInputStream(uri)!!.use { input -> file.outputStream().use { input.copyTo(it) } }
                file.path
            } catch (_: Exception) {
                null
            }
        }
        if (out.isEmpty() && i.action == Intent.ACTION_SEND) {
            val text = i.getStringExtra(Intent.EXTRA_TEXT) ?: return out
            return listOf(File(dir, "tekst-${System.currentTimeMillis()}.txt").apply { writeText(text) }.path)
        }
        return out
    }
}
