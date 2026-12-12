#!/usr/bin/env bash
# Publica o painel (versão só de leitura, com os resultados embutidos) no Azure Container Instances,
# com um endereço público. Não precisa do PC ligado depois de lançado.
#
#   DOCKERHUB_USER=<user> cloud/azure_painel.sh   -> constrói, publica no Docker Hub e lança no ACI
#   cloud/azure_painel.sh apagar                  -> apaga o container (deixa de faturar)
#
# O painel local (PAINEL, por omissão http://127.0.0.1:8080) tem de estar a correr para gerar o instantâneo.
# Os botões de controlo NÃO são publicados: o /snapshot.html esconde-os e não abre ligação ao vivo.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
source cloud/azure_comum.sh
exigir_azure
NAME=${NAME:-vcd-painel}
PAINEL=${PAINEL:-http://127.0.0.1:8080}

if [[ ${1:-} == apagar ]]; then
  az container delete -g "$RG" -n "$NAME" -y -o none && echo "painel apagado"; exit 0
fi

IMAGE=docker.io/${DOCKERHUB_USER:?definir o utilizador do Docker Hub onde publicar}/vcd-painel:${TAG:-$(date +%Y%m%d-%H%M)}
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
mkdir -p "$BUILD/site/api"
curl -fsS "$PAINEL/snapshot.html" -o "$BUILD/site/index.html"
curl -fsS "$PAINEL/api/results.csv" -o "$BUILD/site/api/results.csv"
# garantia: nada de caminhos pessoais na página publicada
if grep -qE '/home/|@gmail' "$BUILD/site/index.html" "$BUILD/site/api/results.csv"; then
  echo "ERRO: a página contém dados pessoais; não publicado"; exit 1
fi
cat > "$BUILD/Dockerfile" <<'EOF'
FROM nginx:alpine
COPY site/ /usr/share/nginx/html/
EOF
docker build -q -t "$IMAGE" "$BUILD" >/dev/null
docker push -q "$IMAGE" >/dev/null
echo "imagem: $IMAGE"

LABEL=vcd-painel-$(az account show --query id -o tsv | sha256sum | cut -c1-6)   # sufixo único, sem expor a subscrição
aci_apagar "$NAME"
az container create -g "$RG" -n "$NAME" -l "$LOC" --image "$IMAGE" --os-type Linux \
  --cpu 0.5 --memory 0.5 --ports 80 --ip-address Public --dns-name-label "$LABEL" \
  --restart-policy Always -o none
FQDN=$(az container show -g "$RG" -n "$NAME" --query ipAddress.fqdn -o tsv)
echo "painel publicado: http://$FQDN/"
echo "custo aprox.: 0,5 vCPU + 0,5 GB ~ 0,03 USD/hora (~0,65 USD/dia). Apagar: cloud/azure_painel.sh apagar"
