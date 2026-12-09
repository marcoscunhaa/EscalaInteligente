import 'dart:typed_data';

import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;

import '../domain/schedule_engine.dart';

// -----------------------------------------------------------------------------
// Escala mensal por colaborador (PDF A4 retrato).
//
// Uma página por colaborador da equipe (loja) escolhida, com o calendário do
// período, o horário de trabalho e as folgas. Sem cobertura diária, gráficos
// ou indicadores gerenciais: só o que o colaborador precisa consultar.
//
// Observação: usa apenas as fontes padrão do PDF (Latin-1), por isso evita
// símbolos fora desse conjunto (travessões longos, setas, estrelas, etc.).
// -----------------------------------------------------------------------------

class _C {
  _C._();
  static final navy800 = pdf.PdfColor.fromInt(0xFF0E2447);
  static final navy700 = pdf.PdfColor.fromInt(0xFF16346A);
  static final navyLine = pdf.PdfColor.fromInt(0xFF2D4A82);
  static final blue600 = pdf.PdfColor.fromInt(0xFF2358E6);
  static final blue100 = pdf.PdfColor.fromInt(0xFFD9E5FF);
  static final blue50 = pdf.PdfColor.fromInt(0xFFEDF3FF);
  static final teal600 = pdf.PdfColor.fromInt(0xFF0C9A88);
  static final teal100 = pdf.PdfColor.fromInt(0xFFCDEFE9);
  static final teal50 = pdf.PdfColor.fromInt(0xFFE6F7F4);
  static final gold500 = pdf.PdfColor.fromInt(0xFFD6A13A);
  static final goldSoft = pdf.PdfColor.fromInt(0xFFF3CF85);
  static final ink = pdf.PdfColor.fromInt(0xFF0B1B34);
  static final body = pdf.PdfColor.fromInt(0xFF3A4A66);
  static final muted = pdf.PdfColor.fromInt(0xFF6F7E97);
  static final faint = pdf.PdfColor.fromInt(0xFFA3AEC2);
  static final line = pdf.PdfColor.fromInt(0xFFE3E9F3);
  static final field = pdf.PdfColor.fromInt(0xFFF7F9FD);
  static final white = pdf.PdfColor.fromInt(0xFFFFFFFF);
  static final skyText = pdf.PdfColor.fromInt(0xFFC9D5EE);
  static final skyMuted = pdf.PdfColor.fromInt(0xFF9FB3DA);
}

const _weekdayHeader = ['SEG', 'TER', 'QUA', 'QUI', 'SEX', 'SÁB', 'DOM'];
const _weekdayShort = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const _monthShort = [
  'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
  'jul', 'ago', 'set', 'out', 'nov', 'dez',
];

