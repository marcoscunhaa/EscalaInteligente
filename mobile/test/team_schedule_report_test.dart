import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:escala_inteligente/domain/schedule_engine.dart';
import 'package:escala_inteligente/reports/team_schedule_report.dart';

// Período de 31 dias a partir de 14/12/2026 (segunda-feira).
List<DateTime> _days() => ScheduleEngine.periodDays(DateTime(2026, 12, 14));

Map<String, Object?> _employee(int id, String name, String role, String store) => {
      'id': id,
      'name': name,
      'role': role,
      'store': store,
      'shift1_start': '08:00',
      'shift1_end': '12:00',
      'shift2_start': '14:00',
      'shift2_end': '18:00',
      'target_hours': 42.0,
    };

/// Trabalha todos os dias, exceto quando o dia da semana (0 = segunda) está em [off].
List<Map<String, Object?>> _assignments(int id, Set<int> off, List<DateTime> days) => [
      for (final d in days)
        {
          'employee_id': id,
          'work_date': ScheduleEngine.iso(d),
          'worked': off.contains(d.weekday - 1) ? 0 : 1,
        }
    ];

/// 1ª semana: folga segunda e domingo (trabalha o sábado). Demais: folga sábado e domingo.
List<Map<String, Object?>> _mixedAssignments(int id, List<DateTime> days) => [
      for (final d in days)
        {
          'employee_id': id,
          'work_date': ScheduleEngine.iso(d),
          'worked': (d.isBefore(DateTime(2026, 12, 21)) ? {0, 6} : {5, 6}).contains(d.weekday - 1) ? 0 : 1,
        }
    ];

/// Semana 1: sábado e domingo trabalhados; semana 2: só o sábado; demais: fim de semana de folga.
List<Map<String, Object?>> _threeKindsAssignments(int id, List<DateTime> days) => [
      for (final d in days)
        {
          'employee_id': id,
          'work_date': ScheduleEngine.iso(d),
          'worked': (d.isBefore(DateTime(2026, 12, 21))
                  ? {0, 1}
                  : d.isBefore(DateTime(2026, 12, 28))
                      ? {0, 6}
                      : {5, 6})
              .contains(d.weekday - 1)
              ? 0
              : 1,
        }
    ];

bool _isPdf(List<int> bytes) =>
    bytes.length > 4 && ascii.decode(bytes.sublist(0, 4)) == '%PDF';

int _pageCount(List<int> bytes) =>
    RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;

