# google_mlkit_text_recognition references the Chinese, Devanagari, Japanese
# and Korean recognisers but only the Latin one is bundled (the app uses
# Latin only), so R8 must not fail on the missing classes.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