String _two(int v) => v.toString().padLeft(2, '0');
String _dmy(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';
String _dm(DateTime d) => '${_two(d.day)}/${_two(d.month)}';

/// Duração em minutos no formato "8h24" ou "168h".
String _dur(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '${h}h' : '${h}h${_two(m)}';
}

// ----------------------------------------------------------------------------
// Modelo de dados (calculado a partir das tabelas do app)
// ----------------------------------------------------------------------------

/// Um colaborador da equipe e o estado de cada dia do período.
class TeamMember {
  TeamMember({
    required this.name,
    required this.role,
    required this.shiftPeriods,
    required this.states,
    required this.dailyMinutes,
    required this.adjusted,
    this.totalMinutes,
    this.plans = const [],
  });

  final String name;
  final String role;

  /// Períodos de trabalho do dia, por exemplo ['08:00 - 12:00', '13:36 - 18:00'].
  final List<String> shiftPeriods;

  /// 1 = trabalho, 0 = folga, null = sem escala (um item por dia do período).
  final List<int?> states;

  /// Minutos trabalhados em cada dia de trabalho (já ajustados à meta semanal).
  final int dailyMinutes;

  /// Verdadeiro quando o horário cadastrado foi ajustado para fechar a meta.
  final bool adjusted;

  /// Total de minutos do período já considerando dias de meio período (cada
  /// semana tem dias inteiros de duração diferente). Nulo = dias × [dailyMinutes].
  final int? totalMinutes;

  /// Horários de cada tipo de semana da escala (normal, com meio período...), já com
  /// os minutos exatos de ajuste. Vazio = usar só [shiftPeriods] e [dailyMinutes].
  final List<ShiftPlan> plans;

  int get workedDays => states.where((s) => s == 1).length;
  int get offDays => states.where((s) => s == 0).length;
  int get plannedMinutes => totalMinutes ?? workedDays * dailyMinutes;
  bool get hasSchedule => states.any((s) => s != null);
}

/// Escala mensal de uma equipe (loja), pronta para virar PDF.
class TeamScheduleData {
  TeamScheduleData({
    required this.team,
    required this.days,
    required this.members,
    required this.generatedAt,
  });

  final String team;

  /// Todos os dias do período, em ordem e sem lacunas.
  final List<DateTime> days;
  final List<TeamMember> members;
  final DateTime generatedAt;

  bool get hasSchedule => members.any((m) => m.hasSchedule);

  /// Equipes (lojas) existentes, sem repetição e em ordem alfabética.
  static List<String> teamsOf(List<Map<String, Object?>> employees) {
    final names = <String>{for (final e in employees) e['store'] as String};
    return names.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Monta o modelo da equipe [team] a partir dos registros do banco local.
  factory TeamScheduleData.build({
    required String team,
    required List<DateTime> days,
    required List<Map<String, Object?>> employees,
    required List<Map<String, Object?>> assignments,
    Set<int> halfDays = const {},
    ExtraMinutesPrefs extraPrefs = const ExtraMinutesPrefs(),
    DateTime? generatedAt,
  }) {
    final isoDays = days.map(ScheduleEngine.iso).toList();

    final byEmployee = <Object?, Map<String, int>>{};
    for (final a in assignments) {
      final date = a['work_date'] as String;
      final worked = (a['worked'] as num?)?.toInt() == 1 ? 1 : 0;
      byEmployee.putIfAbsent(a['employee_id'], () => <String, int>{})[date] =
          worked;
    }

    final members = <TeamMember>[];
    for (final e in employees) {
      if (e['store'] != team) continue;
      final shift = ScheduleEngine.effectiveShift(e, prefs: extraPrefs);
      final dates = byEmployee[e['id']];
      final periods = <String>[
        '${shift['start1']} - ${shift['end1']}',
        if (shift['start2'] != null) '${shift['start2']} - ${shift['end2']}',
      ];
      members.add(TeamMember(
        name: e['name'] as String,
        role: e['role'] as String,
        shiftPeriods: periods,
        states: [for (final d in isoDays) dates?[d]],
        dailyMinutes: shift['daily_minutes'] as int,
        adjusted: (shift['adjustment_minutes'] as int) != 0,
        plans: ScheduleEngine.shiftPlans(
            e,
            {
              for (final d in isoDays)
                if (dates?[d] != null) d: dates![d]!
            },
            halfDays,
            prefs: extraPrefs),
        totalMinutes: halfDays.isEmpty
            ? null
            : ScheduleEngine.monthMinutes(
                shift['target_hours'] as int,
                {
                  for (final d in isoDays)
                    if (dates?[d] != null) d: dates![d]!
                },
                halfDays),
      ));
    }
    members.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return TeamScheduleData(
      team: team,
      days: days,
      members: members,
      generatedAt: generatedAt ?? DateTime.now(),
    );
  }
}

/// Nome sugerido para o arquivo, por exemplo "escala_centro_2026-12-14.pdf".
String teamReportFileName(TeamScheduleData d) =>
    'escala_${_slug(d.team)}_${ScheduleEngine.iso(d.days.first)}.pdf';

String _slug(String value) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final ch in value.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  final out = b
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return out.isEmpty ? 'equipe' : out;
}

// ----------------------------------------------------------------------------
// Construção do PDF
// ----------------------------------------------------------------------------

/// Gera o PDF da equipe: uma página por colaborador.
Future<Uint8List> buildTeamScheduleReport(TeamScheduleData data) async {
  final first = data.days.first;
  final last = data.days.last;
  final doc = pw.Document(
    title: 'Escala mensal - ${data.team} - ${_dmy(first)} a ${_dmy(last)}',
    author: 'Jornada 5x2',
    creator: 'Jornada 5x2',
    subject: 'Escala mensal por colaborador',
  );

  final pageTheme = pw.PageTheme(
    pageFormat: pdf.PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(38, 34, 38, 28),
  );

  if (data.members.isEmpty) {
    doc.addPage(pw.Page(
      pageTheme: pageTheme,
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _emptyNotice(data),
          pw.Spacer(),
          _footer(data, 1, 1),
        ],
      ),
    ));
  } else {
    final total = data.members.length;
    for (var i = 0; i < total; i++) {
      final member = data.members[i];
      final number = i + 1;
      doc.addPage(pw.Page(
        pageTheme: pageTheme,
        build: (ctx) => _memberPage(data, member, number, total),
      ));
    }
  }

  return doc.save();
}

