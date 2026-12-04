# Escala • Gestão de Jornadas

Aplicativo desktop em Python (PySide6) para cadastrar funcionários e planejar a escala semanal 5×2,
com conferência das regras de jornada, feriados e exportação em PDF.

## Executar
1. Crie/selecione um ambiente virtual (Python 3.10+).
2. No terminal:
   ```bash
   pip install -r requirements.txt
   python app.py
   ```

O banco `escala.db` é criado na primeira execução. Bancos criados pela versão 1 são migrados
automaticamente (nada é apagado).

## O que o app faz
- **Painel** com visão da semana, indicadores e pontos de atenção.
- **Equipe**: cadastro, edição e exclusão lógica. Cada pessoa aparece em uma coluna única, com função,
  loja, horários e horas semanais junto ao nome. O formulário confere a jornada enquanto você digita.
- **Escala semanal**: geração 5×2 por loja, navegação entre semanas, filtro por loja, troca de folga
  entre colegas e exportação em PDF. A tabela tem a coluna do funcionário e uma coluna por dia da semana.
- **Feriados**: importação dos feriados nacionais do ano e cadastro de feriados locais, com a loja
  aberta ou fechada em cada um.
- **Configurações**: dias de funcionamento, cobertura mínima por loja e ciclo de folga em domingo.

## Regras conferidas
- 5 dias de trabalho e 2 de descanso por semana (menos dias quando há feriado fechado na semana).
- No máximo 5 dias seguidos, **inclusive na virada de uma semana para a outra**. A geração considera a
  semana anterior e a seguinte, quando já escaladas.
- Descanso mínimo de 11 h entre jornadas (CLT, art. 66) e intervalo de 1 h em jornadas acima de 6 h.
- Limites de 10 h por dia e 44 h por semana. A meta semanal (padrão 42 h) é configurável por pessoa.
- Folga em domingo ao menos 1 vez a cada N semanas (padrão 3, conforme a Lei 10.101/2000, art. 6º,
  parágrafo único, para o comércio). Ajuste conforme a sua convenção coletiva.
- Cobertura mínima por loja em cada dia e aviso de trabalho em feriados (Lei 10.101/2000, art. 6º-A,
  exige autorização em convenção coletiva).

### Meta semanal de horas
A escala não é gerada com jornada menor que a meta. Quando 5 dias × horas por dia ficam abaixo da meta
(por exemplo 40 h para uma meta de 42 h), o app calcula os minutos que faltam por dia (24 min, no
exemplo) e propõe como completar: **sair mais tarde**, **voltar mais cedo do intervalo** (sempre
mantendo 1 h de intervalo) ou **entrar mais cedo**. Só são oferecidas opções que respeitam os limites
de 10 h por dia, 44 h por semana e 11 h de descanso entre jornadas. Você escolhe, e o novo horário é
salvo no cadastro e usado na escala. Se não houver ajuste legal possível, a geração é bloqueada com o
motivo. O formulário de cadastro também tem o botão "Ajustar horário para fechar a meta".

### Trocas de folga
Em um dia, um colega está de folga e o outro trabalha. Quem folgava assume o dia e compensa folgando em
outro dia da semana (você escolhe ou deixa em "Automática"), e o colega faz o inverso. Os dois seguem com
5 dias de trabalho, e a troca é bloqueada se criar 6 dias seguidos. Só vale entre colegas da mesma loja.

## Limitações
- Não calcula adicional noturno, banco de horas, férias, afastamentos nem regras específicas de
  convenção coletiva.
- Feriados estaduais e municipais precisam ser cadastrados manualmente.
- A geração equilibra a cobertura por dia, mas não dimensiona por função nem por sobreposição de turnos.
- Confira a escala com o RH, o contador ou o sindicato antes de publicar a versão oficial.

## Estrutura
- `app.py`: ponto de entrada.
- `escala_app/rules.py`: regras de negócio (sem interface, totalmente testável).
- `escala_app/database.py`: acesso ao SQLite e migrações.
- `escala_app/pdf_export.py`: exportação em PDF.
- `escala_app/theme.py`, `widgets.py`, `dialogs.py`, `main_window.py`: interface.
- `tests/`: testes das regras, do banco e do PDF (`python -m pytest tests`).
