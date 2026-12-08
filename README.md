# Escala • Gestão de Jornadas

Aplicativo desktop em Python para cadastro de funcionários e planejamento de escala semanal 5×2.

## Executar no PyCharm
1. Extraia o ZIP.
2. Abra a pasta `escala_inteligente` no PyCharm.
3. Crie/ selecione um ambiente virtual (Python 3.10+).
4. No terminal do PyCharm, execute:
   ```bash
   pip install -r requirements.txt
   python app.py
   ```

O banco `escala.db` é criado automaticamente na primeira execução e fica na pasta do projeto.

## Funcionalidades
- Cadastro, edição e exclusão lógica de funcionários.
- Nome, função, loja, dois períodos de horário (ou um único período) e meta semanal.
- Configuração dos dias de funcionamento da loja.
- Geração semanal com cinco dias de trabalho e dois dias de descanso.
- Troca de folga entre funcionários da mesma loja em dois dias da mesma semana (quem folga em um dia trabalha no outro), com validação para manter cinco dias de trabalho e bloquear seis dias consecutivos.
- Exportação da escala semanal em PDF.

## Importante: jornada e regras trabalhistas
A Constituição Federal estabelece, como regra geral, limite de 8 horas diárias e 44 horas semanais, sem prejuízo de regras específicas, acordos e convenções coletivas. **42 horas não é uma exigência geral da lei brasileira**; neste aplicativo, 42h é uma meta configurável por funcionário, conforme solicitado.

O app calcula a jornada diária pelos períodos cadastrados e multiplica por cinco dias. Exemplo: 08:00–12:00 e 15:00–19:00 = 8h/dia; em cinco dias, totaliza 40h, não 42h. O sistema avisa quando a jornada cadastrada não alcança a meta.

## Limitações desta primeira versão
- A escala distribui dias de trabalho/folga, mas não otimiza cobertura por função, demanda, quantidade mínima de pessoas ou sobreposição de turnos.
- A validação de sequência de seis dias considera as atribuições da semana exibida; ao planejar semanas consecutivas, confira também a transição entre o domingo anterior e a segunda-feira seguinte.
- Não calcula automaticamente intervalos interjornada, domingos/feriados, banco de horas, adicional noturno ou regras de convenção coletiva.
- Faça conferência com o RH/contador/sindicato antes de publicar a escala oficial.

## Estrutura
- `app.py`: interface, banco de dados e regras da escala.
- `requirements.txt`: dependências.
- `escala.db`: banco local criado automaticamente.