// ---- Página do colaborador -----------------------------------------------------

pw.Widget _memberPage(
    TeamScheduleData d, TeamMember m, int number, int total) {
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      _hero(d, m),
      pw.SizedBox(height: 16),
      _statsRow(m),
      pw.SizedBox(height: 16),
      _sectionLabel('CALENDÁRIO DO PERÍODO'),
      pw.SizedBox(height: 8),
      _calendar(d, m, density: _density(m)),
      pw.SizedBox(height: 10),
      _legend(m),
      pw.SizedBox(height: 14),
      _plansSection(m),
      pw.SizedBox(height: 14),
      _daysOff(d, m),
      pw.Spacer(),
      _footer(d, number, total),
    ],
  );
}

pw.Widget _emptyNotice(TeamScheduleData d) => pw.Container(
      padding: const pw.EdgeInsets.all(24),
      decoration: pw.BoxDecoration(
        color: _C.field,
        borderRadius: pw.BorderRadius.circular(14),
        border: pw.Border.all(color: _C.line, width: 0.8),
      ),
      child: pw.Text(
        'Nenhum colaborador cadastrado na equipe ${d.team}.',
        style: pw.TextStyle(fontSize: 11, color: _C.muted),
      ),
    );

pw.Widget _hero(TeamScheduleData d, TeamMember m) {
  final firstYear = d.days.first.year;
  final lastYear = d.days.last.year;
  final yearLabel = firstYear == lastYear ? '$lastYear' : '$firstYear / $lastYear';
  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(24, 20, 24, 20),
    decoration: pw.BoxDecoration(
      color: _C.navy800,
      borderRadius: pw.BorderRadius.circular(16),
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
                pw.Expanded(
                  child: pw.Text(
                    'ESCALA MENSAL  |  ${d.team.toUpperCase()}',
                    style: pw.TextStyle(
                      fontSize: 8,
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: 1.5,
                      color: _C.goldSoft,
                    ),
                  ),
                ),
              ]),
              pw.SizedBox(height: 12),
              pw.Text(
                m.name,
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                  color: _C.white,
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                m.role,
                style: pw.TextStyle(fontSize: 11, color: _C.skyText),
              ),
            ],
          ),
        ),
        pw.SizedBox(width: 20),
        pw.Container(
          width: 150,
          padding: const pw.EdgeInsets.all(13),
          decoration: pw.BoxDecoration(
            color: _C.navy700,
            borderRadius: pw.BorderRadius.circular(10),
            border: pw.Border.all(color: _C.navyLine, width: 0.8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'PERÍODO',
                style: pw.TextStyle(
                  fontSize: 7.5,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.4,
                  color: _C.skyMuted,
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                '${_dm(d.days.first)} a ${_dm(d.days.last)}',
                style: pw.TextStyle(
                  fontSize: 17,
                  fontWeight: pw.FontWeight.bold,
                  color: _C.white,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                yearLabel,
                style: pw.TextStyle(fontSize: 9.5, color: _C.skyMuted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

// ---- Indicadores do colaborador ----------------------------------------------------

pw.Widget _statsRow(TeamMember m) {
  final has = m.hasSchedule;
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        child: _statTile(
          'DIAS DE TRABALHO',
          has ? '${m.workedDays}' : '-',
          'no período',
          _C.blue600,
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Expanded(
        child: _statTile(
          'FOLGAS',
          has ? '${m.offDays}' : '-',
          'no período',
          _C.teal600,
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Expanded(
        child: _statTile(
          'CARGA HORÁRIA',
          has ? _dur(m.plannedMinutes) : '-',
          'no período',
          _C.gold500,
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Expanded(flex: 13, child: _shiftTile(m)),
    ],
  );
}

const double _tileHeight = 80;

pw.Widget _tileFrame({required pdf.PdfColor accent, required List<pw.Widget> children}) {
  return pw.Container(
    height: _tileHeight,
    padding: const pw.EdgeInsets.fromLTRB(12, 10, 12, 9),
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
        ...children,
      ],
    ),
  );
}

pw.Widget _tileLabel(String label) => pw.Text(
      label,
      style: pw.TextStyle(
        fontSize: 6.6,
        fontWeight: pw.FontWeight.bold,
        letterSpacing: 0.9,
        color: _C.muted,
      ),
    );

pw.Widget _statTile(
    String label, String value, String caption, pdf.PdfColor accent) {
  return _tileFrame(accent: accent, children: [
    _tileLabel(label),
    pw.SizedBox(height: 5),
    pw.Text(
      value,
      style: pw.TextStyle(
        fontSize: 20,
        fontWeight: pw.FontWeight.bold,
        color: _C.ink,
      ),
    ),
    pw.SizedBox(height: 2),
    pw.Text(caption, style: pw.TextStyle(fontSize: 7.5, color: _C.muted)),
  ]);
}

pw.Widget _shiftTile(TeamMember m) {
  return _tileFrame(accent: _C.navy700, children: [
    _tileLabel('HORÁRIO'),
    pw.SizedBox(height: 5),
    for (final p in (m.plans.isEmpty ? m.shiftPeriods : m.plans.first.periods))
      pw.Text(
        p,
        style: pw.TextStyle(
          fontSize: 11,
          fontWeight: pw.FontWeight.bold,
          color: _C.ink,
        ),
      ),
    pw.SizedBox(height: 2),
    pw.Text(
      '${_dur(m.plans.isEmpty ? m.dailyMinutes : m.plans.first.dailyMinutes)} por dia',
      style: pw.TextStyle(fontSize: 7.5, color: _C.muted),
    ),
  ]);
}

/// 0 = normal, 1 = dois tipos de semana, 2 = três ou mais (a página precisa de mais espaço).
int _density(TeamMember m) => m.plans.length >= 3 ? 2 : (m.plans.length == 2 ? 1 : 0);

// ---- Horários da jornada ---------------------------------------------------------------

/// Horário de cada tipo de semana com os minutos exatos que entram na rotina:
/// dia inteiro, dia de meio período e o ajuste (intervalo reduzido / saída estendida).
pw.Widget _plansSection(TeamMember m) {
  final plans = m.plans;
  if (plans.isEmpty) return pw.SizedBox();
  pw.Widget planRow(ShiftPlan p) {
    final weeks = p.weeks == 0
        ? ''
        : '  |  ${p.weeks} ${p.weeks == 1 ? 'semana' : 'semanas'}';
    final times = '${p.hasHalfDay ? 'Dia inteiro' : 'Horário'}: ${p.periods.join('   ')}'
        '  (${_dur(p.dailyMinutes)} por dia)'
        '${p.hasHalfDay ? '     Meio período: ${p.halfPeriod} (${_dur(p.halfMinutes!)})' : ''}';
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 4),
      padding: const pw.EdgeInsets.fromLTRB(10, 5, 10, 5),
      decoration: pw.BoxDecoration(
        color: _C.field,
        borderRadius: pw.BorderRadius.circular(6),
        border: pw.Border.all(color: _C.line, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            '${p.label}$weeks',
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: _C.navy800,
            ),
          ),
          pw.SizedBox(height: 2),
          pw.Text(times, style: pw.TextStyle(fontSize: 8, color: _C.ink)),
          if (p.note != null) ...[
            pw.SizedBox(height: 2),
            pw.Text(
              p.note!,
              style: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: _C.teal600,
              ),
            ),
          ],
          if (p.halfNote != null) ...[
            pw.SizedBox(height: 2),
            pw.Text(
              p.halfNote!,
              style: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: _C.teal600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      _sectionLabel('HORÁRIOS DA JORNADA'),
      pw.SizedBox(height: 8),
      for (final p in plans) planRow(p),
    ],
  );
}

// ---- Calendário -------------------------------------------------------------------

pw.Widget _sectionLabel(String text, {String? trailing}) {
  return pw.Row(children: [
    pw.Container(
      width: 18,
      height: 3,
      decoration: pw.BoxDecoration(
        color: _C.gold500,
        borderRadius: pw.BorderRadius.circular(2),
      ),
    ),
    pw.SizedBox(width: 8),
    pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 8,
        fontWeight: pw.FontWeight.bold,
        letterSpacing: 1.5,
        color: _C.blue600,
      ),
    ),
    pw.Spacer(),
    if (trailing != null)
      pw.Text(
        trailing,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: _C.muted,
        ),
      ),
  ]);
}

pw.Widget _calendar(TeamScheduleData d, TeamMember m, {int density = 0}) {
  // A semana começa na segunda-feira; os espaços antes do primeiro dia ficam em branco.
  final lead = d.days.first.weekday - 1;
  final rows = ((lead + d.days.length) / 7).ceil();
  // Com mais de um tipo de semana a página ganha linhas de horário; as células encolhem.
  final cellHeight = (rows >= 6 ? 48.0 : 58.0) -
      (density == 1 ? (rows >= 6 ? 4.0 : 8.0) : density >= 2 ? (rows >= 6 ? 8.0 : 14.0) : 0.0);

  pw.Widget cell(int slot) {
    final i = slot - lead;
    if (i < 0 || i >= d.days.length) {
      return pw.Container(
        height: cellHeight,
        margin: const pw.EdgeInsets.all(2.5),
      );
    }
    final day = d.days[i];
    final state = m.states[i];
    final showMonth = i == 0 || day.day == 1;

    final pdf.PdfColor bg;
    final pdf.PdfColor border;
    final pdf.PdfColor number;
    final pdf.PdfColor tag;
    final String label;
    if (state == 1) {
      bg = _C.blue50;
      border = _C.blue100;
      number = _C.navy800;
      tag = _C.blue600;
      label = 'TRABALHO';
    } else if (state == 0) {
      bg = _C.teal600;
      border = _C.teal600;
      number = _C.white;
      tag = _C.white;
      label = 'FOLGA';
    } else {
      bg = _C.field;
      border = _C.line;
      number = _C.faint;
      tag = _C.faint;
      label = '-';
    }

    return pw.Container(
      height: cellHeight,
      margin: const pw.EdgeInsets.all(2.5),
      padding: const pw.EdgeInsets.fromLTRB(7, 6, 7, 6),
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: border, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '${day.day}',
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: number,
                ),
              ),
              if (showMonth)
                pw.Text(
                  _monthShort[day.month - 1].toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 6.5,
                    fontWeight: pw.FontWeight.bold,
                    letterSpacing: 0.6,
                    color: tag,
                  ),
                ),
            ],
          ),
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 6.6,
              fontWeight: pw.FontWeight.bold,
              letterSpacing: 0.6,
              color: tag,
            ),
          ),
        ],
      ),
    );
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Row(children: [
        for (var c = 0; c < 7; c++)
          pw.Expanded(
            child: pw.Container(
              alignment: pw.Alignment.center,
              padding: const pw.EdgeInsets.symmetric(vertical: 5),
              child: pw.Text(
                _weekdayHeader[c],
                style: pw.TextStyle(
                  fontSize: 7.2,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: 1.0,
                  color: _C.muted,
                ),
              ),
            ),
          ),
      ]),
      pw.Container(height: 0.8, color: _C.line),
      pw.SizedBox(height: 2),
      for (var r = 0; r < rows; r++)
        pw.Row(children: [
          for (var c = 0; c < 7; c++) pw.Expanded(child: cell(r * 7 + c)),
        ]),
    ],
  );
}

