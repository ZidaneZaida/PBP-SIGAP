# Aturan keep ProGuard/R8 untuk SIGAP.
#
# R8 (minify diaktifkan pada build rilis) meng-obfuscate nama kelas. Plugin di
# bawah ini memakai refleksi / JNI / serialisasi yang mencari kelas atau field
# berdasarkan nama, sehingga tanpa aturan keep akan muncul ClassNotFoundException
# atau field null saat runtime. Aturan di sini menjaga nama yang mereka butuhkan
# sekaligus tetap membiarkan sisa aplikasi diperkecil.

# --- flutter_secure_storage (Android Keystore via refleksi) ---
-keep class com.it_nomads.fluttersecurestorage.** { *; }

# --- sqflite (menyentuh SQLite lewat JNI + nama method plugin) ---
-keep class com.tekartik.sqflite.** { *; }

# --- flutter_ble_peripheral (callback BLE via channel & nama kelas) ---
-keep class com.example.sigap.** { *; }

# --- camera & plugin turunannya (surface + callback native) ---
-keep class io.flutter.plugins.camera.** { *; }
-keep class androidx.camera.** { *; }
-dontwarn androidx.camera.**

# --- firebase_messaging & firebase_core (refleksi model pesan) ---
-keep class com.google.firebase.** { *; }
-keep class io.flutter.plugins.firebase.** { *; }
-dontwarn com.google.firebase.**

# --- permission_handler & geolocator (nama method channel) ---
-keep class com.baseflow.** { *; }

# --- tflite_flutter (TensorFlow Lite / LiteRT JNI & FFI) ---
-keep class org.tensorflow.lite.** { *; }
-keep class com.google.ai.edge.litert.** { *; }
-dontwarn org.tensorflow.lite.**
-dontwarn com.google.ai.edge.litert.**

# --- JSON model Dart lewat dart:convert tidak butuh aturan; tapi kelas
#     yang dipertahankan oleh Flutter engine (embedding) diberi jaring pengaman. ---
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Pertahankan nama method native yang dipanggil balik oleh Flutter engine.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# Abaikan peringatan R8 untuk kelas opsional yang tidak dipakai build ini.
-dontwarn org.jetbrains.annotations.**

# Deferred Components / Play Core: tidak dipakai SIGAP (aplikasi tunggal, bukan
# AAB berfitur modular). Kelas ini direferensikan Flutter engine tetapi tidak
# dibundel, sehingga R8 melaporkannya "missing". Aman diabaikan.
-dontwarn com.google.android.play.core.**
-dontwarn io.flutter.embedding.engine.deferredcomponents.**
