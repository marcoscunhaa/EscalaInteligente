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

  group('ScheduleEngine.validateExchangeStates', () {
    test('aceita troca em que as folgas se alternam entre os dois dias', () {
      // 1 = trabalha, 0 = folga. A trabalha e B folga no 1º dia; no 2º é o contrário.
      expect(
        ScheduleEngine.validateExchangeStates(aFirst: 1, bFirst: 0, aSecond: 0, bSecond: 1),
        isNull,
      );
      expect(
        ScheduleEngine.validateExchangeStates(aFirst: 0, bFirst: 1, aSecond: 1, bSecond: 0),
        isNull,
      );
    });

    test('recusa quando os dois têm o mesmo estado no primeiro dia', () {
      expect(
        ScheduleEngine.validateExchangeStates(aFirst: 1, bFirst: 1, aSecond: 0, bSecond: 1),
        isNotNull,
      );
    });

    test('recusa quando os dois têm o mesmo estado no segundo dia', () {
      expect(
        ScheduleEngine.validateExchangeStates(aFirst: 1, bFirst: 0, aSecond: 0, bSecond: 0),
        isNotNull,
      );
    });

    test('recusa quando a mesma pessoa folga nos dois dias (não é uma troca)', () {
      expect(
        ScheduleEngine.validateExchangeStates(aFirst: 1, bFirst: 0, aSecond: 1, bSecond: 0),
        isNotNull,
      );
    });
  });

  group('ScheduleEngine.weekKeepsFiveDays', () {
    test('semana completa exige exatamente cinco dias de trabalho', () {
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 5, storedDays: 7), isTrue);
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 4, storedDays: 7), isFalse);
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 6, storedDays: 7), isFalse);
    });

    test('semana parcial aceita no máximo cinco dias', () {
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 2, storedDays: 3), isTrue);
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 6, storedDays: 6), isFalse);
    });

    test('trocar apenas um dia quebra o 5×2 de quem entra e de quem sai', () {
      // Regressão: a troca antiga invertia um único dia, deixando A com 4 e B com 6.
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 4, storedDays: 7), isFalse);
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: 6, storedDays: 7), isFalse);
    });

    test('trocar dois dias na mesma semana mantém cinco dias para os dois', () {
      // A folga sáb/dom e B folga seg/ter. B assume o sábado de A e A assume a segunda de B.
      final a = {'seg', 'ter', 'qua', 'qui', 'sex'}..remove('seg');
      final b = {'qua', 'qui', 'sex', 'sab', 'dom'}..remove('sab');
      a.add('sab');
      b.add('seg');
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: a.length, storedDays: 7), isTrue);
      expect(ScheduleEngine.weekKeepsFiveDays(workedDays: b.length, storedDays: 7), isTrue);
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
}
