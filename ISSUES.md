# Backlog de Issues - Estação Raspberry

Este arquivo reúne a visão arquitetural e operacional do projeto, alinhada ao documento [arquitetura_raspberry_supabase_streamlit.docx](arquitetura_raspberry_supabase_streamlit.docx) e ao estado atual do repositório.

## Visão geral da arquitetura

A solução será organizada em camadas com foco em robustez, aquisição serial de dados já processados pelo STM32, persistência local e sincronização com Supabase para visualização via Streamlit.

### Camadas propostas

1. Dispositivos e aquisição de dados
   - STM32 como responsável pela leitura dos sensores físicos e cálculo das grandezas ambientais.
   - Raspberry Pi como concentrador e gateway de dados.
   - Comunicação via serial UART/RS-485/USB entre STM32 e Raspberry Pi.
   - A Raspberry não precisa ler sensores físicos diretamente; ela recebe os dados prontos.

2. Aquisição e protocolo serial
   - O coletor escuta continuamente a porta serial do STM32; o intervalo de transmissão é definido pelo dispositivo.
   - O protocolo observado envia dispositivo, data, hora, temperatura, umidade, chuva acumulada e dois campos analógicos finais; o Raspberry armazena os campos ambientais e ignora os analógicos.
   - Mensagens inválidas/status são ignoradas; a validação de checksum depende da especificação final do firmware.
   - O fluxo foi testado no Raspberry Pi 3 com Debian 13 pela `/dev/ttyACM0` a 115200 baud.

3. Persistência local
   - Armazenamento em arquivo CSV/JSON para tolerância a falhas de rede.
   - Diretório local para dados e logs.
   - Reconciliação posterior com serviço central.

4. Sincronização para Supabase
   - Envio de leituras para tabela central.
   - Retry com backoff em caso de falha de rede.
   - Processamento em lotes para reduzir overhead.

5. Visualização com Streamlit
   - Dashboard de temperatura, umidade e chuva acumulada.
   - Histórico e alertas para anomalias.

6. Operação e monitoramento
   - Logs estruturados, service manager e reinicialização automática.
   - Monitoramento da comunicação serial e do status do STM32.

---

## Status geral

- Sprint atual: manter a coleta do Raspberry Pi e concluir a configuração de sincronização Supabase nesse equipamento.
- Prioridade atual: verificar credenciais e envio Supabase a partir do Raspberry Pi (P1); confirmar consulta no dashboard.
- Fluxo validado no notebook: STM32 -> USB/serial (COM11, 115200 baud) -> CSV local -> Supabase -> dashboard Streamlit local.
- Fluxo serial e armazenamento local também foram confirmados no Raspberry Pi 3/Debian 13 em `/dev/ttyACM0`; o serviço `systemd` foi habilitado e seu início após reboot foi confirmado pelo usuário.
- O formato STM32 observado é `est_XX;data;hora;temperatura;umidade;chuva;an0;an1`; o parser ignora os dois campos analógicos finais. O mestre consultava quatro estações no código compartilhado; a alteração para seis (`NUM_ESCRAVOS 6`) ainda depende do firmware STM32, que não está neste repositório.
- A configuração de credenciais Supabase no Raspberry Pi e a confirmação de uma leitura nova enviada desse Pi ainda não foram verificadas.
- O coletor e o dashboard não armazenam/exibem mais radiação solar; a migração de limpeza do Supabase foi preparada em `supabase_clear_and_remove_solar_radiation.sql`, mas precisa ser executada manualmente no SQL Editor se a tabela remota ainda tiver os dados/coluna antigos.
- O dashboard está publicado no Community Cloud com Python 3.12. A versão atual consulta o histórico completo do Supabase em páginas e foi validada com 15.317 medições.
- Os Secrets estão configurados e o usuário confirmou que apontam para o projeto esperado. O commit `4912257` também adicionou mensagens de diagnóstico seguras para falhas HTTP/rede; não houve erro de consulta durante a validação após o deploy.
- A conexão entre Cloud e Supabase está validada; falta confirmar a chegada contínua de novas medições. A chuva diária agora calcula diferenças separadamente por origem/dispositivo e agrupa os registros no horário de Brasília.
- Commits locais mais recentes: `34aa7c4` (`Prepare Raspberry Pi multi-station collection`) contém o suporte ao formato `est_` com campos analógicos finais ignorados e a remoção da radiação do schema local; confirme o push para `main` antes de atualizar outro clone.

