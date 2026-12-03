# Keep Phlo launcher plugin classes, @Command methods, and @InvokeArg models intact under R8
-keep class cloud.phlo.launcher.** { *; }
-keep class cloud.phlo.os.** { *; }
-keep @app.tauri.annotation.TauriPlugin class * { *; }
-keep @app.tauri.annotation.InvokeArg class * { *; }
-keepclassmembers class * {
    @app.tauri.annotation.Command *;
}
