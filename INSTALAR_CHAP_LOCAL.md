# Instalar um modelo num CHAP local

Passos testados em 18/12/2026 com o `modelo_template_r` (chap-core `latest`, chapkit 2.5.0).

Requisitos: Docker (com Docker Compose v2), `git`, `curl`, `openssl` e o chap-core CLI (`uv tool install chap-core --python 3.13`).
Espaço em disco: cerca de 20 GB livres (15 GB para o CHAP e 2–4 GB por modelo).

Os comandos assumem esta organização de pastas (o CHAP ao lado deste repositório):

```
alguma-pasta/
├── chap-local/chap-core/   ← criado no passo 1
└── Modelos/                ← este repositório
```
A pasta do modelo tem de estar dentro da pasta pessoal (`/home/...`): o Docker Desktop só acede a pastas partilhadas.

## 1. Arrancar o servidor CHAP

```bash
mkdir -p ../chap-local && cd ../chap-local   # a partir da pasta Modelos/
git clone --depth 1 https://github.com/dhis2-chap/chap-core.git
cd chap-core
cp .env.example .env
echo "SERVICEKIT_REGISTRATION_KEY=$(openssl rand -hex 32)" >> .env
docker compose -f compose.ghcr.yml -p chap up -d
```

A primeira descarga tem cerca de 15 GB e demora. Para confirmar que o servidor está a correr:

```bash
curl http://localhost:8000/health
```

A resposta deve ser `{"status":"success","message":"healthy"}`.

## 2. Construir o modelo e ligá-lo ao CHAP

> Os passos 2 e 3 estão automatizados em `scripts/instalar_no_chap.sh template` (ou `chronos`). Abaixo estão os comandos um a um.

O modelo precisa de `renv_env` (R) ou `uv_env` (Python) no `MLproject`: o chapkit **não suporta `docker_env`**.
Também precisa de `Dockerfile`, `compose.yml` e `compose.chap.yml` (ver `modelo_template_r/`).

```bash
cd Modelos/modelo_template_r   # a partir de alguma-pasta/
export SERVICEKIT_REGISTRATION_KEY=$(grep '^SERVICEKIT_REGISTRATION_KEY' ../../chap-local/chap-core/.env | cut -d= -f2)
export GIT_REVISION=$(cat MLproject main.R renv.lock | sha1sum | cut -c1-12)
docker compose -p modelo_template_r -f compose.yml -f compose.chap.yml up --build -d
```

O serviço regista-se sozinho no CHAP. Para confirmar:

```bash
curl http://localhost:8000/v2/services
```

> O `GIT_REVISION` é obrigatório. Sem ele, o CHAP vê o serviço mas recusa criar o modelo.
> Num repositório git também se pode usar o commit: `export GIT_REVISION=$(git rev-parse --short HEAD)`.

## 3. Criar o model template e a configuração

```bash
curl -X POST http://localhost:8000/v1/crud/model-templates/from-service \
  -H 'Content-Type: application/json' -d '{"serviceId": "modelo-template-r"}'
```

A resposta traz o `id` do template (no teste foi o 17). Use-o no `modelTemplateId` do pedido seguinte:

```bash
curl -X POST http://localhost:8000/v1/crud/configured-models \
  -H 'Content-Type: application/json' \
  -d '{"name": "default", "modelTemplateId": 17, "userOptionValues": {}}'
```

Para confirmar que o modelo está pronto, procure-o na lista e veja se está `live`:

```bash
curl http://localhost:8000/v1/crud/configured-models
```

A partir daqui, o modelo aparece na Modeling App de um DHIS2 ligado a este CHAP.

## 4. Testar uma avaliação pela API (o que a Modeling App faz)

```bash
curl -X POST http://localhost:8000/v1/analytics/create-backtest-with-data/ \
  -H 'Content-Type: application/json' -d @pedido.json
```

O ficheiro `pedido.json` tem `geojson`, `providedData` (uma linha por `featureName`, `orgUnit`, `period` e `value`), `modelId`, `nPeriods` e `nSplits`.
Use como exemplo o `example_data/create-backtest-with-data.json` do chap-core.

Para seguir o trabalho e ver o resultado:

```bash
curl http://localhost:8000/v1/jobs/<id>
```

```bash
curl http://localhost:8000/v1/crud/backtests
```

## Outros modelos instalados

| Modelo | Pasta | serviceId | Porta |
|---|---|---|---|
| Template R (binomial negativa) | `modelo_template_r/` | `modelo-template-r` | 9090 |
| Chronos-2 / Chronos-Bolt (Hugging Face) | `modelo_chronos/` | `modelo-chronos` | 9091 |

Para um modelo Python, a revisão calcula-se com `cat MLproject main.py pyproject.toml | sha1sum | cut -c1-12`. Ver o `README.md` de cada pasta.

## Depois de alterar o código do modelo

Uma versão (`version`) só pode ter uma revisão. Se o código mudar, aumente `version` no `MLproject`
(por exemplo `version: 1.0.1`) e repita os passos 2 e 3.

## Parar e limpar

```bash
docker compose -p modelo_template_r down
```

```bash
cd alguma-pasta/chap-local/chap-core && docker compose -f compose.ghcr.yml -p chap down
```

Acrescentar `-v` ao último comando apaga também a base de dados do CHAP.