---

## Issue 1: Implementar leitura serial de dados do STM32 no Raspberry Pi

### Prioridade da Issue 1

P1

### Status da Issue 1

Parcialmente concluída

### Descrição da Issue 1

Neste cenário, o STM32 é o responsável pela leitura dos sensores físicos e pelo cálculo das grandezas ambientais. O Raspberry Pi recebe essas medições por serial e não precisa ler sensores diretamente.

### Objetivo da Issue 1

Permitir que a estação receba, valide e normalize mensagens do STM32 pela porta serial.

### Critérios de aceitação da Issue 1

- O Raspberry lê dados vindos do STM32 via UART/serial.
- O protocolo de comunicação define delimitadores e campos esperados.
- O sistema valida pacotes corrompidos, vazios ou incompletos.
- Os dados entram no sistema em formato estruturado de `SensorReading` ou equivalente.
- Há testes para leitura válida e falha de comunicação serial.
- A aplicação continua estável quando o STM32 não responde.

### Tarefas sugeridas da Issue 1

- [x] Implementar leitura serial em Python, detecção automática quando há uma única porta e padrão de 115200 baud.
- [x] Interpretar os registros STM32 `est_XX;<data>;<hora>;<temperatura>;<umidade>;<chuva>;<an0>;<an1>` (e prefixo `DADOS:`), ignorando os dois últimos campos analógicos, e manter suporte ao protocolo legado.
- [x] Ignorar mensagens de status e descartar quadros inválidos sem parar o coletor.
- [x] Testar comunicação real no notebook pela COM11 e capturar medições.
- [x] Criar testes automatizados de parser e leitor.
- [ ] Completar validação de checksum/integridade conforme o protocolo final do firmware.
- [x] Instalar e validar a coleta serial/CSV no Raspberry Pi 3 com Debian 13 pela `/dev/ttyACM0`, a 115200 baud.
- [ ] Validar recuperação da coleta após desconexão USB ou ausência de dados.
- [ ] Alterar o firmware mestre para `NUM_ESCRAVOS 6` e validar seis escravos; o firmware não faz parte deste repositório.

### Observação de arquitetura da Issue 1

Neste cenário, a classe `Sensor` do projeto deve evoluir para representar a interface de entrada de dados do dispositivo, e não necessariamente um sensor físico direto. A camada de abstração fica responsável por receber dados pela serial e converter em `SensorReading`.

---

## Issue 2: Persistir medições recebidas por serial com tolerância a falhas

### Prioridade da Issue 2

P1

### Status da Issue 2

Parcialmente concluída

### Descrição da Issue 2

A aplicação precisa registrar os dados coletados em armazenamento local antes de sincronizar com Supabase. Isso garante que a estação continue funcionando mesmo sem internet.

### Objetivo da Issue 2

Salvar leituras em arquivo local de forma confiável, com timestamp e sem perda de dados.

### Critérios de aceitação da Issue 2

- O diretório `data` e os arquivos são criados automaticamente.
- Cada leitura inclui timestamp com fuso horário; o Supabase armazena o horário normalizado em UTC.
- O armazenamento local é consistente em CSV ou JSON.
- A aplicação continua funcionando mesmo quando o arquivo ainda não existe.
- Há suporte para reprocessamento de arquivos locais.

### Tarefas sugeridas da Issue 2

- [x] Definir registro CSV com ID estável, timestamp, device_id, valores ambientais e estado de sincronização.
- [x] Criar diretório/arquivo automaticamente e migrar CSVs antigos preservando dados.
- [x] Salvar localmente antes da sincronização e manter pendências em falhas.
- [x] Criar testes de persistência, migração e leitura do CSV.
- [x] Confirmar no Raspberry Pi que as leituras recebidas são gravadas no CSV local.
- [ ] Definir política de retenção e rotação do arquivo local.

---

## Issue 3: Criar CLI de ingestão serial e configuração da estação

### Prioridade da Issue 3

P2

### Status da Issue 3

Parcialmente concluída

### Descrição da Issue 3

