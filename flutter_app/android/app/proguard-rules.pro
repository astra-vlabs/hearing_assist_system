# ── Flutter engine ────────────────────────────────────────────────────────────
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.embedding.** { *; }

# ── Plugin registrant (auto-generated, must never be stripped) ─────────────
-keep class io.flutter.app.FlutterApplication { *; }
-keep class ** extends io.flutter.embedding.android.FlutterActivity { *; }
-keep class ** extends io.flutter.embedding.android.FlutterFragment { *; }

# ── sqflite ───────────────────────────────────────────────────────────────────
-keep class com.tekartik.sqflite.** { *; }

# ── vibration ─────────────────────────────────────────────────────────────────
-keep class com.benjaminabel.vibration.** { *; }

# ── share_plus ────────────────────────────────────────────────────────────────
-keep class dev.flutter.plugins.share.** { *; }

# ── url_launcher ──────────────────────────────────────────────────────────────
-keep class io.flutter.plugins.urllauncher.** { *; }

# ── path_provider ─────────────────────────────────────────────────────────────
-keep class io.flutter.plugins.pathprovider.** { *; }

# ── shared_preferences ────────────────────────────────────────────────────────
-keep class io.flutter.plugins.sharedpreferences.** { *; }

# ── Play Core split install (unused but referenced by Flutter engine) ──────────
-dontwarn com.google.android.play.core.**

# ── Suppress obsolete Java 8 target warnings ──────────────────────────────────
-dontwarn java.lang.invoke.**
