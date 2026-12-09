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
  group('ScheduleEngine.allocateOffDays', () {
    test('distribui folgas para três pessoas mantendo duas trabalhando por dia', () {
      final pairs = <Set<int>>[
        for (var a = 0; a < 7; a++)
          for (var b = a + 1; b < 7; b++) {a, b},
      ];
      final result = ScheduleEngine.allocateOffDays(
        [pairs, pairs, pairs],
        openDays: {0, 1, 2, 3, 4, 5, 6},
        maxOffPerDay: 1,
      );

      expect(result, isNotNull);
      expect(result, hasLength(3));
      final offCounts = List<int>.filled(7, 0);
      for (final off in result!) {
        expect(off, hasLength(2));
        for (final day in off) {
          offCounts[day]++;
        }
      }
      expect(offCounts.every((count) => count <= 1), isTrue);
      expect(offCounts.reduce((a, b) => a + b), 6);
    });

    test('permite três pessoas com loja aberta em cinco dias e mínimo de duas', () {
      final result = ScheduleEngine.allocateOffDays(
        [
          [{5, 6}],
          [{5, 6}],
          [{5, 6}],
        ],
        openDays: {0, 1, 2, 3, 4},
        maxOffPerDay: 1,
      );
      expect(result, [ {5, 6}, {5, 6}, {5, 6} ]);
    });

    test('retorna sem solução quando as combinações excedem o mínimo permitido', () {
      final result = ScheduleEngine.allocateOffDays(
        [
          [{0, 1}],
          [{0, 1}],
          [{0, 1}],
        ],
        openDays: {0, 1, 2, 3, 4, 5, 6},
        maxOffPerDay: 1,
      );
      expect(result, isNull);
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

  group('Ajuste de horário com meio período', () {
    Map<String, Object?> emp(String s1, String e1, String? s2, String? e2, [int target = 42]) => {
          'shift1_start': s1,
          'shift1_end': e1,
          'shift2_start': s2,
          'shift2_end': e2,
          'target_hours': target,
        };

    test('semana sem meio período continua pedindo 24 min (08-12 e 15-19, 42h)', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '15:00', '19:00'));
      expect(shift['lunch_reduction'], 24);
      expect(ScheduleEngine.adjustmentNote(shift), 'Intervalo reduzido em 24 min para completar a meta.');
    });

    test('com um meio período o dia inteiro pede 80 min, não 24', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '15:00', '19:00'), halfWorked: 1);
      expect(shift['daily_minutes'], 560);
      expect(shift['weekly_minutes'], 2520);
      expect(shift['adjustment_minutes'], 80);
      expect(shift['lunch_reduction'], 80);
      expect(shift['end_extension'], 0);
      expect(shift['start2'], '13:40');
      expect(shift['end2'], '19:00');
      expect(ScheduleEngine.adjustmentNote(shift), 'Intervalo reduzido em 80 min para completar a meta.');
    });

    test('intervalo de exatamente 1h não é reduzido: a saída é estendida', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '13:00', '17:00'), halfWorked: 1);
      expect(shift['lunch_reduction'], 0);
      expect(shift['end_extension'], 80);
      expect(shift['start2'], '13:00');
      expect(shift['end2'], '18:20');
      expect(ScheduleEngine.adjustmentNote(shift), 'Saída estendida em 80 min para completar a meta.');
    });

    test('só o que passa de 1h de intervalo é removido e o resto vai para a saída', () {
      // intervalo de 1h30: tira 30 min e estende a saída em 50 min (total 80).
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '13:30', '17:30'), halfWorked: 1);
      expect(shift['lunch_reduction'], 30);
      expect(shift['end_extension'], 50);
      expect(shift['start2'], '13:00');
      expect(shift['end2'], '18:20');
      expect(ScheduleEngine.adjustmentNote(shift),
          'Intervalo reduzido em 30 min e saída estendida em 50 min para completar a meta.');
    });

    test('turno contínuo estende a saída', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '16:00', null, null), halfWorked: 1);
      expect(shift['end1'], '17:20');
      expect(ScheduleEngine.adjustmentNote(shift), 'Saída estendida em 80 min para completar a meta.');
    });

    test('sem ajuste não há aviso', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '15:00', '19:00', 40));
      expect(ScheduleEngine.adjustmentNote(shift), isNull);
    });

    test('o dia de meio período começa na entrada e dura metade do dia inteiro', () {
      final half = ScheduleEngine.halfDayShift(emp('08:00', '12:00', '15:00', '19:00'), 1);
      expect(half['start'], '08:00');
      expect(half['minutes'], 280);
      expect(half['end'], '12:40');
    });

    test('dois meios períodos com 40h: dia inteiro de 10h e meio período de 5h', () {
      final employee = emp('08:00', '12:00', '15:00', '19:00', 40);
      final shift = ScheduleEngine.effectiveShift(employee, halfWorked: 2);
      expect(shift['daily_minutes'], 600);
      expect(ScheduleEngine.halfDayShift(employee, 2)['minutes'], 300);
    });
  });

  group('Onde incrementar os minutos extras', () {
    Map<String, Object?> emp(String s1, String e1, String? s2, String? e2, [int target = 42]) => {
          'shift1_start': s1,
          'shift1_end': e1,
          'shift2_start': s2,
          'shift2_end': e2,
          'target_hours': target,
        };
    const atStart = ExtraMinutesPrefs(week: ExtraPlacement.start, weekend: ExtraPlacement.start);
    const atEnd = ExtraMinutesPrefs(week: ExtraPlacement.end, weekend: ExtraPlacement.end);

    test('padrão (intervalo na semana, fim no meio período) não muda o comportamento anterior', () {
      const prefs = ExtraMinutesPrefs();
      expect(prefs.week, ExtraPlacement.interval);
      expect(prefs.weekendPlacement, ExtraPlacement.end);
      final employee = emp('08:00', '12:00', '15:00', '19:00');
      expect(ScheduleEngine.effectiveShift(employee, halfWorked: 1, prefs: prefs),
          ScheduleEngine.effectiveShift(employee, halfWorked: 1));
    });

    test('fim do expediente: mantém o intervalo e estende a saída', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '15:00', '19:00'), halfWorked: 1, prefs: atEnd);
      expect(shift['start1'], '08:00');
      expect(shift['end1'], '12:00');
      expect(shift['start2'], '15:00');
      expect(shift['end2'], '20:20');
      expect(shift['lunch_reduction'], 0);
      expect(shift['end_extension'], 80);
      expect(shift['start_extension'], 0);
      expect(ScheduleEngine.adjustmentNote(shift), 'Saída estendida em 80 min para completar a meta.');
    });

    test('início do expediente: a jornada começa mais cedo e o resto fica igual', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '15:00', '19:00'), halfWorked: 1, prefs: atStart);
      expect(shift['start1'], '06:40');
      expect(shift['end1'], '12:00');
      expect(shift['start2'], '15:00');
      expect(shift['end2'], '19:00');
      expect(shift['lunch_reduction'], 0);
      expect(shift['end_extension'], 0);
      expect(shift['start_extension'], 80);
      expect(ScheduleEngine.adjustmentNote(shift), 'Entrada antecipada em 80 min para completar a meta.');
    });

    test('a duração do dia inteiro é a mesma em qualquer escolha', () {
      final employee = emp('08:00', '12:00', '15:00', '19:00');
      for (final placement in ExtraPlacement.values) {
        final shift = ScheduleEngine.effectiveShift(employee, prefs: ExtraMinutesPrefs(week: placement));
        expect(shift['daily_minutes'], 504, reason: placement.name);
        expect(shift['adjustment_minutes'], 24, reason: placement.name);
      }
    });

    test('turno contínuo: fim estende a saída e início antecipa a entrada', () {
      final employee = emp('08:00', '16:00', null, null);
      final end = ScheduleEngine.effectiveShift(employee, prefs: atEnd);
      expect(end['start1'], '08:00');
      expect(end['end1'], '16:24');
      final start = ScheduleEngine.effectiveShift(employee, prefs: atStart);
      expect(start['start1'], '07:36');
      expect(start['end1'], '16:00');
    });

    test('quando a jornada precisa ser reduzida, a escolha não interfere', () {
      final shift = ScheduleEngine.effectiveShift(emp('08:00', '12:00', '15:00', '19:00', 35), prefs: atStart);
      expect(shift['start1'], '08:00');
      expect(shift['end2'], '18:00');
      expect(shift['start_extension'], 0);
    });

    test('a entrada antecipada pode passar da meia-noite sem quebrar o relógio', () {
      final shift = ScheduleEngine.effectiveShift(emp('00:30', '04:30', '07:30', '11:30', 42), halfWorked: 1, prefs: atStart);
      expect(shift['start1'], '23:10');
    });

    test('meio período depois do expediente: começa na entrada cadastrada', () {
      final half = ScheduleEngine.halfDayShift(emp('08:00', '12:00', '15:00', '19:00'), 1, prefs: atEnd);
      expect(half['start'], '08:00');
      expect(half['end'], '12:40');
      expect(half['minutes'], 280);
      expect(half['extra_minutes'], 40);
      expect(ScheduleEngine.halfAdjustmentNote(half), 'Meio período: saída estendida em 40 min.');
    });

    test('meio período antes do expediente: entra mais cedo e sai no fim do bloco-base', () {
      final half = ScheduleEngine.halfDayShift(emp('08:00', '12:00', '15:00', '19:00'), 1, prefs: atStart);
      expect(half['start'], '07:20');
      expect(half['end'], '12:00');
      expect(half['minutes'], 280);
      expect(ScheduleEngine.halfAdjustmentNote(half), 'Meio período: entrada antecipada em 40 min.');
    });

    test('meio período sem minutos extras não tem aviso e ignora a escolha', () {
      // 40h com um meio período: meio período de 267 min. Com jornada cadastrada de
      // 10h, o bloco-base (300 min) já passa disso, então não sobra minuto extra.
      final employee = emp('08:00', '13:00', '14:00', '19:00', 40);
      final half = ScheduleEngine.halfDayShift(employee, 1, prefs: atStart);
      expect(half['extra_minutes'], 0);
      expect(half['start'], '08:00');
      expect(half['end'], '12:27');
      expect(ScheduleEngine.halfAdjustmentNote(half), isNull);
    });

    test('meio período não tem intervalo: "intervalo" no fim de semana vale como fim', () {
      const prefs = ExtraMinutesPrefs(weekend: ExtraPlacement.interval);
      expect(prefs.weekendPlacement, ExtraPlacement.end);
      final half = ScheduleEngine.halfDayShift(emp('08:00', '12:00', '15:00', '19:00'), 1, prefs: prefs);
      expect(half['end'], '12:40');
    });

    test('ExtraPlacement.parse aceita só nomes válidos', () {
      expect(ExtraPlacement.parse('start', ExtraPlacement.interval), ExtraPlacement.start);
      expect(ExtraPlacement.parse('end', ExtraPlacement.interval), ExtraPlacement.end);
      expect(ExtraPlacement.parse('lixo', ExtraPlacement.interval), ExtraPlacement.interval);
      expect(ExtraPlacement.parse(null, ExtraPlacement.end), ExtraPlacement.end);
    });

    test('shiftPlans usa a escolha em dia inteiro e em meio período', () {
      final employee = emp('08:00', '12:00', '15:00', '19:00');
      // Semana de 14/12/2026: trabalha seg a qui e domingo (meio período); folga sex e sáb.
      final byDate = {
        '2026-12-14': 1, '2026-12-15': 1, '2026-12-16': 1, '2026-12-17': 1,
        '2026-12-18': 0, '2026-12-19': 0, '2026-12-20': 1,
      };
      final plans = ScheduleEngine.shiftPlans(employee, byDate, {6}, prefs: atStart);
      expect(plans, hasLength(1));
      expect(plans.single.halfWorked, 1);
      expect(plans.single.periods, ['06:40 - 12:00', '15:00 - 19:00']);
      expect(plans.single.halfPeriod, '07:20 - 12:00');
      expect(plans.single.halfNote, 'Meio período: entrada antecipada em 40 min.');
      expect(plans.single.note, 'Entrada antecipada em 80 min para completar a meta.');

      final after = ScheduleEngine.shiftPlans(employee, byDate, {6}, prefs: atEnd).single;
      expect(after.periods, ['08:00 - 12:00', '15:00 - 20:20']);
      expect(after.halfPeriod, '08:00 - 12:40');
    });
  });

  group('ScheduleEngine.shiftPlans', () {
    final employee = {
      'shift1_start': '08:00',
      'shift1_end': '12:00',
      'shift2_start': '15:00',
      'shift2_end': '19:00',
      'target_hours': 42,
    };

    Map<String, int> week(DateTime monday, Set<int> off) => {
          for (var i = 0; i < 7; i++)
            ScheduleEngine.iso(monday.add(Duration(days: i))): off.contains(i) ? 0 : 1,
        };

    test('sem escala gerada devolve só o horário normal', () {
      final plans = ScheduleEngine.shiftPlans(employee, const {}, {5});
      expect(plans, hasLength(1));
      expect(plans.single.halfWorked, 0);
      expect(plans.single.weeks, 0);
      expect(plans.single.hasHalfDay, isFalse);
      expect(plans.single.note, 'Intervalo reduzido em 24 min para completar a meta.');
    });

    test('separa semana normal e semana com meio período, cada uma com seus minutos', () {
      final byDate = {
        ...week(DateTime(2026, 12, 14), {0, 6}), // trabalha o sábado (meio período)
        ...week(DateTime(2026, 12, 21), {5, 6}), // sem fim de semana
      };
      final plans = ScheduleEngine.shiftPlans(employee, byDate, {5});
      expect(plans.map((p) => p.halfWorked), [0, 1]);
      expect(plans.map((p) => p.weeks), [1, 1]);

      final normal = plans[0];
      expect(normal.label, 'Semana normal');
      expect(normal.periods, ['08:00 - 12:00', '14:36 - 19:00']);
      expect(normal.dailyMinutes, 504);
      expect(normal.note, 'Intervalo reduzido em 24 min para completar a meta.');

      final withHalf = plans[1];
      expect(withHalf.label, 'Semana com meio período (sáb)');
      expect(withHalf.periods, ['08:00 - 12:00', '13:40 - 19:00']);
      expect(withHalf.dailyMinutes, 560);
      expect(withHalf.halfPeriod, '08:00 - 12:40');
      expect(withHalf.halfMinutes, 280);
      expect(withHalf.note, 'Intervalo reduzido em 80 min para completar a meta.');
    });

    test('um meio período em sábado numa semana e domingo na outra vira um só horário', () {
      final byDate = {
        ...week(DateTime(2026, 12, 14), {0, 6}), // sábado
        ...week(DateTime(2026, 12, 21), {0, 5}), // domingo
      };
      final plans = ScheduleEngine.shiftPlans(employee, byDate, {5, 6});
      expect(plans, hasLength(1));
      expect(plans.single.weeks, 2);
      expect(plans.single.label, 'Semana com meio período (sáb ou dom)');
    });

    test('sábado e domingo em meio período na mesma semana', () {
      final byDate = week(DateTime(2026, 12, 14), {0, 1});
      final plans = ScheduleEngine.shiftPlans({...employee, 'target_hours': 40}, byDate, {5, 6});
      expect(plans.single.halfWorked, 2);
      expect(plans.single.label, 'Semana com meio período (sáb e dom)');
      expect(plans.single.dailyMinutes, 600);
      expect(plans.single.halfMinutes, 300);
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