A aplicação atual ainda é simples e não expõe parâmetros de operação. A estação precisa ter um ponto de entrada com opções para execução e configuração.

### Objetivo da Issue 3

Tornar a estação útil em linha de comando para uso no Raspberry Pi.

### Critérios de aceitação da Issue 3

- O comando principal aceita parâmetros de configuração.
- É possível executar uma leitura única e um modo contínuo.
- O intervalo de coleta é configurável.
- A aplicação exibe mensagens úteis de status.
- A interface usa `argparse` ou equivalente confiável.

### Tarefas sugeridas da Issue 3

- [x] Implementar execução contínua, mensagens de status e encerramento com `Ctrl+C`.
- [x] Permitir configurar porta, baudrate, timeout e caminho CSV pela função de entrada.
- [x] Documentar o uso no README.
- [ ] Adicionar CLI com `argparse`, modo de leitura única e intervalo configurável.
- [ ] Adicionar testes dos argumentos de linha de comando.

---

## Issue 4: Sincronizar dados com Supabase de forma resiliente

### Prioridade da Issue 4

P1

### Status da Issue 4

Concluída para o fluxo atual

### Descrição da Issue 4

O projeto deve enviar as medições para um banco central em Supabase, preservando as leituras locais em caso de falha de rede.

### Objetivo da Issue 4

Centralizar os dados para histórico, análise e visualização remota.

### Critérios de aceitação da Issue 4

- Há tabelas para armazenar medições com ID, timestamp, temperatura, umidade e chuva acumulada.
- A ingestão salva localmente antes de tentar sincronizar com Supabase.
- Falhas de rede mantêm os dados no CSV com status pendente.
- A sincronização tenta novamente até três vezes com backoff exponencial e retoma pendências na próxima execução.
- Cada leitura usa `sync_id` estável com índice único no Supabase para evitar duplicatas em retries.
- Os dados enviados têm campo de status e origem.
- Existe tratamento para dados duplicados ou incompletos.

### Tarefas sugeridas da Issue 4

- [x] Criar o schema `public.measurements` com `sync_id` único, RLS e leitura pública para o dashboard (`supabase_measurements.sql`).
- [x] Implementar cliente REST, sincronização após persistência local, retry com backoff e retomada de pendências.
- [x] Validar envio real e confirmar as medições pela API; CSV atualizado para `synced`.
- [x] Preservar o identificador do dispositivo e o horário enviados pelo STM32.
- [ ] Configurar credenciais no `.env` do Raspberry Pi e confirmar a sincronização de uma nova leitura desse equipamento ao Supabase.
- [ ] Avaliar worker periódico independente e processamento em lote se o volume justificar.

### Estrutura sugerida da tabela

| Campo | Tipo | Descrição |
| --- | --- | --- |
| id | bigint identity | Identificador interno da medição |
| sync_id | uuid unique | Identificador estável usado para evitar duplicatas |
| device_id | text | Identificador do dispositivo que enviou a leitura |
| measured_at | timestamptz | Momento da leitura |
| temperature | double precision | Temperatura |
| humidity | double precision | Umidade |
| rain_accumulated | double precision | Chuva acumulada em milímetros |
| source | text | Origem da leitura |
| status | text | Status da sincronização |
| metadata | jsonb | Dados extras opcionais |

---

## Issue 5: Construir dashboard com Streamlit

### Prioridade da Issue 5

P2

### Status da Issue 5

Parcialmente concluída

### Descrição da Issue 5

A visualização é parte central da solução. O Streamlit deve reunir um painel simples para acompanhar as medidas em tempo real e em histórico.

### Objetivo da Issue 5

Disponibilizar indicadores e gráficos de monitoramento para o usuário.

### Critérios de aceitação da Issue 5

- Dashboard mostra temperatura, umidade e chuva acumulada.
- Existe visão de histórico temporal.
- Há indicadores de última leitura e alertas de anomalia.
- A interface funciona em rede local e pode ser expandida para acesso remoto.

### Tarefas sugeridas da Issue 5

