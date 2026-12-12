#!/usr/bin/env bash
# Configuração e funções comuns aos scripts do Azure Container Instances (ACI).
# Não se executa: cada script faz `source cloud/azure_comum.sh` na raiz do projeto.
IMAGE=${IMAGE:-docker.io/fabiohorta10/vcd-bench:1.1}   # o ACI puxa a imagem do Docker Hub
RG=${RG:-vcd-rg}
LOC=${LOC:-spaincentral}   # a Azure for Students só permite algumas regiões (ver docs/referencia.md)
# Preços Linux pay-as-you-go em USD: CONFIRMAR para a região em
# https://azure.microsoft.com/pricing/details/container-instances/
PRICE_VCPU_S=${PRICE_VCPU_S:-0.0000135}   # por vCPU-segundo
PRICE_GB_S=${PRICE_GB_S:-0.0000015}       # por GB-segundo
COSTS_HEADER=name,seconds,vcpu,gb,cost_usd_run,cost_usd_hour

# Termina se a Azure CLI não estiver instalada ou sem sessão. Como: `az account show` falha sem login.
exigir_azure() {
  az account show -o none 2>/dev/null || { echo "ERRO: instalar a Azure CLI e correr: az login"; exit 1; }
}

# Cria o resource group. Como: se já existir noutra região o az devolve erro, que se ignora,
# porque cada container leva a sua região (-l).
criar_grupo() { az group create -n "$RG" -l "$LOC" -o none 2>/dev/null || true; }

# Lança um container group: aci_criar <nome> <vCPU> <GB> [args extra do az container create].
# Como: restart-policy Never, para parar (e deixar de faturar) quando o teste acaba.
aci_criar() {
  local nome=$1 cpu=$2 mem=$3; shift 3
  az container create -g "$RG" -n "$nome" -l "$LOC" --image "$IMAGE" --os-type Linux \
    --cpu "$cpu" --memory "$mem" --restart-policy Never "$@" -o none
}

# Já terminou? Como: lê o estado do container na API do Azure (Running, Terminated...).
aci_terminou() {
  [[ $(az container show -g "$RG" -n "$1" \
       --query 'containers[0].instanceView.currentState.state' -o tsv) == Terminated ]]
}

# Guarda a descrição do container sem o ID da subscrição nem o IP: aci_descricao <nome> > ficheiro.json
# Como: JSON do `az container show` filtrado com jq e pelo anonimizar de scripts/comum.sh.
aci_descricao() { az container show -g "$RG" -n "$1" -o json | jq 'del(.ipAddress)' | anonimizar; }

# Apaga container groups, sem falhar se já não existirem.
aci_apagar() { local n; for n in "$@"; do az container delete -g "$RG" -n "$n" -y -o none 2>/dev/null || true; done; }

# Linha de custo em CSV: custo <nome> <segundos> <vCPU> <GB>.
# Como: tempo x (vCPU x preço + GB x preço), calculado com awk; a última coluna é o custo por hora.
custo() {
  awk -v n="$1" -v s="$2" -v c="$3" -v m="$4" -v pc="$PRICE_VCPU_S" -v pm="$PRICE_GB_S" \
    'BEGIN { r = c * pc + m * pm; printf "%s,%d,%s,%s,%.5f,%.4f\n", n, s, c, m, s * r, 3600 * r }'
}
