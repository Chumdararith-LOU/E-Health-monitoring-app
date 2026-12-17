# ML Kit text recognition mentions every script's recogniser. Only the Latin one is bundled
# (device screens show plain digits), so tell R8 the others are absent on purpose.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
