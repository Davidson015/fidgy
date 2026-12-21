import 'package:fidgy/application/domain/game_config.dart';
import 'package:fidgy/application/domain/practice_layout_settings.dart';
import 'package:fidgy/application/domain/session_record.dart';
import 'package:fidgy/application/ui/views/game_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('compact circles fit small and large viewports without overlap', () {
    for (final size in [
      const Size(320, 180),
      const Size(640, 320),
      const Size(1400, 760),
      const Size(1973, 1070)
    ]) {
      for (final hand in Hand.values) {
        for (final scale in [.7, 1.0, 1.3, 2.0]) {
          final layout = FingerCanvasLayout(size, hand, practiceSize: scale);
          final radius = layout.diameter / 2;
          for (final finger in Finger.values) {
            final point = layout.center(finger);
            expect(point.dx - radius, greaterThanOrEqualTo(0));
            expect(point.dy - radius, greaterThanOrEqualTo(0));
            expect(point.dx + radius, lessThanOrEqualTo(size.width));
            expect(point.dy + radius, lessThanOrEqualTo(size.height));
            expect(layout.regionAt(point), finger);
            for (final other in Finger.values.where((f) => f != finger)) {
              expect((point - layout.center(other)).distance,
                  greaterThan(layout.diameter));
            }
          }
        }
      }
    }
  });
  test('wide displays cap spread and mirror regions with matching geometry',
      () {
    final right = FingerCanvasLayout(const Size(1973, 1070), Hand.right);
    final left = FingerCanvasLayout(const Size(1973, 1070), Hand.left);
    expect(right.practiceWidth, 540);
    expect(
        (right.center(Finger.values.last) - right.center(Finger.values.first))
            .dx,
        closeTo(410.4, .00001));
    final larger = FingerCanvasLayout(const Size(1973, 1070), Hand.right,
        practiceSize: 1.2);
    expect(larger.practiceWidth, 648);
    for (final finger in Finger.values) {
      expect(right.center(finger).dx + left.center(finger).dx,
          closeTo(1973, .00001));
      expect(right.geometry(finger).width, right.diameter);
      expect(right.geometry(finger).centerX, right.center(finger).dx);
    }
  });
  test('practice preference is saved and restored independently of sessions',
      () async {
    SharedPreferences.setMockInitialValues({});
    await PracticeLayoutSettings().save(1.2);
    final restored = PracticeLayoutSettings();
    await restored.load();
    expect(restored.practiceSize, 1.2);
    expect(() => restored.save(double.nan), throwsArgumentError);
    expect(() => restored.save(.6), throwsArgumentError);
    await restored.save(2);
    final maximum = PracticeLayoutSettings();
    await maximum.load();
    expect(maximum.practiceSize, 2);
  });
  test(
      'invalid preference defaults safely and old session config remains readable',
      () async {
    SharedPreferences.setMockInitialValues(
        {PracticeLayoutSettings.storageKey: 4.0});
    final settings = PracticeLayoutSettings();
    await settings.load();
    expect(settings.practiceSize, 1);
    final old = SessionConfiguration(
            hand: 'right',
            difficulty: 'easy',
            level: 1,
            seed: 10,
            timeLimitMs: 360000,
            maximumHits: 25,
            passHits: 15,
            initialLives: 5)
        .toJson()
      ..remove('practiceSize');
    expect(SessionConfiguration.fromJson(old).practiceSize, 1);
    old['practiceSize'] = 1.2;
    old['layoutVersion'] = 'five-regions-compact-v2';
    final current = SessionConfiguration.fromJson(old);
    expect(current.toJson()['practiceSize'], 1.2);
    expect(current.layoutVersion, 'five-regions-compact-v2');
  });
}
