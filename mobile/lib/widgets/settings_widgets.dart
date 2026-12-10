import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'ui_kit.dart';

// Widgets da aba Ajustes. São só de apresentação: recebem o valor atual e
// avisam a mudança por callback; quem decide e grava é a tela.

const _dayNames = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

// -----------------------------------------------------------------------------
// Seção numerada
// -----------------------------------------------------------------------------

/// Cartão de uma preferência, numerado ("PASSO 2 DE 6") e com um resumo do
/// valor atual no canto, para ler o estado dos ajustes sem abrir cada cartão.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    this.step,
    this.total,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.summary,
    this.tone = Tone.brand,
  });

  final int? step;
  final int? total;
  final IconData icon;
  final String title;
  final String subtitle;
  final String? summary;
  final Tone tone;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final summaryText = summary;
    return SoftCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (step != null && total != null)
            Text(
              'PASSO $step DE $total',
              style: const TextStyle(
                fontSize: 10,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w800,
                color: AppColors.faint,
              ),
            ),
          const Spacer(),
          if (summaryText != null) StatusPill(summaryText, tone: tone),
        ]),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBadge(icon, tone: tone),
          const SizedBox(width: 13),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: AppColors.ink,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                    fontSize: 12.5, color: AppColors.muted, height: 1.35),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        ...children,
      ]),
    );
  }
}

// -----------------------------------------------------------------------------
// Escolha entre opções
// -----------------------------------------------------------------------------

/// Uma opção de [ChoiceTiles]: nome, explicação curta e ícone.
class ChoiceOption<T> {
  const ChoiceOption({
    required this.value,
    required this.label,
    this.caption,
    this.icon,
    this.tone,
  });

  final T value;
  final String label;
  final String? caption;
  final IconData? icon;

  /// Cor da opção quando escolhida; sem valor, usa a do grupo.
  final Tone? tone;
}

/// Opções lado a lado, cada uma em um bloco com nome e explicação curta. Mais
/// fácil de entender do que um botão segmentado só com rótulos.
class ChoiceTiles<T> extends StatelessWidget {
  const ChoiceTiles({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.tone = Tone.brand,
  });

  final List<ChoiceOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final Tone tone;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _ChoiceTile(
                  label: options[i].label,
                  caption: options[i].caption,
                  icon: options[i].icon,
                  tone: options[i].tone ?? tone,
                  selected: options[i].value == selected,
                  enabled: enabled,
                  onTap: () => onChanged(options[i].value),
                ),
              ),
            ],
          ],
        ),
      );
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.label,
    required this.caption,
    required this.icon,
    required this.tone,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String? caption;
  final IconData? icon;
  final Tone tone;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    final captionText = caption;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Semantics(
        button: true,
        selected: selected,
        enabled: enabled,
        inMutuallyExclusiveGroup: true,
        label: label,
        child: Material(
          color: selected ? c.bg : Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? c.fg : AppColors.line,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: InkWell(
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    if (icon != null)
                      Icon(icon, size: 20, color: selected ? c.fg : AppColors.muted),
                    const Spacer(),
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 150),
                      opacity: selected ? 1 : 0,
                      child: Icon(Icons.check_circle_rounded, size: 18, color: c.fg),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: selected ? c.fg : AppColors.ink,
                    ),
                  ),
                  if (captionText != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      captionText,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.3,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Dias da semana
// -----------------------------------------------------------------------------

/// Sete círculos (Seg a Dom) para marcar dias da semana. Cada toque avisa o
/// índice do dia (0 = segunda).
class DayToggleRow extends StatelessWidget {
  const DayToggleRow({
    super.key,
    required this.selected,
    required this.onToggle,
    this.tone = Tone.brand,
  });

  final Set<int> selected;
  final ValueChanged<int> onToggle;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    return Row(children: [
      for (var i = 0; i < 7; i++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: AspectRatio(
              aspectRatio: 1,
              child: Semantics(
                button: true,
                selected: selected.contains(i),
                label: _dayNames[i],
                child: Material(
                  color: selected.contains(i) ? c.fg : Colors.white,
                  shape: CircleBorder(
                    side: BorderSide(
                      color: selected.contains(i) ? c.fg : AppColors.line,
                    ),
                  ),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => onToggle(i),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _dayNames[i],
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: selected.contains(i)
                                  ? Colors.white
                                  : AppColors.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

// -----------------------------------------------------------------------------
// Equipe mínima
// -----------------------------------------------------------------------------

/// Contador do mínimo de pessoas trabalhando de uma equipe.
class TeamStaffStepper extends StatelessWidget {
  const TeamStaffStepper({
    super.key,
    required this.team,
    required this.people,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 20,
  });

  final String team;

  /// Quantas pessoas tem a equipe.
  final int people;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final tooBig = value > people;
    final peopleLabel = people == 1 ? '1 pessoa' : '$people pessoas';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: tooBig ? AppColors.rose50 : AppColors.field,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tooBig ? AppColors.rose100 : AppColors.line),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              team,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              tooBig ? 'Maior que a equipe ($peopleLabel)' : 'Equipe de $peopleLabel',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.3,
                color: tooBig ? AppColors.rose600 : AppColors.muted,
              ),
            ),
          ]),
        ),
        _RoundButton(
          icon: Icons.remove_rounded,
          label: 'Diminuir mínimo de $team',
          onTap: value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 42,
          child: Center(
            child: Text(
              '$value',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ),
        _RoundButton(
          icon: Icons.add_rounded,
          label: 'Aumentar mínimo de $team',
          onTap: value < max ? () => onChanged(value + 1) : null,
        ),
      ]),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Material(
            color: onTap == null ? Colors.white : AppColors.blue50,
            shape: CircleBorder(
              side: BorderSide(
                color: onTap == null ? AppColors.line : AppColors.blue100,
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Icon(
                icon,
                size: 20,
                color: onTap == null ? AppColors.faint : AppColors.blue600,
              ),
            ),
          ),
        ),
      );
}

// -----------------------------------------------------------------------------
// Sábado e domingo
// -----------------------------------------------------------------------------

/// Escolha entre dia todo e meio período para um dia do fim de semana.
class WeekendDayCard extends StatelessWidget {
  const WeekendDayCard({
    super.key,
    required this.day,
    required this.open,
    required this.half,
    required this.onChanged,
  });

  final String day;

  /// A loja abre nesse dia? Se não, a escolha fica desativada.
  final bool open;

  /// Verdadeiro quando o dia é de meio período.
  final bool half;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.field,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(
              day,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: open ? AppColors.ink : AppColors.faint,
              ),
            ),
            const Spacer(),
            if (!open)
              const StatusPill('Fechado',
                  tone: Tone.neutral, icon: Icons.lock_outline_rounded),
          ]),
          const SizedBox(height: 10),
          ChoiceTiles<bool>(
            enabled: open,
            selected: half,
            onChanged: onChanged,
            options: const [
              ChoiceOption(
                value: false,
                label: 'Dia todo',
                caption: 'Jornada normal',
                icon: Icons.wb_sunny_outlined,
              ),
              ChoiceOption(
                value: true,
                label: 'Meio período',
                caption: 'Metade da jornada',
                icon: Icons.timelapse_rounded,
                tone: Tone.warning,
              ),
            ],
          ),
          if (!open) ...[
            const SizedBox(height: 8),
            const Text(
              'Marque este dia em "Dias de funcionamento" para escolher.',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.35),
            ),
          ],
        ]),
      );
}

