import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:escala_inteligente/domain/schedule_engine.dart';
import 'package:escala_inteligente/reports/executive_report.dart';

List<DateTime> _week() => List.generate(7, (i) => DateTime(2026, 11, 30 + i));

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

/// Cria as linhas de escala: o funcionário trabalha em todos os dias, exceto
/// nos índices informados em [off] (0 = segunda ... 6 = domingo).
List<Map<String, Object?>> _assignments(
    int id, Set<int> off, List<DateTime> week) {
  return [
    for (var i = 0; i < 7; i++)
      {
        'employee_id': id,
        'work_date': ScheduleEngine.iso(week[i]),
        'worked': off.contains(i) ? 0 : 1,
      }
  ];
}

bool _isPdf(List<int> bytes) =>
    bytes.length > 4 && ascii.decode(bytes.sublist(0, 4)) == '%PDF';

void main() {
  group('ReportData.build', () {
    test('calcula cobertura diária, horas e alerta de equipe mínima', () {
      final week = _week();
      final employees = [
        _employee(1, 'Ana Souza', 'Caixa', 'Centro'),
        _employee(2, 'Bruno Lima', 'Vendedor', 'Centro'),
        _employee(3, 'Carla Dias', 'Gerente', 'Centro'),
      ];
      final assignments = [
        ..._assignments(1, {5, 6}, week),
        ..._assignments(2, {0, 6}, week),
        ..._assignments(3, {1, 6}, week),
      ];

      final data = ReportData.build(
        week: week,
        employees: employees,
        assignments: assignments,
        swapLogs: const [],
        targetHours: 42,
        minStaffPerDay: 2,
        openDays: {0, 1, 2, 3, 4, 5, 6},
        priorityDays: {4},
        generatedAt: DateTime(2026, 12, 5, 9, 30),
      );

      expect(data.hasSchedule, isTrue);
      expect(data.peopleCount, 3);
      expect(data.storeCount, 1);
      expect(data.dailyCoverage, [2, 2, 3, 3, 3, 2, 0]);
      expect(data.employees.every((e) => e.workedDays == 5), isTrue);
      // 42h semanais = 8,4h por dia x 5 dias.
      expect(data.employees.first.hours, closeTo(42.0, 0.001));
      expect(data.totalHours, closeTo(126.0, 0.001));
      expect(
        data.alerts.any((a) => a.contains('Centro') && a.contains('Domingo')),
        isTrue,
      );
      expect(data.stores.single.belowMinDays, 1);
    });

    test('semana sem escala gerada avisa e não quebra', () {
      final data = ReportData.build(
        week: _week(),
        employees: [_employee(1, 'Ana Souza', 'Caixa', 'Centro')],
        assignments: const [],
        swapLogs: const [],
        targetHours: 42,
        minStaffPerDay: 1,
        openDays: {0, 1, 2, 3, 4, 5, 6},
        priorityDays: {},
      );

      expect(data.hasSchedule, isFalse);
      expect(data.dailyCoverage.every((v) => v == null), isTrue);
      expect(data.alerts.first, contains('ainda não foi gerada'));
    });

    test('inclui apenas trocas da semana exibida', () {
      final week = _week();
      final data = ReportData.build(
        week: week,
        employees: [_employee(1, 'Ana Souza', 'Caixa', 'Centro')],
        assignments: _assignments(1, {5, 6}, week),
        swapLogs: [
          {
            'work_date': '2026-12-02',
            'employee_a_name': 'Ana Souza',
            'employee_b_name': 'Bruno Lima',
            'reason': 'Consulta médica',
          },
          {
            'work_date': '2026-10-01',
            'employee_a_name': 'Ana Souza',
            'employee_b_name': 'Bruno Lima',
            'reason': 'Fora da semana',
          },
        ],
        targetHours: 42,
        minStaffPerDay: 1,
        openDays: {0, 1, 2, 3, 4, 5, 6},
        priorityDays: {},
      );

      expect(data.swaps, hasLength(1));
      expect(data.swaps.single, contains('Consulta médica'));
    });
  });

  group('buildExecutiveReport', () {
    test('gera um PDF válido com duas lojas e várias páginas', () async {
      final week = _week();
      final employees = <Map<String, Object?>>[];
      final assignments = <Map<String, Object?>>[];
      for (var i = 1; i <= 26; i++) {
        final store = i <= 18 ? 'Shopping Iguatemi' : 'Centro';
        employees.add(_employee(i, 'Colaborador Exemplo $i', 'Vendedor', store));
        assignments.addAll(_assignments(i, {i % 7, (i + 3) % 7}, week));
      }

      final data = ReportData.build(
        week: week,
        employees: employees,
        assignments: assignments,
        swapLogs: const [],
        targetHours: 42,
        minStaffPerDay: 3,
        openDays: {0, 1, 2, 3, 4, 5, 6},
        priorityDays: {4, 5},
      );

      final bytes = await buildExecutiveReport(data);
      expect(_isPdf(bytes), isTrue);
      expect(bytes.length, greaterThan(5000));
    });

    test('gera PDF mesmo sem escala e sem funcionários', () async {
      final empty = ReportData.build(
        week: _week(),
        employees: const [],
        assignments: const [],
        swapLogs: const [],
        targetHours: 40,
        minStaffPerDay: 1,
        openDays: {0, 1, 2, 3, 4, 5, 6},
        priorityDays: {},
      );
      expect(_isPdf(await buildExecutiveReport(empty)), isTrue);

      final noSchedule = ReportData.build(
        week: _week(),
        employees: [_employee(1, 'Ana Souza', 'Caixa', 'Centro')],
        assignments: const [],
        swapLogs: const [],
        targetHours: 42,
        minStaffPerDay: 1,
        openDays: {0, 1, 2, 3, 4, 5, 6},
        priorityDays: {},
      );
      expect(_isPdf(await buildExecutiveReport(noSchedule)), isTrue);
    });
  });
}
