/// User-presentable failure categories shared by all features.
///
/// Repositories translate platform exceptions into an [AppFailure] so the UI
/// can show an actionable message without inspecting raw exceptions.
sealed class AppFailure implements Exception {
  const AppFailure(this.message);

  /// Short, user-facing explanation. Must not contain file paths or secrets.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

class PermissionFailure extends AppFailure {
  const PermissionFailure([
    super.message = 'Access to this location is needed.',
  ]);
}

class NotFoundFailure extends AppFailure {
  const NotFoundFailure([super.message = 'The file was moved or deleted.']);
}

class UnsupportedFailure extends AppFailure {
  const UnsupportedFailure([super.message = "This format isn't supported."]);
}

class StorageFailure extends AppFailure {
  const StorageFailure([super.message = 'There is not enough storage space.']);
}

class UnexpectedFailure extends AppFailure {
  const UnexpectedFailure([super.message = 'Something went wrong. Try again.']);
}
