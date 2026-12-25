import 'manifest.dart';

/// Why a listed file cannot be used.
enum DiscardReason {
  /// It was still being written.
  unclosed,

  /// Its size differs from the size recorded when it was closed.
  sizeMismatch,

  /// It has no content.
  empty,
}

/// What can be saved from a session.
class RecoveryPlan {
  RecoveryPlan._(this.manifest, this.discard, this.missing, this.unlisted);

  /// The session with only the usable files, in the order to join them.
  ///
  /// A session that was still recording is marked interrupted.
  final SessionManifest manifest;

  /// Damaged files that exist and may be deleted.
  final Map<String, DiscardReason> discard;

  /// Listed files that no longer exist.
  final List<String> missing;

  /// Files the manifest does not know about. Do not delete them blindly.
  final List<String> unlisted;

  /// The usable files in joining order.
  List<Segment> get usable => manifest.segments;

  /// Pictures contained in the usable files.
  int get usableShots => usable.fold(0, (sum, segment) => sum + segment.shots);
}

/// Compares [manifest] with [files], a map of file name to size in bytes.
RecoveryPlan planRecovery(SessionManifest manifest, Map<String, int> files) {
  final usable = <Segment>[];
  final discard = <String, DiscardReason>{};
  final missing = <String>[];
  for (final segment in manifest.segments) {
    final size = files[segment.name];
    if (size == null) {
      missing.add(segment.name);
    } else if (size <= 0) {
      discard[segment.name] = DiscardReason.empty;
    } else if (!segment.isClosed) {
      discard[segment.name] = DiscardReason.unclosed;
    } else if (size != segment.bytes) {
      discard[segment.name] = DiscardReason.sizeMismatch;
    } else {
      usable.add(segment);
    }
  }
  usable.sort((a, b) => a.firstShot.compareTo(b.firstShot));
  final listed = {for (final segment in manifest.segments) segment.name};
  return RecoveryPlan._(
    manifest.copyWith(
      state: manifest.state == SessionState.recording
          ? SessionState.interrupted
          : manifest.state,
      segments: usable,
    ),
    Map.unmodifiable(discard),
    List.unmodifiable(missing),
    List.unmodifiable(
        files.keys.where((name) => !listed.contains(name)).toList()..sort()),
  );
}