- [x] Implementar página com métricas, última leitura, gráficos e histórico.
- [x] Consultar Supabase primeiro e usar CSV local como fallback.
- [x] Testar o dashboard local no navegador com dados reais do Supabase.
- [x] Preparar leitura de Streamlit Secrets, ignorar `secrets.toml` local e documentar configuração segura.
- [x] Configurar `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` (ou `SUPABASE_ANON_KEY`) em **App settings > Secrets** no Community Cloud.
- [x] Publicar o dashboard no Streamlit Community Cloud com Python 3.12 e confirmar que o app abre.
- [x] Exibir diagnóstico seguro quando a consulta ao Supabase falhar, incluindo o status HTTP quando disponível.
- [x] Confirmar no Cloud que a consulta retorna medições existentes em `public.measurements`.
- [x] Carregar todo o histórico do Supabase por páginas, incluindo mais de 10.000 medições.
- [x] Atualizar os dados do dashboard a cada 60 segundos enquanto a página estiver aberta.
- [x] Limitar os gráficos de temperatura e umidade ao dia da medição mais recente, mantendo chuva e histórico diário completos.
- [x] Publicar no Community Cloud as mudanças de paginação, atualização periódica e gráficos do último dia.
- [x] Separar acumuladores de chuva por origem/dispositivo e agrupar datas no fuso de Brasília para evitar picos artificiais entre séries distintas; validação no Supabase: 1,308 mm em 05/10/2026.
- [x] Manter o histórico carregado na sessão e buscar somente medições com `id` novo a cada 60 segundos; sem novos registros, não rerenderizar o dashboard.
- [x] Publicar no Community Cloud a atualização incremental do histórico.
- [ ] Se registros existentes forem editados/excluídos no futuro, adicionar `updated_at`/versionamento ou Supabase Realtime para detectar essas mudanças sem reler o histórico.
- [x] Adicionar um seletor de data ao gráfico de temperatura, listando os dias com medições e exibindo os dados do dia selecionado.
- [ ] Publicar no Community Cloud o seletor de data do gráfico de temperatura.
- [x] Adicionar seletor de data independente ao gráfico de umidade, com as datas disponíveis e o gráfico filtrado pelo dia escolhido.
- [ ] Publicar no Community Cloud o seletor de data do gráfico de umidade.
- [x] Traduzir rótulos dos gráficos para português e usar eixo temporal contínuo, mostrando somente os horários em intervalos de duas horas.
- [ ] Publicar no Community Cloud os rótulos traduzidos dos gráficos.
- [x] Adicionar gráfico de radiação solar com seletor independente de dias que tenham valores, sem fabricar dados ausentes.
- [x] Ampliar protocolo serial, CSV e payload do Supabase com `RAD`/`solar_radiation` opcional em W/m², preservando registros antigos.
- [x] Adicionar migração aditiva do Supabase para `solar_radiation`.
- [x] Manter o dashboard compatível com o schema atual do Supabase enquanto a coluna `solar_radiation` ainda não existir.
- [x] Aplicar a coluna `solar_radiation` no Supabase.
- [x] Importar `Qg_AVG` do CSV para `solar_radiation` nas 15.271 medições existentes de 01/09/2026 a 24/10/2026; preencher 15.043 valores nulos, preservar 228 valores já correspondentes e confirmar zero duplicatas ou divergências.
- [x] Confirmar no dashboard o seletor de datas e o gráfico de radiação solar com os valores importados.
- [x] Remover a coluna de radiação solar do armazenamento local, payload Supabase e dashboard, conforme decisão de dezembro/2026.
- [ ] Executar no SQL Editor do Supabase `supabase_clear_and_remove_solar_radiation.sql` para limpar os registros remotos e remover a coluna antiga, caso ainda exista.
- [ ] Atualizar o firmware STM32 para transmitir `RAD` e validar a sincronização de novas leituras de radiação.
- [ ] Confirmar que uma nova medição é coletada e sincronizada continuamente.
- [ ] Confirmar acesso ao dashboard como visitante sem autenticação.
- [ ] Implementar filtros por período/dispositivo e alertas de anomalia.

---

## Issue 6: Automatizar operação em background e registrar logs estruturados

### Prioridade da Issue 6

P2

### Status da Issue 6

Parcialmente concluída

### Descrição da Issue 6

Para uso real em Raspberry Pi, a estação precisa rodar de forma contínua e registrar eventos importantes sem intervenção manual.

### Objetivo da Issue 6

Garantir execução estável e observabilidade do sistema.

