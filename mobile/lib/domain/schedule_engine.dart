import 'package:sqflite/sqflite.dart';

class ScheduleEngine {
  static DateTime mondayOf(DateTime d) => DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
  static String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  static int _minutes(String value) { final p = value.split(':'); return int.parse(p[0]) * 60 + int.parse(p[1]); }
  static String _clock(int value) {
    final n = value % (24 * 60);
    return '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
  }

  static Map<String, Object?> effectiveShift(Map<String, Object?> employee) {
    final start1 = employee['shift1_start'] as String;
    final end1 = employee['shift1_end'] as String;
    final start2 = employee['shift2_start'] as String?;
    final end2 = employee['shift2_end'] as String?;
    final first = _minutes(end1) - _minutes(start1);
    final second = start2 == null || end2 == null ? 0 : _minutes(end2) - _minutes(start2);
    final base = first + second;
    final target = (employee['target_hours'] as num?)?.toInt() ?? 42;
    final targetDaily = target * 60 ~/ 5;
    final delta = targetDaily - base;
    var effectiveStart2 = start2;
    var effectiveEnd1 = end1;
    var effectiveEnd2 = end2;
    var lunchReduction = 0;
    var endExtension = 0;

    if (delta > 0 && start2 != null && end2 != null) {
      final gap = _minutes(start2) - _minutes(end1);
      lunchReduction = gap > 60 ? (delta < gap - 60 ? delta : gap - 60) : 0;
      effectiveStart2 = _clock(_minutes(start2) - lunchReduction);
      endExtension = delta - lunchReduction;
      effectiveEnd2 = _clock(_minutes(end2) + endExtension);
    } else if (delta > 0) {
      endExtension = delta;
      effectiveEnd1 = _clock(_minutes(end1) + endExtension);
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
      'start1': start1, 'end1': effectiveEnd1, 'start2': effectiveStart2, 'end2': effectiveEnd2,
      'base_minutes': base, 'daily_minutes': targetDaily, 'target_hours': target,
      'adjustment_minutes': delta, 'lunch_reduction': lunchReduction,
      'end_extension': endExtension, 'weekly_minutes': targetDaily * 5,
    };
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
  static Future<List<String>> generateMonth(Database db, DateTime start, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1}) async {
    final first = mondayOf(start);
    final end = periodEnd(first);
    final weeks = (end.difference(first).inDays ~/ 7) + 1;
    final warnings = <String>{};
    await db.transaction((tx) async {
      await tx.delete('assignments', where: 'work_date BETWEEN ? AND ?',
        whereArgs: [iso(first), iso(first.add(Duration(days: weeks * 7 - 1)))]);
      for (var w = 0; w < weeks; w++) {
        warnings.addAll(await _generateWeek(tx, first.add(Duration(days: 7 * w)), openDays,
          priorityDays: priorityDays, minStaffPerDay: minStaffPerDay, lastDate: end));
      }
    });
    return warnings.toList();
  }

