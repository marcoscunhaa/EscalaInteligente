import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Tons semânticos usados em pílulas, badges e avisos.
enum Tone { brand, success, warning, danger, neutral }

@immutable
class ToneColors {
  const ToneColors(this.bg, this.fg, this.border);

  final Color bg;
  final Color fg;
  final Color border;

  static ToneColors of(Tone tone) => switch (tone) {
        Tone.brand => const ToneColors(
            AppColors.blue50, AppColors.blue600, AppColors.blue100),
        Tone.success => const ToneColors(
            AppColors.teal50, AppColors.teal600, AppColors.teal100),
        Tone.warning => const ToneColors(
            AppColors.gold50, AppColors.gold600, AppColors.gold100),
        Tone.danger => const ToneColors(
            AppColors.rose50, AppColors.rose600, AppColors.rose100),
        Tone.neutral => const ToneColors(
            Color(0xFFF1F4F9), AppColors.muted, AppColors.line),
      };
}

/// Cartão branco com borda fina e sombra suave em camadas.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.only(bottom: 14),
    this.radius = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: AppColors.line),
          boxShadow: AppShadows.soft,
        ),
        child: child,
      );
}

/// Pílula compacta para status, horários e métricas.
class StatusPill extends StatelessWidget {
  const StatusPill(this.text, {super.key, this.tone = Tone.brand, this.icon});

  final String text;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: c.fg),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: c.fg,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// Ícone dentro de um quadrado suave, usado em cabeçalhos de cartões.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.tone = Tone.brand, this.size = 42});

  final IconData icon;
  final Tone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = ToneColors.of(tone);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: c.border),
      ),
      child: Icon(icon, color: c.fg, size: size * 0.5),
    );
  }
}

/// Avatar do funcionário: emoji da função sobre fundo suave com borda fina.
class AvatarBadge extends StatelessWidget {
  const AvatarBadge(this.emoji, {super.key, this.size = 50});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.blue50, Color(0xFFF7FAFF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(size * 0.34),
          border: Border.all(color: AppColors.blue100),
        ),
        child: Center(
          child: Text(emoji, style: TextStyle(fontSize: size * 0.44)),
        ),
      );
}

/// Cabeçalho de página: filete dourado, título forte e subtítulo discreto.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 2, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 16,
                        height: 3,
                        decoration: BoxDecoration(
                          color: AppColors.gold500,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        eyebrow,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                          color: AppColors.blue600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      letterSpacing: -0.9,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.muted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            if (action != null)
              Padding(padding: const EdgeInsets.only(left: 12), child: action!),
          ],
        ),
      );
}

/// Rótulo de grupo (ex.: nome da loja) com contagem.
class GroupLabel extends StatelessWidget {
  const GroupLabel({
    super.key,
    required this.icon,
    required this.text,
    required this.count,
  });

  final IconData icon;
  final String text;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
        child: Row(
          children: [
            Icon(icon, size: 15, color: AppColors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                text.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                  color: AppColors.muted,
                ),
              ),
            ),
            StatusPill('$count', tone: Tone.neutral),
          ],
        ),
      );
}

/// Indicador numérico com ícone, usado no resumo da equipe.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    this.tone = Tone.brand,
  });

  final String value;
  final String label;
  final IconData icon;
  final Tone tone;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.line),
          boxShadow: AppShadows.soft,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBadge(icon, tone: tone, size: 34),
            const SizedBox(height: 12),
            Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.6,
                height: 1,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                color: AppColors.muted,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
              ),
            ),
          ],
        ),
      );
}

/// Painel de destaque em gradiente azul-marinho com brilhos decorativos.
class HeroPanel extends StatelessWidget {
  const HeroPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.navy900, AppColors.navy800, AppColors.navy700],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: AppShadows.lifted,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            children: [
              Positioned(
                right: -44,
                top: -56,
                child: _Orb(
                  size: 180,
                  color: AppColors.blue500.withValues(alpha: 0.24),
                ),
              ),
              Positioned(
                left: -36,
                bottom: -66,
                child: _Orb(
                  size: 160,
                  color: AppColors.gold500.withValues(alpha: 0.10),
                ),
              ),
              Padding(padding: const EdgeInsets.all(20), child: child),
            ],
          ),
        ),
      );
}

class _Orb extends StatelessWidget {
  const _Orb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

/// Célula de um dia da semana: trabalho, folga ou sem escala.
class DayCell extends StatelessWidget {
  const DayCell({
    super.key,
    required this.label,
    required this.day,
    required this.state,
    this.isToday = false,
  });

