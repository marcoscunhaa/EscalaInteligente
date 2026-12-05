import 'dart:typed_data';

import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;

import '../domain/schedule_engine.dart';

// -----------------------------------------------------------------------------
// Relatório executivo semanal (PDF A4 paisagem) para apresentação à diretoria.
//
// Observação: usa apenas as fontes padrão do PDF (Latin-1), por isso evita
// símbolos fora desse conjunto (travessões longos, setas, estrelas, etc.).
// -----------------------------------------------------------------------------

class _C {
  _C._();
  static final navy900 = pdf.PdfColor.fromInt(0xFF081426);
  static final navy800 = pdf.PdfColor.fromInt(0xFF0E2447);
  static final navy700 = pdf.PdfColor.fromInt(0xFF16346A);
  static final blue600 = pdf.PdfColor.fromInt(0xFF2358E6);
  static final blue100 = pdf.PdfColor.fromInt(0xFFD9E5FF);
  static final blue50 = pdf.PdfColor.fromInt(0xFFEDF3FF);
  static final teal600 = pdf.PdfColor.fromInt(0xFF0C9A88);
  static final teal100 = pdf.PdfColor.fromInt(0xFFCDEFE9);
  static final teal50 = pdf.PdfColor.fromInt(0xFFE6F7F4);
  static final gold500 = pdf.PdfColor.fromInt(0xFFD6A13A);
  static final gold600 = pdf.PdfColor.fromInt(0xFF9A6A0F);
  static final gold100 = pdf.PdfColor.fromInt(0xFFF6E7C3);
  static final gold50 = pdf.PdfColor.fromInt(0xFFFCF5E4);
  static final rose600 = pdf.PdfColor.fromInt(0xFFC93C3C);
  static final rose100 = pdf.PdfColor.fromInt(0xFFF6CFCF);
  static final rose50 = pdf.PdfColor.fromInt(0xFFFDEDED);
  static final ink = pdf.PdfColor.fromInt(0xFF0B1B34);
  static final body = pdf.PdfColor.fromInt(0xFF3A4A66);
  static final muted = pdf.PdfColor.fromInt(0xFF6F7E97);
  static final faint = pdf.PdfColor.fromInt(0xFFA3AEC2);
  static final line = pdf.PdfColor.fromInt(0xFFE3E9F3);
  static final field = pdf.PdfColor.fromInt(0xFFF7F9FD);
  static final white = pdf.PdfColor.fromInt(0xFFFFFFFF);
}

const _dayNames = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const _dayNamesFull = [
  'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado', 'Domingo'
];

