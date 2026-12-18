# The ML Kit bridge references optional scripts, but VitArca uses only Latin OCR.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class tech.softwareologists.vitarca.LlmNative { native <methods>; }
