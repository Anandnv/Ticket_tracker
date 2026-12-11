# Build status

This workspace did not have Flutter or Dart installed, so the Android project wrapper could not be generated here and `flutter test` could not be executed. The supplied files are the Dart app prototype and its tests, not a signed APK.

Before use, have a Flutter developer generate the Android wrapper, run dependency resolution and tests, then configure Firebase Authentication/Firestore and Android notifications. The first thing to validate with the team is the route output and default travel-date suggestions against actual train bookings.
