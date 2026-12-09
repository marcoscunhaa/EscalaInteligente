import 'package:flutter/material.dart';

import '../domain/schedule_engine.dart';
import '../theme/app_theme.dart';
import 'ui_kit.dart';

// Widgets da aba Escala. São só de apresentação: recebem dados prontos e não
// tomam nenhuma decisão de escala.

const _dayNames = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
const _monthNames = [
  'jan', 'fev', 'mar', 'abr', 'mai', 'jun',
  'jul', 'ago', 'set', 'out', 'nov', 'dez',
];

/// Duração em minutos no formato "8h24" ou "9h".
String formatDuration(int minutes) => minutes % 60 == 0
    ? '${minutes ~/ 60}h'
    : '${minutes ~/ 60}h${(minutes % 60).toString().padLeft(2, '0')}';

// -----------------------------------------------------------------------------
// Ações rápidas
// -----------------------------------------------------------------------------

/// Botão em bloco com ícone e rótulo, usado nas ações da escala.
class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = Tone.brand,
  });

  final IconData icon;
  final String label;
  final Tone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: AppShadows.soft,
        ),
        child: Material(
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.line),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconBadge(icon, tone: tone, size: 40),
                  const SizedBox(height: 9),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

// -----------------------------------------------------------------------------
// Avisos, cabeçalhos e legenda
// -----------------------------------------------------------------------------

/// Faixa de aviso com ícone e texto, em um tom suave.
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.tone = Tone.warning,
  });

  final String text;
  final IconData icon;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: c.fg),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: c.fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Título de grupo (equipe/loja) acima dos cartões das pessoas.
class TeamHeader extends StatelessWidget {
  const TeamHeader({super.key, required this.name, required this.people});

  final String name;
  final int people;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
        child: Row(children: [
          Container(
            width: 4,
            height: 16,
            decoration: BoxDecoration(
              color: AppColors.gold500,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            name,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            people == 1 ? '1 pessoa' : '$people pessoas',
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
        ]),
      );
}

/// Legenda das cores do calendário e da faixa do mês.
class ScheduleLegend extends StatelessWidget {
  const ScheduleLegend({
    super.key,
    this.showHalf = false,
    this.showNone = true,
    this.showToday = false,
  });

  final bool showHalf;
  final bool showNone;
  final bool showToday;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          const LegendDot(AppColors.blue600, 'Trabalho'),
          const LegendDot(AppColors.teal600, 'Folga'),
          if (showHalf) const LegendDot(AppColors.gold500, 'Meio período'),
          if (showNone) const LegendDot(AppColors.faint, 'Sem escala'),
          if (showToday) const _LegendRing('Hoje'),
        ],
      );
}

class _LegendRing extends StatelessWidget {
  const _LegendRing(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.gold500, width: 2),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
}

// -----------------------------------------------------------------------------
// Resumo do mês de uma pessoa
// -----------------------------------------------------------------------------

/// Números do mês (trabalho, folgas, horas) e uma faixa com um traço por dia,
/// para enxergar o mês inteiro de relance.
class MonthOverview extends StatelessWidget {
  const MonthOverview({
    super.key,
    required this.workDays,
    required this.offDays,
    required this.hours,
    required this.days,
    required this.states,
    required this.halfWeekdays,
    required this.todayIso,
    required this.startLabel,
    required this.endLabel,
  });

  final int workDays;
  final int offDays;
  final double hours;
  final List<DateTime> days;

  /// 1 = trabalho, 0 = folga, null = sem escala, um por dia de [days].
  final List<int?> states;

  /// Dias da semana (0 = segunda) que são meio período.
  final Set<int> halfWeekdays;
  final String todayIso;
  final String startLabel;
  final String endLabel;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
        decoration: BoxDecoration(
          color: AppColors.field,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(children: [
          Row(children: [
            _Stat('$workDays', 'dias de trabalho', AppColors.blue600),
            const _StatDivider(),
            _Stat('$offDays', offDays == 1 ? 'folga' : 'folgas', AppColors.teal600),
            const _StatDivider(),
            _Stat('${hours.toStringAsFixed(0)} h', 'no período', AppColors.ink),
          ]),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(children: [
              _MonthStrip(
                days: days,
                states: states,
                halfWeekdays: halfWeekdays,
                todayIso: todayIso,
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(startLabel, style: _captionStyle),
                  Text(endLabel, style: _captionStyle),
                ],
              ),
            ]),
          ),
        ]),
      );
}

