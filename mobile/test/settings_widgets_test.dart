import 'package:escala_inteligente/domain/schedule_engine.dart';
import 'package:escala_inteligente/domain/settings_signature.dart';
import 'package:escala_inteligente/widgets/settings_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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

  Widget content({
    int target = 42,
    ValueChanged<int>? onTarget,
    bool half = false,
    bool open = true,
    int people = 3,
    int minStaff = 2,
  }) =>
      Column(children: [
        SettingsSection(
          step: 1,
          total: 6,
          icon: Icons.timelapse_rounded,
          title: 'Carga horária',
          subtitle: 'A mesma meta semanal para todos os funcionários.',
          summary: '$target h',
          children: [
            ChoiceTiles<int>(
              selected: target,
              onChanged: onTarget ?? (_) {},
              options: const [
                ChoiceOption(value: 40, label: '40 horas', caption: 'Por semana'),
                ChoiceOption(value: 42, label: '42 horas', caption: 'Por semana'),
              ],
            ),
            const ExpandableHint(text: 'Texto de ajuda longo.'),
          ],
        ),
        DayToggleRow(selected: const {0, 1, 2, 3, 4, 5}, onToggle: (_) {}),
        TeamStaffStepper(
          team: 'Loja Centro',
          people: people,
          value: minStaff,
          onChanged: (_) {},
        ),
        WeekendDayCard(day: 'Sábado', open: open, half: half, onChanged: (_) {}),
        SettingsSaveBar(visible: true, onSave: () {}),
      ]);

  for (final w in [320.0, 360.0, 412.0]) {
    testWidgets('renderiza sem estouro em ${w.toInt()} px', (tester) async {
      await pump(tester, content(), width: w);
      expect(tester.takeException(), isNull);
      expect(find.text('PASSO 1 DE 6'), findsOneWidget);
    });
  }

  testWidgets('avisa quando o mínimo é maior que a equipe', (tester) async {
    await pump(tester, content(people: 1, minStaff: 2));
    expect(find.textContaining('Maior que a equipe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dia fechado mostra aviso e desativa a escolha', (tester) async {
    await pump(tester, content(open: false));
    expect(find.text('Fechado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tocar em uma opção avisa a mudança', (tester) async {
    int? chosen;
    await pump(tester, content(onTarget: (v) => chosen = v));
    await tester.tap(find.text('40 horas'));
    expect(chosen, 40);
  });

  testWidgets('"Como funciona" abre e fecha o texto', (tester) async {
    await pump(tester, content());
    expect(find.text('Texto de ajuda longo.'), findsNothing);
    await tester.tap(find.text('Como funciona'));
    await tester.pumpAndSettle();
    expect(find.text('Texto de ajuda longo.'), findsOneWidget);
  });

  testWidgets('barra de salvar bloqueada explica o motivo', (tester) async {
    await pump(
      tester,
      SettingsSaveBar(
        visible: true,
        onSave: () {},
        blockedReason: 'Marque pelo menos 5 dias de funcionamento',
      ),
    );
    expect(find.text('Marque pelo menos 5 dias de funcionamento'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
  });

  group('settingsSignature', () {
    String sig({
      int target = 42,
      Set<int> open = const {0, 1, 2, 3, 4},
      Set<int> priority = const {},
      Set<int> half = const {},
      ExtraMinutesPrefs? extra,
      Map<String, int> staff = const {'A': 1},
    }) =>
        settingsSignature(
          target: target,
          openDays: open,
          priorityDays: priority,
          halfDays: half,
          extra: extra ?? const ExtraMinutesPrefs(),
          minStaffByTeam: staff,
        );

    test('é igual para as mesmas preferências, em qualquer ordem', () {
      expect(sig(open: {4, 3, 2, 1, 0}), sig());
    });

    test('muda quando qualquer preferência muda', () {
      final base = sig();
      expect(sig(target: 40), isNot(base));
      expect(sig(open: {0, 1, 2, 3, 4, 5}), isNot(base));
      expect(sig(priority: {5}), isNot(base));
      expect(sig(half: {6}), isNot(base));
      expect(sig(staff: {'A': 2}), isNot(base));
      expect(
        sig(extra: const ExtraMinutesPrefs(week: ExtraPlacement.start)),
        isNot(base),
      );
    });

    test('ignora meio período fora de sábado e domingo', () {
      expect(sig(half: {2}), sig());
    });
  });
}
