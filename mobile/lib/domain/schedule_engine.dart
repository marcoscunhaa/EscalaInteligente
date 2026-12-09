import 'package:sqflite/sqflite.dart';

/// Onde entram os minutos extras necessários para fechar a meta semanal.
enum ExtraPlacement {
  /// Reduz o intervalo (só o que passa de 1 h); o que sobrar vai para a saída.
  interval,

  /// Estende o fim do expediente.
  end,

  /// Antecipa a entrada: a jornada começa mais cedo.
  start;

  static ExtraPlacement parse(Object? value, ExtraPlacement fallback) {
    for (final p in ExtraPlacement.values) {
      if (p.name == value) return p;
    }
    return fallback;
  }
}

/// Escolha do usuário sobre onde incrementar os minutos extras.
///
/// - [week]: dias inteiros de trabalho (com intervalo): intervalo, fim ou início do expediente.
/// - [weekend]: dia de meio período (sábado/domingo): é um período contínuo, sem
///   intervalo, então só cabe depois (fim) ou antes (início) do expediente.
///
/// O padrão (intervalo na semana, fim no meio período) preserva o comportamento anterior.
class ExtraMinutesPrefs {
  const ExtraMinutesPrefs({
    this.week = ExtraPlacement.interval,
    this.weekend = ExtraPlacement.end,
  });

  final ExtraPlacement week;
  final ExtraPlacement weekend;

  /// Meio período não tem intervalo: qualquer valor diferente de "início" vira "fim".
  ExtraPlacement get weekendPlacement =>
      weekend == ExtraPlacement.start ? ExtraPlacement.start : ExtraPlacement.end;

  ExtraMinutesPrefs copyWith({ExtraPlacement? week, ExtraPlacement? weekend}) =>
      ExtraMinutesPrefs(week: week ?? this.week, weekend: weekend ?? this.weekend);

  @override
  bool operator ==(Object other) =>
      other is ExtraMinutesPrefs && other.week == week && other.weekendPlacement == weekendPlacement;

  @override
  int get hashCode => Object.hash(week, weekendPlacement);
}

class ScheduleEngine {
  static DateTime mondayOf(DateTime d) => DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
  static String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  static int _minutes(String value) { final p = value.split(':'); return int.parse(p[0]) * 60 + int.parse(p[1]); }
  static String _clock(int value) {
    final n = value % (24 * 60);
    return '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
  }

  /// Horário do dia INTEIRO de trabalho. [halfWorked] é quantos dias de meio período
  /// a pessoa trabalha na mesma semana: cada um deles vale 0,5 dia, então os dias
  /// inteiros ficam mais longos (ver [fullDayMinutes]). Se sobra tempo a cumprir,
  /// primeiro encurta o intervalo (só o que passar de 1 h) e o resto vai para a saída.
  ///
  /// [prefs] define onde entram os minutos que faltam: no intervalo (padrão), no fim
  /// do expediente ou antes dele, antecipando a entrada. Só vale para dias inteiros
  /// com acréscimo; quando a jornada precisa ser reduzida, a redução continua no fim.
  static Map<String, Object?> effectiveShift(Map<String, Object?> employee,
      {int halfWorked = 0, ExtraMinutesPrefs prefs = const ExtraMinutesPrefs()}) {
    final start1 = employee['shift1_start'] as String;
    final end1 = employee['shift1_end'] as String;
    final start2 = employee['shift2_start'] as String?;
    final end2 = employee['shift2_end'] as String?;
    final first = _minutes(end1) - _minutes(start1);
    final second = start2 == null || end2 == null ? 0 : _minutes(end2) - _minutes(start2);
    final base = first + second;
    final target = (employee['target_hours'] as num?)?.toInt() ?? 42;
    final targetDaily = fullDayMinutes(target, halfWorked);
    final delta = targetDaily - base;
    var effectiveStart1 = start1;
    var effectiveStart2 = start2;
    var effectiveEnd1 = end1;
    var effectiveEnd2 = end2;
    var lunchReduction = 0;
    var endExtension = 0;
    var startExtension = 0;

    if (delta > 0 && prefs.week == ExtraPlacement.start) {
      // Jornada começa mais cedo: o intervalo e a saída ficam como cadastrados.
      startExtension = delta;
      effectiveStart1 = _clock(_minutes(start1) - startExtension);
    } else if (delta > 0 && prefs.week == ExtraPlacement.interval && start2 != null && end2 != null) {
      final gap = _minutes(start2) - _minutes(end1);
      lunchReduction = gap > 60 ? (delta < gap - 60 ? delta : gap - 60) : 0;
      effectiveStart2 = _clock(_minutes(start2) - lunchReduction);
      endExtension = delta - lunchReduction;
      effectiveEnd2 = _clock(_minutes(end2) + endExtension);
    } else if (delta > 0) {
      // Fim do expediente (ou turno contínuo, que não tem intervalo para reduzir).
      endExtension = delta;
      if (start2 != null && end2 != null) {
        effectiveEnd2 = _clock(_minutes(end2) + endExtension);
      } else {
        effectiveEnd1 = _clock(_minutes(end1) + endExtension);
      }
    } else if (delta < 0) {
      var reduction = -delta;
      if (start2 != null && end2 != null && second > 0) {
        final reduceSecond = reduction < second ? reduction : second;
        final remainingSecond = second - reduceSecond;
        if (remainingSecond > 0) {
          effectiveEnd2 = _clock(_minutes(end2) - reduceSecond);
        } else {
          effectiveStart2 = null;
          effectiveEnd2 = null;
        }
        reduction -= reduceSecond;
      }
      if (reduction > 0) {
        effectiveEnd1 = _clock(_minutes(end1) - reduction);
      }
    }
    return {
      'start1': effectiveStart1, 'end1': effectiveEnd1, 'start2': effectiveStart2, 'end2': effectiveEnd2,
      'base_minutes': base, 'daily_minutes': targetDaily, 'target_hours': target,
      'adjustment_minutes': delta, 'lunch_reduction': lunchReduction,
      'end_extension': endExtension, 'start_extension': startExtension,
      'weekly_minutes': target * 60, 'half_worked': halfWorked,
    };
  }

