import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:printing/printing.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'data/local_database.dart';
import 'domain/schedule_engine.dart';
import 'reports/team_schedule_report.dart';
import 'theme/app_theme.dart';
import 'widgets/schedule_widgets.dart';
import 'widgets/ui_kit.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EscalaApp());
}

class EscalaApp extends StatelessWidget {
  const EscalaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Jornada 5x2',
        debugShowCheckedModeBanner: false,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light(),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  bool loading = true;
  DateTime planStart = ScheduleEngine.defaultPlanStart;
  List<Map<String, Object?>> employees = [];
  List<Map<String, Object?>> assignments = [];
  Set<int> openDays = {0, 1, 2, 3, 4, 5, 6};
  Set<int> priorityDays = {};
  int targetHours = 42;
  int minStaffPerDay = 1;
  /// Mínimo de pessoas trabalhando por equipe (loja); equipe sem valor usa [minStaffPerDay].
  Map<String, int> minStaffByStore = {};
  /// Dias (5 = sábado, 6 = domingo) em que a loja funciona em meio período.
  Set<int> halfDays = {};
  /// Onde entram os minutos extras: semana (intervalo/fim/início) e meio período (fim/início).
  ExtraMinutesPrefs extraPrefs = const ExtraMinutesPrefs();
  List<Map<String, Object?>> swapLogs = [];
  String? dataPath;

  static const dayNames = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
  static const monthNames = [
    'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
    'jul', 'ago', 'set', 'out', 'nov', 'dez',
  ];

  /// Todos os dias do mês de planejamento (ex.: 14/12/2026 a 13/01/2027).
  List<DateTime> get period => ScheduleEngine.periodDays(planStart);
  DateTime get monday => ScheduleEngine.mondayOf(planStart);
  String iso(DateTime d) => ScheduleEngine.iso(d);
  /// Duração em minutos no formato "8h24" ou "9h".
  String durLabel(int minutes) =>
      minutes % 60 == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h${(minutes % 60).toString().padLeft(2, '0')}';

  /// Horários do funcionário para cada tipo de semana da escala (normal, com meio período...).
  List<ShiftPlan> shiftPlansFor(Map<String, Object?> e, List<DateTime> days, List<int?> states) =>
      ScheduleEngine.shiftPlans(
        e,
        {
          for (var i = 0; i < days.length; i++)
            if (states[i] != null) iso(days[i]): states[i]!
        },
        ScheduleEngine.effectiveHalfDays(halfDays, openDays),
        prefs: extraPrefs,
      );

  /// Lê as escolhas de minutos extras gravadas em `settings`.
  ExtraMinutesPrefs extraPrefsFrom(Map<String, Object?> row) => ExtraMinutesPrefs(
        week: ExtraPlacement.parse(row['extra_week'], ExtraPlacement.interval),
        weekend: ExtraPlacement.parse(row['extra_weekend'], ExtraPlacement.end),
      );

