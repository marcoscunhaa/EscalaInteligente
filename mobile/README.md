# Escala Inteligente Mobile

Aplicativo Flutter/Dart para Android e iOS, reconstruído a partir dos recursos da versão desktop Python.

## Recursos
- Cadastro, edição e exclusão lógica de funcionários.
- Função, loja, um ou dois períodos de horário e meta semanal individual.
- Configuração dos dias de funcionamento.
- Geração semanal 5×2 com rodízio de folgas.
- Trocas entre funcionários da mesma loja, com validação de cinco dias e seis dias consecutivos.
- SQLite local com inicialização automática.

## Pasta local
Na primeira inicialização, o app cria a pasta privada `EscalaInteligente` dentro do diretório de documentos/dados do aplicativo e cria `escala.db`. Não há envio automático à nuvem. A desinstalação pode apagar os dados; faça backup antes de trocar de aparelho.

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