const _captionStyle = TextStyle(
  fontSize: 10.5,
  color: AppColors.muted,
  fontWeight: FontWeight.w600,
);

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label, this.color);

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ]),
      );
}

class _StatDivider extends StatelessWidget {
  const _StatDivider();

  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 32, color: AppColors.line);
}

class _MonthStrip extends StatelessWidget {
  const _MonthStrip({
    required this.days,
    required this.states,
    required this.halfWeekdays,
    required this.todayIso,
  });

  final List<DateTime> days;
  final List<int?> states;
  final Set<int> halfWeekdays;
  final String todayIso;

  Color _colorOf(int i) {
    final state = states[i];
    if (state == 1) {
      return halfWeekdays.contains(days[i].weekday - 1)
          ? AppColors.gold500
          : AppColors.blue600;
    }
    if (state == 0) return AppColors.teal600;
    return AppColors.line;
  }

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (var i = 0; i < days.length; i++)
            Expanded(
              child: Container(
                height: 22,
                // Um respiro maior na virada de semana ajuda a ler o mês.
                margin: EdgeInsets.only(
                  left: i > 0 && days[i].weekday == 1 ? 4 : 1,
                  right: 1,
                ),
                decoration: BoxDecoration(
                  color: _colorOf(i),
                  borderRadius: BorderRadius.circular(4),
                  border: ScheduleEngine.iso(days[i]) == todayIso
                      ? Border.all(color: AppColors.gold500, width: 1.6)
                      : null,
                ),
              ),
            ),
        ],
      );
}

// -----------------------------------------------------------------------------
// Horários de trabalho
// -----------------------------------------------------------------------------

/// Horários da pessoa, um bloco por tipo de semana. Cada período aparece com
/// seu nome (manhã, tarde...) e, quando houve ajuste, o motivo em uma linha.
class ShiftSummary extends StatelessWidget {
  const ShiftSummary({super.key, required this.plans});

  final List<ShiftPlan> plans;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < plans.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Divider(height: 1, color: AppColors.line),
              ),
            _PlanBlock(plan: plans[i], showLabel: plans.length > 1),
          ],
        ],
      );
}

class _PlanBlock extends StatelessWidget {
  const _PlanBlock({required this.plan, required this.showLabel});

  final ShiftPlan plan;
  final bool showLabel;

  static String _clock(String range) => range.replaceFirst(' - ', ' – ');

  static String _periodName(String range, int count) {
    if (count == 1) return 'Expediente';
    final hour = int.tryParse(range.split(':').first) ?? 8;
    if (hour < 12) return 'Manhã';
    if (hour < 18) return 'Tarde';
    return 'Noite';
  }

  static IconData _periodIcon(String name) => switch (name) {
        'Manhã' => Icons.wb_sunny_outlined,
        'Tarde' => Icons.wb_twilight_rounded,
        'Noite' => Icons.nightlight_outlined,
        _ => Icons.schedule_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final count = plan.periods.length;
    final halfPeriod = plan.halfPeriod;
    final halfMinutes = plan.halfMinutes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLabel)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Expanded(
                child: Text(
                  plan.label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                    height: 1.3,
                  ),
                ),
              ),
              if (plan.weeks > 0) ...[
                const SizedBox(width: 8),
                StatusPill(
                  plan.weeks == 1 ? '1 semana' : '${plan.weeks} semanas',
                  tone: plan.hasHalfDay ? Tone.warning : Tone.brand,
                ),
              ],
            ]),
          ),
        Row(children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Builder(builder: (context) {
                final name = _periodName(plan.periods[i], count);
                return _TimeTile(
                  icon: _periodIcon(name),
                  color: i == 0 ? AppColors.blue600 : AppColors.teal600,
                  caption: name,
                  time: _clock(plan.periods[i]),
                );
              }),
            ),
          ],
        ]),
        if (plan.hasHalfDay && halfPeriod != null) ...[
          const SizedBox(height: 8),
          _TimeTile(
            icon: Icons.timelapse_rounded,
            color: AppColors.gold600,
            caption: halfMinutes == null
                ? 'Meio período'
                : 'Meio período · ${formatDuration(halfMinutes)}',
            time: _clock(halfPeriod),
            background: AppColors.gold50,
            border: AppColors.gold100,
          ),
        ],
        if (plan.note != null) _Note(plan.note!),
        if (plan.halfNote != null) _Note(plan.halfNote!),
      ],
    );
  }
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.icon,
    required this.color,
    required this.caption,
    required this.time,
    this.background = Colors.white,
    this.border = AppColors.line,
  });

  final IconData icon;
  final Color color;
  final String caption;
  final String time;
  final Color background;
  final Color border;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  caption.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: color,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                time,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ],
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1.5),
              child: Icon(Icons.info_outline_rounded,
                  size: 13, color: AppColors.teal600),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: AppColors.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
}

