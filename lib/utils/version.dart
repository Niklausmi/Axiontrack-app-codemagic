// lib/utils/version.dart
//
// Single source of truth for the user-visible version string.
//
// The Settings screen used to hardcode "3.0.0" while pubspec.yaml said
// 4.1.0+5, so the app reported a version two majors behind the real one -
// useless when a user is describing a bug or following an update prompt.
// Kept in sync by hand with pubspec.yaml (Dart has no compile-time way to read
// it), which is why it lives in one place instead of being inlined in the UI.
// Remember to bump kAppBuildNumber whenever the build number in pubspec.yaml
// changes, otherwise the reported version drifts from the uploaded artifact.
const String kAppVersion = '4.1.0';
const int kAppBuildNumber = 7;
