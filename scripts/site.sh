#!/usr/bin/env bash
# Instala o painel como serviço do utilizador: arranca sozinho ao iniciar sessão e corre no host
# (necessário para lançar os testes nativos e ler a GPU NVIDIA).
#   scripts/site.sh          instalar/reiniciar     -> http://localhost:8080
#   scripts/site.sh stop     parar e desativar
# Sem instalar nada: python3 dashboard/server.py
set -euo pipefail
cd "$(dirname "$0")/.."
UNIT=~/.config/systemd/user/vcd-dashboard.service

if [[ "${1:-}" == stop ]]; then
  systemctl --user disable --now vcd-dashboard.service; exit 0
fi
mkdir -p "$(dirname "$UNIT")"
sed "s#@PROJETO@#$PWD#g" dashboard/vcd-dashboard.service > "$UNIT"   # caminho real desta cópia do projeto
systemctl --user daemon-reload
systemctl --user enable vcd-dashboard.service
systemctl --user restart vcd-dashboard.service
sleep 2
systemctl --user --no-pager status vcd-dashboard.service | head -5
echo "Site: http://localhost:8080"