// -----------------------------------------------------------------------------
// Calendário do mês
// -----------------------------------------------------------------------------

/// Bloco de número grande com legenda, para o topo do calendário do mês.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.tone = Tone.brand,
    this.valueColor,
  });

  final String value;
  final String label;
  final Tone tone;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border),
      ),
      child: Column(children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            color: valueColor ?? c.fg,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: c.fg.withValues(alpha: 0.85),
          ),
        ),
      ]),
    );
  }
}

/// Grade do mês, de segunda a domingo. Mostra o mês na virada (ex.: "JAN"),
/// marca o dia de hoje e destaca os dias de meio período.
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({
    super.key,
    required this.days,
    required this.states,
    required this.halfWeekdays,
    required this.todayIso,
  });

  final List<DateTime> days;

  /// 1 = trabalho, 0 = folga, null = sem escala, um por dia de [days].
  final List<int?> states;

  /// Dias da semana (0 = segunda) que são meio período.
  final Set<int> halfWeekdays;
  final String todayIso;

  static const double _cellHeight = 60;

  Widget _cell(DateTime d, Map<String, int?> byIso) {
    final key = ScheduleEngine.iso(d);
    if (!byIso.containsKey(key)) return const SizedBox(height: _cellHeight);
    final state = byIso[key];
    final isWork = state == 1;
    final isOff = state == 0;
    final isHalf = isWork && halfWeekdays.contains(d.weekday - 1);

    final Color bg;
    final Color bd;
    final Color fg;
    final IconData icon;
    if (isHalf) {
      bg = AppColors.gold50;
      bd = AppColors.gold100;
      fg = AppColors.gold600;
      icon = Icons.timelapse_rounded;
    } else if (isWork) {
      bg = AppColors.blue50;
      bd = AppColors.blue100;
      fg = AppColors.blue600;
      icon = Icons.check_rounded;
    } else if (isOff) {
      bg = AppColors.teal50;
      bd = AppColors.teal100;
      fg = AppColors.teal600;
      icon = Icons.coffee_rounded;
    } else {
      bg = const Color(0xFFF5F7FB);
      bd = AppColors.line;
      fg = AppColors.faint;
      icon = Icons.remove_rounded;
    }

    final today = key == todayIso;
    final showMonth = d.day == 1 || key == ScheduleEngine.iso(days.first);
    return Container(
      height: _cellHeight,
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: today ? AppColors.gold500 : bd,
          width: today ? 2 : 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 10,
            child: showMonth
                ? Text(
                    _monthNames[d.month - 1].toUpperCase(),
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: fg.withValues(alpha: 0.75),
                    ),
                  )
                : null,
          ),
          Text(
            '${d.day}',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg),
          ),
          const SizedBox(height: 2),
          Icon(icon, size: 14, color: fg),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byIso = <String, int?>{
      for (var i = 0; i < days.length; i++) ScheduleEngine.iso(days[i]): states[i],
    };
    final gridStart = ScheduleEngine.mondayOf(days.first);
    final gridDays = days.last.difference(gridStart).inDays + 1;
    final rows = (gridDays / 7).ceil();
    return Column(children: [
      Row(
        children: [
          for (final name in _dayNames)
            Expanded(
              child: Center(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      for (var r = 0; r < rows; r++)
        Row(
          children: [
            for (var c = 0; c < 7; c++)
              Expanded(
                child: _cell(
                  DateTime(gridStart.year, gridStart.month, gridStart.day + r * 7 + c),
                  byIso,
                ),
              ),
          ],
        ),
    ]);
  }
}
