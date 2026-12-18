#!/usr/bin/env bash
# Testa os modelos como serviços chapkit (Docker) e avalia-os com `chap eval`.
# Não precisa de servidor CHAP nem de R instalado.
#
#   ./scripts/testar.sh template     # só o template R
#   ./scripts/testar.sh chronos      # Chronos-2 com clima, Chronos-2 sem clima, Chronos-Bolt
#   ./scripts/testar.sh tudo         # os dois (por omissão)
#
# Resultados em teste_local/resultados/: eval_*.nc, eval_*.html (gráficos) e metricas_*.csv,
# e no fim uma tabela de comparação.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
DADOS="$RAIZ/teste_local/dados.csv"
SAIDA="$RAIZ/teste_local/resultados"
SPLITS="${SPLITS:-3}"
PERIODOS="${PERIODOS:-3}"
ALVO="${1:-tudo}"

erro() { echo "ERRO: $*" >&2; exit 1; }
passo() { echo; echo "==> $*"; }

verificar_requisitos() {
  command -v docker >/dev/null || erro "falta o Docker"
  docker info >/dev/null 2>&1 || erro "o Docker não está a correr (abrir o Docker Desktop)"
  docker compose version >/dev/null 2>&1 || erro "falta o Docker Compose v2"
  command -v chap >/dev/null || erro "falta o chap-core: uv tool install chap-core --python 3.13"
  command -v curl >/dev/null || erro "falta o curl"
  [ -f "$DADOS" ] || erro "não encontrei $DADOS"
  mkdir -p "$SAIDA"
}

# arrancar_servico <pasta> <porta> <ficheiros para a revisão...>
arrancar_servico() {
  local pasta="$1" porta="$2"; shift 2
  passo "Construir e arrancar $pasta (porta $porta). A primeira vez demora."
  ( cd "$RAIZ/$pasta"
    export GIT_REVISION
    GIT_REVISION=$(cat "$@" | sha1sum | cut -c1-12)
    docker compose -p "$pasta" up --build -d )
  echo -n "À espera do serviço"
  for _ in $(seq 1 120); do
    if curl -sf "http://localhost:$porta/health" >/dev/null; then echo " pronto."; return 0; fi
    echo -n "."; sleep 5
  done
  echo; docker compose -p "$pasta" logs --tail 50 || true
  erro "o serviço $pasta não respondeu em http://localhost:$porta/health"
}

parar_servico() {
  ( cd "$RAIZ/$1" && docker compose -p "$1" down )
}

# avaliar <nome> <porta> [config.yml]
avaliar() {
  local nome="$1" porta="$2" config="${3:-}"
  local extra=()
  [ -n "$config" ] && extra=(--model-configuration-yaml "$config")
  passo "chap eval: $nome"
  ( cd "$SAIDA"
    chap eval --model-name "http://localhost:$porta" --run-config.is-chapkit-model \
      --dataset-csv "$DADOS" --output-file "eval_$nome.nc" --plot \
      --backtest-params.n-splits "$SPLITS" --backtest-params.n-periods "$PERIODOS" \
      "${extra[@]}"
    chap export-metrics "eval_$nome.nc" --output-file "metricas_$nome.csv" )
  echo "OK: $SAIDA/metricas_$nome.csv"
}

testar_template() {
  arrancar_servico modelo_template_r 9090 MLproject main.R renv.lock
  avaliar template_r 9090
  parar_servico modelo_template_r
}

testar_chronos() {
  arrancar_servico modelo_chronos 9091 MLproject main.py pyproject.toml
  avaliar chronos2_clima 9091
  avaliar chronos2_sem_clima 9091 "$RAIZ/modelo_chronos/config_chronos2_sem_clima.yml"
  avaliar chronos_bolt 9091 "$RAIZ/modelo_chronos/config_bolt.yml"
  parar_servico modelo_chronos
}

tabela() {
  passo "Comparação (CRPS, MAE, RMSE: menor é melhor; cobertura 10-90 ideal ≈ 0,80)"
  awk -F, '
    FNR == 1 { for (i = 1; i <= NF; i++) c[$i] = i; next }
    {
      nome = FILENAME; sub(/.*metricas_/, "", nome); sub(/\.csv$/, "", nome)
      printf "%-22s %8.1f %8.1f %8.1f %7.1f%% %10.2f\n", nome, $c["crps"], $c["mae"], $c["rmse"], $c["mape"], $c["coverage_10_90"]
    }
    BEGIN { printf "%-22s %8s %8s %8s %8s %10s\n", "modelo", "CRPS", "MAE", "RMSE", "MAPE", "cob.10-90" }
  ' "$SAIDA"/metricas_*.csv
}

verificar_requisitos
case "$ALVO" in
  template) testar_template ;;
  chronos)  testar_chronos ;;
  tudo)     testar_template; testar_chronos ;;
  *) erro "uso: $0 [template|chronos|tudo]" ;;
esac
tabela
