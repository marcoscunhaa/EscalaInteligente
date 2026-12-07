# Escala Inteligente Mobile

Aplicativo Flutter/Dart para Android e iOS, reconstruído a partir dos recursos da versão desktop Python.

## Recursos
- Cadastro, edição e exclusão lógica de funcionários.
- Função, loja, um ou dois períodos de horário e meta semanal individual.
- Configuração dos dias de funcionamento.
- Geração mensal 5×2 com rodízio de folgas: 1 mês a partir de 14/12/2026 (14/12 a 13/01), data de início ajustável na aba Escala. Ao tocar em um funcionário abre o calendário completo do mês.
- Trocas entre funcionários da mesma loja, com validação de cinco dias e seis dias consecutivos.
- SQLite local com inicialização automática.

## Pasta local
Na primeira inicialização, o app cria a pasta privada `EscalaInteligente` dentro do diretório de documentos/dados do aplicativo e cria `escala.db`. Não há envio automático à nuvem. A desinstalação pode apagar os dados; faça backup antes de trocar de aparelho.

## Design
O visual segue uma linha corporativa: azul-marinho e azul royal, verde-água para folgas e detalhes em dourado, com sombras leves em camadas.
- `lib/theme/app_theme.dart`: paleta (`AppColors`), sombras (`AppShadows`) e `ThemeData` global.
- `lib/widgets/ui_kit.dart`: componentes reutilizáveis (`SoftCard`, `StatusPill`, `IconBadge`, `HeroPanel`, `DayCell`, etc.).
- `ProfileAvatar` (em `ui_kit.dart`): avatar de perfil circular com iniciais, gradiente exclusivo por pessoa e selo da função, usado nas abas Equipe e Escala.

## Logo e ícone do aplicativo
A logo do Jornada 5x2 é um anel de sete cápsulas (uma semana): cinco azuis para os dias de trabalho, duas douradas para a folga, com o monograma "J" ao centro.
- `assets/brand/logo.svg`: fonte vetorial; `assets/brand/logo_app.png`: usada dentro do app (widget `BrandLogo`); `assets/brand/icon_1024.png`: arte mestre.
- `native_icons/`: ícones prontos de Android (adaptativo + monocromático para ícones temáticos do Android 13+) e iOS (`AppIcon.appiconset`). Como `android/` e `ios/` são gerados pelo `flutter create`, o workflow copia essas pastas por cima do ícone padrão do Flutter. Se você gerar as pastas nativas localmente, copie `native_icons/android/res/.` para `android/app/src/main/res/` e `native_icons/ios/AppIcon.appiconset/.` para `ios/Runner/Assets.xcassets/AppIcon.appiconset/`.
- Para alterar cores ou formas, edite `tool/generate_brand_assets.py` e rode `python3 tool/generate_brand_assets.py` dentro de `mobile` (precisa de `rsvg-convert` e Pillow).

## Relatório PDF para a diretoria
`lib/reports/executive_report.dart` gera o PDF A4 paisagem exportado na aba Escala (o app pergunta qual semana do mês exportar):
- **Página 1 (resumo executivo):** indicadores (equipe, lojas, meta, cobertura média, horas planejadas, pontos de atenção), gráfico de cobertura diária, resumo por loja e pontos de atenção (dias abaixo da equipe mínima, folgas em dias de maior demanda, colaboradores fora do 5x2).
- **Páginas seguintes (detalhamento):** matriz por loja com a jornada diária, a situação de cada dia, dias e horas de cada colaborador, mais as trocas registradas na semana.
- A montagem dos dados (`ReportData.build`) é separada do desenho do PDF e coberta por `test/executive_report_test.dart`.

## Builds automáticos (GitHub Actions)
O workflow `.github/workflows/mobile-build.yml` roda a cada push em `main`, `feature/flutter-mobile`, `feature/remake-visual-mobile` e `feature/logo-icone-app` (e manualmente em *Actions → Run workflow*) e publica dois artefatos:
- **jornada-5x2-android-apk**: APK de release para instalar direto no Android.
- **jornada-5x2-ios-ipa-unsigned**: IPA do iOS **sem assinatura**. Ele compila, mas não instala em iPhone como está: é preciso assiná-lo (Apple Developer Program, ou re-assinatura via AltStore/Sideloadly com Apple ID). Para publicar na App Store/TestFlight, será necessário configurar certificado e perfil de provisionamento como *secrets* do repositório.

## Gerar as pastas nativas Android/iOS
O repositório contém o código Flutter e as dependências. Com o Flutter SDK instalado, gere os projetos nativos uma vez dentro da pasta `mobile`:

```bash
flutter create --platforms=android,ios .
```

Depois execute:

## Executar
```bash
cd mobile
flutter pub get
flutter run
```

Build Android: `flutter build apk --release`.

42h é uma meta configurável do projeto, não uma exigência geral da legislação brasileira. O sistema não substitui a conferência de convenções coletivas, intervalos, descanso entre jornadas, domingos/feriados ou regras específicas da categoria.