void main() {
  group('TeamScheduleData', () {
    test('lista as equipes sem repetição e em ordem alfabética', () {
      final teams = TeamScheduleData.teamsOf([
        _employee(1, 'Ana', 'Caixa', 'Shopping'),
        _employee(2, 'Bia', 'Caixa', 'Centro'),
        _employee(3, 'Caio', 'Caixa', 'Shopping'),
      ]);
      expect(teams, ['Centro', 'Shopping']);
    });

    test('com sábado em meio período as horas do mês continuam fechando a meta semanal', () {
      final days = _days();
      final data = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [_employee(1, 'Bruno Lima', 'Vendedor', 'Centro')],
        // folga segunda e domingo: trabalha de terça a sábado (sábado é meio período)
        assignments: _assignments(1, {0, 6}, days),
        halfDays: {5},
      );
      final bruno = data.members.single;
      // 4 semanas completas de 42h + terça e quarta da semana parcial (2 × 8h24).
      expect(bruno.plannedMinutes, 4 * 2520 + 2 * 504);
      expect(bruno.plannedMinutes, bruno.workedDays * 504);
    });

    test('informa o horário de cada tipo de semana quando há meio período', () {
      final days = _days();
      final data = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [_employee(1, 'Bruno Lima', 'Vendedor', 'Centro')],
        // 1ª semana trabalha o sábado (meio período); as demais folgam sábado e domingo.
        assignments: _mixedAssignments(1, days),
        halfDays: {5},
      );
      final plans = data.members.single.plans;
      expect(plans.map((p) => p.halfWorked), [0, 1]);
      expect(plans[0].note, 'Intervalo reduzido em 24 min para completar a meta.');
      expect(plans[1].periods, ['08:00 - 12:00', '13:00 - 18:20']);
      expect(plans[1].halfPeriod, '08:00 - 12:40');
      expect(plans[1].note,
          'Intervalo reduzido em 60 min e saída estendida em 20 min para completar a meta.');
    });

    test('o PDF cabe em uma página com um, dois e três tipos de semana', () async {
      final days = _days();
      final one = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [_employee(1, 'Bruno Lima', 'Vendedor', 'Centro')],
        assignments: _assignments(1, {5, 6}, days),
      );
      final two = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [_employee(1, 'Bruno Lima', 'Vendedor', 'Centro')],
        assignments: _mixedAssignments(1, days),
        halfDays: {5},
      );
      final three = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [
          {..._employee(1, 'Bruno Lima', 'Vendedor', 'Centro'), 'target_hours': 40.0},
        ],
        assignments: _threeKindsAssignments(1, days),
        halfDays: {5, 6},
      );
      expect(one.members.single.plans, hasLength(1));
      expect(two.members.single.plans, hasLength(2));
      expect(three.members.single.plans.map((p) => p.halfWorked), [0, 1, 2]);
      for (final data in [one, two, three]) {
        final bytes = await buildTeamScheduleReport(data);
        expect(_isPdf(bytes), isTrue);
        expect(_pageCount(bytes), 1);
      }
    });

    test('filtra a equipe escolhida e calcula dias, folgas e horas', () {
      final days = _days();
      final data = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [
          _employee(1, 'Bruno Lima', 'Vendedor', 'Centro'),
          _employee(2, 'Ana Souza', 'Caixa', 'Centro'),
          _employee(3, 'Outra Loja', 'Caixa', 'Shopping'),
        ],
        assignments: [
          ..._assignments(1, {5, 6}, days),
          ..._assignments(2, {0, 6}, days),
          ..._assignments(3, {6}, days),
        ],
      );

      expect(data.members.map((m) => m.name), ['Ana Souza', 'Bruno Lima']);
      expect(data.hasSchedule, isTrue);
      final bruno = data.members.last;
      expect(bruno.states, hasLength(days.length));
      expect(bruno.workedDays + bruno.offDays, days.length);
      // 42h semanais = 8h24 por dia (504 min).
      expect(bruno.dailyMinutes, 504);
      expect(bruno.plannedMinutes, bruno.workedDays * 504);
    });

    test('colaborador sem escala gerada fica sem estados', () {
      final data = TeamScheduleData.build(
        team: 'Centro',
        days: _days(),
        employees: [_employee(1, 'Ana Souza', 'Caixa', 'Centro')],
        assignments: const [],
      );
      expect(data.hasSchedule, isFalse);
      expect(data.members.single.states.every((s) => s == null), isTrue);
    });

    test('nome do arquivo não tem acento nem espaço', () {
      final data = TeamScheduleData.build(
        team: 'Shopping Iguatemi São José',
        days: _days(),
        employees: const [],
        assignments: const [],
      );
      expect(teamReportFileName(data), 'escala_shopping_iguatemi_sao_jose_2026-12-14.pdf');
    });
  });

  group('buildTeamScheduleReport', () {
    test('gera uma página por colaborador da equipe', () async {
      final days = _days();
      final employees = <Map<String, Object?>>[];
      final assignments = <Map<String, Object?>>[];
      for (var i = 1; i <= 5; i++) {
        employees.add(_employee(i, 'Colaborador $i', 'Vendedor', 'Centro'));
        assignments.addAll(_assignments(i, {i % 7, (i + 3) % 7}, days));
      }
      employees.add(_employee(9, 'De Outra Loja', 'Caixa', 'Shopping'));

      final data = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: employees,
        assignments: assignments,
      );
      final bytes = await buildTeamScheduleReport(data);
      expect(_isPdf(bytes), isTrue);
      expect(_pageCount(bytes), 5);
    });

    test('gera PDF sem escala e com equipe vazia', () async {
      final days = _days();
      final noSchedule = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [_employee(1, 'Ana Souza', 'Caixa', 'Centro')],
        assignments: const [],
      );
      expect(_isPdf(await buildTeamScheduleReport(noSchedule)), isTrue);

      final empty = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: const [],
        assignments: const [],
      );
      expect(_isPdf(await buildTeamScheduleReport(empty)), isTrue);
    });

    test('período que começa no domingo (6 linhas) cabe em uma página', () async {
      final days = ScheduleEngine.periodDays(DateTime(2026, 11, 1));
      final data = TeamScheduleData.build(
        team: 'Centro',
        days: days,
        employees: [_employee(1, 'Ana Souza', 'Caixa', 'Centro')],
        assignments: _assignments(1, {5, 6}, days),
      );
      expect(_pageCount(await buildTeamScheduleReport(data)), 1);
    });
  });
}
