import 'dart:math';

/// How serious a condition is, in rising order.
enum WarningLevel {
  /// Keep shooting.
  normal,

  /// Tell the user.
  caution,

  /// End the session now.
  stop,
}

/// Device temperature as reported by the system.
enum ThermalStatus {
  /// Cool.
  nominal,

  /// Slightly warm.
  fair,

  /// Hot.
  serious,

  /// Too hot to continue.
  critical,
}

/// Limits for a value where less is worse.
class LowLimit {
  /// Warns at [caution] or below and stops at [stop] or below.
  ///
  /// A level is left only after the value rises [margin] above its limit,
  /// which keeps warnings from flickering.
  LowLimit({required this.caution, required this.stop, required this.margin}) {
    if (stop < 0 || caution < stop || margin < 0) {
      throw ArgumentError('Need 0 <= stop <= caution and margin >= 0.');
    }
  }

  /// Limit of the caution level.
  final int caution;

  /// Limit of the stop level.
  final int stop;

  /// Recovery needed to leave a level.
  final int margin;

  /// The level for [value] when the level so far was [previous].
  WarningLevel evaluate(int value, WarningLevel previous) {
    if (value <= stop ||
        previous == WarningLevel.stop && value < stop + margin) {
      return WarningLevel.stop;
    }
    if (value <= caution ||
        previous != WarningLevel.normal && value < caution + margin) {
      return WarningLevel.caution;
    }
    return WarningLevel.normal;
  }
}

/// The level of each monitored condition.
class WarningState {
  /// Creates a state; the default is all normal.
  const WarningState({
    this.storage = WarningLevel.normal,
    this.battery = WarningLevel.normal,
    this.thermal = WarningLevel.normal,
  });

  /// Free space.
  final WarningLevel storage;

  /// Battery charge.
  final WarningLevel battery;

  /// Temperature.
  final WarningLevel thermal;

  /// The most serious of the three.
  WarningLevel get overall => WarningLevel
      .values[max(storage.index, max(battery.index, thermal.index))];

  /// Returns a copy with the given fields replaced.
  WarningState copyWith({
    WarningLevel? storage,
    WarningLevel? battery,
    WarningLevel? thermal,
  }) =>
      WarningState(
        storage: storage ?? this.storage,
        battery: battery ?? this.battery,
        thermal: thermal ?? this.thermal,
      );
}

/// Judges device readings while shooting.
class WarningRules {
  /// Creates rules; storage limits are bytes, battery limits percent.
  WarningRules({LowLimit? storage, LowLimit? battery})
      : storage = storage ??
            LowLimit(caution: 1000000000, stop: 300000000, margin: 100000000),
        battery = battery ?? LowLimit(caution: 20, stop: 5, margin: 3);

  /// Free space limits.
  final LowLimit storage;

  /// Battery limits.
  final LowLimit battery;

  /// The new state. A charging battery never warns.
  WarningState evaluate({
    required int freeBytes,
    required int batteryPercent,
    required ThermalStatus thermal,
    bool charging = false,
    WarningState previous = const WarningState(),
  }) {
    RangeError.checkNotNegative(freeBytes, 'freeBytes');
    RangeError.checkValueInInterval(batteryPercent, 0, 100, 'batteryPercent');
    return WarningState(
      storage: storage.evaluate(freeBytes, previous.storage),
      battery: charging
          ? WarningLevel.normal
          : battery.evaluate(batteryPercent, previous.battery),
      thermal: _thermalLevel(thermal, previous.thermal),
    );
  }

  // One step of cooling is not enough to leave a level.
  WarningLevel _thermalLevel(ThermalStatus status, WarningLevel previous) =>
      switch (status) {
        ThermalStatus.critical => WarningLevel.stop,
        ThermalStatus.serious => previous == WarningLevel.stop
            ? WarningLevel.stop
            : WarningLevel.caution,
        ThermalStatus.fair => previous == WarningLevel.normal
            ? WarningLevel.normal
            : WarningLevel.caution,
        ThermalStatus.nominal => WarningLevel.normal,
      };
}