### Critérios de aceitação da Issue 6

- O processo roda em segundo plano como serviço do sistema.
- Há instruções para `systemd` ou cron.
- Logs de inicialização, falhas e coleta são registrados.
- O sistema reinicia automaticamente quando necessário.

### Tarefas sugeridas da Issue 6

- [x] Configurar `systemd` no Raspberry Pi para iniciar a coleta no boot e reiniciar o processo.
- [x] Confirmar inicialização automática após reboot e documentar comandos de status/logs com `journalctl`.
- [x] Registrar saída de coleta e sincronização no journal do serviço.
- [ ] Avaliar recuperação sem loop em caso de falha persistente da porta serial.
- [ ] Adicionar logs estruturados e procedimento de manutenção/rotação.

---

## Issue 7: Aumentar qualidade de software com testes e integração contínua

### Prioridade da Issue 7

P2

### Status da Issue 7

Parcialmente concluída

### Descrição da Issue 7

O projeto precisa reforçar cobertura e qualidade para reduzir regressões e facilitar manutenção.

### Objetivo da Issue 7

Aumentar confiabilidade e preparar o código para evoluir com segurança.

### Critérios de aceitação da Issue 7

- Há testes para leitura, persistência, configuração e falha de sensor.
- O projeto usa lint e validações mínimas em CI.
- O código segue convenções consistentes e nomes claros.

### Tarefas sugeridas da Issue 7

- [x] Adicionar testes de parser, armazenamento, falhas/retries do Supabase e configuração do dashboard.
- [x] Executar a suíte completa; 58 testes passaram na última validação.
- [ ] Configurar lint com `ruff` ou equivalente.
- [ ] Executar testes automaticamente em CI.
- [ ] Medir cobertura e definir uma meta.

---

## Issue 8: Definir boas práticas de arquitetura e produção

### Prioridade da Issue 8

P3

### Status da Issue 8

Parcialmente concluída

### Descrição da Issue 8

Além do desenvolvimento funcional, o projeto deve seguir boas práticas de engenharia para desempenho, segurança e operação em ambiente real.

### Objetivo da Issue 8

Preparar a solução para uso em produção com escalabilidade e robustez.

### Critérios de aceitação da Issue 8

- O projeto usa UTC em timestamps.
- Variáveis de ambiente são usadas para configuração sensível.
- Há política básica de retry e observabilidade.
- Há plano para retenção de dados, backup e monitoramento.

### Tarefas sugeridas da Issue 8

- [x] Manter endpoints e credenciais em variáveis de ambiente/Secrets; `.env` e `secrets.toml` ficam fora do Git.
- [x] Restringir o dashboard às chaves públicas do Supabase e documentar que chaves `SECRET`/`SERVICE_ROLE` não devem ser usadas nele.
- [x] Implementar retry com backoff exponencial para sincronização.
- [ ] Separar formalmente ambientes de desenvolvimento, teste e produção.
- [x] Documentar instalação, permissões `dialout`, execução e operação do serviço `systemd` no Raspberry Pi.
- [ ] Definir retenção e backup do CSV local.

---

## Priorização final

1. Issue 4 - configurar credenciais e confirmar sincronização Supabase originada no Raspberry Pi (P1)
2. Issue 1 - validar recuperação após desconexão serial e ampliar o mestre para seis estações (P1)
3. Issue 2 - definir retenção e rotação do CSV (P1)
4. Issue 7 - configurar lint e CI (P2)
5. Issue 3 - concluir CLI com argparse, modo de leitura única e intervalo configurável (P2)
6. Issue 6 - concluir recuperação de falha serial e logs estruturados (P2)
7. Issue 8 - boas práticas de operação em produção (P3)

---

## Observação arquitetural

A abordagem ideal para este projeto é um modelo híbrido e resiliente:

- coleta e processamento no STM32;
- ingestão e validação da mensagem no Raspberry Pi via serial;
- persistência local para tolerância a falhas;
- sincronização segura com Supabase;
- visualização em Streamlit.

Essa arquitetura combina simplicidade operacional com robustez, sendo adequada tanto para protótipo quanto para evolução em produção real, especialmente quando o STM32 é o dispositivo de campo e o Raspberry atua como gateway e concentrador.