pw.Widget _legendDot(pdf.PdfColor color, String label) =>
    pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
      pw.Container(
        width: 6,
        height: 6,
        decoration: pw.BoxDecoration(color: color, shape: pw.BoxShape.circle),
      ),
      pw.SizedBox(width: 5),
      pw.Text(label, style: pw.TextStyle(fontSize: 7.5, color: _C.muted)),
    ]);

pw.Widget _legend(TeamMember m) {
  final hasGap = m.states.any((s) => s == null);
  return pw.Row(mainAxisAlignment: pw.MainAxisAlignment.center, children: [
    _legendDot(_C.blue600, 'Dia de trabalho'),
    pw.SizedBox(width: 16),
    _legendDot(_C.teal600, 'Folga'),
    if (hasGap) ...[
      pw.SizedBox(width: 16),
      _legendDot(_C.faint, 'Sem escala'),
    ],
  ]);
}

// ---- Folgas ---------------------------------------------------------------------------

pw.Widget _daysOff(TeamScheduleData d, TeamMember m) {
  final off = <String>[];
  for (var i = 0; i < d.days.length; i++) {
    if (m.states[i] == 0) {
      off.add('${_weekdayShort[d.days[i].weekday - 1]} ${_dm(d.days[i])}');
    }
  }
  final String? count = !m.hasSchedule
      ? null
      : (off.length == 1 ? '1 dia' : '${off.length} dias');

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      _sectionLabel('FOLGAS NO PERÍODO', trailing: count),
      pw.SizedBox(height: 10),
      if (!m.hasSchedule)
        pw.Text(
          'A escala deste colaborador ainda não foi gerada para o período.',
          style: pw.TextStyle(fontSize: 9, color: _C.muted),
        )
      else if (off.isEmpty)
        pw.Text(
          'Nenhuma folga registrada no período.',
          style: pw.TextStyle(fontSize: 9, color: _C.muted),
        )
      else
        pw.Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final o in off) _offChip(o)],
        ),
    ],
  );
}

pw.Widget _offChip(String text) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: pw.BoxDecoration(
        color: _C.teal50,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: _C.teal100, width: 0.6),
      ),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: _C.teal600,
        ),
      ),
    );

// ---- Rodapé -----------------------------------------------------------------------------

pw.Widget _footer(TeamScheduleData d, int number, int total) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 7),
      decoration: pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _C.line, width: 0.8)),
      ),
      child: pw.Row(children: [
        pw.Text('Jornada 5x2  |  ${d.team}',
            style: pw.TextStyle(fontSize: 7.5, color: _C.muted)),
        pw.Spacer(),
        pw.Text('Emitido em ${_dmy(d.generatedAt)}',
            style: pw.TextStyle(fontSize: 7.5, color: _C.faint)),
        pw.Spacer(),
        pw.Text('Página $number de $total',
            style: pw.TextStyle(
              fontSize: 7.5,
              fontWeight: pw.FontWeight.bold,
              color: _C.body,
            )),
      ]),
    );
