# Escala Inteligente Mobile

Aplicativo Flutter/Dart para Android e iOS, reconstruído a partir dos recursos da versão desktop Python.

## Recursos
- Cadastro, edição e exclusão lógica de funcionários.
- Função, loja, um ou dois períodos de horário e meta semanal individual.
- Configuração dos dias de funcionamento.
- Mínimo de pessoas trabalhando definido por equipe (loja): cada equipe tem o seu número.
- Sábado e domingo podem ser marcados como dia normal ou meio período. Quem trabalha em meio período faz metade da jornada nesse dia, os demais dias da semana ficam mais longos para fechar a meta de horas, a escala continua 5×2 e combinações que passariam de 10 horas em um dia são evitadas.
- O horário de cada funcionário mostra os minutos exatos de ajuste de cada tipo de semana (normal e com meio período): primeiro encurta o intervalo, só o que passa de 1 h, e o restante vai para a saída. O mesmo aparece no PDF da equipe.
- Geração mensal 5×2 com rodízio de folgas: 1 mês a partir de 14/12/2026 (14/12 a 13/01), data de início ajustável na aba Escala. Ao tocar em um funcionário abre o calendário completo do mês.
- Trocas de folga entre funcionários da mesma loja em dois dias da mesma semana, com validação de cinco dias e seis dias consecutivos.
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

## PDF da escala mensal por equipe
`lib/reports/team_schedule_report.dart` gera o PDF A4 retrato exportado na aba Escala. Ao tocar em **Exportar PDF**, o app pergunta de qual **equipe** (cada loja é uma equipe) gerar o arquivo:
- **Uma página por colaborador**, em ordem alfabética, com cabeçalho (nome, função, período), indicadores (dias de trabalho, folgas, carga horária, horário diário), calendário do mês e lista das folgas.
- Sem cobertura diária, gráficos ou indicadores gerenciais: só o que o colaborador precisa consultar.
- O arquivo sugerido é `escala_<equipe>_<inicio>.pdf`.
- A montagem dos dados (`TeamScheduleData.build`) é separada do desenho do PDF e coberta por `test/team_schedule_report_test.dart`.

## Builds automáticos (GitHub Actions)
O workflow `.github/workflows/mobile-build.yml` roda a cada push em `main`, `feature/flutter-mobile`, `feature/remake-visual-mobile`, `feature/logo-icone-app` e `feature/preparar-play-store` (e manualmente em *Actions → Run workflow*) e publica estes artefatos:
- **jornada-5x2-android-apk**: APK de release para instalar direto no Android.
- **jornada-5x2-android-aab**: App Bundle assinado com a chave de upload, o arquivo que vai para a Play Store (só é gerado quando os *secrets* de assinatura existem; veja abaixo).
- **jornada-5x2-ios-ipa-unsigned**: IPA do iOS **sem assinatura**. Ele compila, mas não instala em iPhone como está: é preciso assiná-lo (Apple Developer Program, ou re-assinatura via AltStore/Sideloadly com Apple ID). Para publicar na App Store/TestFlight, será necessário configurar certificado e perfil de provisionamento como *secrets* do repositório.

## Publicar na Play Store
O workflow já deixa o Android pronto para a Play Store. Falta só você criar a chave de assinatura e cadastrar os *secrets*.

**1. Package name.** O applicationId é `br.com.marcosdata.escala_inteligente` (prefixo definido em `APP_ORG`, no topo do workflow). A Play Store rejeita `com.example`, e o package name **não pode mais mudar depois da primeira publicação**. Se quiser outro prefixo, troque `APP_ORG` *antes* de enviar o primeiro AAB (e o `--org` do comando local mais abaixo).

**2. Criar a keystore de upload (uma vez, no seu computador).**
```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
base64 -w0 upload-keystore.jks > upload-keystore.base64.txt   # no macOS: base64 -i upload-keystore.jks
```
Use senhas **sem barra invertida (`\`)**. **Faça backup do `.jks` e das senhas** (gerenciador de senhas + cópia offline) e nunca os envie ao Git (o `.gitignore` já bloqueia `*.jks` e `key.properties`). Ao criar o app na Play Console, mantenha o *Play App Signing* ativado: assim a chave que os usuários veem fica com o Google e, se você perder a chave de upload, dá para pedir um reset.

**3. Cadastrar os secrets** em *GitHub → Settings → Secrets and variables → Actions*:

| Secret | Valor |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | conteúdo de `upload-keystore.base64.txt` |
| `ANDROID_KEYSTORE_PASSWORD` | senha da keystore |
| `ANDROID_KEY_ALIAS` | `upload` (ou o alias que você usou) |
| `ANDROID_KEY_PASSWORD` | senha da chave |

**4. Gerar o AAB.** Rode o workflow (*Actions → Run workflow*) e baixe o artefato `jornada-5x2-android-aab`. É esse `app-release.aab` que você envia na Play Console.

**Como o build protege você**
- `--build-number` usa o número da execução do workflow como `versionCode`, então cada build tem um número maior que o anterior (a Play exige isso). Para mudar a versão exibida (`1.0.0`), edite `version` no `pubspec.yaml`.
- Sem os secrets, o APK sai com chave de debug só para teste e o AAB **não** é publicado como artefato.
- O passo *Verify package name, target API and signature* (`tool/verify_android_build.sh`) derruba o build se o package for `com.example`, se o `targetSdkVersion` for menor que `MIN_TARGET_SDK` (36, exigência atual da Play Store) ou se, com secrets configurados, o APK estiver assinado com a chave de debug.
- `tool/configure_android_release.py` edita o `build.gradle(.kts)` gerado pelo Flutter e **falha com erro claro** se o formato do arquivo mudar, em vez de publicar com a chave errada.
- Se o Flutter *stable* um dia gerar `targetSdk` abaixo do mínimo, o build falha: atualize o Flutter ou ajuste o `MIN_TARGET_SDK` conforme a [política da Play Store](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en).

## Gerar as pastas nativas Android/iOS
O repositório contém o código Flutter e as dependências. Com o Flutter SDK instalado, gere os projetos nativos uma vez dentro da pasta `mobile`:

```bash
flutter create --platforms=android,ios --org br.com.marcosdata .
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