String _dmy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _dm(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String _num1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

// ----------------------------------------------------------------------------
// Modelo de dados do relatório (calculado a partir das tabelas do app)
// ----------------------------------------------------------------------------

class StoreSummary {
  StoreSummary({
    required this.name,
    required this.people,
    required this.avgCoverage,
    required this.minCoverage,
    required this.criticalDay,
    required this.belowMinDays,
  });

  final String name;
  final int people;
  final double avgCoverage;
  final int minCoverage;
  final String criticalDay;
  final int belowMinDays;
}

class EmployeeRow {
  EmployeeRow({
    required this.name,
    required this.role,
    required this.store,
    required this.schedule,
    required this.states,
    required this.workedDays,
    required this.hours,
    required this.adjusted,
  });

  final String name;
  final String role;
  final String store;
  final String schedule;

  /// 1 = trabalho, 0 = folga, null = sem escala (por dia da semana).
  final List<int?> states;
  final int workedDays;
  final double hours;
  final bool adjusted;
}

class ReportData {
  ReportData({
    required this.week,
    required this.targetHours,
    required this.minStaffPerDay,
    required this.openDays,
    required this.priorityDays,
    required this.generatedAt,
    required this.employees,
    required this.stores,
    required this.dailyCoverage,
    required this.alerts,
    required this.swaps,
    required this.hasSchedule,
  });

  final List<DateTime> week;
  final int targetHours;
  final int minStaffPerDay;
  final Set<int> openDays;
  final Set<int> priorityDays;
  final DateTime generatedAt;
  final List<EmployeeRow> employees;
  final List<StoreSummary> stores;

  /// Pessoas trabalhando por dia (soma de todas as lojas); null = sem escala.
  final List<int?> dailyCoverage;
  final List<String> alerts;
  final List<String> swaps;
  final bool hasSchedule;

  int get peopleCount => employees.length;
  int get storeCount => stores.length;

  double get totalHours => employees.fold(0.0, (a, e) => a + e.hours);

  double get avgCoverage {
    final values = <int>[];
    for (var i = 0; i < 7; i++) {
      final v = dailyCoverage[i];
      if (v != null && openDays.contains(i)) values.add(v);
    }
    if (values.isEmpty) return 0;
    return values.reduce((a, b) => a + b) / values.length;
  }

  int? get peakDay => _extreme(true);
  int? get lowDay => _extreme(false);

  int? _extreme(bool max) {
    int? best;
    for (var i = 0; i < 7; i++) {
      final v = dailyCoverage[i];
      if (v == null || !openDays.contains(i)) continue;
      if (best == null ||
          (max ? v > dailyCoverage[best]! : v < dailyCoverage[best]!)) {
        best = i;
      }
    }
    return best;
  }

  /// Monta o modelo a partir dos registros do banco local.
  factory ReportData.build({
    required List<DateTime> week,
    required List<Map<String, Object?>> employees,
    required List<Map<String, Object?>> assignments,
    required List<Map<String, Object?>> swapLogs,
    required int targetHours,
    required int minStaffPerDay,
    required Set<int> openDays,
    required Set<int> priorityDays,
    Map<int, DayRule> dayRules = const {},
    DateTime? generatedAt,
  }) {
    final isoDays = week.map(ScheduleEngine.iso).toList();

    int? stateOf(Object? employeeId, String day) {
      for (final a in assignments) {
        if (a['employee_id'] == employeeId && a['work_date'] == day) {
          return (a['worked'] as num?)?.toInt() == 1 ? 1 : 0;
        }
      }
      return null;
    }

    final rows = <EmployeeRow>[];
    for (final e in employees) {
      final shift = ScheduleEngine.effectiveShift(e);
      final states = [for (final d in isoDays) stateOf(e['id'], d)];
      final worked = states.where((s) => s == 1).length;
      final first = '${shift['start1']}-${shift['end1']}';
      final second = shift['start2'] == null
          ? ''
          : '  |  ${shift['start2']}-${shift['end2']}';
      rows.add(EmployeeRow(
        name: e['name'] as String,
        role: e['role'] as String,
        store: e['store'] as String,
        schedule: first + second,
        states: states,
        workedDays: worked,
        hours: ScheduleEngine.workedMinutes(
              e,
              [for (var i = 0; i < isoDays.length; i++) if (states[i] == 1) isoDays[i]],
              dayRules,
            ).values.fold<int>(0, (a, b) => a + b) /
            60,
        adjusted: (shift['adjustment_minutes'] as int) != 0,
      ));
    }
    rows.sort((a, b) {
      final s = a.store.toLowerCase().compareTo(b.store.toLowerCase());
      return s != 0 ? s : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    final hasSchedule = rows.any((r) => r.states.any((s) => s != null));

    // Cobertura diária total.
    final daily = List<int?>.filled(7, null);
    for (var i = 0; i < 7; i++) {
      final has = rows.any((r) => r.states[i] != null);
      if (has) daily[i] = rows.where((r) => r.states[i] == 1).length;
    }

    // Resumo e alertas por loja.
    final alerts = <String>[];
    final storeNames = <String>[];
    for (final r in rows) {
      if (!storeNames.contains(r.store)) storeNames.add(r.store);
    }
    final summaries = <StoreSummary>[];
    for (final store in storeNames) {
      final members = rows.where((r) => r.store == store).toList();
      final counts = <int, int>{};
      for (var i = 0; i < 7; i++) {
        if (!openDays.contains(i)) continue;
        if (!members.any((m) => m.states[i] != null)) continue;
        counts[i] = members.where((m) => m.states[i] == 1).length;
      }
      var minCov = 0;
      var critical = '-';
      var below = 0;
      var avg = 0.0;
      if (counts.isNotEmpty) {
        final entries = counts.entries.toList();
        final low = entries.reduce((a, b) => b.value < a.value ? b : a);
        minCov = low.value;
        critical = _dayNames[low.key];
        avg = entries.fold<int>(0, (a, b) => a + b.value) / entries.length;
        for (final en in entries) {
          if (en.value < minStaffPerDay) {
            below++;
            alerts.add(
                '$store: apenas ${en.value} pessoa(s) em ${_dayNamesFull[en.key]} (${_dm(week[en.key])}); mínimo configurado: $minStaffPerDay.');
          }
        }
      }
      summaries.add(StoreSummary(
        name: store,
        people: members.length,
        avgCoverage: avg,
        minCoverage: minCov,
        criticalDay: critical,
        belowMinDays: below,
      ));
    }

    if (!hasSchedule) {
      alerts.insert(0,
          'A escala desta semana ainda não foi gerada. Gere a escala no aplicativo antes de apresentar o relatório.');
    } else {
      for (final r in rows) {
        if (r.workedDays != 5 && r.states.any((s) => s != null)) {
          alerts.add(
              '${r.name} (${r.store}): ${r.workedDays} dia(s) de trabalho na semana; o modelo 5x2 prevê 5.');
        }
      }
      for (final store in storeNames) {
        final members = rows.where((r) => r.store == store).toList();
        var offOnPriority = 0;
        for (final p in priorityDays) {
          offOnPriority += members.where((m) => m.states[p] == 0).length;
        }
        if (offOnPriority > 0) {
          final names = (priorityDays.toList()..sort())
              .map((i) => _dayNames[i])
              .join(', ');
          alerts.add(
              '$store: $offOnPriority folga(s) em dias de maior demanda ($names).');
        }
      }
    }

    final weekSet = isoDays.toSet();
    final swaps = <String>[];
    for (final s in swapLogs) {
      final d = s['work_date'] as String?;
      if (d == null || !weekSet.contains(d)) continue;
      final date = DateTime.tryParse(d);
      swaps.add(
          '${date == null ? d : _dm(date)}: ${s['employee_a_name'] ?? 'Funcionário'} e ${s['employee_b_name'] ?? 'Funcionário'} - ${s['reason'] ?? ''}');
    }

    return ReportData(
      week: week,
      targetHours: targetHours,
      minStaffPerDay: minStaffPerDay,
      openDays: openDays,
      priorityDays: priorityDays,
      generatedAt: generatedAt ?? DateTime.now(),
      employees: rows,
      stores: summaries,
      dailyCoverage: daily,
      alerts: alerts,
      swaps: swaps,
      hasSchedule: hasSchedule,
    );
  }
}

// ----------------------------------------------------------------------------
// Construção do PDF
// ----------------------------------------------------------------------------

Future<Uint8List> buildExecutiveReport(ReportData data) async {
  final doc = pw.Document(
    title: 'Escala semanal - ${_dmy(data.week.first)} a ${_dmy(data.week.last)}',
    author: 'Jornada 5x2',
    creator: 'Jornada 5x2',
    subject: 'Relatório executivo de escala semanal',
  );

  final pageTheme = pw.PageTheme(
    pageFormat: pdf.PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.fromLTRB(34, 26, 34, 30),
  );

  doc.addPage(pw.MultiPage(
    pageTheme: pageTheme,
    header: (ctx) => ctx.pageNumber == 1 ? pw.SizedBox() : _runningHeader(data),
    footer: (ctx) => _footer(ctx, data),
    build: (ctx) => [
      _cover(data),
      pw.SizedBox(height: 12),
      _kpiRow(data),
      pw.SizedBox(height: 12),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(flex: 11, child: _coverageChart(data)),
          pw.SizedBox(width: 14),
          pw.Expanded(flex: 10, child: _storeSummaryCard(data)),
        ],
      ),
      pw.SizedBox(height: 10),
      _attentionCard(data),
      pw.NewPage(),
      _sectionTitle('Detalhamento da escala',
          'Situação de cada funcionário nos dias da semana, agrupada por loja.'),
      pw.SizedBox(height: 10),
      _legend(),
      pw.SizedBox(height: 12),
      ..._detailByStore(data),
      if (data.swaps.isNotEmpty) ...[
        pw.SizedBox(height: 14),
        _swapsCard(data),
      ],
      pw.SizedBox(height: 14),
      _notes(data),
    ],
  ));

  return doc.save();
}

// ---- Blocos de página ------------------------------------------------------

pw.Widget _cover(ReportData d) {
  final summary = _executiveSentence(d);
  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(24, 15, 24, 15),
    decoration: pw.BoxDecoration(
      color: _C.navy800,
      borderRadius: pw.BorderRadius.circular(14),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(children: [
                pw.Container(
                  width: 22,
                  height: 3,
                  decoration: pw.BoxDecoration(
                    color: _C.gold500,
                    borderRadius: pw.BorderRadius.circular(2),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  'RELATÓRIO EXECUTIVO  |  ESCALA 5X2',
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 1.6,
                    color: pdf.PdfColor.fromInt(0xFFF3CF85),
                  ),
                ),
              ]),
              pw.SizedBox(height: 10),
              pw.Text(
                'Escala semanal',
                style: pw.TextStyle(
                  fontSize: 26,
                  fontWeight: pw.FontWeight.bold,
                  color: _C.white,
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                summary,
                style: pw.TextStyle(
                  fontSize: 10,
                  color: pdf.PdfColor.fromInt(0xFFC9D5EE),
                  lineSpacing: 2,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 24),
        pw.Container(
          width: 190,
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: pdf.PdfColor.fromInt(0xFF16346A),
            borderRadius: pw.BorderRadius.circular(10),
            border: pw.Border.all(color: pdf.PdfColor.fromInt(0xFF2D4A82)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('PERÍODO',
                  style: pw.TextStyle(
                      fontSize: 7.5,
                      letterSpacing: 1.4,
                      fontWeight: pw.FontWeight.bold,
                      color: pdf.PdfColor.fromInt(0xFF9FB3DA))),
              pw.SizedBox(height: 5),
              pw.Text(
                '${_dm(d.week.first)} a ${_dm(d.week.last)}',
                style: pw.TextStyle(
                    fontSize: 19,
                    fontWeight: pw.FontWeight.bold,
                    color: _C.white),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                '${d.week.last.year}',
                style: pw.TextStyle(
                    fontSize: 9.5, color: pdf.PdfColor.fromInt(0xFF9FB3DA)),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                'Emitido em ${_dmy(d.generatedAt)} às ${_hm(d.generatedAt)}',
                style: pw.TextStyle(
                    fontSize: 8, color: pdf.PdfColor.fromInt(0xFF9FB3DA)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _executiveSentence(ReportData d) {
  if (!d.hasSchedule) {
    return 'A escala desta semana ainda não foi gerada. Os indicadores abaixo refletem apenas o cadastro da equipe.';
  }
  final peak = d.peakDay;
  final low = d.lowDay;
  final b = StringBuffer(
      '${d.peopleCount} pessoas em ${d.storeCount} loja(s), com meta de ${d.targetHours}h semanais. ');
  b.write('Média de ${_num1(d.avgCoverage)} pessoas trabalhando por dia aberto');
  if (peak != null && low != null && peak != low) {
    b.write(
        '; maior presença na ${_dayNamesFull[peak].toLowerCase()} (${d.dailyCoverage[peak]}) e menor na ${_dayNamesFull[low].toLowerCase()} (${d.dailyCoverage[low]})');
  }
  b.write('.');
  return b.toString();
}

pw.Widget _kpiRow(ReportData d) {
  final attention = d.alerts.length;
  final tiles = <pw.Widget>[
    _kpi('EQUIPE ATIVA', '${d.peopleCount}', 'colaboradores', _C.blue600),
    _kpi('LOJAS', '${d.storeCount}', 'unidades atendidas', _C.teal600),
    _kpi('META SEMANAL', '${d.targetHours}h', 'por colaborador', _C.gold500),
    _kpi(
        'COBERTURA MÉDIA',
        d.hasSchedule ? _num1(d.avgCoverage) : '-',
        'pessoas por dia aberto',
        _C.navy700),
    _kpi(
        'HORAS PLANEJADAS',
        d.hasSchedule ? d.totalHours.toStringAsFixed(0) : '-',
        'total da equipe',
        _C.blue600),
    _kpi(
        'PONTOS DE ATENÇÃO',
        d.hasSchedule || attention > 0 ? '$attention' : '-',
        attention == 0 ? 'tudo em ordem' : 'requer revisão',
        attention == 0 ? _C.teal600 : _C.rose600),
  ];
  return pw.Row(children: [
    for (var i = 0; i < tiles.length; i++) ...[
      pw.Expanded(child: tiles[i]),
      if (i != tiles.length - 1) pw.SizedBox(width: 9),
    ],
  ]);
}

pw.Widget _kpi(String label, String value, String caption, pdf.PdfColor accent) {
  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(11, 9, 11, 9),
    decoration: pw.BoxDecoration(
      color: _C.white,
      borderRadius: pw.BorderRadius.circular(10),
      border: pw.Border.all(color: _C.line, width: 0.8),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          width: 18,
          height: 3,
          decoration: pw.BoxDecoration(
            color: accent,
            borderRadius: pw.BorderRadius.circular(2),
          ),
        ),
        pw.SizedBox(height: 8),
        pw.Text(label,
            style: pw.TextStyle(
                fontSize: 6.8,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 1.0,
                color: _C.muted)),
        pw.SizedBox(height: 5),
        pw.Text(value,
            style: pw.TextStyle(
                fontSize: 20, fontWeight: pw.FontWeight.bold, color: _C.ink)),
        pw.SizedBox(height: 2),
        pw.Text(caption, style: pw.TextStyle(fontSize: 7.5, color: _C.muted)),
      ],
    ),
  );
}

pw.Widget _card({required String title, String? subtitle, required pw.Widget child}) {
  return pw.Container(
    padding: const pw.EdgeInsets.all(14),
    decoration: pw.BoxDecoration(
      color: _C.white,
      borderRadius: pw.BorderRadius.circular(12),
      border: pw.Border.all(color: _C.line, width: 0.8),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(title,
            style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: _C.ink)),
        if (subtitle != null) ...[
          pw.SizedBox(height: 2),
          pw.Text(subtitle, style: pw.TextStyle(fontSize: 8, color: _C.muted)),
        ],
        pw.SizedBox(height: 9),
        child,
      ],
    ),
  );
}

pw.Widget _coverageChart(ReportData d) {
  final values = [for (final v in d.dailyCoverage) v ?? 0];
  final maxV = values.fold<int>(1, (a, b) => b > a ? b : a);
  const maxBar = 72.0;

  pw.Widget bar(int i) {
    final v = d.dailyCoverage[i];
    final open = d.openDays.contains(i);
    final below = v != null && open && v < d.minStaffPerDay;
    final color = !open
        ? _C.line
        : below
            ? _C.rose600
            : (d.priorityDays.contains(i) ? _C.blue600 : _C.navy700);
    final h = v == null ? 2.0 : (v / maxV * maxBar).clamp(2.0, maxBar);
    return pw.Expanded(
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.end,
        children: [
          pw.Text(
            v == null ? '-' : '$v',
            style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: below ? _C.rose600 : _C.ink),
          ),
          pw.SizedBox(height: 4),
          pw.Container(
            width: 26,
            height: h,
            decoration: pw.BoxDecoration(
              color: color,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(5),
                topRight: pw.Radius.circular(5),
              ),
            ),
          ),
          pw.SizedBox(height: 5),
          pw.Container(height: 0.8, color: _C.line),
          pw.SizedBox(height: 5),
          pw.Text(_dayNames[i],
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: d.priorityDays.contains(i) ? _C.blue600 : _C.body)),
          pw.Text(_dm(d.week[i]),
              style: pw.TextStyle(fontSize: 7, color: _C.muted)),
          pw.SizedBox(height: 3),
          pw.Container(
            width: 4,
            height: 4,
            decoration: pw.BoxDecoration(
              color: d.priorityDays.contains(i) ? _C.gold500 : _C.white,
              shape: pw.BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }

  return _card(
    title: 'Cobertura diária',
    subtitle: 'Pessoas trabalhando em cada dia, somando todas as lojas.',
    child: pw.Column(children: [
      pw.SizedBox(
        height: maxBar + 56,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [for (var i = 0; i < 7; i++) bar(i)],
        ),
      ),
      pw.SizedBox(height: 8),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
        _legendDot(_C.navy700, 'Cobertura'),
        pw.SizedBox(width: 12),
        _legendDot(_C.blue600, 'Dia de maior demanda'),
        pw.SizedBox(width: 12),
        _legendDot(_C.rose600, 'Abaixo do mínimo'),
        pw.SizedBox(width: 12),
        _legendDot(_C.gold500, 'Prioridade'),
      ]),
    ]),
  );
}

pw.Widget _legendDot(pdf.PdfColor color, String label) => pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
      pw.Container(
        width: 6,
        height: 6,
        decoration: pw.BoxDecoration(color: color, shape: pw.BoxShape.circle),
      ),
      pw.SizedBox(width: 4),
      pw.Text(label, style: pw.TextStyle(fontSize: 7, color: _C.muted)),
    ]);

