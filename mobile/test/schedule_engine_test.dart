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
  group('ScheduleEngine.respectsMinimumStaffing', () {
    test('bloqueia uma segunda folga quando só pode haver uma por dia', () {
      expect(
        ScheduleEngine.respectsMinimumStaffing({2}, [0, 0, 1, 0, 0, 0, 0], 1, {0, 1, 2, 3, 4, 5, 6}),
        isFalse,
      );
    });

    test('permite a primeira folga quando ainda há capacidade', () {
      expect(
        ScheduleEngine.respectsMinimumStaffing({2}, [0, 0, 0, 0, 0, 0, 0], 1, {0, 1, 2, 3, 4, 5, 6}),
        isTrue,
      );
    });

    test('não aplica mínimo de equipe em dia em que a loja está fechada', () {
      expect(
        ScheduleEngine.respectsMinimumStaffing({6}, [0, 0, 0, 0, 0, 0, 2], 1, {0, 1, 2, 3, 4, 5}),
        isTrue,
      );
    });
  });

  group('ScheduleEngine.effectiveShift', () {
    test('completa 42 horas reduzindo o intervalo de almoço quando possível', () {
      final shift = ScheduleEngine.effectiveShift({
        'shift1_start': '08:00',
        'shift1_end': '12:00',
        'shift2_start': '15:00',
        'shift2_end': '19:00',
        'target_hours': 42,
      });
      expect(shift['start2'], '14:36');
      expect(shift['end2'], '19:00');
      expect(shift['daily_minutes'], 504);
      expect(shift['weekly_minutes'], 2520);
      expect(shift['lunch_reduction'], 24);
    });

    test('mantém 40 horas quando a jornada-base já soma oito horas por dia', () {
      final shift = ScheduleEngine.effectiveShift({
        'shift1_start': '08:00',
        'shift1_end': '12:00',
        'shift2_start': '15:00',
        'shift2_end': '19:00',
        'target_hours': 40,
      });
      expect(shift['start2'], '15:00');
      expect(shift['end2'], '19:00');
      expect(shift['daily_minutes'], 480);
      expect(shift['weekly_minutes'], 2400);
      expect(shift['adjustment_minutes'], 0);
    });

    test('completa a meta estendendo a saída em turno contínuo', () {
      final shift = ScheduleEngine.effectiveShift({
        'shift1_start': '08:00',
        'shift1_end': '16:00',
        'shift2_start': null,
        'shift2_end': null,
        'target_hours': 42,
      });
      expect(shift['end1'], '16:24');
      expect(shift['daily_minutes'], 504);
    });
  });

  group('Período mensal', () {
    test('14/12/2026 termina em 13/01/2027 (31 dias)', () {
      final start = ScheduleEngine.defaultPlanStart;
      expect(start.weekday, DateTime.monday);
      expect(ScheduleEngine.iso(ScheduleEngine.periodEnd(start)), '2027-01-13');
      final days = ScheduleEngine.periodDays(start);
      expect(days.length, 31);
      expect(ScheduleEngine.iso(days.first), '2026-12-14');
      expect(ScheduleEngine.iso(days.last), '2027-01-13');
    });
  });
  group('Horário reduzido por dia', () {
    final emp = {
      'shift1_start': '08:00', 'shift1_end': '12:00',
      'shift2_start': '14:00', 'shift2_end': '18:00',
      'target_hours': 42,
    };
    final rules = ScheduleEngine.parseDayRules(
        ScheduleEngine.encodeDayRules({6: const DayRule(start: '08:00', end: '12:00')}));

    test('ida e volta do JSON', () {
      expect(rules[6]!.reduced, isTrue);
      expect(rules[6]!.minutes, 240);
      expect(ScheduleEngine.parseDayRules(null), isEmpty);
    });

    test('domingo de 4h: os outros 4 dias absorvem o resto de 42h', () {
      // Semana 14-20/12/2026 completa: 4 dias normais + domingo (20/12).
      final minutes = ScheduleEngine.workedMinutes(
          emp, ['2026-12-14', '2026-12-15', '2026-12-16', '2026-12-17', '2026-12-20'], rules,
          lastDate: DateTime(2027, 1, 13));
      expect(minutes['2026-12-20'], 240);
      expect(minutes['2026-12-14'], (2520 - 240) ~/ 4);
      expect(minutes.values.fold<int>(0, (a, b) => a + b), 2520);
    });

    test('sem regra especial usa a jornada padrão', () {
      final minutes = ScheduleEngine.workedMinutes(
          emp, ['2026-12-14', '2026-12-15'], const {}, lastDate: DateTime(2027, 1, 13));
      expect(minutes['2026-12-14'], 504);
    });
  });
}
