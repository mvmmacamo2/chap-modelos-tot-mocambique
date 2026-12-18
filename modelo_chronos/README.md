# Modelo CHAP: Chronos-2 / Chronos-Bolt (Hugging Face)

Embrulha os modelos pré-treinados da Amazon no contrato `train`/`predict` do CHAP (licença Apache 2.0):

- [`amazon/chronos-2`](https://huggingface.co/amazon/chronos-2) (por omissão): aceita covariáveis. Aqui usa a chuva (`rainfall`) e a temperatura média (`mean_temperature`), passadas e futuras.
- [`amazon/chronos-bolt-small`](https://huggingface.co/amazon/chronos-bolt-small): usa só o histórico de casos.

Como funciona:

- **Zero-shot:** o modelo não é ajustado aos dados. O `train` só guarda as opções escolhidas. O `predict` dá ao Chronos o histórico de cada local e recebe a previsão.
- **Saída:** os modelos dão quantis (9 no Bolt, 21 no Chronos-2). O `main.py` converte-os em 100 amostras por interpolação, com as caudas extrapoladas e os valores negativos cortados a 0.
- **Covariáveis em falta:** são preenchidas por interpolação e, se não chegar, pela média.

## Opções (`user_options` no `MLproject`)

| Opção | Valores | Por omissão |
|---|---|---|
| `modelo_hf` | `amazon/chronos-2`, `amazon/chronos-bolt-small` | `amazon/chronos-2` |
| `usar_covariaveis` | `true` / `false` (só tem efeito no Chronos-2) | `true` |

No CHAP, escolhem-se ao criar a configuração (`userOptionValues`). No `chap eval`, passam-se num YAML com `--model-configuration-yaml`.
Há dois exemplos prontos: `config_bolt.yml` e `config_chronos2_sem_clima.yml`.

## Ficheiros

| Ficheiro | Função |
|---|---|
| `MLproject` | Metadados, covariáveis, opções, ambiente (`uv_env`) e comandos |
| `main.py` | `train` / `predict` |
| `pyproject.toml` | Dependências (PyTorch só para CPU) |
| `Dockerfile` | Imagem chapkit. Descarrega os pesos dos dois modelos durante a construção, por isso o servidor funciona sem internet |
| `compose.yml`, `compose.chap.yml` | Arrancar sozinho (porta 9091) ou ligado ao CHAP local |
| `config_*.yml` | Exemplos de opções para o `chap eval` |

## Testar

A forma mais simples, com Docker: `./scripts/testar.sh chronos` (na raiz do repositório). Avalia as três variantes.

### Sem Docker (precisa de uv e chap-core)

A partir da pasta `teste_local/`:

```bash
chap eval --model-name ../modelo_chronos --dataset-csv dados.csv --output-file eval_chronos2.nc --plot \
  --backtest-params.n-splits 3 --backtest-params.n-periods 3
```

Para comparar as variantes, repetir com `--model-configuration-yaml ../modelo_chronos/config_bolt.yml`
ou `--model-configuration-yaml ../modelo_chronos/config_chronos2_sem_clima.yml` (e outro `--output-file`).
Para tirar as métricas para CSV: `chap export-metrics eval_chronos2.nc --output-file metricas_chronos2.csv`.

Na primeira execução descarrega o PyTorch e os pesos: são precisos cerca de 3 GB livres.

## Instalar no CHAP local

Seguir os mesmos passos do [guia](../INSTALAR_CHAP_LOCAL.md), com estas diferenças:

```bash
export GIT_REVISION=$(cat MLproject main.py pyproject.toml | sha1sum | cut -c1-12)
docker compose -p modelo_chronos -f compose.yml -f compose.chap.yml up --build -d
```

O `serviceId` é `modelo-chronos`. A imagem final tem cerca de 4–5 GB.

## Resultados até agora (Laos, 3 locais, 3 partições × 3 meses)

| Métrica | Template R (binomial negativa) | Chronos-Bolt |
|---|---|---|
| CRPS (menor = melhor) | 69,9 | 69,0 |
| MAE | 100,0 | 98,9 |
| MAPE | 46 % | 32 % |
| RMSE | 126 | 149 |
| Cobertura do intervalo 10–90 % (ideal ≈ 80 %) | 56 % | 96 % |

O template R tem intervalos estreitos demais (é confiante demais). O Chronos-Bolt tem intervalos largos demais (é cauteloso demais).
São só 27 previsões, por isso não dá para tirar conclusões.

### Estado do Chronos-2

- **Testado:** um ensaio manual (corte em 2012-10, 3 meses). Com chuva e temperatura, as previsões ficaram mais perto dos casos reais e com intervalos mais estreitos do que sem covariáveis.
- **Por testar:** a versão 2.0.0 deste `main.py` com o `chap eval` (as três variantes) e a imagem chapkit com os dois modelos. O primeiro teste falhou por falta de espaço em disco, não por erro no código.
