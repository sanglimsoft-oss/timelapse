import 'json.dart';

/// Battery drain while shooting, learned from measurements.
class BatteryModel {
  /// Creates a model; [percentPerHour] is null until something was measured.
  BatteryModel([this.percentPerHour]) {
    final rate = percentPerHour;
    if (rate != null && (!rate.isFinite || rate < 0)) {
      throw ArgumentError.value(rate, 'percentPerHour', 'Must not be negative');
    }
  }

  /// Reads the output of [toJson]. Unknown keys are ignored.
  factory BatteryModel.fromJson(Map<String, Object?> json) {
    checkVersion(json);
    return decoding(() =>
        BatteryModel(readField<num?>(json, 'percentPerHour')?.toDouble()));
  }

  /// Percent of the battery used in one hour.
  final double? percentPerHour;

  /// Adds a measurement of [percentUsed] over [elapsed].
  ///
  /// Longer measurements count more: one hour moves the rate halfway to the
  /// new value.
  BatteryModel measured(
      {required double percentUsed, required Duration elapsed}) {
    if (elapsed <= Duration.zero) {
      throw ArgumentError.value(elapsed, 'elapsed', 'Must be positive');
    }
    if (!percentUsed.isFinite || percentUsed < 0 || percentUsed > 100) {
      throw ArgumentError.value(percentUsed, 'percentUsed', 'Use 0 to 100');
    }
    final hours = elapsed.inMicroseconds / Duration.microsecondsPerHour;
    final rate = percentUsed / hours;
    final old = percentPerHour;
    if (old == null) return BatteryModel(rate);
    return BatteryModel(old + (rate - old) * hours / (hours + 1));
  }

  /// Percent needed to shoot for [time], or null without measurements.
  double? percentFor(Duration time) {
    final rate = percentPerHour;
    if (rate == null) return null;
    return rate * time.inMicroseconds / Duration.microsecondsPerHour;
  }

  /// Returns a copy with another rate.
  BatteryModel copyWith({double? percentPerHour}) =>
      BatteryModel(percentPerHour ?? this.percentPerHour);

  /// A JSON map.
  Map<String, Object?> toJson() =>
      {'version': 1, 'percentPerHour': percentPerHour};
}
