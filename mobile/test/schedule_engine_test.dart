import 'package:flutter_test/flutter_test.dart';
import 'package:escala_inteligente/domain/schedule_engine.dart';

void main() {
  group('ScheduleEngine.sixDayViolation', () {
    test('permite cinco dias consecutivos', () {
      final result = ScheduleEngine.sixDayViolation([
        '2026-12-01','2026-12-02','2026-12-03','2026-12-04','2026-12-05'
      ]);
      expect(result, isNull);
    });

    test('identifica seis dias consecutivos', () {
      final result = ScheduleEngine.sixDayViolation([
        '2026-12-01','2026-12-02','2026-12-03','2026-12-04','2026-12-05','2026-12-06'
      ]);
      expect(result, DateTime(2026,12,6));
    });

    test('considera sequência que atravessa a virada do mês', () {
      final result = ScheduleEngine.sixDayViolation([
        '2026-11-28','2026-11-29','2026-11-30','2026-12-01','2026-12-02','2026-12-03'
      ]);
      expect(result, DateTime(2026,12,3));
    });
  });
}