pw.Widget _pill(String text, pdf.PdfColor bg, pdf.PdfColor fg, pdf.PdfColor border) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
    decoration: pw.BoxDecoration(
      color: bg,
      borderRadius: pw.BorderRadius.circular(10),
      border: pw.Border.all(color: border, width: 0.6),
    ),
    child: pw.Text(text,
        style: pw.TextStyle(
            fontSize: 7, fontWeight: pw.FontWeight.bold, color: fg)),
  );
}

pw.Widget _storeSummaryCard(ReportData d) {
  pw.Widget head(String t, {pw.Alignment a = pw.Alignment.centerLeft}) =>
      pw.Container(
        alignment: a,
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: pw.Text(t,
            style: pw.TextStyle(
                fontSize: 6.8,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 0.8,
                color: _C.muted)),
      );
  pw.Widget cell(String t,
          {bool bold = false, pw.Alignment a = pw.Alignment.centerLeft}) =>
      pw.Container(
        alignment: a,
        padding: const pw.EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        child: pw.Text(t,
            style: pw.TextStyle(
                fontSize: 9,
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: bold ? _C.ink : _C.body)),
      );

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _C.line, width: 0.8)),
      ),
      children: [
        head('LOJA'),
        head('EQUIPE', a: pw.Alignment.center),
        head('MÉDIA', a: pw.Alignment.center),
        head('MENOR', a: pw.Alignment.center),
        head('SITUAÇÃO', a: pw.Alignment.center),
      ],
    ),
    for (final s in d.stores)
      pw.TableRow(
        decoration: pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _C.line, width: 0.5)),
        ),
        children: [
          cell(s.name, bold: true),
          cell('${s.people}', a: pw.Alignment.center),
          cell(d.hasSchedule ? _num1(s.avgCoverage) : '-',
              a: pw.Alignment.center),
          cell(d.hasSchedule ? '${s.minCoverage} (${s.criticalDay})' : '-',
              a: pw.Alignment.center),
          pw.Container(
            alignment: pw.Alignment.center,
            padding: const pw.EdgeInsets.symmetric(vertical: 5),
            child: !d.hasSchedule
                ? _pill('SEM ESCALA', _C.field, _C.muted, _C.line)
                : s.belowMinDays == 0
                    ? _pill('NA META', _C.teal50, _C.teal600, _C.teal100)
                    : _pill('${s.belowMinDays} DIA(S) CRÍTICO', _C.rose50,
                        _C.rose600, _C.rose100),
          ),
        ],
      ),
  ];

  return _card(
    title: 'Resumo por loja',
    subtitle: 'Cobertura média e dia de menor presença em cada unidade.',
    child: d.stores.isEmpty
        ? pw.Text('Nenhum funcionário cadastrado.',
            style: pw.TextStyle(fontSize: 9, color: _C.muted))
        : pw.Table(
            columnWidths: {
              0: const pw.FlexColumnWidth(2.6),
              1: const pw.FlexColumnWidth(1),
              2: const pw.FlexColumnWidth(1),
              3: const pw.FlexColumnWidth(1.5),
              4: const pw.FlexColumnWidth(2.2),
            },
            defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
            children: rows,
          ),
  );
}