  /// Horário do dia de MEIO PERÍODO: um período contínuo, sem intervalo, com metade
  /// de um dia inteiro ([halfDayMinutes]).
  ///
  /// O bloco-base é a metade da jornada cadastrada, a partir da entrada cadastrada.
  /// Os minutos que passam disso ('extra_minutes') entram, conforme [prefs], depois
  /// do bloco-base (fim do expediente, padrão) ou antes dele (entrada antecipada).
  static Map<String, Object?> halfDayShift(Map<String, Object?> employee, int halfWorked,
      {ExtraMinutesPrefs prefs = const ExtraMinutesPrefs()}) {
    final start = employee['shift1_start'] as String;
    final target = (employee['target_hours'] as num?)?.toInt() ?? 42;
    final minutes = halfDayMinutes(target, halfWorked);
    final end1 = employee['shift1_end'] as String;
    final start2 = employee['shift2_start'] as String?;
    final end2 = employee['shift2_end'] as String?;
    final registered = (_minutes(end1) - _minutes(start)) +
        (start2 == null || end2 == null ? 0 : _minutes(end2) - _minutes(start2));
    final baseHalf = (registered / 2).round();
    final extra = minutes > baseHalf ? minutes - baseHalf : 0;
    final earlier = extra > 0 && prefs.weekendPlacement == ExtraPlacement.start;
    return {
      'start': earlier ? _clock(_minutes(start) - extra) : start,
      'end': earlier ? _clock(_minutes(start) + baseHalf) : _clock(_minutes(start) + minutes),
      'minutes': minutes,
      'extra_minutes': extra,
      'start_extension': earlier ? extra : 0,
      'end_extension': earlier ? 0 : extra,
    };
  }

  /// Aviso do ajuste do dia de meio período, ou nulo se não há minutos extras.
  static String? halfAdjustmentNote(Map<String, Object?> half) {
    final start = half['start_extension'] as int;
    final end = half['end_extension'] as int;
    if (start > 0) return 'Meio período: entrada antecipada em $start min.';
    if (end > 0) return 'Meio período: saída estendida em $end min.';
    return null;
  }

  /// Texto do aviso de ajuste do horário, com os minutos exatos que entram na rotina:
  /// intervalo reduzido, saída estendida, os dois, ou jornada reduzida. Nulo se não há ajuste.
  static String? adjustmentNote(Map<String, Object?> shift) {
    final delta = shift['adjustment_minutes'] as int;
    if (delta == 0) return null;
    final startExtension = (shift['start_extension'] as int?) ?? 0;
    if (startExtension > 0) return 'Entrada antecipada em $startExtension min para completar a meta.';
    final lunch = shift['lunch_reduction'] as int;
    final extension = shift['end_extension'] as int;
    if (lunch > 0 && extension > 0) {
      return 'Intervalo reduzido em $lunch min e saída estendida em $extension min para completar a meta.';
    }
    if (lunch > 0) return 'Intervalo reduzido em $lunch min para completar a meta.';
    if (extension > 0) return 'Saída estendida em $extension min para completar a meta.';
    return 'Jornada reduzida em ${-delta} min para fechar a carga semanal.';
  }

