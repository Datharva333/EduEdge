# llama_flutter_android: its native code (jni_wrapper.cpp) calls Kotlin
# lambdas by name -- GetMethodID(callback, "invoke", ...) -- for model-load
# progress and generated tokens. R8 renames these in release builds, which
# crashes the app with NoSuchMethodError when the model loads.
-keep class kotlin.jvm.functions.** { *; }
-keep class com.write4me.llama_flutter_android.** { *; }
