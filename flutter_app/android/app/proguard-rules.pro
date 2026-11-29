# ONNX Runtime (the hold model, ADR 0003): its JNI code finds these classes,
# their fields and methods by name at run time. Stripped, the first model
# run aborts with "JNI DETECTED ERROR ... java_class == null".
-keep class ai.onnxruntime.** { *; }
