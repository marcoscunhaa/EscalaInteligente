import 'package:escala_inteligente/domain/schedule_engine.dart';
import 'package:escala_inteligente/widgets/schedule_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Dezembro/2026 a janeiro/2027 (31 dias), como no app.
  final days = [for (var i = 0; i < 31; i++) DateTime(2026, 12, 14 + i)];
  final states = <int?>[
    for (var i = 0; i < days.length; i++) (i % 7 == 0 || i % 7 == 6) ? 0 : 1,
  ];
  const plans = [
    ShiftPlan(
      halfWorked: 0,
      weeks: 2,
      halfWeekdays: [],
      periods: ['08:00 - 12:00', '14:36 - 19:00'],
      dailyMinutes: 504,
      note: 'Intervalo reduzido em 24 min para completar a meta.',
      adjustmentMinutes: 24,
    ),
    ShiftPlan(
      halfWorked: 1,
      weeks: 3,
      halfWeekdays: [6],
      periods: ['08:00 - 12:00', '13:40 - 19:00'],
      dailyMinutes: 560,
      halfPeriod: '08:00 - 12:40',
      halfMinutes: 280,
      halfNote: 'Meio período: saída estendida em 40 min.',
      adjustmentMinutes: 80,
    ),
  ];

  Future<void> pump(WidgetTester tester, Widget child, {double width = 360}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ));
  }

  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('resumo do mês e horários cabem em ${width.toInt()} px de largura', (tester) async {
      await pump(
        tester,
        Column(children: [
          MonthOverview(
            workDays: 21,
            offDays: 10,
            hours: 176,
            days: days,
            states: states,
            halfWeekdays: const {6},
            todayIso: '2026-12-20',
            startLabel: '14 dez',
            endLabel: '13 jan',
          ),
          const SizedBox(height: 12),
          const ShiftSummary(plans: plans),
        ]),
        width: width,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Manhã'.toUpperCase()), findsNWidgets(2));
      expect(find.text('Tarde'.toUpperCase()), findsNWidgets(2));
      expect(find.text('08:00 – 12:00'), findsNWidgets(2));
      expect(find.text('14:36 – 19:00'), findsOneWidget);
      expect(find.text('08:00 – 12:40'), findsOneWidget);
      expect(find.text('Semana normal'), findsOneWidget);
      expect(find.text('2 semanas'), findsOneWidget);
      expect(find.text('1 semana'), findsNothing);
      expect(find.text('Intervalo reduzido em 24 min para completar a meta.'), findsOneWidget);
    });

    testWidgets('calendário do mês cabe em ${width.toInt()} px de largura', (tester) async {
      await pump(
        tester,
        MonthCalendar(
          days: days,
          states: states,
          halfWeekdays: const {6},
          todayIso: '2026-12-20',
        ),
        width: width,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Seg'), findsOneWidget);
      expect(find.text('Dom'), findsOneWidget);
      // Primeiro dia do período e virada de mês mostram o mês.
      expect(find.text('DEZ'), findsOneWidget);
      expect(find.text('JAN'), findsOneWidget);
    });
  }

  testWidgets('turno contínuo mostra "Expediente" e um único bloco', (tester) async {
    await pump(
      tester,
      const ShiftSummary(plans: [
        ShiftPlan(
          halfWorked: 0,
          weeks: 4,
          halfWeekdays: [],
          periods: ['08:00 - 16:24'],
          dailyMinutes: 504,
        ),
      ]),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('EXPEDIENTE'), findsOneWidget);
    expect(find.text('08:00 – 16:24'), findsOneWidget);
    // Com um único tipo de semana não há título nem contagem de semanas.
    expect(find.text('Semana normal'), findsNothing);
  });

  testWidgets('legenda mostra meio período e hoje só quando pedidos', (tester) async {
    await pump(tester, const ScheduleLegend());
    expect(find.text('Meio período'), findsNothing);
    expect(find.text('Hoje'), findsNothing);
    await pump(tester, const ScheduleLegend(showHalf: true, showToday: true));
    expect(find.text('Meio período'), findsOneWidget);
    expect(find.text('Hoje'), findsOneWidget);
  });

  test('formatDuration', () {
    expect(formatDuration(540), '9h');
    expect(formatDuration(504), '8h24');
    expect(formatDuration(65), '1h05');
  });
}
