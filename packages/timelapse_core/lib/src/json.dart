/// Returns `json[key]` as [T] or throws a [FormatException].
T readField<T>(Map<Object?, Object?> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw FormatException('Missing or invalid "$key".');
}

/// Rejects documents that are not version 1.
void checkVersion(Map<String, Object?> json) {
  if (json['version'] != 1) {
    throw const FormatException('Unsupported version.');
  }
}

/// Runs [build], reporting rejected values as broken data.
T decoding<T>(T Function() build) {
  try {
    return build();
  } on ArgumentError catch (error) {
    throw FormatException('Invalid data: $error');
  }
}

/// Reads an ISO 8601 UTC time.
DateTime readTime(Map<Object?, Object?> json, String key) {
  final time = DateTime.tryParse(readField<String>(json, key));
  if (time == null || !time.isUtc) {
    throw FormatException('"$key" is not a UTC time.');
  }
  return time;
}
