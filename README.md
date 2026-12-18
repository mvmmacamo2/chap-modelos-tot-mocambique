# Modelos para o CHAP: ToT Clima e Saúde (Moçambique)

Material da sessão **"Instalar e adaptar modelos no CHAP"** (Dia 3) da formação de formadores (ToT) sobre as ferramentas
clima-saúde do DHIS2 (CHAP e Modeling App). A formação decorre de 21 a 23 de dezembro de 2026, em Macaneta, Maputo.

Objetivo do Dia 3: a equipa técnica do INS sai a saber

1. o que é o contrato de um modelo externo do CHAP (`train` / `predict`, formato dos dados, ficheiro `MLproject`);
2. adaptar um modelo seu a esse contrato (a partir do template em R);
3. testá-lo localmente e avaliá-lo com `chap eval`;
4. instalá-lo num servidor CHAP para aparecer na Modeling App.

Documentação oficial: <https://chap.dhis2.org/chap-modeling-platform/external_models/>

## Conteúdo

| Pasta / ficheiro | O que é |
|---|---|
| [`modelo_template_r/`](modelo_template_r/README.md) | **Ponto de partida para os modelos do INS.** Modelo em R (binomial negativa com chuva, temperatura, sazonalidade e população), pronto para o CHAP |
| [`modelo_chronos/`](modelo_chronos/README.md) | Exemplo em Python com um modelo pré-treinado do Hugging Face (Chronos-2 / Chronos-Bolt). Serve como referência de comparação |
| [`INSTALAR_CHAP_LOCAL.md`](INSTALAR_CHAP_LOCAL.md) | Passo a passo para pôr um CHAP a correr num computador e instalar lá um modelo |
| [`WINDOWS.md`](WINDOWS.md) | **Como correr tudo no Windows** (WSL2 + Docker Desktop) |
| `scripts/testar.sh` | Testa os modelos como serviços (Docker) com `chap eval` e mostra uma tabela de comparação. Não precisa de servidor CHAP nem de R |
| `scripts/instalar_no_chap.sh` | Instala um modelo num CHAP local já a correr: constrói, regista, cria o template e as configurações |
| `teste_local/` | Dados de exemplo (`dados.csv`: Laos, 3 locais, 2010–2012, do chap-core) e resultados das avaliações (`*.nc`, `*.html`, `metricas*.csv`) |

## O contrato em resumo

O CHAP chama dois comandos, definidos no `MLproject`:

```
train   <train_data.csv> <ficheiro_modelo>
predict <ficheiro_modelo> <historic_data.csv> <future_data.csv> <out_file.csv>
```

- **Entrada:** CSV com `time_period` (`2024-03` para meses, `2024-W12` para semanas), `location`, `disease_cases` e as covariáveis declaradas em `required_covariates` (por exemplo `rainfall`, `mean_temperature`, `population`).
- **Saída do `predict`:** `time_period`, `location`, `sample_0` … `sample_99`. São 100 amostras por local e período, que o CHAP usa para calcular os intervalos de incerteza.
- **`MLproject`:** nome, versão, metadados (`meta_data`), covariáveis, tipo de período (`month` / `week` / `any`), horizonte (`min/max_prediction_periods`), opções do utilizador (`user_options`), ambiente (`renv_env` para R, `uv_env` para Python) e os comandos.

## Começar depressa

No Linux, ou no Windows dentro do WSL2 (ver [`WINDOWS.md`](WINDOWS.md)):

```bash
./scripts/testar.sh tudo                    # testar os 4 modelos/variantes
./scripts/instalar_no_chap.sh template      # depois de arrancar o CHAP (passo 1 do guia)
./scripts/instalar_no_chap.sh chronos
```

## Percurso sugerido para a sessão prática

1. **Ler o template:** `modelo_template_r/MLproject` e `modelo_template_r/main.R`.
2. **Correr o template com os dados de exemplo**, sem servidor:
   ```bash
   cd teste_local
   chap eval --model-name ../modelo_template_r --dataset-csv dados.csv --output-file eval.nc --plot \
     --backtest-params.n-splits 3 --backtest-params.n-periods 3
   ```
   Sem R instalado, correr o template como serviço Docker (ver o [README do template](modelo_template_r/README.md)).
3. **Adaptar:** substituir `ajustar_modelo()` e `prever_media()` em `main.R` pela lógica do modelo do INS. Atualizar `required_covariates` no `MLproject` e os pacotes no `renv.lock`.
4. **Avaliar e comparar:** repetir o `chap eval` e comparar as métricas (CRPS, MAE, cobertura dos intervalos) com as do template e do Chronos. Para as tirar para CSV: `chap export-metrics eval.nc --output-file metricas.csv`.
5. **Instalar no CHAP:** seguir [`INSTALAR_CHAP_LOCAL.md`](INSTALAR_CHAP_LOCAL.md).

## Requisitos

- Para avaliar localmente: [uv](https://docs.astral.sh/uv/) e o chap-core CLI (`uv tool install chap-core --python 3.13`). Para o template sem Docker, também R com o pacote `MASS`.
- Para instalar num CHAP local: Docker com Compose v2 e cerca de 20 GB livres em disco.
- No Docker Desktop para Linux, as pastas dos modelos e dos dados têm de estar dentro da pasta pessoal (`/home/...`). Pastas como `/tmp` não são partilhadas com o Docker.

## O que já foi testado (18/12/2026)

| Teste | Template R | Chronos-Bolt | Chronos-2 |
|---|---|---|---|
| `train` / `predict` à mão | ✅ | ✅ | ✅ (ensaio manual) |
| `chap eval` local | ✅ | ✅ | ⏳ por fazer |
| Serviço chapkit (Docker) + `chap eval` | ✅ | ✅ | ⏳ por fazer |
| Registo num CHAP local + avaliação pela API | ✅ | ✅ | ⏳ por fazer |
| `scripts/testar.sh` | ✅ | ⏳ por fazer | ⏳ por fazer |
| `scripts/instalar_no_chap.sh` | ⏳ por fazer (os comandos foram testados um a um) | ⏳ | ⏳ |
| Modeling App (interface do DHIS2) | ❌ não testado: não havia instância DHIS2 | ❌ | ❌ |

Métricas obtidas no conjunto de exemplo: ver o [README do Chronos](modelo_chronos/README.md#resultados-até-agora-laos-3-locais-3-partições--3-meses).

## Problemas conhecidos e soluções

| Problema | Causa / solução |
|---|---|
| O chapkit recusa o modelo | O chapkit não suporta `docker_env`. Usar `renv_env` (R) ou `uv_env` (Python) |
| O CHAP vê o serviço mas não cria o modelo ("no git revision") | Construir a imagem com `GIT_REVISION` (ver `compose.yml` de cada modelo) |
| O `chap eval` avisa que as covariáveis não são usadas | Declará-las em `required_covariates` no `MLproject` |
| `mounts denied` no Docker | Os ficheiros estão fora da pasta pessoal (por exemplo em `/tmp`) |
| Depois de mudar o código, o CHAP não aceita a nova imagem | Aumentar `version` no `MLproject` (uma versão só pode ter uma revisão) |
| Disco cheio depois de apagar imagens | O Docker Desktop para Linux não devolve o espaço do disco virtual (`Docker.raw`) ao computador. Só um *Clean / Purge data* o reduz, e apaga todos os dados do Docker |
