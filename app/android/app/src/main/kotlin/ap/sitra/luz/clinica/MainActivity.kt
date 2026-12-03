package ap.sitra.luz.clinica

import android.content.ContentValues
import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val previous = manager.getNotificationChannel("sitra_avisos")
            // Android no permite cambiar el sonido de un canal ya creado.
            // Versionar una vez el canal permite adoptar el tono sin borrar datos.
            val channel = NotificationChannel("sitra_avisos_mensaje_v2", "Mensajes de SITRA-Luz",
                previous?.importance ?: NotificationManager.IMPORTANCE_HIGH)
            channel.description = "Avisos con tono breve de mensaje y vibración corta"
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            // Referencia explícita para conservar el tono en APK release.
            // La URI por nombre se mantiene estable al actualizar la aplicación.
            val soundName = resources.getResourceEntryName(R.raw.sitra_mensaje)
            val ownSound = Uri.parse("android.resource://$packageName/raw/$soundName")
            // Conservar una selección explícita del usuario en Ajustes de Android.
            val sound = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && previous?.hasUserSetSound() == true)
                previous.sound else ownSound
            channel.setSound(sound, attributes)
            channel.enableVibration(true)
            channel.vibrationPattern = longArrayOf(0, 60)
            manager.createNotificationChannel(channel)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { splash ->
                splash.animate().alpha(0f).setDuration(220L)
                    .withEndAction { splash.remove() }.start()
            }
        }
    }

    private val CHANNEL = "ap.sitra.luz.clinica/galeria"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "guardarImagenEnGaleria") {
                    val filePath = call.argument<String>("filePath")
                    val fileName = call.argument<String>("fileName")
                        ?: "SITRA_LUZ_${System.currentTimeMillis()}.jpg"
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "Ruta de imagen vacía", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val savedUri = guardarEnMediaStore(filePath, fileName)
                        result.success(savedUri)
                    } catch (e: Exception) {
                        result.error("SAVE_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun guardarEnMediaStore(filePath: String, fileName: String): String {
        val sourceFile = File(filePath)
        if (!sourceFile.exists()) {
            throw IllegalArgumentException("El archivo de origen no existe: $filePath")
        }
        val resolver = applicationContext.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(
                    MediaStore.Images.Media.RELATIVE_PATH,
                    Environment.DIRECTORY_PICTURES + "/SITRA_Luz"
                )
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
        }
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("No se pudo crear registro en MediaStore")
        resolver.openOutputStream(uri)?.use { outStream ->
            FileInputStream(sourceFile).use { inStream ->
                inStream.copyTo(outStream)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        }
        return uri.toString()
    }
}