  static const _weekdayAbbr = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

  /// Horários que valem para o funcionário no período, um para cada tipo de semana
  /// que aparece na escala: "normal" (nenhum meio período trabalhado) e semanas com
  /// 1 ou 2 dias de meio período. [byDate] mapeia data ISO -> 1 (trabalha) / 0 (folga).
  /// Sem escala gerada devolve só o horário normal. Mesmo agrupamento por semana de
  /// [monthMinutes], então os horários batem com as horas totais.
  static List<ShiftPlan> shiftPlans(Map<String, Object?> employee, Map<String, int> byDate, Set<int> halfDays,
      {ExtraMinutesPrefs prefs = const ExtraMinutesPrefs()}) {
    final workedByWeek = <String, List<String>>{};
    byDate.forEach((day, worked) {
      final monday = iso(mondayOf(DateTime.parse(day)));
      final list = workedByWeek.putIfAbsent(monday, () => []);
      if (worked == 1) list.add(day);
    });
    final weeksByHalf = <int, int>{};
    final halfWeekdaysByHalf = <int, Set<int>>{};
    for (final worked in workedByWeek.values) {
      final half = halfDaysWorked(worked, halfDays);
      weeksByHalf[half] = (weeksByHalf[half] ?? 0) + 1;
      final names = halfWeekdaysByHalf.putIfAbsent(half, () => <int>{});
      for (final day in worked) {
        final weekday = DateTime.parse(day).weekday - 1;
        if (halfDays.contains(weekday)) names.add(weekday);
      }
    }
    if (weeksByHalf.isEmpty) weeksByHalf[0] = 0;
    final keys = weeksByHalf.keys.toList()..sort();
    return [
      for (final half in keys) _planFor(employee, half, weeksByHalf[half]!, (halfWeekdaysByHalf[half] ?? <int>{}).toList()..sort(), prefs)
    ];
  }

  static ShiftPlan _planFor(Map<String, Object?> employee, int half, int weeks, List<int> halfWeekdays, ExtraMinutesPrefs prefs) {
    final shift = effectiveShift(employee, halfWorked: half, prefs: prefs);
    final halfShift = half > 0 ? halfDayShift(employee, half, prefs: prefs) : null;
    return ShiftPlan(
      halfWorked: half,
      weeks: weeks,
      halfWeekdays: halfWeekdays,
      periods: [
        '${shift['start1']} - ${shift['end1']}',
        if (shift['start2'] != null) '${shift['start2']} - ${shift['end2']}',
      ],
      dailyMinutes: shift['daily_minutes'] as int,
      note: adjustmentNote(shift),
      halfPeriod: halfShift == null ? null : '${halfShift['start']} - ${halfShift['end']}',
      halfMinutes: halfShift == null ? null : halfShift['minutes'] as int,
      halfNote: halfShift == null ? null : halfAdjustmentNote(halfShift),
      adjustmentMinutes: shift['adjustment_minutes'] as int,
    );
  }

  static DateTime? sixDayViolation(List<String> dates) {
    final set = dates.map(DateTime.parse).toSet();
    if (set.isEmpty) return null;
    var cursor = set.reduce((a, b) => a.isBefore(b) ? a : b).subtract(const Duration(days: 5));
    final end = set.reduce((a, b) => a.isAfter(b) ? a : b);
    var run = 0;
    while (!cursor.isAfter(end)) {
      if (set.contains(cursor)) { run++; if (run >= 6) return cursor; } else { run = 0; }
      cursor = cursor.add(const Duration(days: 1));
    }
    return null;
  }

  static bool respectsMinimumStaffing(Set<int> offDays, List<int> currentOffCounts, int maxOffPerDay, Set<int> openDays) {
    return offDays.every((day) => !openDays.contains(day) || currentOffCounts[day] < maxOffPerDay);
  }