// -----------------------------------------------------------------------------
// Explicações e salvamento
// -----------------------------------------------------------------------------

/// Link "Como funciona" que abre e fecha uma explicação longa, para a tela
/// ficar limpa e o texto continuar à mão.
class ExpandableHint extends StatefulWidget {
  const ExpandableHint({super.key, required this.text, this.label = 'Como funciona'});

  final String text;
  final String label;

  @override
  State<ExpandableHint> createState() => _ExpandableHintState();
}

class _ExpandableHintState extends State<ExpandableHint> {
  bool open = false;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => open = !open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.help_outline_rounded,
                    size: 16, color: AppColors.blue600),
                const SizedBox(width: 6),
                Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.blue600,
                  ),
                ),
                Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 19,
                  color: AppColors.blue600,
                ),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      widget.text,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.muted,
                        height: 1.5,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      );
}

/// Barra fixa no rodapé que aparece quando há alterações não salvas.
class SettingsSaveBar extends StatelessWidget {
  const SettingsSaveBar({
    super.key,
    required this.visible,
    required this.onSave,
    this.blockedReason,
  });

  /// Há alterações não salvas?
  final bool visible;
  final VoidCallback onSave;

  /// Quando preenchido, o botão fica desativado e o texto explica o motivo.
  final String? blockedReason;

  @override
  Widget build(BuildContext context) {
    final blocked = blockedReason != null;
    return AnimatedSlide(
      offset: visible ? Offset.zero : const Offset(0, 1.4),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      child: IgnorePointer(
        ignoring: !visible,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          decoration: BoxDecoration(
            color: AppColors.navy800,
            borderRadius: BorderRadius.circular(20),
            boxShadow: AppShadows.lifted,
          ),
          child: Row(children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: blocked ? AppColors.rose600 : AppColors.gold500,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                blockedReason ?? 'Alterações não salvas',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(96, 44),
                backgroundColor: Colors.white,
                foregroundColor: AppColors.navy800,
                disabledBackgroundColor: Colors.white24,
                disabledForegroundColor: Colors.white54,
              ),
              onPressed: blocked ? null : onSave,
              icon: const Icon(Icons.check_rounded, size: 19),
              label: const Text('Salvar'),
            ),
          ]),
        ),
      ),
    );
  }
}
