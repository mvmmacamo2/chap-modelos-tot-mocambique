# Modelo template CHAP em R

Modelo de exemplo para adaptar os modelos do INS ao CHAP (Dia 3 da ToT).

## Ficheiros

| Ficheiro | Função |
|---|---|
| `MLproject` | Diz ao CHAP/chapkit como correr o modelo: metadados, covariáveis, ambiente (`renv`) e comandos `train`/`predict` |
| `main.R` | Código do modelo: `train` ajusta e guarda; `predict` lê o modelo e gera amostras |
| `renv.lock`, `.Rprofile`, `renv/` | Ambiente R (pacotes). Gerados por `renv::init()` / `renv::snapshot()` |
| `Dockerfile` | Constrói a imagem chapkit do modelo (base `ghcr.io/dhis2-chap/chapkit-r-cli`) |
| `compose.yml` | Constrói e arranca o modelo como serviço em http://localhost:9090 |
| `compose.chap.yml` | Liga o serviço a um CHAP local e regista-o automaticamente |

## Contrato

```
Rscript main.R train   <train_data.csv> <model.rds>
Rscript main.R predict <model.rds> <historic_data.csv> <future_data.csv> <out_file.csv>
```

- Entrada: CSV com `time_period` (`2024-03` ou `2024-W12`), `location`, `disease_cases` e covariáveis (`rainfall`, `mean_temperature`, `population`).
- Saída do `predict`: `time_period`, `location`, `sample_0` … `sample_99`. São 100 amostras por local e período, que o CHAP usa para os intervalos de incerteza.

## Modelo

Binomial negativa (`MASS::glm.nb`): `casos ~ local + mês + chuva + temperatura + offset(log(população))`.
Para adaptar um modelo do INS, substituir `ajustar_modelo()` e `prever_media()` em `main.R`.
Se o modelo usa desfasamentos (lags), ler `historic_data` em `predict_cmd()`.
Pacotes extra: no R, `renv::install("pacote")` e depois `renv::snapshot()`.

## 1. Testar o modelo como serviço (só precisa de Docker e chap-core)

```bash
docker compose up --build
```

Noutro terminal:

```bash
chap eval --model-name http://localhost:9090 --run-config.is-chapkit-model \
  --dataset-csv https://raw.githubusercontent.com/dhis2-chap/chap-core/master/example_data/laos_subset.csv \
  --output-file eval.nc --plot --backtest-params.n-splits 3 --backtest-params.n-periods 3
```

Se tiver R instalado, também dá para testar sem Docker: `chap eval --model-name . --dataset-csv ...`.

## 2. Instalar num CHAP local (para aparecer na Modeling App)

Ver `../INSTALAR_CHAP_LOCAL.md`.