pw.Widget _attentionCard(ReportData d) {
  final ok = d.alerts.isEmpty;
  final shown = d.alerts.take(3).toList();
  final extra = d.alerts.length - shown.length;
  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(16, 11, 16, 11),
    decoration: pw.BoxDecoration(
      color: ok ? _C.teal50 : _C.gold50,
      borderRadius: pw.BorderRadius.circular(12),
      border: pw.Border.all(color: ok ? _C.teal100 : _C.gold100, width: 0.8),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          ok ? 'PONTOS DE ATENÇÃO  |  NENHUM' : 'PONTOS DE ATENÇÃO',
          style: pw.TextStyle(
              fontSize: 7.8,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 1.3,
              color: ok ? _C.teal600 : _C.gold600),
        ),
        pw.SizedBox(height: 7),
        if (ok)
          pw.Text(
            'Todas as lojas atendem a equipe mínima e cada colaborador cumpre o modelo 5x2 nesta semana.',
            style: pw.TextStyle(fontSize: 9, color: _C.teal600, lineSpacing: 2),
          )
        else ...[
          for (final a in shown)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3.5),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Container(
                    width: 4,
                    height: 4,
                    margin: const pw.EdgeInsets.only(top: 3.5, right: 7),
                    decoration: pw.BoxDecoration(
                        color: _C.gold600, shape: pw.BoxShape.circle),
                  ),
                  pw.Expanded(
                    child: pw.Text(a,
                        style: pw.TextStyle(
                            fontSize: 8.8, color: _C.gold600, lineSpacing: 1.5)),
                  ),
                ],
              ),
            ),
          if (extra > 0)
            pw.Text('e mais $extra ponto(s) de atenção.',
                style: pw.TextStyle(fontSize: 8, color: _C.gold600)),
        ],
      ],
    ),
  );
}

