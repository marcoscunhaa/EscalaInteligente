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

  group('Mínimo por equipe', () {
    test('usa o valor da equipe quando existe', () {
      expect(ScheduleEngine.minStaffFor('Centro', {'Centro': 3, 'Norte': 2}, 1), 3);
      expect(ScheduleEngine.minStaffFor('Norte', {'Centro': 3, 'Norte': 2}, 1), 2);
    });

    test('equipe sem valor próprio usa o padrão da empresa', () {
      expect(ScheduleEngine.minStaffFor('Sul', {'Centro': 3}, 2), 2);
      expect(ScheduleEngine.minStaffFor('Sul', const {}, 1), 1);
    });
  });

  group('Meio período (sábado e domingo)', () {
    test('só sábado e domingo abertos podem ser meio período', () {
      expect(ScheduleEngine.effectiveHalfDays({5, 6, 2}, {0, 1, 2, 3, 4, 6}), {6});
      expect(ScheduleEngine.effectiveHalfDays({5, 6}, {0, 1, 2, 3, 4}), isEmpty);
      expect(ScheduleEngine.effectiveHalfDays(const {}, {0, 1, 2, 3, 4, 5, 6}), isEmpty);
    });

    test('sem meio período o dia inteiro continua meta ÷ 5', () {
      expect(ScheduleEngine.fullDayMinutes(42, 0), 504);
      expect(ScheduleEngine.fullDayMinutes(40, 0), 480);
    });

    test('um meio período alonga os dias inteiros e a semana fecha na meta', () {
      expect(ScheduleEngine.fullDayMinutes(42, 1), 560);
      expect(ScheduleEngine.halfDayMinutes(42, 1), 280);
      expect(4 * 560 + 280, 42 * 60);
      expect(ScheduleEngine.fullDayMinutes(40, 1), 533);
    });

    test('dois meios períodos: 40h cabe em 10h, 42h passa do limite diário', () {
      expect(ScheduleEngine.fullDayMinutes(40, 2), 600);
      expect(ScheduleEngine.withinDailyLimit(40, 2), isTrue);
      expect(ScheduleEngine.fullDayMinutes(42, 2), 630);
      expect(ScheduleEngine.withinDailyLimit(42, 2), isFalse);
      expect(ScheduleEngine.withinDailyLimit(42, 1), isTrue);
    });

    test('conta quantos dias trabalhados caem em meio período', () {
      expect(
        ScheduleEngine.halfDaysWorked(['2026-12-15', '2026-12-19', '2026-12-20'], {5, 6}),
        2,
      );
      expect(ScheduleEngine.halfDaysWorked(['2026-12-15', '2026-12-19'], {6}), 0);
    });

    test('horas do mês: semana sem meio período = dias × meta ÷ 5', () {
      final byDate = {
        '2026-12-14': 1, '2026-12-15': 1, '2026-12-16': 1, '2026-12-17': 1, '2026-12-18': 1,
        '2026-12-19': 0, '2026-12-20': 0,
      };
      expect(ScheduleEngine.monthMinutes(42, byDate, {5, 6}), 2520);
    });

    test('horas do mês: trabalhar um sábado de meio período mantém 42h na semana', () {
      final byDate = {
        '2026-12-14': 0, '2026-12-15': 1, '2026-12-16': 1, '2026-12-17': 1, '2026-12-18': 1,
        '2026-12-19': 1, '2026-12-20': 0,
      };
      expect(ScheduleEngine.monthMinutes(42, byDate, {5}), 2520);
      // Se o sábado fosse dia normal, seriam 5 dias de 504 min: mesma meta.
      expect(ScheduleEngine.monthMinutes(42, byDate, const {}), 2520);
    });

    test('horas do mês somam cada semana separadamente', () {
      final byDate = {
        // semana 1: folga seg e dom, trabalha o sábado (meio período)
        '2026-12-14': 0, '2026-12-15': 1, '2026-12-16': 1, '2026-12-17': 1, '2026-12-18': 1,
        '2026-12-19': 1, '2026-12-20': 0,
        // semana 2: folga sáb e dom, sem meio período
        '2026-12-21': 1, '2026-12-22': 1, '2026-12-23': 1, '2026-12-24': 1, '2026-12-25': 1,
        '2026-12-26': 0, '2026-12-27': 0,
      };
      expect(ScheduleEngine.monthMinutes(42, byDate, {5}), 2 * 2520);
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
