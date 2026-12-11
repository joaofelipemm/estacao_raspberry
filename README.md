# Estação Raspberry

Projeto base para monitoramento ambiental com Raspberry Pi, incluindo leitura de sensores, armazenamento de dados e uso em linha de comando.

## Estrutura

- `src/estacao_raspberry/` — código principal do pacote
- `tests/` — testes automáticos
- `requirements.txt` — dependências do projeto
- `pyproject.toml` — configuração do pacote Python

## Requisitos

- Python 3.10+
- Raspberry Pi 3 com Raspberry Pi OS
- Conexão USB serial com o STM32
- Ambiente virtual Python

## Instalação no Raspberry Pi

```bash
sudo apt update
sudo apt install -y python3 python3-venv python3-pip
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
python -m pip install -e .
```

Se o usuário não tiver acesso à porta serial, adicione-o ao grupo `dialout` e entre novamente na sessão:

```bash
sudo usermod -aG dialout "$USER"
```

Para executar os testes, instale `pytest` no ambiente virtual:

```bash
python -m pip install pytest
python -m pytest -q
```

## Coleta serial

```bash
python -m estacao_raspberry.main
```

O coletor detecta automaticamente uma porta USB serial (`/dev/ttyACM*` ou `/dev/ttyUSB*`) e usa 115200 baud. Se não houver uma porta USB, tenta `/dev/serial0`. Com várias portas, informe explicitamente a escolhida:

```bash
python -c 'from estacao_raspberry.main import main; main(port="/dev/ttyACM0")'
```

### Iniciar automaticamente no Raspberry Pi

Para manter a coleta em background e iniciar o serviço no boot, crie `/etc/systemd/system/estacao-raspberry.service`. Substitua `USUARIO` pelo resultado de `id -un` e ajuste `/home/USUARIO` conforme `echo "$HOME"`:

```ini
[Unit]
Description=Coleta serial da Estacao Raspberry
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=USUARIO
SupplementaryGroups=dialout
WorkingDirectory=/home/USUARIO/estacao_raspberry
EnvironmentFile=-/home/USUARIO/estacao_raspberry/.env
ExecStart=/home/USUARIO/estacao_raspberry/.venv/bin/python -u -m estacao_raspberry.main
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
```

Ative o serviço e acompanhe os logs:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now estacao-raspberry
sudo systemctl status estacao-raspberry
sudo journalctl -u estacao-raspberry -f
```

Use `sudo systemctl restart estacao-raspberry` após alterar `.env`; pare o serviço com `sudo systemctl stop estacao-raspberry`. O usuário configurado precisa pertencer ao grupo `dialout`.

## Dashboard online-first

O dashboard pode funcionar em nuvem sem depender de hardware local. Ao configurar as variáveis de ambiente do Supabase, a aplicação carrega os dados da tabela `measurements` automaticamente. Caso as variáveis não existam, o sistema usa o CSV local como fallback.

Opcionalmente, crie `.env` na raiz do projeto para configurar a sincronização:

```env
SUPABASE_URL=https://seu-projeto.supabase.co
SUPABASE_SECRET_KEY=sua_chave_secreta
DEVICE_ID=estacao-rpi
```

No Raspberry Pi, `SUPABASE_SECRET_KEY` (ou `SUPABASE_SERVICE_ROLE_KEY`) é usada pelo coletor para inserir medições; mantenha o `.env` privado e nunca o envie ao GitHub. Para publicar no Streamlit Community Cloud, configure apenas `SUPABASE_URL` e `SUPABASE_PUBLISHABLE_KEY` (ou `SUPABASE_ANON_KEY`) nos Secrets; não coloque a chave secreta ali.

A aplicação espera uma tabela `public.measurements` com `sync_id` único para que o retry não duplique leituras. Cada leitura fica em uma linha, e `device_id` identifica a estação (`est_01` a `est_06`); assim, as seis estações compartilham a mesma tabela. Para criar a tabela e permitir que o dashboard consulte as medições, execute o arquivo [`supabase_measurements.sql`](supabase_measurements.sql) no SQL Editor do Supabase. Para limpar os registros existentes e remover a coluna de radiação solar, execute uma única vez [`supabase_clear_and_remove_solar_radiation.sql`](supabase_clear_and_remove_solar_radiation.sql). Esse script apaga todas as medições da tabela.

```sql
ALTER TABLE public.measurements
ADD COLUMN IF NOT EXISTS rain_accumulated double precision;

ALTER TABLE public.measurements
ADD COLUMN IF NOT EXISTS sync_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS measurements_sync_id_unique
ON public.measurements (sync_id);

ALTER TABLE public.measurements
ALTER COLUMN pressure DROP NOT NULL;
```

O protocolo serial legado aceita `TEMP`, `HUM` e `RAIN`, por exemplo: `<TEMP=23.4;HUM=58.1;RAIN=12.5>`. O leitor também aceita os registros STM32 `est_01;data;hora;temperatura;umidade;chuva;an0;an1` (ou `DADOS:` seguido dos campos). Os dois últimos campos analógicos são ignorados. Cada leitura válida é associada à estação pelo `device_id`.

Ao executar `python -m estacao_raspberry.main`, cada leitura é gravada localmente antes da sincronização. O CSV mantém um ID estável e o estado `pending`/`synced`; o Raspberry tenta cada pendência até três vezes com espera exponencial. Falhas mantêm a leitura pendente para a próxima execução. A coluna `sync_id` com índice único no Supabase torna seguro repetir uma requisição cuja resposta tenha se perdido.

O coletor permanece escutando a porta serial até ser interrompido com `Ctrl+C` ou parado como serviço. No Raspberry Pi/Linux, uma única porta USB serial (`/dev/ttyACM0` ou `/dev/ttyUSB0`) é priorizada automaticamente; se não houver uma, o alias UART `/dev/serial0` é usado quando disponível. O usuário do Raspberry Pi precisa ter permissão de acesso à porta (normalmente pelo grupo `dialout`). O padrão é 115200 baud. São aceitos quadros legados e mensagens STM32 com identificadores como `est_01` até `est_06`; os dois campos analógicos finais são ignorados. Para consultar as seis estações, configure também `NUM_ESCRAVOS` como `6` no firmware do mestre STM32. Cada leitura válida é acrescentada em `data/measurements.csv`, preservando o identificador e o timestamp do dispositivo quando informados.

Depois:

```bash
.venv/bin/streamlit run dashboard.py
```

## Próximos passos

1. Adicionar leitura de sensores reais (DHT22, BMP280, etc.)
2. Gravar dados em arquivo JSON/CSV
3. Criar API ou painel web para visualizar informações
4. Melhorar observabilidade e política de retenção dos logs
5. Melhorar a visualização do dashboard em Streamlit

## Observação

O projeto foi inicializado em uma estrutura modular para facilitar o crescimento sem misturar leitura de sensores, configuração e execução principal.
