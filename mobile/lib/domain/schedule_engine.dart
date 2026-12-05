import 'dart:convert';

import 'package:sqflite/sqflite.dart';

/// Regra de um dia da semana: horário normal (sem [start]/[end]) ou reduzido
/// (ex.: domingo das 08:00 às 12:00). Dias fechados ficam fora de `open_days`.
class DayRule {
  const DayRule({this.start, this.end});
  final String? start;
  final String? end;
  bool get reduced => start != null && end != null;
  int get minutes =>
      reduced ? ScheduleEngine.toMinutes(end!) - ScheduleEngine.toMinutes(start!) : 0;
}

class ScheduleEngine {
  static DateTime mondayOf(DateTime d) => DateTime(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));
  static String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  static int toMinutes(String value) => _minutes(value);
  static int _minutes(String value) { final p = value.split(':'); return int.parse(p[0]) * 60 + int.parse(p[1]); }
  static String _clock(int value) {
    final n = value % (24 * 60);
    return '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
  }

  static Map<String, Object?> effectiveShift(Map<String, Object?> employee, {int? dailyMinutes}) {
    final start1 = employee['shift1_start'] as String;
    final end1 = employee['shift1_end'] as String;
    final start2 = employee['shift2_start'] as String?;
    final end2 = employee['shift2_end'] as String?;
    final first = _minutes(end1) - _minutes(start1);
    final second = start2 == null || end2 == null ? 0 : _minutes(end2) - _minutes(start2);
    final base = first + second;
    final target = (employee['target_hours'] as num?)?.toInt() ?? 42;
    final targetDaily = dailyMinutes ?? target * 60 ~/ 5;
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

  static Map<int, DayRule> parseDayRules(Object? raw) {
    if (raw is! String || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final rules = <int, DayRule>{};
      decoded.forEach((k, v) {
        final m = v as Map<String, dynamic>;
        if (m['start'] != null && m['end'] != null) {
          rules[int.parse(k)] = DayRule(start: m['start'] as String, end: m['end'] as String);
        }
      });
      return rules;
    } catch (_) {
      return {};
    }
  }

  static String encodeDayRules(Map<int, DayRule> rules) => jsonEncode({
        for (final e in rules.entries)
          if (e.value.reduced) '${e.key}': {'start': e.value.start, 'end': e.value.end}
      });

  /// Minutos trabalhados em cada dia de trabalho ([workedIso]). Dias reduzidos
  /// valem a duração da janela; numa semana completa de 5 dias, os demais dias
  /// absorvem o restante da meta semanal (limitado a 10 h por dia).
  /// [lastDate] é o fim do período: semanas que o ultrapassam são parciais.
  static Map<String, int> workedMinutes(Map<String, Object?> employee, Iterable<String> workedIso, Map<int, DayRule> rules, {DateTime? lastDate}) {
    final target = (employee['target_hours'] as num?)?.toInt() ?? 42;
    final std = target * 60 ~/ 5;
    final byWeek = <String, List<DateTime>>{};
    for (final d in workedIso.map(DateTime.parse)) {
      byWeek.putIfAbsent(iso(mondayOf(d)), () => []).add(d);
    }
    final result = <String, int>{};
    for (final entry in byWeek.entries) {
      final monday = DateTime.parse(entry.key);
      final fullWeek = lastDate == null || !monday.add(const Duration(days: 6)).isAfter(lastDate);
      final reducedDays = entry.value.where((d) => rules[d.weekday - 1]?.reduced ?? false).toList();
      final normalDays = entry.value.length - reducedDays.length;
      var normal = std;
      if (fullWeek && entry.value.length == 5 && reducedDays.isNotEmpty && normalDays > 0) {
        final reducedSum = reducedDays.fold<int>(0, (a, d) => a + rules[d.weekday - 1]!.minutes);
        normal = ((target * 60 - reducedSum) ~/ normalDays).clamp(0, 600);
      }
      for (final d in entry.value) {
        final rule = rules[d.weekday - 1];
        result[iso(d)] = (rule != null && rule.reduced) ? rule.minutes : normal;
      }
    }
    return result;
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

  /// Maior sequência de dias consecutivos em [work] e a sequência que termina em [last].
  static (int longest, int trailing) _runs(Set<DateTime> work, DateTime from, DateTime last) {
    var run = 0, longest = 0;
    for (var d = from; !d.isAfter(last); d = d.add(const Duration(days: 1))) {
      if (work.contains(d)) { run++; if (run > longest) longest = run; } else { run = 0; }
    }
    return (longest, run);
  }

  /// Planeja uma semana (segunda a domingo) por loja, com busca (backtracking):
  /// - cada pessoa folga 2 dias na semana, em quaisquer dias (não precisam ser seguidos);
  /// - nenhum dia fica abaixo do mínimo de funcionários da loja;
  /// - nunca mais de 6 dias de trabalho seguidos (inclusive na virada de semana);
  /// - se for impossível dar 2 folgas a todos, a semana pode ter de 1 a 3 folgas
  ///   (mínimo legal de 1 descanso semanal), compensadas na semana seguinte;
  /// - a folga cai no domingo ao menos uma vez a cada 3 semanas (Lei 10.101/2000, art. 6º).
  static Future<List<String>> _generateWeek(DatabaseExecutor tx, DateTime monday, Set<int> openDays, {Set<int> priorityDays = const {}, int minStaffPerDay = 1, DateTime? lastDate}) async {
    if (openDays.length < 5) throw StateError('A loja precisa funcionar em pelo menos cinco dias.');
    final people = await tx.query('employees', where: 'active=1', orderBy: 'store,name');
    if (people.isEmpty) throw StateError('Cadastre funcionários antes de gerar a escala.');
    if (minStaffPerDay < 1) throw StateError('O mínimo de funcionários por dia deve ser pelo menos 1.');
    final byStore = <String, List<Map<String, Object?>>>{};
    for (final person in people) {
      byStore.putIfAbsent(person['store'] as String, () => []).add(person);
    }
    for (final entry in byStore.entries) {
      if (entry.value.length < minStaffPerDay) {
        throw StateError('A loja ${entry.key} tem ${entry.value.length} funcionário(s), mas o mínimo configurado é $minStaffPerDay. Ajuste a regra ou cadastre mais pessoas.');
      }
    }
    final warnings = <String>[];
    final weekIndex = monday.difference(DateTime(2024, 1, 1)).inDays ~/ 7;
    final sunday = monday.add(const Duration(days: 6));
    final closed = {0, 1, 2, 3, 4, 5, 6}.difference(openDays);
    final window = DateTime(monday.year, monday.month, monday.day - 10);
    final windowEnd = DateTime(monday.year, monday.month, monday.day + 16);
    final prevWeekStart = DateTime(monday.year, monday.month, monday.day - 7);

    for (final entry in byStore.entries) {
      final team = entry.value;
      final n = team.length;
      final maxOff = n - minStaffPerDay;

      // Contexto de cada pessoa (dias vizinhos já gravados).
      final neighbours = <List<DateTime>>[];
      final needsSunday = <bool>[];
      final prevOffs = <int>[];
      for (final e in team) {
        final id = e['id'] as int;
        final near = await tx.query('assignments', columns: ['work_date'],
          where: 'employee_id=? AND worked=1 AND work_date BETWEEN ? AND ? AND (work_date < ? OR work_date > ?)',
          whereArgs: [id, iso(window), iso(windowEnd), iso(monday), iso(sunday)]);
        neighbours.add(near.map((r) => DateTime.parse(r['work_date'] as String)).toList());
        final past = await tx.query('assignments', columns: ['work_date', 'worked'],
          where: 'employee_id=? AND work_date BETWEEN ? AND ?',
          whereArgs: [id, iso(DateTime(monday.year, monday.month, monday.day - 14)), iso(monday.subtract(const Duration(days: 1)))]);
        needsSunday.add(!past.any((r) => r['worked'] == 0 && DateTime.parse(r['work_date'] as String).weekday == DateTime.sunday));
        final lastWeek = past.where((r) => !DateTime.parse(r['work_date'] as String).isBefore(prevWeekStart)).toList();
        prevOffs.add(lastWeek.length >= 7 ? lastWeek.where((r) => r['worked'] == 0).length : 2);
      }

      List<List<Map<String, Object?>>> buildCandidates(Set<int> sizes) {
        return List.generate(n, (index) {
          final list = <Map<String, Object?>>[];
          for (var mask = 1; mask < 128; mask++) {
            final off = [for (var d = 0; d < 7; d++) if (mask & (1 << d) != 0) d];
            if (!sizes.contains(off.length)) continue;
            if (!closed.every(off.contains)) continue;
            final workDays = [for (var d = 0; d < 7; d++) if (mask & (1 << d) == 0) d];
            final dates = workDays.map((d) => monday.add(Duration(days: d))).toList();
            final all = {...neighbours[index], ...dates};
            if (sixDayViolation(all.map(iso).toList()) != null) continue;
            final runs = _runs(all, window, sunday);
            var score = off.where(priorityDays.contains).length * 100000;
            score += runs.$1 * 40 + runs.$2 * 150;
            if (needsSunday[index] && openDays.contains(6) && !off.contains(6)) score += 3000;
            if (off.length == 1) score += 20000;
            if (off.length == 3 && prevOffs[index] >= 2) score += 20000;
            score += (off.fold<int>(0, (a, b) => a + b) + index + weekIndex.abs()) % 7;
            list.add({'off': off, 'dates': dates, 'score': score});
          }
          return list;
        });
      }

      List<Map<String, Object?>>? solve(Set<int> sizes) {
        final cands = buildCandidates(sizes);
        final counts = List.filled(7, 0);
        final chosen = List<Map<String, Object?>?>.filled(n, null);
        var nodes = 0;
        bool dfs(int i) {
          if (i == n) return true;
          if (++nodes > 60000) return false;
          final scored = <(int, Map<String, Object?>)>[];
          for (final c in cands[i]) {
            final off = c['off'] as List<int>;
            if (off.any((d) => openDays.contains(d) && counts[d] >= maxOff)) continue;
            scored.add(((c['score'] as int) + off.fold<int>(0, (a, d) => a + counts[d] * 1000), c));
          }
          scored.sort((x, y) => x.$1.compareTo(y.$1));
          for (final item in scored) {
            final off = item.$2['off'] as List<int>;
            for (final d in off) { counts[d]++; }
            chosen[i] = item.$2;
            if (dfs(i + 1)) return true;
            for (final d in off) { counts[d]--; }
          }
          return false;
        }
        return dfs(0) ? chosen.cast<Map<String, Object?>>() : null;
      }

      var plan = solve({2});
      var flexible = false;
      if (plan == null) {
        plan = solve({1, 2, 3});
        flexible = true;
      }
      if (plan == null) {
        throw StateError('Não foi possível montar as folgas da loja ${entry.key} na semana de ${iso(monday)} respeitando o mínimo de $minStaffPerDay funcionário(s) por dia. Reduza o mínimo ou cadastre mais pessoas.');
      }

      for (var index = 0; index < n; index++) {
        final e = team[index];
        final id = e['id'] as int;
        final dates = (plan[index]['dates'] as List<DateTime>).map(iso).toSet();
        final offCount = 7 - dates.length;
        if (flexible && offCount != 2) {
          warnings.add('${e['name']}: semana de ${iso(monday)} com $offCount folga(s); a diferença é compensada em outra semana.');
        }
        await tx.delete('assignments', where: 'employee_id=? AND work_date BETWEEN ? AND ?',
          whereArgs: [id, iso(monday), iso(sunday)]);
        for (var i = 0; i < 7; i++) {
          final date = monday.add(Duration(days: i));
          if (lastDate != null && date.isAfter(lastDate)) continue;
          await tx.insert('assignments', {'employee_id': id, 'work_date': iso(date), 'worked': dates.contains(iso(date)) ? 1 : 0},
            conflictAlgorithm: ConflictAlgorithm.replace);
        }
        final shift = effectiveShift(e);
        final target = shift['target_hours'] as int;
        if (shift['base_minutes'] != target * 60 ~/ 5) {
          final daily = shift['daily_minutes'] as int;
          warnings.add('${e['name']}: jornada ajustada para $target h/semana (${daily ~/ 60}h${(daily % 60).toString().padLeft(2, '0')} por dia).');
        }
      }

      // Conferência final do mínimo de pessoas por dia.
      for (final dayIndex in openDays) {
        final day = monday.add(Duration(days: dayIndex));
        if (lastDate != null && day.isAfter(lastDate)) continue;
        final result = await tx.rawQuery(
          'SELECT COUNT(*) AS staff_count FROM assignments a INNER JOIN employees e ON e.id=a.employee_id WHERE e.active=1 AND e.store=? AND a.work_date=? AND a.worked=1',
          [entry.key, iso(day)],
        );
        if ((result.first['staff_count'] as num).toInt() < minStaffPerDay) {
          throw StateError('Não foi possível manter o mínimo de $minStaffPerDay funcionário(s) na loja ${entry.key} em ${iso(day)}.');
        }
      }
    }
    return warnings;
  }

  /// Troca de folga: quem trabalha em [date] passa a folgar e quem folgava passa a
  /// trabalhar. Para ninguém ficar sem as 2 folgas da semana, o app escolhe um dia de
  /// compensação em que a troca se inverte (preferindo a mesma semana; se não houver,
  /// uma semana vizinha, com 4 a 6 dias de trabalho). Nunca permite 6 dias seguidos.
  /// Retorna o erro (se houver) e a data de compensação usada.
  static Future<({String? error, String? compDate})> swap(Database db, int a, int b, DateTime date) async {
    if (a == b) return (error: 'Selecione duas pessoas diferentes.', compDate: null);
    return db.transaction((tx) async {
      final people = await tx.query('employees', where: 'id IN (?,?)', whereArgs: [a, b]);
      if (people.length != 2) return (error: 'Funcionário não encontrado.', compDate: null);
      if (people[0]['store'] != people[1]['store']) {
        return (error: 'A troca só pode ocorrer entre pessoas da mesma loja.', compDate: null);
      }
      final day = iso(date);
      final settings = await tx.query('settings', where: 'id=1');
      final openDays = (jsonDecode(settings.first['open_days'] as String) as List).cast<int>().toSet();

      Future<Map<String, int>> load(int id) async {
        final rows = await tx.query('assignments', where: 'employee_id=?', whereArgs: [id]);
        return {for (final r in rows) r['work_date'] as String: r['worked'] as int};
      }

      final sa = await load(a), sb = await load(b);
      if (!sa.containsKey(day) || !sb.containsKey(day)) {
        return (error: 'Gere a escala do mês antes da troca.', compDate: null);
      }
      if (sa[day] == sb[day]) {
        return (error: 'Um funcionário precisa trabalhar e o outro estar de folga.', compDate: null);
      }
      // giver trabalha em [day] e passa a folgar; taker folga e passa a trabalhar.
      final giverId = sa[day] == 1 ? a : b;
      final giver = giverId == a ? sa : sb;
      final taker = giverId == a ? sb : sa;
      final takerId = giverId == a ? b : a;

      int weekCount(Map<String, int> m, DateTime monday) {
        var c = 0;
        for (var i = 0; i < 7; i++) { if (m[iso(monday.add(Duration(days: i)))] == 1) c++; }
        return c;
      }
      bool weekFull(Map<String, int> m, DateTime monday) =>
          List.generate(7, (i) => m.containsKey(iso(monday.add(Duration(days: i))))).every((v) => v);

      bool valid(Map<String, int> m, Set<DateTime> mondays, bool sameWeek) {
        if (sixDayViolation([for (final e in m.entries) if (e.value == 1) e.key]) != null) return false;
        if (sameWeek) return true;
        for (final monday in mondays) {
          if (!weekFull(m, monday)) continue;
          final c = weekCount(m, monday);
          if (c < 4 || c > 6) return false;
        }
        return true;
      }

      final baseMonday = mondayOf(date);
      final candidates = <DateTime>[];
      for (final key in giver.keys) {
        final d = DateTime.parse(key);
        if (key == day || giver[key] != 0 || taker[key] != 1) continue;
        if (!openDays.contains(d.weekday - 1)) continue;
        if (d.difference(date).inDays.abs() > 21) continue;
        candidates.add(d);
      }
      int rank(DateTime d) =>
          (mondayOf(d) == baseMonday ? 0 : 1000) + d.difference(date).inDays.abs();
      candidates.sort((x, y) => rank(x).compareTo(rank(y)));

      for (final d in candidates) {
        final key = iso(d);
        final sameWeek = mondayOf(d) == baseMonday;
        final g = Map<String, int>.from(giver);
        g[day] = 0;
        g[key] = 1;
        final t = Map<String, int>.from(taker);
        t[day] = 1;
        t[key] = 0;
        final mondays = {baseMonday, mondayOf(d)};
        if (!valid(g, mondays, sameWeek) || !valid(t, mondays, sameWeek)) continue;
        for (final entry in [(giverId, {day: 0, key: 1}), (takerId, {day: 1, key: 0})]) {
          for (final change in entry.$2.entries) {
            await tx.update('assignments', {'worked': change.value},
              where: 'employee_id=? AND work_date=?', whereArgs: [entry.$1, change.key]);
          }
        }
        return (error: null, compDate: key);
      }
      return (
        error: 'Troca bloqueada: não há um dia de compensação que mantenha as folgas semanais e evite seis dias seguidos.',
        compDate: null,
      );
    });
  }
}
