#!/usr/bin/env bash
# Instala um modelo num CHAP local já a correr (passos 2 e 3 do INSTALAR_CHAP_LOCAL.md).
#
#   ./scripts/instalar_no_chap.sh template
#   ./scripts/instalar_no_chap.sh chronos
#
# Precisa do CHAP a correr (passo 1 do guia) em http://localhost:8000 e do ficheiro
# ../chap-local/chap-core/.env (ou CHAP_ENV=/caminho/para/.env).
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
CHAP="${CHAP_URL:-http://localhost:8000}"
CHAP_ENV="${CHAP_ENV:-$RAIZ/../chap-local/chap-core/.env}"

erro() { echo "ERRO: $*" >&2; exit 1; }
passo() { echo; echo "==> $*"; }
json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

case "${1:-}" in
  template) PASTA=modelo_template_r; SERVICO=modelo-template-r; FICHEIROS=(MLproject main.R renv.lock) ;;
  chronos)  PASTA=modelo_chronos;    SERVICO=modelo-chronos;    FICHEIROS=(MLproject main.py pyproject.toml) ;;
  *) erro "uso: $0 template|chronos" ;;
esac

command -v python3 >/dev/null || erro "falta o python3"
curl -sf "$CHAP/health" >/dev/null || erro "o CHAP não responde em $CHAP (ver passo 1 do INSTALAR_CHAP_LOCAL.md)"
[ -f "$CHAP_ENV" ] || erro "não encontrei $CHAP_ENV (definir CHAP_ENV)"

passo "Construir e ligar $PASTA ao CHAP"
export SERVICEKIT_REGISTRATION_KEY GIT_REVISION
SERVICEKIT_REGISTRATION_KEY=$(grep '^SERVICEKIT_REGISTRATION_KEY' "$CHAP_ENV" | cut -d= -f2)
[ -n "$SERVICEKIT_REGISTRATION_KEY" ] || erro "SERVICEKIT_REGISTRATION_KEY vazio em $CHAP_ENV"
cd "$RAIZ/$PASTA"
GIT_REVISION=$(cat "${FICHEIROS[@]}" | sha1sum | cut -c1-12)
echo "GIT_REVISION=$GIT_REVISION"
docker compose -p "$PASTA" -f compose.yml -f compose.chap.yml up --build -d

passo "À espera que o serviço $SERVICO se registe"
for _ in $(seq 1 120); do
  curl -sf "$CHAP/v2/services" | grep -q "\"$SERVICO\"" && break
  echo -n "."; sleep 5
done
curl -sf "$CHAP/v2/services" | grep -q "\"$SERVICO\"" || erro "o serviço não se registou (ver: docker compose -p $PASTA logs)"
echo " registado."

passo "Criar o model template"
RESPOSTA=$(curl -s -X POST "$CHAP/v1/crud/model-templates/from-service" \
  -H 'Content-Type: application/json' -d "{\"serviceId\": \"$SERVICO\"}")
echo "$RESPOSTA"
TEMPLATE_ID=$(echo "$RESPOSTA" | json "d.get('id','')" 2>/dev/null || true)
[ -n "$TEMPLATE_ID" ] || erro "não foi criado o template. Se o código mudou, aumentar 'version' no MLproject e repetir."
echo "Template id: $TEMPLATE_ID"

criar_config() {  # criar_config <nome> <userOptionValues JSON>
  passo "Criar a configuração '$1'"
  curl -s -X POST "$CHAP/v1/crud/configured-models" -H 'Content-Type: application/json' \
    -d "{\"name\": \"$1\", \"modelTemplateId\": $TEMPLATE_ID, \"userOptionValues\": $2}"
  echo
}

if [ "$PASTA" = modelo_chronos ]; then
  criar_config chronos2_clima '{"modelo_hf": "amazon/chronos-2", "usar_covariaveis": true}'
  criar_config chronos2_sem_clima '{"modelo_hf": "amazon/chronos-2", "usar_covariaveis": false}'
  criar_config chronos_bolt '{"modelo_hf": "amazon/chronos-bolt-small", "usar_covariaveis": false}'
else
  criar_config default '{}'
fi

passo "Modelos configurados no CHAP"
curl -s "$CHAP/v1/crud/configured-models" | json "'\n'.join(f\"{m.get('id')}  {m.get('name')}  template={m.get('modelTemplateId')}\" for m in d)" || true
echo
echo "Pronto. Para testar uma avaliação pela API, ver o passo 4 do INSTALAR_CHAP_LOCAL.md."
