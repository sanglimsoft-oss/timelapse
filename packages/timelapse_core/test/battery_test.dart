import 'package:test/test.dart';
import 'package:timelapse_core/timelapse_core.dart';

const hour = Duration(hours: 1);

void main() {
  test('learns the drain rate', () {
    final first = BatteryModel()
        .measured(percentUsed: 5, elapsed: const Duration(minutes: 30));
    expect(first.percentPerHour, 10);
    // One hour at 20 moves 10 halfway.
    final second = first.measured(percentUsed: 20, elapsed: hour);
    expect(second.percentPerHour, 15);
    expect(second.percentFor(hour * 2), 30);
  });

  test('knows nothing before measuring', () {
    expect(BatteryModel().percentFor(hour), isNull);
    expect(
        BatteryModel.fromJson(BatteryModel().toJson()).percentPerHour, isNull);
  });

  test('round trips and rejects bad values', () {
    final model = BatteryModel(12.5);
    expect(BatteryModel.fromJson(model.toJson()).percentPerHour, 12.5);
    expect(model.copyWith().percentPerHour, 12.5);
    expect(() => BatteryModel(-1), throwsArgumentError);
    expect(() => model.measured(percentUsed: 1, elapsed: Duration.zero),
        throwsArgumentError);
    expect(() => model.measured(percentUsed: 101, elapsed: hour),
        throwsArgumentError);
    expect(() => BatteryModel.fromJson({'version': 1, 'percentPerHour': 'x'}),
        throwsFormatException);
  });
}