  /// Escolhe uma combinação de duas folgas por funcionário sem ultrapassar
  /// a capacidade diária. Usa backtracking para não deixar uma escolha gulosa
  /// de um funcionário inviabilizar os demais da mesma equipe.
  static List<Set<int>>? allocateOffDays(
    List<List<Set<int>>> optionsByEmployee, {
    required Set<int> openDays,
    required int maxOffPerDay,
  }) {
    final order = List<int>.generate(optionsByEmployee.length, (i) => i)
      ..sort((a, b) => optionsByEmployee[a].length.compareTo(optionsByEmployee[b].length));
    final counts = List<int>.filled(7, 0);
    final selected = List<Set<int>?>.filled(optionsByEmployee.length, null);

    bool search(int position) {
      if (position == order.length) return true;
      final employeeIndex = order[position];
      for (final off in optionsByEmployee[employeeIndex]) {
        if (!respectsMinimumStaffing(off, counts, maxOffPerDay, openDays)) continue;
        for (final day in off) {
          counts[day]++;
        }
        selected[employeeIndex] = off;
        if (search(position + 1)) return true;
        selected[employeeIndex] = null;
        for (final day in off) {
          counts[day]--;
        }
      }
      return false;
    }

    if (!search(0)) return null;
    return [for (final item in selected) item!];
  }

  /// Limite de horas em um único dia de trabalho (8h + 2h de prorrogação, CLT art. 59).
  static const int maxDailyMinutes = 600;

  /// Meio período só existe em sábado (5) e domingo (6) em que a loja abre.
  static Set<int> effectiveHalfDays(Set<int> halfDays, Set<int> openDays) =>
      halfDays.where((d) => (d == 5 || d == 6) && openDays.contains(d)).toSet();

  /// Mínimo de pessoas trabalhando da equipe [store]: o valor próprio da equipe
  /// ou, se ela não tiver um, o [fallback] (padrão da empresa).
  static int minStaffFor(String store, Map<String, int> byStore, int fallback) =>
      byStore[store] ?? fallback;

  /// Minutos de um dia INTEIRO de trabalho quando a pessoa trabalha [halfWorked]
  /// dias de meio período na semana. Um meio período vale 0,5 dia; a semana tem
  /// sempre 5 dias de trabalho, então a meta semanal se divide em (5 − 0,5·k) partes.
  static int fullDayMinutes(int targetHours, int halfWorked) =>
      (targetHours * 60 / (5 - 0.5 * halfWorked)).round();

  /// Minutos de um dia de meio período (metade de um dia inteiro).
  static int halfDayMinutes(int targetHours, int halfWorked) =>
      (fullDayMinutes(targetHours, halfWorked) / 2).round();

  /// Verdadeiro quando o dia inteiro de trabalho não passa do limite diário.
  static bool withinDailyLimit(int targetHours, int halfWorked) =>
      fullDayMinutes(targetHours, halfWorked) <= maxDailyMinutes;

  /// Quantos dos dias trabalhados ([isoDates]) caem em dia de meio período.
  static int halfDaysWorked(Iterable<String> isoDates, Set<int> halfDays) =>
      isoDates.where((d) => halfDays.contains(DateTime.parse(d).weekday - 1)).length;

  /// Total de minutos trabalhados no período. [byDate] mapeia data ISO -> 1/0.
  /// Cada semana é calculada à parte, porque os dias inteiros mudam de duração
  /// conforme a pessoa trabalha (ou não) em dia de meio período. Em semana
  /// parcial (fim do período) só os dias gravados entram na conta.
  static int monthMinutes(int targetHours, Map<String, int> byDate, Set<int> halfDays) {
    final weeks = <String, List<DateTime>>{};
    byDate.forEach((day, worked) {
      if (worked != 1) return;
      final d = DateTime.parse(day);
      weeks.putIfAbsent(iso(mondayOf(d)), () => []).add(d);
    });
    var total = 0;
    for (final days in weeks.values) {
      final half = days.where((d) => halfDays.contains(d.weekday - 1)).length;
      total += (days.length - half) * fullDayMinutes(targetHours, half) +
          half * halfDayMinutes(targetHours, half);
    }
    return total;
  }

  /// Início padrão do planejamento mensal (segunda-feira, 14/12/2026).
  static final DateTime defaultPlanStart = DateTime(2026, 12, 14);

  /// Último dia do período mensal que começa em [start]
  /// (ex.: 14/12/2026 -> 13/01/2027).
  static DateTime periodEnd(DateTime start) =>
      DateTime(start.year, start.month + 1, start.day - 1);

  /// Todos os dias do período mensal que começa em [start].
  static List<DateTime> periodDays(DateTime start) {
    final end = periodEnd(start);
    final total = end.difference(DateTime(start.year, start.month, start.day)).inDays + 1;
    return List.generate(total, (i) => DateTime(start.year, start.month, start.day + i));
  }