  String dateLabel(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
  String shortDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')} ${monthNames[d.month - 1]}';

  @override
  void initState() {
    super.initState();
    loadData();
  }

  // ---------------------------------------------------------------------------
  // Dados e regras (inalterados)
  // ---------------------------------------------------------------------------

  Future<void> loadData() async {
    final db = await LocalDatabase.instance.database;
    final settings = await db.query('settings', where: 'id=1');
    final selectedTarget =
        (settings.first['target_hours'] as num).toInt() == 40 ? 40 : 42;
    await db.update('employees', {'target_hours': selectedTarget.toDouble()});
    final people =
        await db.query('employees', where: 'active=1', orderBy: 'store,name');
    final rows = await db.query('assignments');
    final storeRows = await db.query('store_settings');
    if (!mounted) return;
    setState(() {
      employees = people;
      assignments = rows;
      targetHours = selectedTarget;
      minStaffPerDay =
          (settings.first['min_staff_per_day'] as num?)?.toInt() ?? 1;
      minStaffByStore = {
        for (final r in storeRows) r['store'] as String: (r['min_staff'] as num).toInt()
      };
      halfDays = (jsonDecode(settings.first['half_days'] as String? ?? '[]') as List)
          .cast<int>()
          .toSet();
      extraPrefs = extraPrefsFrom(settings.first);
      openDays = (jsonDecode(settings.first['open_days'] as String) as List)
          .cast<int>()
          .toSet();
      priorityDays =
          (jsonDecode(settings.first['priority_days'] as String) as List)
              .cast<int>()
              .toSet();
      dataPath = LocalDatabase.instance.dataDirectory;
      loading = false;
    });
    await loadSwapLogs();
  }

  Future<void> loadSwapLogs() async {
    final db = await LocalDatabase.instance.database;
    final rows = await db.rawQuery(
        'SELECT s.*, a.name AS employee_a_name, b.name AS employee_b_name FROM swap_logs s LEFT JOIN employees a ON a.id=s.employee_a_id LEFT JOIN employees b ON b.id=s.employee_b_id ORDER BY s.created_at DESC');
    if (mounted) setState(() => swapLogs = rows);
  }

  void message(String value) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(value)));

  Future<void> refresh() async {
    final db = await LocalDatabase.instance.database;
    final settings = await db.query('settings', where: 'id=1');
    final selectedTarget =
        (settings.first['target_hours'] as num).toInt() == 40 ? 40 : 42;
    final people =
        await db.query('employees', where: 'active=1', orderBy: 'store,name');
    final rows = await db.query('assignments');
    final minStaff =
        (settings.first['min_staff_per_day'] as num?)?.toInt() ?? 1;
    final storeRows = await db.query('store_settings');
    if (mounted) {
      setState(() {
        employees = people;
        assignments = rows;
        targetHours = selectedTarget;
        minStaffPerDay = minStaff;
        minStaffByStore = {
          for (final r in storeRows) r['store'] as String: (r['min_staff'] as num).toInt()
        };
        halfDays = (jsonDecode(settings.first['half_days'] as String? ?? '[]') as List)
            .cast<int>()
            .toSet();
        extraPrefs = extraPrefsFrom(settings.first);
      });
    }
    await loadSwapLogs();
  }

  Future<void> generate() async {
    try {
      final db = await LocalDatabase.instance.database;
      final warnings = await ScheduleEngine.generateMonth(db, planStart, openDays,
          priorityDays: priorityDays,
          minStaffPerDay: minStaffPerDay,
          minStaffByStore: minStaffByStore,
          halfDays: halfDays,
          extraPrefs: extraPrefs);
      await refresh();
      message(warnings.isEmpty ? 'Escala 5×2 do mês gerada (${shortDate(period.first)} a ${shortDate(period.last)}).' : warnings.join(' | '));
    } catch (e) {
      message(e.toString());
    }
  }

  /// Equipes (lojas) cadastradas, em ordem alfabética.
  List<String> get teamNames => TeamScheduleData.teamsOf(employees);

  int minStaffFor(String team) =>
      ScheduleEngine.minStaffFor(team, minStaffByStore, minStaffPerDay);

  Future<void> saveDays() async {
    final db = await LocalDatabase.instance.database;
    await db.update(
        'settings',
        {
          'open_days': jsonEncode(openDays.toList()..sort()),
          'priority_days': jsonEncode(priorityDays.toList()..sort()),
          'target_hours': targetHours.toDouble(),
          'min_staff_per_day': minStaffPerDay,
          'half_days': jsonEncode((halfDays.where((d) => d == 5 || d == 6).toList())..sort()),
          'extra_week': extraPrefs.week.name,
          'extra_weekend': extraPrefs.weekendPlacement.name,
        },
        where: 'id=1');
    // Mínimo por equipe: grava um valor para cada equipe existente.
    for (final team in teamNames) {
      await db.insert(
          'store_settings',
          {'store': team, 'min_staff': minStaffFor(team)},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await db.update('employees', {'target_hours': targetHours.toDouble()});
    await refresh();
    message('Preferências da escala salvas para toda a equipe.');
  }

  // ---------------------------------------------------------------------------
  // Formulário de funcionário
  // ---------------------------------------------------------------------------

  Widget field(TextEditingController c, String label,
          {bool number = false, bool words = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: c,
          textCapitalization:
              words ? TextCapitalization.words : TextCapitalization.none,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(labelText: label),
          validator: (v) {
            if (v == null || v.trim().isEmpty) return 'Obrigatório';
            if (number && (double.tryParse(v) == null || double.parse(v) <= 0)) {
              return 'Valor inválido';
            }
            return null;
          },
        ),
      );

  TimeOfDay _parseTime(String value) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value);
    if (m == null) return const TimeOfDay(hour: 8, minute: 0);
    return TimeOfDay(
        hour: int.parse(m[1]!) % 24, minute: int.parse(m[2]!) % 60);
  }

  Widget timeField(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: c,
          readOnly: true,
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.schedule_rounded,
                size: 19, color: AppColors.muted),
          ),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
          onTap: () async {
            final picked = await showTimePicker(
              context: context,
              initialTime: _parseTime(c.text),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
                child: child!,
              ),
            );
            if (picked != null) {
              c.text =
                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
            }
          },
        ),
      );

  Widget _formLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 2),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
            color: AppColors.muted,
          ),
        ),
      );

  Future<void> employeeForm([Map<String, Object?>? employee]) async {
    final name = TextEditingController(text: employee?['name'] as String? ?? '');
    final role = TextEditingController(text: employee?['role'] as String? ?? '');
    final store =
        TextEditingController(text: employee?['store'] as String? ?? '');
    final s1 = TextEditingController(
        text: employee?['shift1_start'] as String? ?? '08:00');
    final e1 = TextEditingController(
        text: employee?['shift1_end'] as String? ?? '12:00');
    final s2 = TextEditingController(
        text: employee?['shift2_start'] as String? ?? '15:00');
    final e2 = TextEditingController(
        text: employee?['shift2_end'] as String? ?? '19:00');
    bool second = employee?['shift2_start'] != null;
    final form = GlobalKey<FormState>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refreshSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              22, 4, 22, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    IconBadge(
                      employee == null
                          ? Icons.person_add_alt_1_rounded
                          : Icons.edit_rounded,
                      size: 48,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            employee == null
                                ? 'Novo funcionário'
                                : 'Editar funcionário',
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Dados e períodos de trabalho',
                            style: TextStyle(
                                fontSize: 12.5, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                  ]),
                  const SizedBox(height: 22),
                  _formLabel('IDENTIFICAÇÃO'),
                  field(name, 'Nome completo', words: true),
                  Row(children: [
                    Expanded(child: field(role, 'Função', words: true)),
                    const SizedBox(width: 10),
                    Expanded(child: field(store, 'Loja', words: true)),
                  ]),
                  const SizedBox(height: 4),
                  _formLabel('JORNADA'),
                  Row(children: [
                    Expanded(child: timeField(s1, 'Entrada 1')),
                    const SizedBox(width: 10),
                    Expanded(child: timeField(e1, 'Saída 1')),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Material(
                      color: AppColors.field,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SwitchListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 14),
                        title: const Text(
                          'Possui segundo período?',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        subtitle: const Text(
                          'Ex.: manhã e tarde, com intervalo',
                          style: TextStyle(
                              fontSize: 11.5, color: AppColors.muted),
                        ),
                        value: second,
                        onChanged: (v) {
                          refreshSheet(() => second = v);
                        },
                      ),
                    ),
                  ),
                  if (second)
                    Row(children: [
                      Expanded(child: timeField(s2, 'Entrada 2')),
                      const SizedBox(width: 10),
                      Expanded(child: timeField(e2, 'Saída 2')),
                    ]),
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: AppColors.blue50,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.blue100),
                    ),
                    child: Row(children: [
                      const Icon(Icons.timelapse_rounded,
                          color: AppColors.blue600, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Carga horária da equipe: $targetHours horas por semana. Ajuste em Ajustes.',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.blue600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    icon: const Icon(Icons.check_rounded, size: 20),
                    label: const Text('Salvar funcionário'),
                    onPressed: () async {
                      if (!form.currentState!.validate()) return;
                      int? mins(String s) {
                        final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$')
                            .firstMatch(s);
                        return m == null
                            ? null
                            : int.parse(m[1]!) * 60 + int.parse(m[2]!);
                      }

                      final a = mins(s1.text), b = mins(e1.text);
                      final c = second ? mins(s2.text) : 0;
                      final d = second ? mins(e2.text) : 0;
                      if (a == null ||
                          b == null ||
                          b <= a ||
                          (second &&
                              (c == null || d == null || d <= c || c < b))) {
                        message(
                            'Confira os horários. Use HH:mm e saída posterior à entrada.');
                        return;
                      }
                      final db = await LocalDatabase.instance.database;
                      final values = {
                        'name': name.text.trim(),
                        'role': role.text.trim(),
                        'store': store.text.trim(),
                        'shift1_start': s1.text,
                        'shift1_end': e1.text,
                        'shift2_start': second ? s2.text : null,
                        'shift2_end': second ? e2.text : null,
                        'target_hours': targetHours.toDouble(),
                      };
                      if (employee == null) {
                        await db.insert('employees', values);
                      } else {
                        await db.update('employees', values,
                            where: 'id=?', whereArgs: [employee['id']]);
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      await refresh();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool?> confirmDelete(String name) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Row(children: [
            IconBadge(Icons.delete_outline_rounded, tone: Tone.danger, size: 40),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Excluir funcionário?',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
          ]),
          content: Text(
            '$name deixará de aparecer na equipe e na escala.',
            style: const TextStyle(color: AppColors.body, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.rose600,
                  minimumSize: const Size(0, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Excluir'),
            ),
          ],
        ),
      );

  // ---------------------------------------------------------------------------
  // Trocas e histórico
  // ---------------------------------------------------------------------------

  Future<void> swap() async {
    if (employees.length < 2) {
      message('Cadastre pelo menos dois funcionários.');
      return;
    }
    int a = employees.first['id'] as int,
        b = employees.last['id'] as int,
        day = 0;
    // O segundo dia da troca precisa estar na mesma semana do primeiro (5×2 semanal).
    List<int> sameWeek(int i) => [
          for (var j = 0; j < period.length; j++)
            if (j != i &&
                iso(ScheduleEngine.mondayOf(period[j])) ==
                    iso(ScheduleEngine.mondayOf(period[i])))
              j
        ];
    int? day2 = sameWeek(day).firstOrNull;
    final reason = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          title: const Row(children: [
            IconBadge(Icons.swap_horiz_rounded, size: 40),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Registrar troca',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ]),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text(
                'Escolha duas pessoas da mesma loja e dois dias da mesma semana. Em um dia uma trabalha e a outra folga; no outro dia é o contrário. Assim cada uma mantém seus cinco dias de trabalho.',
                style: TextStyle(
                    fontSize: 12.5, color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                value: a,
                isExpanded: true,
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                decoration: const InputDecoration(labelText: 'Funcionário A'),
                items: employees
                    .map((e) => DropdownMenuItem(
                        value: e['id'] as int,
                        child: Text(e['name'] as String,
                            overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) => setDialog(() => a = v!),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                value: b,
                isExpanded: true,
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                decoration: const InputDecoration(labelText: 'Funcionário B'),
                items: employees
                    .map((e) => DropdownMenuItem(
                        value: e['id'] as int,
                        child: Text(e['name'] as String,
                            overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) => setDialog(() => b = v!),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                value: day,
                isExpanded: true,
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                decoration: const InputDecoration(labelText: 'Primeiro dia'),
                items: List.generate(
                    period.length,
                    (i) => DropdownMenuItem(
                        value: i,
                        child: Text(
                            '${dayNames[period[i].weekday - 1]} · ${dateLabel(period[i])}'))),
                onChanged: (v) => setDialog(() {
                  day = v!;
                  final options = sameWeek(day);
                  if (day2 == null || !options.contains(day2)) {
                    day2 = options.firstOrNull;
                  }
                }),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: ValueKey('swap-day2-$day'),
                value: day2,
                isExpanded: true,
                dropdownColor: Colors.white,
                borderRadius: BorderRadius.circular(14),
                decoration: const InputDecoration(
                    labelText: 'Segundo dia (mesma semana)'),
                items: sameWeek(day)
                    .map((i) => DropdownMenuItem(
                        value: i,
                        child: Text(
                            '${dayNames[period[i].weekday - 1]} · ${dateLabel(period[i])}')))
                    .toList(),
                onChanged: (v) => setDialog(() => day2 = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reason,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Motivo da troca *',
                  hintText: 'Ex.: compromisso pessoal, consulta, evento familiar…',
                  alignLabelWithHint: true,
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar')),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () async {
                if (a == b) {
                  message('Escolha dois funcionários diferentes.');
                  return;
                }
                final secondDay = day2;
                if (secondDay == null) {
                  message('Esse dia não tem outro dia na mesma semana do período. Escolha outro primeiro dia.');
                  return;
                }
                if (reason.text.trim().length < 4) {
                  message('Informe o motivo da troca.');
                  return;
                }
                final db = await LocalDatabase.instance.database;
                final result = await ScheduleEngine.swap(
                    db, a, b, period[day], period[secondDay],
                    halfDays:
                        ScheduleEngine.effectiveHalfDays(halfDays, openDays));
                if (result != null) {
                  if (ctx.mounted) Navigator.pop(ctx);
                  message(result);
                  return;
                }
                await db.insert('swap_logs', {
                  'employee_a_id': a,
                  'employee_b_id': b,
                  'work_date': iso(period[day]),
                  'work_date_b': iso(period[secondDay]),
                  'reason': reason.text.trim(),
                  'created_at': DateTime.now().toIso8601String(),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                await refresh();
                message('Troca validada e registrada no histórico.');
              },
              icon: const Icon(Icons.verified_rounded, size: 19),
              label: const Text('Validar e registrar'),
            ),
          ],
        ),
      ),
    );
    reason.dispose();
  }

  Future<void> showSwapHistory() async {
    await loadSwapLogs();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * .74,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const IconBadge(Icons.history_rounded, size: 46),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Histórico de trocas',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                            letterSpacing: -0.5,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Registro das alterações realizadas na escala.',
                          style:
                              TextStyle(fontSize: 12.5, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 18),
                Expanded(
                  child: swapLogs.isEmpty
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconBadge(Icons.history_rounded,
                                  tone: Tone.neutral, size: 60),
                              SizedBox(height: 14),
                              Text('Nenhuma troca registrada ainda.',
                                  style: TextStyle(
                                      color: AppColors.muted,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          itemCount: swapLogs.length,
                          itemBuilder: (ctx, i) {
                            final log = swapLogs[i];
                            final date =
                                DateTime.tryParse(log['work_date'] as String? ?? '');
                            final dateB = DateTime.tryParse(
                                log['work_date_b'] as String? ?? '');
                            final created = DateTime.tryParse(
                                log['created_at'] as String? ?? '');
                            return SoftCard(
                              padding: const EdgeInsets.all(16),
                              margin: const EdgeInsets.only(bottom: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    const Icon(Icons.event_rounded,
                                        size: 16, color: AppColors.blue600),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        date == null
                                            ? 'Data indisponível'
                                            : dateB == null
                                                ? dateLabel(date)
                                                : '${dateLabel(date)}  ⇄  ${dateLabel(dateB)}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.ink,
                                        ),
                                      ),
                                    ),
                                    const StatusPill('VALIDADA',
                                        tone: Tone.success,
                                        icon: Icons.verified_rounded),
                                  ]),
                                  const SizedBox(height: 10),
                                  Text(
                                    '${log['employee_a_name'] ?? 'Funcionário'}  ⇄  ${log['employee_b_name'] ?? 'Funcionário'}',
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Motivo: ${log['reason']}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.body,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Registrada em ${created == null ? '—' : dateLabel(created)}',
                                    style: const TextStyle(
                                        fontSize: 10.5, color: AppColors.faint),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Exportação em PDF
  // ---------------------------------------------------------------------------

  Future<void> exportPdf() async {
    if (assignments.isEmpty) {
      message('Gere uma escala antes de exportar.');
      return;
    }
    final teams = TeamScheduleData.teamsOf(employees);
    if (teams.isEmpty) {
      message('Cadastre funcionários antes de exportar.');
      return;
    }
    final days = period;
    final team = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                      color: AppColors.line,
                      borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Exportar escala em PDF',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Escolha a equipe. Cada colaborador recebe uma página com a escala de ${shortDate(days.first)} a ${shortDate(days.last)}.',
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              for (final name in teams)
                _teamOption(ctx, name,
                    employees.where((e) => e['store'] == name).length),
            ],
          ),
        ),
      ),
    );
    if (team == null) return;
    try {
      final data = TeamScheduleData.build(
        team: team,
        days: days,
        employees: employees,
        assignments: assignments,
        halfDays: ScheduleEngine.effectiveHalfDays(halfDays, openDays),
        extraPrefs: extraPrefs,
      );
      final bytes = await buildTeamScheduleReport(data);
      await Printing.layoutPdf(
        name: teamReportFileName(data),
        onLayout: (format) async => bytes,
      );
    } catch (e) {
      message('Não foi possível gerar o PDF: $e');
    }
  }

  Widget _teamOption(BuildContext ctx, String name, int people) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: AppColors.field,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.pop(ctx, name),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(children: [
                const IconBadge(Icons.storefront_rounded, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink)),
                      const SizedBox(height: 2),
                      Text(
                          people == 1
                              ? '1 colaborador'
                              : '$people colaboradores',
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                ),
                const Icon(Icons.picture_as_pdf_outlined,
                    size: 20, color: AppColors.blue600),
              ]),
            ),
          ),
        ),
      );

  // ---------------------------------------------------------------------------
  // Estrutura geral
  // ---------------------------------------------------------------------------

  Widget _brandMark() => const BrandLogo(size: 44);

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandLogo(size: 88),
              SizedBox(height: 28),
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                    color: AppColors.blue600, strokeWidth: 3),
              ),
            ],
          ),
        ),
      );
    }
    final pages = [employeesPage(), schedulePage(), settingsPage()];
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 74,
        titleSpacing: 20,
        title: Row(children: [
          _brandMark(),
          const SizedBox(width: 12),
          const Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Jornada 5x2',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: AppColors.ink,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'GESTÃO INTELIGENTE DE JORNADAS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ]),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: StatusPill('$targetHours h/sem',
                icon: Icons.schedule_rounded),
          ),
        ],
      ),
      body: SafeArea(child: IndexedStack(index: tab, children: pages)),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: AppShadows.nav,
        ),
        child: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (v) => setState(() => tab = v),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups_rounded),
              label: 'Equipe',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month_rounded),
              label: 'Escala',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune_rounded),
              label: 'Ajustes',
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Aba Equipe
  // ---------------------------------------------------------------------------

  Widget employeesPage() {
    final stores = employees.map((e) => e['store']).toSet();
    final items = <Widget>[];
    String? lastStore;
    for (final e in employees) {
      final store = e['store'] as String;
      if (store != lastStore) {
        final count = employees.where((x) => x['store'] == store).length;
        items.add(GroupLabel(
            icon: Icons.storefront_rounded, text: store, count: count));
        lastStore = store;
      }
      items.add(employeeCard(e));
    }

    return RefreshIndicator(
      color: AppColors.blue600,
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          SectionHeader(
            eyebrow: 'EQUIPE',
            title: 'Sua equipe',
            subtitle: 'Pessoas, funções e jornadas em um só lugar.',
            action: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: () => employeeForm(),
              icon: const Icon(Icons.add_rounded, size: 19),
              label: const Text('Adicionar'),
            ),
          ),
          Row(children: [
            Expanded(
              child: MetricTile(
                value: employees.length.toString(),
                label: 'PESSOAS',
                icon: Icons.groups_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: MetricTile(
                value: stores.length.toString(),
                label: 'LOJAS',
                icon: Icons.storefront_rounded,
                tone: Tone.success,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: MetricTile(
                value: '${targetHours}h',
                label: 'META SEMANAL',
                icon: Icons.schedule_rounded,
                tone: Tone.warning,
              ),
            ),
          ]),
          const SizedBox(height: 20),
          if (employees.isEmpty)
            SoftCard(
              padding: const EdgeInsets.fromLTRB(24, 30, 24, 26),
              child: Column(children: [
                const IconBadge(Icons.group_add_rounded, size: 64),
                const SizedBox(height: 16),
                const Text(
                  'Sua equipe começa aqui',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Adicione funcionários para organizar as jornadas e montar escalas 5×2.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: AppColors.muted, height: 1.45, fontSize: 13),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => employeeForm(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Cadastrar primeiro funcionário'),
                ),
              ]),
            ),
          ...items,
        ],
      ),
    );
  }

  Widget employeeCard(Map<String, Object?> e) {
    final hasSecond = e['shift2_start'] != null && e['shift2_end'] != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showEmployeeMonth(e),
      child: SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ProfileAvatar(name: e['name'] as String, role: e['role'] as String, size: 56),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 2),
            Text(
              e['name'] as String,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              e['role'] as String,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
            const SizedBox(height: 11),
            Wrap(spacing: 6, runSpacing: 6, children: [
              StatusPill('${e['shift1_start']}–${e['shift1_end']}',
                  icon: Icons.wb_sunny_outlined),
              if (hasSecond)
                StatusPill('${e['shift2_start']}–${e['shift2_end']}',
                    icon: Icons.wb_cloudy_outlined),
              StatusPill('${(e['target_hours'] as num).toStringAsFixed(0)}h/sem',
                  tone: Tone.success, icon: Icons.schedule_rounded),
            ]),
          ]),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, color: AppColors.muted),
          onSelected: (v) async {
            if (v == 'edit') {
              await employeeForm(e);
              return;
            }
            final ok = await confirmDelete(e['name'] as String);
            if (ok != true) return;
            final db = await LocalDatabase.instance.database;
            await db.update('employees', {'active': 0},
                where: 'id=?', whereArgs: [e['id']]);
            await refresh();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'edit',
              child: Row(children: [
                Icon(Icons.edit_outlined, size: 19, color: AppColors.body),
                SizedBox(width: 10),
                Text('Editar cadastro'),
              ]),
            ),
            PopupMenuItem(
              value: 'delete',
              child: Row(children: [
                Icon(Icons.delete_outline_rounded,
                    size: 19, color: AppColors.rose600),
                SizedBox(width: 10),
                Text('Excluir funcionário',
                    style: TextStyle(color: AppColors.rose600)),
              ]),
            ),
          ],
        ),
      ]),
    ));
  }

  // ---------------------------------------------------------------------------
  // Aba Escala
  // ---------------------------------------------------------------------------

  Widget _heroNav(IconData icon, VoidCallback onPressed) => IconButton(
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          foregroundColor: Colors.white,
        ),
        onPressed: onPressed,
        icon: Icon(icon),
      );

  Widget _heroStat(String label, String value) => Expanded(
        child: Column(children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.62),
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ]),
      );

  Widget _heroDivider() => Container(
        width: 1,
        height: 30,
        color: Colors.white.withValues(alpha: 0.16),
      );

  /// Estado (1 trabalho, 0 folga, null sem escala) de cada dia de [days].
  List<int?> monthStates(int employeeId, List<DateTime> days) {
    final byDate = <String, int>{};
    for (final a in assignments) {
      if (a['employee_id'] == employeeId) {
        byDate[a['work_date'] as String] = a['worked'] as int;
      }
    }
    return days.map((d) => byDate[iso(d)]).toList();
  }

  Future<void> pickPlanStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: planStart,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
      helpText: 'Início do plano mensal (ajustado para segunda-feira)',
    );
    if (picked == null) return;
    setState(() => planStart = ScheduleEngine.mondayOf(picked));
    message('Plano de ${shortDate(period.first)} a ${shortDate(period.last)}. Toque em Gerar escala do mês.');
  }

  /// Horas do período para um funcionário (mesma conta usada no calendário e nos cartões).
  double monthHours(Map<String, Object?> e, List<DateTime> days, List<int?> states) =>
      ScheduleEngine.monthMinutes(
        (e['target_hours'] as num?)?.toInt() ?? 42,
        {
          for (var i = 0; i < days.length; i++)
            if (states[i] != null) iso(days[i]): states[i]!
        },
        ScheduleEngine.effectiveHalfDays(halfDays, openDays),
      ) /
      60;

  /// Calendário completo do mês de um funcionário.
  Future<void> showEmployeeMonth(Map<String, Object?> e) async {
    final days = period;
    final states = monthStates(e['id'] as int, days);
    final hasPlan = states.any((v) => v != null);
    final work = states.where((v) => v == 1).length;
    final off = states.where((v) => v == 0).length;
    final plans = shiftPlansFor(e, days, states);
    final hours = monthHours(e, days, states);
    final todayIso = iso(DateTime.now());
    final halfSet = ScheduleEngine.effectiveHalfDays(halfDays, openDays);
    final todayInPeriod = days.any((d) => iso(d) == todayIso);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        maxChildSize: 0.95,
        builder: (ctx, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                    color: AppColors.line, borderRadius: BorderRadius.circular(4)),
              ),
            ),
            const SizedBox(height: 16),
            Row(children: [
              ProfileAvatar(name: e['name'] as String, role: e['role'] as String, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e['name'] as String,
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          letterSpacing: -0.3)),
                  const SizedBox(height: 3),
                  Text('${e['role']} · ${e['store']}',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  const SizedBox(height: 3),
                  Text('${shortDate(days.first)} – ${shortDate(days.last)} · ${days.length} dias',
                      style: const TextStyle(
                          color: AppColors.blue600,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ]),
              ),
              IconButton(
                tooltip: 'Fechar',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.field,
                  foregroundColor: AppColors.muted,
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: StatTile(value: '$work', label: 'dias de trabalho')),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                    value: '$off',
                    label: off == 1 ? 'folga' : 'folgas',
                    tone: Tone.success),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  value: '${hours.toStringAsFixed(0)} h',
                  label: 'no período',
                  tone: Tone.neutral,
                  valueColor: AppColors.ink,
                ),
              ),
            ]),
            if (!hasPlan) ...[
              const SizedBox(height: 14),
              const InfoBanner(
                text: 'Ainda não há escala gerada para este mês. Use "Gerar escala do mês".',
              ),
            ],
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.field,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.schedule_rounded, size: 16, color: AppColors.blue600),
                  SizedBox(width: 7),
                  Text('HORÁRIO DE TRABALHO',
                      style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w800,
                          color: AppColors.muted)),
                ]),
                const SizedBox(height: 12),
                ShiftSummary(plans: plans),
              ]),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.calendar_month_rounded, size: 16, color: AppColors.blue600),
                  SizedBox(width: 7),
                  Text('CALENDÁRIO',
                      style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w800,
                          color: AppColors.muted)),
                ]),
                const SizedBox(height: 12),
                MonthCalendar(
                  days: days,
                  states: states,
                  halfWeekdays: halfSet,
                  todayIso: todayIso,
                ),
                const SizedBox(height: 14),
                ScheduleLegend(
                  showHalf: halfSet.isNotEmpty,
                  showNone: !hasPlan || states.contains(null),
                  showToday: todayInPeriod,
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget schedulePage() {
    final days = period;
    final todayIso = iso(DateTime.now());
    final halfSet = ScheduleEngine.effectiveHalfDays(halfDays, openDays);
    final total = employees.length;
    final scheduled =
        employees.where((e) => monthStates(e['id'] as int, days).any((v) => v != null)).length;
    final allDone = total > 0 && scheduled == total;
    final missing = total - scheduled;

    final statusText = total == 0
        ? 'Cadastre a equipe na aba Equipe para começar.'
        : scheduled == 0
            ? 'Nenhuma escala gerada ainda. Toque no botão abaixo para criar.'
            : allDone
                ? 'Escala pronta para toda a equipe. Confira os cartões abaixo.'
                : '$missing ${missing == 1 ? 'pessoa está' : 'pessoas estão'} sem escala. Gere novamente para incluir.';

    // Equipes: com mais de uma, os cartões ficam agrupados sob o nome da equipe.
    String storeOf(Map<String, Object?> e) => ((e['store'] as String?) ?? '').trim();
    final grouped = employees.map(storeOf).toSet().length > 1;
    final cards = <Widget>[];
    String? lastStore;
    for (final e in employees) {
      final store = storeOf(e);
      if (grouped && store != lastStore) {
        cards.add(TeamHeader(
          name: store.isEmpty ? 'Sem equipe' : store,
          people: employees.where((x) => storeOf(x) == store).length,
        ));
        lastStore = store;
      }
      cards.add(scheduleCard(
        e,
        days,
        monthStates(e['id'] as int, days),
        todayIso,
        halfSet: halfSet,
        showStore: !grouped,
      ));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      children: [
        const SectionHeader(
          eyebrow: 'ESCALA',
          title: 'Sua escala',
          subtitle: 'Planeje o mês com clareza e equilíbrio.',
        ),
        HeroPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.event_note_rounded,
                  color: Colors.white.withValues(alpha: 0.7), size: 18),
              const SizedBox(width: 8),
              Text(
                'PLANO DO MÊS',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 10.5,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.gold500.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: AppColors.gold500.withValues(alpha: 0.55)),
                ),
                child: const Text(
                  '5 × 2',
                  style: TextStyle(
                    color: Color(0xFFF3CF85),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            Text(
              '${shortDate(days.first)} – ${shortDate(days.last)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(
                  '${days.length} dias · ${days.first.year == days.last.year ? days.last.year : '${days.first.year}/${days.last.year}'}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Material(
                color: Colors.white.withValues(alpha: 0.12),
                shape: StadiumBorder(
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: pickPlanStart,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.edit_calendar_rounded, size: 16, color: Colors.white),
                      SizedBox(width: 6),
                      Text(
                        'Alterar início',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              ),
              child: Row(children: [
                _heroStat('PESSOAS', '$total'),
                _heroDivider(),
                _heroStat('COM ESCALA', '$scheduled/$total'),
                _heroDivider(),
                _heroStat('META SEMANAL', '${targetHours}h'),
              ]),
            ),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  allDone ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                  size: 16,
                  color: allDone
                      ? const Color(0xFF7FE3D2)
                      : Colors.white.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.navy800,
                ),
                onPressed: generate,
                icon: Icon(
                    allDone ? Icons.refresh_rounded : Icons.auto_awesome_rounded,
                    size: 20),
                label: Text(allDone ? 'Gerar novamente' : 'Gerar escala do mês'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 18),
        const Padding(
          padding: EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            'AÇÕES RÁPIDAS',
            style: TextStyle(
              fontSize: 10.5,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
              color: AppColors.muted,
            ),
          ),
        ),
        Row(children: [
          Expanded(
            child: QuickActionTile(
              icon: Icons.swap_horiz_rounded,
              label: 'Trocar folga',
              onTap: swap,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: QuickActionTile(
              icon: Icons.picture_as_pdf_outlined,
              label: 'Exportar PDF',
              tone: Tone.success,
              onTap: exportPdf,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: QuickActionTile(
              icon: Icons.history_rounded,
              label: 'Histórico',
              tone: Tone.warning,
              onTap: showSwapHistory,
            ),
          ),
        ]),
        const SizedBox(height: 26),
        Row(children: [
          const Expanded(
            child: Text(
              'Escala da equipe',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.4,
              ),
            ),
          ),
          StatusPill(total == 1 ? '1 pessoa' : '$total pessoas'),
        ]),
        const SizedBox(height: 4),
        const Text(
          'Toque em um cartão para abrir o calendário completo do mês.',
          style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4),
        ),
        const SizedBox(height: 12),
        ScheduleLegend(
          showHalf: halfSet.isNotEmpty,
          showNone: scheduled < total,
          showToday: days.any((d) => iso(d) == todayIso),
        ),
        const SizedBox(height: 16),
        if (employees.isEmpty)
          const SoftCard(
            child: Row(children: [
              IconBadge(Icons.groups_outlined, tone: Tone.neutral),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Cadastre funcionários na aba Equipe para visualizar a escala.',
                  style: TextStyle(color: AppColors.body, height: 1.4),
                ),
              ),
            ]),
          ),
        ...cards,
      ],
    );
  }

  Widget scheduleCard(
    Map<String, Object?> e,
    List<DateTime> days,
    List<int?> states,
    String todayIso, {
    required Set<int> halfSet,
    required bool showStore,
  }) {
    final count = states.where((v) => v == 1).length;
    final offCount = states.where((v) => v == 0).length;
    final hasPlan = states.any((v) => v != null);
    final target = (e['target_hours'] as num?)?.toInt() ?? 42;
    final plans = shiftPlansFor(e, days, states);
    final hours = monthHours(e, days, states);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: AppShadows.soft,
      ),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColors.line),
        ),
        child: InkWell(
          onTap: () => showEmployeeMonth(e),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  ProfileAvatar(name: e['name'] as String, role: e['role'] as String, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        e['name'] as String,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          fontSize: 16,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        showStore ? '${e['role']} · ${e['store']}' : '${e['role']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ]),
                  ),
                  if (!hasPlan) ...[
                    const SizedBox(width: 8),
                    const StatusPill('Sem escala',
                        tone: Tone.warning, icon: Icons.info_outline_rounded),
                  ],
                ]),
                const SizedBox(height: 16),
                if (hasPlan)
                  MonthOverview(
                    workDays: count,
                    offDays: offCount,
                    hours: hours,
                    days: days,
                    states: states,
                    halfWeekdays: halfSet,
                    todayIso: todayIso,
                    startLabel: shortDate(days.first),
                    endLabel: shortDate(days.last),
                  )
                else
                  const InfoBanner(
                    text: 'Escala ainda não gerada. Use "Gerar escala do mês" no topo da página.',
                  ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.field,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.schedule_rounded,
                          size: 16, color: AppColors.blue600),
                      const SizedBox(width: 7),
                      const Expanded(
                        child: Text(
                          'HORÁRIO DE TRABALHO',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.w800,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                      Text(
                        'Meta $target h/sem',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    ShiftSummary(plans: plans),
                  ]),
                ),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: const BoxDecoration(
                color: AppColors.blue50,
                border: Border(top: BorderSide(color: AppColors.blue100)),
              ),
              child: const Row(children: [
                Icon(Icons.calendar_month_rounded, size: 17, color: AppColors.blue600),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ver calendário completo do mês',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.blue600,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.blue600),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Aba Ajustes
  // ---------------------------------------------------------------------------

  Widget _settingCard({
    required IconData icon,
    required Tone tone,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) =>
      SoftCard(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBadge(icon, tone: tone),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    color: AppColors.ink,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.muted, height: 1.35),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          ...children,
        ]),
      );

  /// Contador do mínimo de pessoas trabalhando de UMA equipe (loja).
  Widget _teamStepper(String team) {
    final value = minStaffFor(team);
    final size = employees.where((e) => e['store'] == team).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.field,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(children: [
        IconButton.filledTonal(
          onPressed: value > 1
              ? () => setState(() => minStaffByStore[team] = value - 1)
              : null,
          icon: const Icon(Icons.remove_rounded),
        ),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              team,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink),
            ),
            Text(
              '$value',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.6,
                height: 1.1,
              ),
            ),
            Text(
              value > size
                  ? 'mínimo maior que a equipe ($size pessoa${size == 1 ? '' : 's'})'
                  : value == 1
                      ? 'funcionário trabalhando · equipe de $size'
                      : 'funcionários trabalhando · equipe de $size',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 11.5,
                  color: value > size ? AppColors.rose600 : AppColors.muted),
            ),
          ]),
        ),
        IconButton.filledTonal(
          onPressed: value < 20
              ? () => setState(() => minStaffByStore[team] = value + 1)
              : null,
          icon: const Icon(Icons.add_rounded),
        ),
      ]),
    );
  }

  /// Escolha entre dia normal e meio período para sábado e domingo.
  Widget _weekendMode(int dayIndex) {
    final open = openDays.contains(dayIndex);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        SizedBox(
          width: 74,
          child: Text(
            dayIndex == 5 ? 'Sábado' : 'Domingo',
            style: TextStyle(
                fontWeight: FontWeight.w800,
                color: open ? AppColors.ink : AppColors.faint),
          ),
        ),
        Expanded(
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Normal')),
              ButtonSegment(value: true, label: Text('Meio período')),
            ],
            selected: {halfDays.contains(dayIndex)},
            onSelectionChanged: open
                ? (v) => setState(() {
                      if (v.first) {
                        halfDays.add(dayIndex);
                      } else {
                        halfDays.remove(dayIndex);
                      }
                    })
                : null,
          ),
        ),
      ]),
    );
  }

  /// Escolha de onde incrementar os minutos extras (semana ou meio período).
  /// [allowInterval] é falso no meio período, que é direto e não tem intervalo.
  Widget _extraChoice({
    required String title,
    required ExtraPlacement value,
    required bool allowInterval,
    required String Function(ExtraPlacement) describe,
    required ValueChanged<ExtraPlacement> onChanged,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ExtraPlacement>(
              showSelectedIcon: false,
              segments: [
                if (allowInterval)
                  const ButtonSegment(
                      value: ExtraPlacement.interval, label: Text('Intervalo')),
                const ButtonSegment(
                    value: ExtraPlacement.start, label: Text('Entrada')),
                const ButtonSegment(
                    value: ExtraPlacement.end, label: Text('Saída')),
              ],
              selected: {value},
              onSelectionChanged: (v) => setState(() => onChanged(v.first)),
            ),
          ),
          const SizedBox(height: 8),
          Text(describe(value),
              style: const TextStyle(
                  fontSize: 12, color: AppColors.muted, height: 1.45)),
        ]),
      );

  Widget _dayChips(Set<int> selected, {Color? selectedColor, Color? checkColor}) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List.generate(
          7,
          (i) => FilterChip(
            label: Text(dayNames[i]),
            selected: selected.contains(i),
            selectedColor: selectedColor,
            checkmarkColor: checkColor,
            onSelected: (v) {
              setState(() {
                if (v) {
                  selected.add(i);
                } else {
                  selected.remove(i);
                }
              });
            },
          ),
        ),
      );

  Widget settingsPage() => ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          const SectionHeader(
            eyebrow: 'AJUSTES',
            title: 'Preferências',
            subtitle: 'Ajuste o funcionamento da sua operação.',
          ),
          _settingCard(
            icon: Icons.timelapse_rounded,
            tone: Tone.brand,
            title: 'Carga horária da equipe',
            subtitle: 'A mesma meta será aplicada a todos os funcionários.',
            children: [
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(
                        value: 40,
                        label: Text('40 horas'),
                        icon: Icon(Icons.schedule_rounded)),
                    ButtonSegment(
                        value: 42,
                        label: Text('42 horas'),
                        icon: Icon(Icons.bolt_rounded)),
                  ],
                  selected: {targetHours},
                  onSelectionChanged: (v) => setState(() => targetHours = v.first),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'O sistema calcula a duração diária e ajusta o retorno do intervalo ou o horário de saída para completar a meta.',
                style: TextStyle(
                    fontSize: 12, color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: saveDays,
                  icon: const Icon(Icons.save_rounded, size: 19),
                  label: const Text('Aplicar à equipe'),
                ),
              ),
            ],
          ),
          _settingCard(
            icon: Icons.storefront_rounded,
            tone: Tone.brand,
            title: 'Dias de funcionamento',
            subtitle: 'Selecione os dias em que a loja abre.',
            children: [
              _dayChips(openDays),
              const SizedBox(height: 12),
              Row(children: [
                Icon(
                  openDays.length < 5
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 15,
                  color: openDays.length < 5
                      ? AppColors.rose600
                      : AppColors.teal600,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    openDays.length < 5
                        ? 'Marque pelo menos 5 dias para permitir a escala 5×2.'
                        : '${openDays.length} dias abertos por semana.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: openDays.length < 5
                          ? AppColors.rose600
                          : AppColors.muted,
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: openDays.length < 5 ? null : saveDays,
                  child: const Text('Salvar dias de funcionamento'),
                ),
              ),
            ],
          ),
          _settingCard(
            icon: Icons.groups_2_rounded,
            tone: Tone.success,
            title: 'Equipe mínima por dia',
            subtitle:
                'Defina o mínimo de pessoas trabalhando em cada equipe nos dias abertos.',
            children: [
              if (teamNames.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Cadastre funcionários para definir o mínimo de cada equipe.',
                    style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                  ),
                )
              else
                ...teamNames.map(_teamStepper),
              const SizedBox(height: 2),
              const Text(
                'Exemplo: com 3 pessoas na equipe e mínimo de 2, apenas 1 poderá folgar por dia. Se alguma equipe tiver menos pessoas que o seu mínimo, a geração será bloqueada.',
                style: TextStyle(
                    fontSize: 12, color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: saveDays,
                  icon: const Icon(Icons.save_rounded, size: 19),
                  label: const Text('Salvar equipe mínima'),
                ),
              ),
            ],
          ),
          _settingCard(
            icon: Icons.wb_twilight_rounded,
            tone: Tone.warning,
            title: 'Sábado e domingo',
            subtitle: 'Informe se a loja funciona o dia todo ou só meio período.',
            children: [
              _weekendMode(5),
              _weekendMode(6),
              const Text(
                'Quem trabalha em um dia de meio período faz metade da jornada nesse dia, e os demais dias da semana ficam um pouco mais longos para fechar a meta de horas. A escala continua 5×2 (cinco dias de trabalho e dois de folga) e evita combinações que passariam de 10 horas em um dia.',
                style: TextStyle(
                    fontSize: 12, color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: saveDays,
                  icon: const Icon(Icons.save_rounded, size: 19),
                  label: const Text('Salvar fim de semana'),
                ),
              ),
            ],
          ),
          _settingCard(
            icon: Icons.more_time_rounded,
            tone: Tone.brand,
            title: 'Minutos extras da jornada',
            subtitle:
                'Escolha onde incrementar os minutos que faltam para fechar a meta de horas.',
            children: [
              _extraChoice(
                title: 'Dias inteiros (semana e fim de semana normal)',
                value: extraPrefs.week,
                allowInterval: true,
                describe: (p) => switch (p) {
                  ExtraPlacement.interval =>
                    'Reduz o intervalo (só o que passa de 1 h). Se ainda faltar, estende a saída.',
                  ExtraPlacement.end =>
                    'Mantém o intervalo e a entrada; o expediente termina mais tarde.',
                  ExtraPlacement.start =>
                    'Mantém o intervalo e a saída; o expediente começa mais cedo.',
                },
                onChanged: (p) => extraPrefs = extraPrefs.copyWith(week: p),
              ),
              _extraChoice(
                title: 'Sábado e domingo em meio período',
                value: extraPrefs.weekendPlacement,
                allowInterval: false,
                describe: (p) => p == ExtraPlacement.start
                    ? 'O meio período é direto, sem intervalo: a diferença entra antes, e o expediente começa mais cedo.'
                    : 'O meio período é direto, sem intervalo: a diferença entra depois, e o expediente termina mais tarde.',
                onChanged: (p) => extraPrefs = extraPrefs.copyWith(weekend: p),
              ),
              const Text(
                'A escolha vale para toda a equipe e muda só o horário exibido (no app e no PDF); os dias de trabalho e de folga não mudam.',
                style: TextStyle(
                    fontSize: 12, color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: saveDays,
                  icon: const Icon(Icons.save_rounded, size: 19),
                  label: const Text('Salvar minutos extras'),
                ),
              ),
            ],
          ),
          _settingCard(
            icon: Icons.trending_up_rounded,
            tone: Tone.warning,
            title: 'Dias de maior demanda',
            subtitle: 'A escala tenta manter mais pessoas trabalhando nesses dias.',
            children: [
              _dayChips(priorityDays,
                  selectedColor: AppColors.gold50,
                  checkColor: AppColors.gold600),
              const SizedBox(height: 12),
              const Text(
                'Dias marcados são prioritários: a geração evita folgas neles sempre que possível.',
                style: TextStyle(
                    fontSize: 12, color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: saveDays,
                  icon: const Icon(Icons.save_rounded, size: 19),
                  label: const Text('Salvar prioridades'),
                ),
              ),
            ],
          ),
          _settingCard(
            icon: Icons.phonelink_lock_rounded,
            tone: Tone.success,
            title: 'Seus dados, no seu aparelho',
            subtitle: 'Sem sincronização em nuvem.',
            children: [
              const Text(
                'Cadastros e escalas ficam armazenados localmente. A desinstalação pode apagar os dados.',
                style: TextStyle(
                    fontSize: 12.5, color: AppColors.body, height: 1.5),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.field,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.line),
                ),
                child: SelectableText(
                  dataPath ?? 'Preparando pasta local…',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.muted,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.gold50,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.gold100),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    color: AppColors.gold600, size: 21),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'A carga horária de 40h ou 42h é aplicada igualmente a toda a equipe. O aplicativo é uma ferramenta de organização e não substitui a conferência de convenções coletivas, intervalos legais, descanso entre jornadas, domingos, feriados ou regras específicas da categoria.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.gold600,
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Center(
            child: Padding(
              padding: EdgeInsets.only(top: 22),
              child: Text(
                'JORNADA 5X2  ·  VERSÃO MOBILE',
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w800,
                  color: AppColors.faint,
                ),
              ),
            ),
          ),
        ],
      );
}