// ---- Detalhamento ------------------------------------------------------------

pw.Widget _sectionTitle(String title, String subtitle) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(children: [
          pw.Container(
            width: 18,
            height: 3,
            decoration: pw.BoxDecoration(
              color: _C.gold500,
              borderRadius: pw.BorderRadius.circular(2),
            ),
          ),
          pw.SizedBox(width: 8),
          pw.Text('DETALHAMENTO',
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.5,
                  color: _C.blue600)),
        ]),
        pw.SizedBox(height: 6),
        pw.Text(title,
            style: pw.TextStyle(
                fontSize: 21, fontWeight: pw.FontWeight.bold, color: _C.ink)),
        pw.SizedBox(height: 3),
        pw.Text(subtitle, style: pw.TextStyle(fontSize: 9, color: _C.muted)),
      ],
    );

pw.Widget _legend() => pw.Row(children: [
      _legendDot(_C.blue600, 'Trabalho'),
      pw.SizedBox(width: 14),
      _legendDot(_C.teal600, 'Folga'),
      pw.SizedBox(width: 14),
      _legendDot(_C.faint, 'Sem escala'),
      pw.SizedBox(width: 14),
      _legendDot(_C.gold500, 'Horário ajustado para fechar a meta'),
    ]);

List<pw.Widget> _detailByStore(ReportData d) {
  final out = <pw.Widget>[];
  final stores = <String>[];
  for (final e in d.employees) {
    if (!stores.contains(e.store)) stores.add(e.store);
  }
  if (stores.isEmpty) {
    out.add(pw.Text('Nenhum funcionário cadastrado.',
        style: pw.TextStyle(fontSize: 9, color: _C.muted)));
    return out;
  }

  const chunkSize = 10;
  for (final store in stores) {
    final members = d.employees.where((e) => e.store == store).toList();
    for (var from = 0; from < members.length; from += chunkSize) {
      final to = from + chunkSize > members.length ? members.length : from + chunkSize;
      final part = members.sublist(from, to);
      final continued = from > 0;
      out.add(pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 14),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: pw.BoxDecoration(
                color: _C.navy800,
                borderRadius: pw.BorderRadius.only(
                  topLeft: pw.Radius.circular(9),
                  topRight: pw.Radius.circular(9),
                ),
              ),
              child: pw.Row(children: [
                pw.Text(
                    continued ? '${store.toUpperCase()}  (continuação)' : store.toUpperCase(),
                    style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        letterSpacing: 1.2,
                        color: _C.white)),
                pw.Spacer(),
                pw.Text('${members.length} colaborador(es)',
                    style: pw.TextStyle(
                        fontSize: 8, color: pdf.PdfColor.fromInt(0xFFC9D5EE))),
              ]),
            ),
            _storeTable(d, part),
          ],
        ),
      ));
    }
  }
  return out;
}