  /// Gera a escala de 1 mês a partir de [start] (segunda-feira), semana a semana,
  /// em uma única transação. A última semana pode ficar parcial: os dias além do
  /// fim do período não são gravados, mas contam para a regra dos seis dias.
  static Future<List<String>> generateMonth(Database db, DateTime start, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1, Map<String, int> minStaffByStore = const {}, Set<int> halfDays = const {}, ExtraMinutesPrefs extraPrefs = const ExtraMinutesPrefs()}) async {
    final first = mondayOf(start);
    final end = periodEnd(first);
    final weeks = (end.difference(first).inDays ~/ 7) + 1;
    final warnings = <String>{};
    await db.transaction((tx) async {
      await tx.delete('assignments', where: 'work_date BETWEEN ? AND ?',
        whereArgs: [iso(first), iso(first.add(Duration(days: weeks * 7 - 1)))]);
      for (var w = 0; w < weeks; w++) {
        warnings.addAll(await _generateWeek(tx, first.add(Duration(days: 7 * w)), openDays,
          priorityDays: priorityDays, minStaffPerDay: minStaffPerDay,
          minStaffByStore: minStaffByStore, halfDays: halfDays, extraPrefs: extraPrefs, lastDate: end));
      }
    });
    return warnings.toList();
  }

  static Future<List<String>> generate(Database db, DateTime monday, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1, Map<String, int> minStaffByStore = const {}, Set<int> halfDays = const {}, ExtraMinutesPrefs extraPrefs = const ExtraMinutesPrefs()}) async {
    List<String> result = [];
    await db.transaction((tx) async {
      result = await _generateWeek(tx, monday, openDays, priorityDays: priorityDays, minStaffPerDay: minStaffPerDay, minStaffByStore: minStaffByStore, halfDays: halfDays, extraPrefs: extraPrefs);
    });
    return result;
  }

  static Future<List<String>> _generateWeek(DatabaseExecutor db, DateTime monday, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1, Map<String, int> minStaffByStore = const {}, Set<int> halfDays = const {}, ExtraMinutesPrefs extraPrefs = const ExtraMinutesPrefs(), DateTime? lastDate}) async {
    if (openDays.length < 5) throw StateError('A loja precisa funcionar em pelo menos cinco dias.');
    final people = await db.query('employees', where: 'active=1', orderBy: 'store,name');
    if (people.isEmpty) throw StateError('Cadastre funcionários antes de gerar a escala.');
    if (minStaffPerDay < 1 || minStaffByStore.values.any((v) => v < 1)) throw StateError('O mínimo de funcionários por dia deve ser pelo menos 1.');
    final halfSet = effectiveHalfDays(halfDays, openDays);
    final teamSizes = <String, int>{};
    for (final person in people) {
      final store = person['store'] as String;
      teamSizes[store] = (teamSizes[store] ?? 0) + 1;
    }
    for (final entry in teamSizes.entries) {
      final minimum = minStaffFor(entry.key, minStaffByStore, minStaffPerDay);
      if (entry.value < minimum) {
        throw StateError('A equipe ' + entry.key + ' tem ' + entry.value.toString() + ' funcionário(s), mas o mínimo configurado é ' + minimum.toString() + '. Ajuste a regra ou cadastre mais pessoas.');
      }
    }
    final warnings = <String>[];
    final weekIndex = monday.difference(DateTime(2024, 1, 1)).inDays ~/ 7;

    {
      final tx = db;
      // Planeja cada equipe como um conjunto. A seleção antiga era gulosa:
      // escolhia as folgas de uma pessoa antes de verificar se as demais ainda
      // teriam uma combinação possível, podendo deixar dias abaixo do mínimo.
      final peopleByStore = <String, List<Map<String, Object?>>>{};
      for (final person in people) {
        final store = person['store'] as String;
        peopleByStore.putIfAbsent(store, () => []).add(person);
      }

      for (final entry in peopleByStore.entries) {
        final store = entry.key;
        final storePeople = entry.value;
        final minimum = minStaffFor(store, minStaffByStore, minStaffPerDay);
        final maxOffPerDay = storePeople.length - minimum;
        final candidatesByEmployee = <Map<String, Object?>>[];

        for (var index = 0; index < storePeople.length; index++) {
          final e = storePeople[index];
          final id = e['id'] as int;
          final targetHours = (e['target_hours'] as num?)?.toInt() ?? 42;
          final outside = await tx.query(
            'assignments',
            columns: ['work_date'],
            where: 'employee_id=? AND worked=1 AND (work_date < ? OR work_date > ?)',
            whereArgs: [id, iso(monday), iso(monday.add(const Duration(days: 6)))],
          );
          final outsideDates = outside.map((r) => r['work_date'] as String).toList();
          final options = <Map<String, Object?>>[];

          for (var a = 0; a < 7; a++) {
            for (var b = a + 1; b < 7; b++) {
              final off = {a, b};
              final work = List.generate(7, (i) => i).where((i) => !off.contains(i)).toSet();
              if (work.length != 5 || work.any((day) => !openDays.contains(day))) continue;
              if (!withinDailyLimit(targetHours, work.where(halfSet.contains).length)) continue;

              final dates = List.generate(7, (i) => monday.add(Duration(days: i)))
                  .where((d) => work.contains(d.weekday - 1))
                  .map(iso)
                  .toList();
              if (sixDayViolation([...outsideDates, ...dates]) != null) continue;

              final priorityPenalty = off.where(priorityDays.contains).length * 100000;
              final rotation = (a + b + index + weekIndex.abs()) % 7;
              options.add({
                'off': off,
                'dates': dates,
                'base_score': priorityPenalty + rotation,
              });
            }
          }

          if (options.isEmpty) {
            throw StateError(
              '${e['name']} não possui combinação segura nesta semana. '
              'Verifique os dias de funcionamento, a carga horária e as folgas da semana anterior.',
            );
          }
          options.sort((a, b) => (a['base_score'] as int).compareTo(b['base_score'] as int));
          candidatesByEmployee.add({'employee': e, 'options': options});
        }

        // Resolve a equipe inteira com backtracking. As opções são ordenadas
        // para manter a rotação, e a busca retrocede quando uma combinação bloqueia outra.
        final selectedOffDays = allocateOffDays(
          candidatesByEmployee
              .map((item) => (item['options'] as List<Map<String, Object?>>)
                  .map((option) => option['off'] as Set<int>)
                  .toList())
              .toList(),
          openDays: openDays,
          maxOffPerDay: maxOffPerDay,
        );
        if (selectedOffDays == null) {
          throw StateError(
            'Não foi possível montar uma combinação para a equipe $store '
            'mantendo pelo menos $minimum funcionário(s) trabalhando por dia. '
            'Ajuste as folgas, os dias de funcionamento ou o mínimo da equipe.',
          );
        }

        final selected = <int, Map<String, Object?>>{};
        for (var i = 0; i < candidatesByEmployee.length; i++) {
          final item = candidatesByEmployee[i];
          final options = item['options'] as List<Map<String, Object?>>;
          final off = selectedOffDays[i];
          selected[(item['employee'] as Map<String, Object?>)['id'] as int] =
              options.firstWhere((option) => (option['off'] as Set<int>).containsAll(off));
        }

        // Só grava depois de encontrar uma combinação válida para toda a equipe.
        for (final e in storePeople) {
          final id = e['id'] as int;
          final chosen = selected[id]!;
          final dates = chosen['dates'] as List<String>;
          await tx.delete(
            'assignments',
            where: 'employee_id=? AND work_date BETWEEN ? AND ?',
            whereArgs: [id, iso(monday), iso(monday.add(const Duration(days: 6)))],
          );
          for (var i = 0; i < 7; i++) {
            final date = monday.add(Duration(days: i));
            if (lastDate != null && date.isAfter(lastDate)) continue;
            await tx.insert(
              'assignments',
              {
                'employee_id': id,
                'work_date': iso(date),
                'worked': dates.contains(iso(date)) ? 1 : 0,
              },
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }

          final half = halfDaysWorked(dates, halfSet);
          final shift = effectiveShift(e, halfWorked: half, prefs: extraPrefs);
          final target = shift['target_hours'] as int;
          final daily = shift['daily_minutes'] as int;
          if ((shift['adjustment_minutes'] as int) != 0) {
            String hm(int m) => '${m ~/ 60}h${(m % 60).toString().padLeft(2, '0')}';
            warnings.add(half == 0
                ? '${e['name']}: jornada ajustada para $target h/semana (${hm(daily)} por dia).'
                : '${e['name']}: em semana com meio período, dia inteiro de ${hm(daily)} e meio período de ${hm(halfDayMinutes(target, half))}. ${adjustmentNote(shift)}');
          }
        }
      }

      // Final safeguard: never commit a generated week that violates the configured
      // minimum staffing level, including when an employee had no valid combination.
      for (final entry in teamSizes.entries) {
        final minimum = minStaffFor(entry.key, minStaffByStore, minStaffPerDay);
        for (final dayIndex in openDays) {
          final day = monday.add(Duration(days: dayIndex));
          if (lastDate != null && day.isAfter(lastDate)) continue;
          final date = iso(day);
          final result = await tx.rawQuery(
            'SELECT COUNT(*) AS staff_count FROM assignments a INNER JOIN employees e ON e.id=a.employee_id WHERE e.active=1 AND e.store=? AND a.work_date=? AND a.worked=1',
            [entry.key, date],
          );
          final working = (result.first['staff_count'] as num).toInt();
          if (working < minimum) {
            final halfHint = halfSet.isEmpty
                ? ''
                : ' Com meio período no fim de semana, cada pessoa só consegue trabalhar alguns dias de fim de semana sem passar de ${maxDailyMinutes ~/ 60} horas por dia; reduza o mínimo da equipe, use a meta de 40 horas ou deixe o fim de semana em dia normal.';
            throw StateError('Não foi possível manter o mínimo de $minimum funcionário(s) na equipe ${entry.key} em $date. Ajuste a escala ou a quantidade mínima.$halfHint');
          }
        }
      }
    }
    return warnings;
  }

  /// Valida os estados (1 = trabalha, 0 = folga) de A e B nos dois dias da troca.
  /// Em [firstDay] uma pessoa trabalha e a outra folga; em [secondDay] é o contrário,
  /// ou seja, quem folga num dia trabalha no outro. Retorna a mensagem de erro ou null.
  static String? validateExchangeStates({
    required int aFirst,
    required int bFirst,
    required int aSecond,
    required int bSecond,
  }) {
    if (aFirst == bFirst) return 'No primeiro dia, uma pessoa precisa trabalhar e a outra estar de folga.';
    if (aSecond == bSecond) return 'No segundo dia, uma pessoa precisa trabalhar e a outra estar de folga.';
    if (aFirst == aSecond) {
      return 'Quem folga em um dia precisa trabalhar no outro. Escolha dois dias em que as folgas se alternam.';
    }
    return null;
  }

  /// Semana completa (7 dias gravados): exatamente 5 dias de trabalho.
  /// Semana parcial (início/fim do período): no máximo 5.
  static bool weekKeepsFiveDays({required int workedDays, required int storedDays}) =>
      storedDays >= 7 ? workedDays == 5 : workedDays <= 5;

  /// Troca de folga entre duas pessoas da mesma loja, sempre em DOIS dias da mesma
  /// semana: em [firstDay] uma trabalha e a outra folga, e em [secondDay] acontece o
  /// contrário. Assim cada pessoa continua com cinco dias de trabalho na semana.
  /// Retorna null quando a troca foi aplicada, ou a mensagem do motivo da recusa
  /// (nesse caso nada é alterado).
  static Future<String?> swap(Database db, int a, int b, DateTime firstDay, DateTime secondDay, {Set<int> halfDays = const {}}) async {
    if (a == b) return 'Selecione duas pessoas diferentes.';
    final x = DateTime(firstDay.year, firstDay.month, firstDay.day);
    final y = DateTime(secondDay.year, secondDay.month, secondDay.day);
    final dayX = iso(x), dayY = iso(y);
    if (dayX == dayY) return 'Escolha dois dias diferentes para a troca.';
    if (iso(mondayOf(x)) != iso(mondayOf(y))) {
      return 'Os dois dias da troca precisam estar na mesma semana (segunda a domingo).';
    }
    try {
      await db.transaction((tx) async {
        final people = await tx.query('employees', where: 'id IN (?,?)', whereArgs: [a, b]);
        if (people.length != 2) throw _SwapRejected('Funcionário não encontrado.');
        if (people[0]['store'] != people[1]['store']) {
          throw _SwapRejected('A troca só pode ocorrer entre pessoas da mesma loja.');
        }
        String nameOf(int id) => people.firstWhere((p) => p['id'] == id)['name'] as String;
        int targetOf(int id) => (people.firstWhere((p) => p['id'] == id)['target_hours'] as num?)?.toInt() ?? 42;

        final rows = await tx.query('assignments',
          where: 'employee_id IN (?,?) AND work_date IN (?,?)', whereArgs: [a, b, dayX, dayY]);
        if (rows.length != 4) throw _SwapRejected('Gere a escala do mês antes da troca.');
        int worked(int id, String day) =>
          rows.firstWhere((r) => r['employee_id'] == id && r['work_date'] == day)['worked'] as int;

        final problem = validateExchangeStates(
          aFirst: worked(a, dayX), bFirst: worked(b, dayX),
          aSecond: worked(a, dayY), bSecond: worked(b, dayY),
        );
        if (problem != null) throw _SwapRejected(problem);

        for (final id in [a, b]) {
          for (final day in [dayX, dayY]) {
            await tx.update('assignments', {'worked': 1 - worked(id, day)},
              where: 'employee_id=? AND work_date=?', whereArgs: [id, day]);
          }
        }

        // Rede de segurança: confere o resultado final. Se algo falhar, a exceção
        // desfaz a transação inteira e nenhuma alteração é gravada.
        final monday = mondayOf(x), sunday = monday.add(const Duration(days: 6));
        for (final id in [a, b]) {
          final week = await tx.query('assignments', columns: ['work_date'],
            where: 'employee_id=? AND work_date BETWEEN ? AND ? AND worked=1', whereArgs: [id, iso(monday), iso(sunday)]);
          final stored = await tx.query('assignments', columns: ['work_date'],
            where: 'employee_id=? AND work_date BETWEEN ? AND ?', whereArgs: [id, iso(monday), iso(sunday)]);
          if (!weekKeepsFiveDays(workedDays: week.length, storedDays: stored.length)) {
            throw _SwapRejected('Troca bloqueada: ${nameOf(id)} deixaria de ter cinco dias de trabalho na semana (5×2).');
          }
          // Meio período: trocar o dia pode mudar quantos meios períodos a pessoa faz
          // na semana e, com isso, o tamanho dos dias inteiros (limite diário).
          if (stored.length >= 7 &&
              !withinDailyLimit(targetOf(id), halfDaysWorked(week.map((r) => r['work_date'] as String), halfDays))) {
            throw _SwapRejected('Troca bloqueada: ${nameOf(id)} passaria de ${maxDailyMinutes ~/ 60} horas em um dia de trabalho para fechar a meta semanal.');
          }
          final all = await tx.query('assignments', columns: ['work_date'],
            where: 'employee_id=? AND worked=1', whereArgs: [id]);
          if (sixDayViolation(all.map((r) => r['work_date'] as String).toList()) != null) {
            throw _SwapRejected('Troca bloqueada: ${nameOf(id)} ficaria com seis dias seguidos de trabalho.');
          }
        }
      });
      return null;
    } on _SwapRejected catch (e) {
      return e.message;
    }
  }
}

