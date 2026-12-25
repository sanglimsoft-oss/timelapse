import 'json.dart';

/// Whether a session is running, complete or was cut off.
enum SessionState {
  /// Pictures are being taken.
  recording,

  /// Ended normally; nothing changes any more.
  finished,

  /// Stopped without finishing; it can be resumed or finished.
  interrupted,
}

/// When to close the current file and start the next.
class SegmentPolicy {
  /// Closes a file after [maxShots] or [maxDuration], whichever comes first.
  SegmentPolicy(
      {this.maxShots = 300, this.maxDuration = const Duration(minutes: 5)}) {
    if (maxShots < 1 || maxDuration <= Duration.zero) {
      throw ArgumentError('Segment limits must be positive.');
    }
  }

  /// Most pictures in one file.
  final int maxShots;

  /// Longest time a file stays open.
  final Duration maxDuration;

  /// Whether a file with [shots] pictures open for [openFor] should close.
  ///
  /// An empty file is never closed.
  bool shouldClose(int shots, Duration openFor) =>
      shots > 0 && (shots >= maxShots || openFor >= maxDuration);
}

/// One video file of a session.
class Segment {
  /// Creates a segment; [bytes] is null while the file is open.
  Segment(
      {required this.name,
      required this.firstShot,
      this.shots = 0,
      this.bytes}) {
    // Names come back from disk and are used to open or delete files.
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains(r'\')) {
      throw ArgumentError.value(name, 'name', 'Must be a plain file name');
    }
    RangeError.checkNotNegative(firstShot, 'firstShot');
    RangeError.checkNotNegative(shots, 'shots');
    if (bytes != null) RangeError.checkNotNegative(bytes!, 'bytes');
  }

  factory Segment._fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Invalid segment.');
    return Segment(
      name: readField<String>(json, 'name'),
      firstShot: readField<int>(json, 'firstShot'),
      shots: readField<int>(json, 'shots'),
      bytes: readField<int?>(json, 'bytes'),
    );
  }

  /// File name without a directory.
  final String name;

  /// Index of the first picture in this file.
  final int firstShot;

  /// Pictures in the file; known once it is closed.
  final int shots;

  /// Size recorded when the file was closed.
  final int? bytes;

  /// Whether the file was completed.
  bool get isClosed => bytes != null;

  Map<String, Object?> _toJson() =>
      {'name': name, 'firstShot': firstShot, 'shots': shots, 'bytes': bytes};
}

/// The list of files of one session, saved after every change.
class SessionManifest {
  /// Creates a manifest; at most the last segment may be open.
  SessionManifest({
    required this.id,
    required DateTime createdAt,
    this.state = SessionState.recording,
    List<Segment> segments = const [],
  })  : createdAt = createdAt.toUtc(),
        segments = List.unmodifiable(segments) {
    final names = <String>{};
    for (var i = 0; i < this.segments.length; i++) {
      final segment = this.segments[i];
      if (!names.add(segment.name)) {
        throw ArgumentError('Duplicate segment "${segment.name}".');
      }
      if (!segment.isClosed && i != this.segments.length - 1) {
        throw ArgumentError('Only the last segment may be open.');
      }
    }
    if (state == SessionState.finished && openSegment != null) {
      throw ArgumentError('A finished session has no open segment.');
    }
  }

  /// Reads the output of [toJson]. Unknown keys are ignored.
  factory SessionManifest.fromJson(Map<String, Object?> json) {
    checkVersion(json);
    return decoding(() => SessionManifest(
          id: readField<String>(json, 'id'),
          createdAt: readTime(json, 'createdAt'),
          state: SessionState.values.asNameMap()[json['state']] ??
              (throw const FormatException('Unknown state.')),
          segments: [
            for (final item in readField<List<Object?>>(json, 'segments'))
              Segment._fromJson(item),
          ],
        ));
  }

  /// Identifier chosen by the app.
  final String id;

  /// When the session began, in UTC.
  final DateTime createdAt;

  /// Current state.
  final SessionState state;

  /// Files in shooting order.
  final List<Segment> segments;

  /// The file being written, or null.
  Segment? get openSegment =>
      segments.isEmpty || segments.last.isClosed ? null : segments.last;

  /// Starts a new file whose first picture is [firstShot].
  SessionManifest startSegment(String name, {required int firstShot}) {
    _require(state == SessionState.recording && openSegment == null,
        'start a segment');
    return copyWith(segments: [
      ...segments,
      Segment(name: name, firstShot: firstShot),
    ]);
  }

  /// Records that the open file was completed.
  SessionManifest closeSegment({required int shots, required int bytes}) {
    final open = openSegment;
    if (state != SessionState.recording || open == null) {
      throw StateError('Cannot close a segment in this state.');
    }
    return copyWith(segments: [
      ...segments.take(segments.length - 1),
      Segment(
          name: open.name,
          firstShot: open.firstShot,
          shots: shots,
          bytes: bytes),
    ]);
  }

  /// Ends the session. The open file must be closed or recovered first.
  SessionManifest finish() {
    _require(state != SessionState.finished && openSegment == null, 'finish');
    return copyWith(state: SessionState.finished);
  }

  /// Marks a running session as cut off.
  SessionManifest interrupt() {
    _require(state == SessionState.recording, 'interrupt');
    return copyWith(state: SessionState.interrupted);
  }

  /// Continues an interrupted session, dropping a file left open.
  SessionManifest resume() {
    _require(state == SessionState.interrupted, 'resume');
    return copyWith(
      state: SessionState.recording,
      segments: [...segments.where((segment) => segment.isClosed)],
    );
  }

  /// Returns a copy with the given fields replaced.
  SessionManifest copyWith({SessionState? state, List<Segment>? segments}) =>
      SessionManifest(
        id: id,
        createdAt: createdAt,
        state: state ?? this.state,
        segments: segments ?? this.segments,
      );

  /// A JSON map.
  Map<String, Object?> toJson() => {
        'version': 1,
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'state': state.name,
        'segments': [for (final segment in segments) segment._toJson()],
      };

  void _require(bool allowed, String action) {
    if (!allowed) throw StateError('Cannot $action in state ${state.name}.');
  }
}
