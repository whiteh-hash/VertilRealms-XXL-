# proguard-rules.pro — Fase 0: sin minificación (isMinifyEnabled=false).
# Cuando se active, conservar el paquete de plugins de Godot (reflexión JNI).
-keep class org.godotengine.godot.plugin.** { *; }
-keepclassmembers class com.unboundstudio.app.bridge.UnboundBridgePlugin { public *; }