/// Recusa de uma troca: lançada dentro da transação para desfazer qualquer alteração.
class _SwapRejected implements Exception {
  _SwapRejected(this.message);
  final String message;
}

/// Horário de um tipo de semana (normal ou com meio período), já com os minutos
/// exatos de ajuste. Usado pelo cartão do funcionário, pelo calendário e pelo PDF.
class ShiftPlan {
  const ShiftPlan({
    required this.halfWorked,
    required this.weeks,
    required this.halfWeekdays,
    required this.periods,
    required this.dailyMinutes,
    this.note,
    this.halfPeriod,
    this.halfMinutes,
    this.halfNote,
    this.adjustmentMinutes = 0,
  });

  /// Quantos dias de meio período a pessoa trabalha nessas semanas (0, 1 ou 2).
  final int halfWorked;

  /// Em quantas semanas do período esse horário vale.
  final int weeks;

  /// Dias da semana (0 = seg) em que o meio período foi trabalhado.
  final List<int> halfWeekdays;

  /// Períodos do dia inteiro, por exemplo ['08:00 - 12:00', '13:40 - 19:00'].
  final List<String> periods;

  /// Duração de um dia inteiro de trabalho, em minutos.
  final int dailyMinutes;

  /// Aviso do ajuste (intervalo reduzido, saída estendida...) ou nulo.
  final String? note;

  /// Horário do dia de meio período (nulo quando [halfWorked] é 0) e sua duração.
  final String? halfPeriod;
  final int? halfMinutes;

  /// Aviso do ajuste do meio período (entrada antecipada / saída estendida) ou nulo.
  final String? halfNote;

  /// Ajuste diário aplicado para fechar a meta (positivo = acréscimo).
  final int adjustmentMinutes;

  bool get hasHalfDay => halfWorked > 0;

  /// "Semana normal" ou "Semana com meio período (dom)".
  String get label {
    if (!hasHalfDay) return 'Semana normal';
    final names = halfWeekdays.map((d) => ScheduleEngine._weekdayAbbr[d]).toList();
    final joined = names.join(halfWorked > 1 ? ' e ' : ' ou ');
    return names.isEmpty ? 'Semana com meio período' : 'Semana com meio período ($joined)';
  }
}
