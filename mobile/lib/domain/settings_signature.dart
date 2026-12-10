import 'schedule_engine.dart';

/// Resumo em texto das preferências da escala, para saber se há alterações
/// ainda não salvas: duas assinaturas iguais significam preferências iguais.
///
/// Segue o que `saveDays` grava: carga horária, dias de funcionamento, dias de
/// maior demanda, meio período (só sábado e domingo), onde entram os minutos
/// extras e o mínimo de pessoas de cada equipe.
String settingsSignature({
  required int target,
  required Set<int> openDays,
  required Set<int> priorityDays,
  required Set<int> halfDays,
  required ExtraMinutesPrefs extra,
  required Map<String, int> minStaffByTeam,
}) {
  String ints(Iterable<int> values) => (values.toList()..sort()).join(',');
  final teams = minStaffByTeam.keys.toList()..sort();
  return [
    target,
    ints(openDays),
    ints(priorityDays),
    ints(halfDays.where((d) => d == 5 || d == 6)),
    extra.week.name,
    extra.weekendPlacement.name,
    teams.map((t) => '$t=${minStaffByTeam[t]}').join(','),
  ].join('|');
}