pw.Widget _storeTable(ReportData d, List<EmployeeRow> members) {
  pw.Widget head(String t, {pw.Alignment a = pw.Alignment.center, pdf.PdfColor? c}) =>
      pw.Container(
        alignment: a,
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 5),
        child: pw.Text(t,
            style: pw.TextStyle(
                fontSize: 6.8,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 0.7,
                color: c ?? _C.muted)),
      );

  pw.Widget dayCell(int? s) {
    final pdf.PdfColor bg;
    final pdf.PdfColor fg;
    final pdf.PdfColor bd;
    final String txt;
    if (s == 1) {
      bg = _C.blue50;
      fg = _C.blue600;
      bd = _C.blue100;
      txt = 'Trabalho';
    } else if (s == 0) {
      bg = _C.teal50;
      fg = _C.teal600;
      bd = _C.teal100;
      txt = 'Folga';
    } else {
      bg = _C.field;
      fg = _C.faint;
      bd = _C.line;
      txt = '-';
    }
    return pw.Container(
      margin: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 4),
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: bd, width: 0.5),
      ),
      child: pw.Text(txt,
          style: pw.TextStyle(
              fontSize: 6.8, fontWeight: pw.FontWeight.bold, color: fg)),
    );
  }

  final rows = <pw.TableRow>[
    pw.TableRow(
      decoration: pw.BoxDecoration(
        color: _C.field,
        border: pw.Border(bottom: pw.BorderSide(color: _C.line, width: 0.8)),
      ),
      children: [
        head('COLABORADOR', a: pw.Alignment.centerLeft),
        head('JORNADA DIÁRIA'),
        for (var i = 0; i < 7; i++)
          head('${_dayNames[i].toUpperCase()} ${_dm(d.week[i])}',
              c: d.priorityDays.contains(i) ? _C.blue600 : null),
        head('DIAS'),
        head('HORAS'),
      ],
    ),
    for (final e in members)
      pw.TableRow(
        decoration: pw.BoxDecoration(
          color: _C.white,
          border: pw.Border(bottom: pw.BorderSide(color: _C.line, width: 0.5)),
        ),
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(e.name,
                    style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: _C.ink)),
                pw.SizedBox(height: 1.5),
                pw.Text(e.role,
                    style: pw.TextStyle(fontSize: 7.3, color: _C.muted)),
              ],
            ),
          ),
          pw.Container(
            alignment: pw.Alignment.center,
            padding: const pw.EdgeInsets.symmetric(horizontal: 3),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                if (e.adjusted)
                  pw.Container(
                    width: 4,
                    height: 4,
                    margin: const pw.EdgeInsets.only(right: 4),
                    decoration: pw.BoxDecoration(
                        color: _C.gold500, shape: pw.BoxShape.circle),
                  ),
                pw.Flexible(
                  child: pw.Text(e.schedule,
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(fontSize: 7.3, color: _C.body)),
                ),
              ],
            ),
          ),
          for (final s in e.states) dayCell(s),
          pw.Container(
            alignment: pw.Alignment.center,
            child: pw.Text('${e.workedDays}',
                style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: e.workedDays == 5 ? _C.ink : _C.rose600)),
          ),
          pw.Container(
            alignment: pw.Alignment.center,
            child: pw.Text('${_num1(e.hours)}h',
                style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: _C.ink)),
          ),
        ],
      ),
  ];

  return pw.Container(
    decoration: pw.BoxDecoration(
      // A biblioteca de PDF só aceita cantos arredondados com borda uniforme.
      border: pw.Border.all(color: _C.line, width: 0.8),
      borderRadius: pw.BorderRadius.only(
        bottomLeft: pw.Radius.circular(9),
        bottomRight: pw.Radius.circular(9),
      ),
    ),
    child: pw.Table(
      columnWidths: {
        0: const pw.FlexColumnWidth(3.1),
        1: const pw.FlexColumnWidth(2.5),
        for (var i = 2; i < 9; i++) i: const pw.FlexColumnWidth(1.25),
        9: const pw.FlexColumnWidth(0.8),
        10: const pw.FlexColumnWidth(1),
      },
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      children: rows,
    ),
  );
}