  final String label;
  final int day;

  /// 1 = trabalho, 0 = folga, null = sem escala.
  final int? state;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final work = state == 1;
    final off = state == 0;
    final Color bg = work
        ? AppColors.blue50
        : off
            ? AppColors.teal50
            : const Color(0xFFF5F7FB);
    final Color border = work
        ? AppColors.blue100
        : off
            ? AppColors.teal100
            : AppColors.line;
    final Color fg = work
        ? AppColors.blue600
        : off
            ? AppColors.teal600
            : AppColors.faint;
    final IconData icon = work
        ? Icons.check_rounded
        : off
            ? Icons.coffee_rounded
            : Icons.remove_rounded;

    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            color: isToday ? AppColors.blue600 : AppColors.muted,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 50,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(height: 3),
              Text(
                day.toString().padLeft(2, '0'),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: fg.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: 4,
          height: 4,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isToday ? AppColors.blue600 : Colors.transparent,
          ),
        ),
      ],
    );
  }
}

/// Ponto de legenda com rótulo.
class LegendDot extends StatelessWidget {
  const LegendDot(this.color, this.label, {super.key});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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

/// Ícone representativo da função, usado no selo do avatar.
IconData roleIcon(String role) {
  final v = role.toLowerCase();
  if (v.contains('gerent') || v.contains('supervisor')) {
    return Icons.workspace_premium_rounded;
  }
  if (v.contains('caix')) return Icons.point_of_sale_rounded;
  if (v.contains('vend')) return Icons.shopping_bag_rounded;
  if (v.contains('estoq') || v.contains('almox')) return Icons.inventory_2_rounded;
  if (v.contains('atend')) return Icons.support_agent_rounded;
  if (v.contains('segur')) return Icons.shield_rounded;
  return Icons.badge_rounded;
}

/// Iniciais para o avatar: primeira e última palavra do nome.
String initialsOf(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.characters.first.toUpperCase();
  return (parts.first.characters.first + parts.last.characters.first)
      .toUpperCase();
}

/// Avatar de perfil: círculo com gradiente exclusivo por pessoa, iniciais,
/// anel branco, sombra leve e selo da função no canto inferior.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    required this.role,
    this.size = 56,
    this.showRoleBadge = true,
  });

  final String name;
  final String role;
  final double size;
  final bool showRoleBadge;

  static const List<List<Color>> _palettes = [
    [Color(0xFF2358E6), Color(0xFF16346A)], // azul royal
    [Color(0xFF0C9A88), Color(0xFF0A5F6B)], // verde-água
    [Color(0xFF5B5BD6), Color(0xFF30307F)], // índigo
    [Color(0xFFB9852B), Color(0xFF7A5210)], // bronze
    [Color(0xFF3F6FA8), Color(0xFF1B3A5E)], // aço
    [Color(0xFF8A4FA3), Color(0xFF4F2A68)], // ameixa
    [Color(0xFFC2566B), Color(0xFF7D2A40)], // vinho
    [Color(0xFF2E8B6A), Color(0xFF1B5A44)], // esmeralda
  ];

  List<Color> get _colors {
    var h = 0;
    for (final c in name.trim().toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return _palettes[h % _palettes.length];
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors;
    final badge = size * 0.36;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: colors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: Colors.white, width: size * 0.045),
              boxShadow: [
                BoxShadow(
                  color: colors.last.withValues(alpha: 0.28),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
                const BoxShadow(
                  color: Color(0x14081426),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              initialsOf(name),
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                height: 1,
              ),
            ),
          ),
          if (showRoleBadge)
            Positioned(
              right: -size * 0.04,
              bottom: -size * 0.04,
              child: Container(
                width: badge,
                height: badge,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.line),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1F081426),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: Icon(roleIcon(role), size: badge * 0.58, color: colors.first),
              ),
            ),
        ],
      ),
    );
  }
}

/// Logo do Jornada 5x2: anel de sete cápsulas (5 dias de trabalho em azul e
/// 2 de folga em dourado) com o monograma "J". O arquivo é o mesmo ícone
/// usado no launcher (`tool/generate_brand_assets.py`).
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * 0.2266),
          boxShadow: const [
            BoxShadow(
                color: Color(0x330E2447), blurRadius: 14, offset: Offset(0, 6)),
          ],
        ),
        child: Image.asset(
          'assets/brand/logo_app.png',
          width: size,
          height: size,
          filterQuality: FilterQuality.high,
          semanticLabel: 'Logo Jornada 5x2',
        ),
      );
}