  static Future<List<String>> generate(Database db, DateTime monday, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1}) async {
    List<String> result = [];
    await db.transaction((tx) async {
      result = await _generateWeek(tx, monday, openDays, priorityDays: priorityDays, minStaffPerDay: minStaffPerDay);
    });
    return result;
  }

  static Future<List<String>> _generateWeek(DatabaseExecutor db, DateTime monday, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1, DateTime? lastDate}) async {
    if (openDays.length < 5) throw StateError('A loja precisa funcionar em pelo menos cinco dias.');
    final people = await db.query('employees', where: 'active=1', orderBy: 'store,name');
    if (people.isEmpty) throw StateError('Cadastre funcionários antes de gerar a escala.');
    if (minStaffPerDay < 1) throw StateError('O mínimo de funcionários por dia deve ser pelo menos 1.');
    final teamSizes = <String, int>{};
    for (final person in people) {
      final store = person['store'] as String;
      teamSizes[store] = (teamSizes[store] ?? 0) + 1;
    }
    for (final entry in teamSizes.entries) {
      if (entry.value < minStaffPerDay) {
        throw StateError('A loja ' + entry.key + ' tem ' + entry.value.toString() + ' funcionário(s), mas o mínimo configurado é ' + minStaffPerDay.toString() + '. Ajuste a regra ou cadastre mais pessoas.');
      }
    }
    final warnings = <String>[];
    final weekIndex = monday.difference(DateTime(2024, 1, 1)).inDays ~/ 7;

    {
      final tx = db;
      final offCountsByStore = <String, List<int>>{};
      for (var index = 0; index < people.length; index++) {
        final e = people[index];
        final id = e['id'] as int;
        final store = e['store'] as String;
        final offCounts = offCountsByStore.putIfAbsent(store, () => List.filled(7, 0));
        final maxOffPerDay = teamSizes[store]! - minStaffPerDay;
        final options = <Map<String, Object?>>[];

        final outside = await tx.query('assignments', columns: ['work_date'],
          where: 'employee_id=? AND worked=1 AND (work_date < ? OR work_date > ?)',
          whereArgs: [id, iso(monday), iso(monday.add(const Duration(days: 6)))]);
        final outsideDates = outside.map((r) => r['work_date'] as String).toList();

        for (var a = 0; a < 7; a++) {
          for (var b = a + 1; b < 7; b++) {
            final off = {a, b};
            final work = List.generate(7, (i) => i).where((i) => !off.contains(i)).toSet();
            if (work.length != 5 || work.any((day) => !openDays.contains(day))) continue;
            if (!respectsMinimumStaffing(off, offCounts, maxOffPerDay, openDays)) continue;
            final dates = List.generate(7, (i) => monday.add(Duration(days: i)))
              .where((d) => work.contains(d.weekday - 1)).map(iso).toList();
            if (sixDayViolation([...outsideDates, ...dates]) != null) continue;
            final priorityPenalty = off.where(priorityDays.contains).length * 100000;
            final fairnessPenalty = off.fold<int>(0, (sum, day) => sum + offCounts[day] * 1000);
            final rotation = (a + b + index + weekIndex.abs()) % 7;
            options.add({'off': off, 'dates': dates, 'score': priorityPenalty + fairnessPenalty + rotation});
          }
        }

        if (options.isEmpty) {
          warnings.add('${e['name']} não possui combinação segura nesta semana; escala anterior preservada.');
          continue;
        }
        options.sort((a, b) => (a['score'] as int).compareTo(b['score'] as int));
        final chosen = options.first;
        final dates = chosen['dates'] as List<String>;
        final off = chosen['off'] as Set<int>;
        for (final day in off) { offCounts[day]++; }

        await tx.delete('assignments', where: 'employee_id=? AND work_date BETWEEN ? AND ?',
          whereArgs: [id, iso(monday), iso(monday.add(const Duration(days: 6)))]);
        for (var i = 0; i < 7; i++) {
          final date = monday.add(Duration(days: i));
          if (lastDate != null && date.isAfter(lastDate)) continue;
          await tx.insert('assignments', {'employee_id': id, 'work_date': iso(date), 'worked': dates.contains(iso(date)) ? 1 : 0},
            conflictAlgorithm: ConflictAlgorithm.replace);
        }
        final shift = effectiveShift(e);
        final target = shift['target_hours'] as int;
        final base = shift['base_minutes'] as int;
        if (base != target * 60 ~/ 5) {
          final daily = shift['daily_minutes'] as int;
          warnings.add('${e['name']}: jornada ajustada para $target h/semana (${daily ~/ 60}h${(daily % 60).toString().padLeft(2, '0')} por dia).');
        }
      }

      // Final safeguard: never commit a generated week that violates the configured
      // minimum staffing level, including when an employee had no valid combination.
      for (final entry in teamSizes.entries) {
        for (final dayIndex in openDays) {
          final day = monday.add(Duration(days: dayIndex));
          if (lastDate != null && day.isAfter(lastDate)) continue;
          final date = iso(day);
          final result = await tx.rawQuery(
            'SELECT COUNT(*) AS staff_count FROM assignments a INNER JOIN employees e ON e.id=a.employee_id WHERE e.active=1 AND e.store=? AND a.work_date=? AND a.worked=1',
            [entry.key, date],
          );
          final working = (result.first['staff_count'] as num).toInt();
          if (working < minStaffPerDay) {
            throw StateError('Não foi possível manter o mínimo de $minStaffPerDay funcionário(s) na loja ${entry.key} em $date. Ajuste a escala ou a quantidade mínima.');
          }
        }
      }
    }
    return warnings;
  }

  static Future<String?> swap(Database db, int a, int b, DateTime date) async {
    if (a == b) return 'Selecione duas pessoas diferentes.';
    return db.transaction((tx) async {
      final people = await tx.query('employees', where: 'id IN (?,?)', whereArgs: [a, b]);
      if (people.length != 2) return 'Funcionário não encontrado.';
      if (people[0]['store'] != people[1]['store']) return 'A troca só pode ocorrer entre pessoas da mesma loja.';
      final day = iso(date);
      final rows = await tx.query('assignments', where: 'employee_id IN (?,?) AND work_date=?', whereArgs: [a, b, day]);
      if (rows.length != 2) return 'Gere a escala do mês antes da troca.';
      final wa = rows.firstWhere((r) => r['employee_id'] == a)['worked'] as int;
      final wb = rows.firstWhere((r) => r['employee_id'] == b)['worked'] as int;
      if (wa == wb) return 'Um funcionário precisa trabalhar e o outro estar de folga.';
      await tx.update('assignments', {'worked': wb}, where: 'employee_id=? AND work_date=?', whereArgs: [a, day]);
      await tx.update('assignments', {'worked': wa}, where: 'employee_id=? AND work_date=?', whereArgs: [b, day]);

      for (final id in [a, b]) {
        final monday = mondayOf(date), sunday = monday.add(const Duration(days: 6));
        final week = await tx.query('assignments', columns: ['work_date'],
          where: 'employee_id=? AND work_date BETWEEN ? AND ? AND worked=1', whereArgs: [id, iso(monday), iso(sunday)]);
        final all = await tx.query('assignments', columns: ['work_date'],
          where: 'employee_id=? AND worked=1', whereArgs: [id]);
        final stored = await tx.query('assignments', columns: ['work_date'],
          where: 'employee_id=? AND work_date BETWEEN ? AND ?', whereArgs: [id, iso(monday), iso(sunday)]);
        // Semana completa: exatamente 5 dias; semana parcial (fim do mês): no máximo 5.
        final weekBroken = stored.length >= 7 ? week.length != 5 : week.length > 5;
        if (weekBroken || sixDayViolation(all.map((r) => r['work_date'] as String).toList()) != null) {
          await tx.update('assignments', {'worked': wa}, where: 'employee_id=? AND work_date=?', whereArgs: [a, day]);
          await tx.update('assignments', {'worked': wb}, where: 'employee_id=? AND work_date=?', whereArgs: [b, day]);
          return 'Troca bloqueada: quebraria o 5×2 ou criaria seis dias consecutivos.';
        }
      }
      return null;
    });
  }
}
