import 'package:test/test.dart';
import 'package:timelapse_core/timelapse_core.dart';

void main() {
  const normal = WarningLevel.normal,
      caution = WarningLevel.caution,
      stop = WarningLevel.stop;

  test('holds a level until the value recovers past the margin', () {
    final limit = LowLimit(caution: 20, stop: 5, margin: 3);
    var level = normal;
    final seen = <WarningLevel>[];
    for (final value in [21, 20, 22, 23, 5, 7, 8, 30]) {
      seen.add(level = limit.evaluate(value, level));
    }
    expect(
        seen, [normal, caution, caution, normal, stop, stop, caution, normal]);
  });

  test('combines readings and ignores the battery while charging', () {
    final rules = WarningRules();
    final state = rules.evaluate(
        freeBytes: 500000000,
        batteryPercent: 3,
        thermal: ThermalStatus.nominal);
    expect(
        (state.storage, state.battery, state.overall), (caution, stop, stop));
    final charging = rules.evaluate(
        freeBytes: 2000000000,
        batteryPercent: 3,
        thermal: ThermalStatus.nominal,
        charging: true,
        previous: state);
    expect(charging.overall, normal);
  });

  test('cools down one level at a time', () {
    final rules = WarningRules();
    var state = const WarningState();
    final seen = <WarningLevel>[];
    for (final status in [
      ThermalStatus.fair,
      ThermalStatus.critical,
      ThermalStatus.serious,
      ThermalStatus.fair,
      ThermalStatus.nominal,
    ]) {
      state = rules.evaluate(
          freeBytes: 2000000000,
          batteryPercent: 80,
          thermal: status,
          previous: state);
      seen.add(state.thermal);
    }
    expect(seen, [normal, stop, stop, caution, normal]);
    expect(state.copyWith(storage: caution).overall, caution);
  });

  test('rejects impossible limits and readings', () {
    expect(() => LowLimit(caution: 1, stop: 2, margin: 0), throwsArgumentError);
    expect(
        () => WarningRules().evaluate(
            freeBytes: -1, batteryPercent: 50, thermal: ThermalStatus.fair),
        throwsRangeError);
  });
}
