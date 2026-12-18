/// What this build was made from, passed in by the build workflows
/// (`ios.yml`, `android.yml`, `windows.yml`) as dart-defines. A local build
/// (`flutter run`) passes none, so every value is empty there.
library;

/// The `pubspec.yaml` version, e.g. `0.0.3+4`.
const String appVersion = String.fromEnvironment('APP_VERSION');

/// The full hash of the commit the build was made from.
const String gitCommit = String.fromEnvironment('GIT_COMMIT');

/// When that commit was made, ISO 8601 with its offset (`git log %cI`).
const String gitCommitDate = String.fromEnvironment('GIT_COMMIT_DATE');

/// The commit's short hash, or null for a local build.
String? get shortCommit => gitCommit.isEmpty
    ? null
    : gitCommit.substring(0, gitCommit.length.clamp(0, 7));

/// When the commit was made, in local time, or null when unknown.
DateTime? get commitDate => DateTime.tryParse(gitCommitDate)?.toLocal();