pw.Widget _swapsCard(ReportData d) {
  return _card(
    title: 'Trocas registradas na semana',
    subtitle: 'Alterações validadas e documentadas no histórico do aplicativo.',
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final s in d.swaps.take(10))
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Text(s,
                style: pw.TextStyle(fontSize: 8.5, color: _C.body)),
          ),
        if (d.swaps.length > 10)
          pw.Text('e mais ${d.swaps.length - 10} troca(s).',
              style: pw.TextStyle(fontSize: 8, color: _C.muted)),
      ],
    ),
  );
}

pw.Widget _notes(ReportData d) {
  return pw.Container(
    padding: const pw.EdgeInsets.all(14),
    decoration: pw.BoxDecoration(
      color: _C.field,
      borderRadius: pw.BorderRadius.circular(10),
      border: pw.Border.all(color: _C.line, width: 0.8),
    ),
    child: pw.Text(
      'Observações: a carga horária de ${d.targetHours}h semanais é aplicada igualmente a toda a equipe e os horários diários são ajustados para fechar a meta. Este documento é uma ferramenta de organizacao e não substitui a conferência de convenções coletivas, intervalos legais, descanso entre jornadas, domingos, feriados ou regras específicas da categoria.',
      style: pw.TextStyle(fontSize: 7.8, color: _C.muted, lineSpacing: 2),
    ),
  );
}

