# ML Kit creates some of its classes by their name. Its own rules keep those classes, but since version 9 of the Android
# Gradle plugin that does not keep their constructor, and without it a release build closes when it reads a photo:
# https://developer.android.com/build/releases/agp-9-0-0-release-notes#behavior-changes
-keepclassmembers class com.google.** { <init>(); }