// ---- Cabeçalho corrente e rodapé ----------------------------------------------

pw.Widget _runningHeader(ReportData d) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 14),
      padding: const pw.EdgeInsets.only(bottom: 8),
      decoration: pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _C.line, width: 0.8)),
      ),
      child: pw.Row(children: [
        pw.Container(
          width: 14,
          height: 3,
          decoration: pw.BoxDecoration(
            color: _C.gold500,
            borderRadius: pw.BorderRadius.circular(2),
          ),
        ),
        pw.SizedBox(width: 7),
        pw.Text('JORNADA 5X2',
            style: pw.TextStyle(
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
                letterSpacing: 1.4,
                color: _C.navy800)),
        pw.Spacer(),
        pw.Text('Escala semanal  |  ${_dm(d.week.first)} a ${_dmy(d.week.last)}',
            style: pw.TextStyle(fontSize: 8, color: _C.muted)),
      ]),
    );

pw.Widget _footer(pw.Context ctx, ReportData d) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.only(top: 7),
      decoration: pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _C.line, width: 0.8)),
      ),
      child: pw.Row(children: [
        pw.Text('Jornada 5x2  |  Relatório executivo',
            style: pw.TextStyle(fontSize: 7.5, color: _C.muted)),
        pw.Spacer(),
        pw.Text('Documento de uso interno',
            style: pw.TextStyle(fontSize: 7.5, color: _C.faint)),
        pw.Spacer(),
        pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}',
            style: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: _C.body)),
      ]),
    );
