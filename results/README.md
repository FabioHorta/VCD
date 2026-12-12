# Resultados

Uma pasta por suite e, dentro dela, uma por execução (`AAAAMMDD-HHMMSS`).

| Pasta | Script | Conteúdo |
|---|---|---|
| `projeto1/` | `scripts/p1_suite.sh` | testes iguais aos das VMs do projeto 1, em container e nativo |
| `projeto1-azure/` | `cloud/azure_p1.sh` | os mesmos testes no Azure |
| `local/` | `scripts/local_suite.sh` | nativo e configurações Docker |
| `geekbench/` | `scripts/geekbench.sh` | Geekbench 6 nativo e em container |
| `lan/` | `scripts/net_lan.sh` | rede Wi-Fi entre dois PCs |
| `stress/` | `scripts/stress_suite.sh` | 12 cenários de stress e limites |
| `gpu/` | `scripts/gpu_suite.sh` | GPU Intel e NVIDIA |
| `azure/` | `cloud/azure_aci.sh` | Azure com 1, 2 e 4 vCPU, e custos |
| `vm_project1.csv` | — | médias das VMs Proxmox e VMware, medidas no projeto 1 |
| `projeto1-anterior/` | (script do projeto 1) | medições brutas do nativo do projeto 1, acrescentadas na auditoria |
| `consolidado/` | `scripts/analise.py` | estatísticas recalculadas, índices, verificações e somas SHA-256 dos originais |
| `storage/` | `scripts/storage_suite.sh` | perfil de validação do disco (ainda sem execuções) |

As medições do painel (`ui/`, `consola/`) e os ensaios `RAPIDO=1` (`ensaios/`) ficam só no PC, fora do git.

Ficheiros de cada execução:

- `*.log`: saída completa, com uma linha por medição: `RESULT,config,rep,teste,métrica,valor,unidade`;
- `summary.csv`: média, desvio-padrão, coeficiente de variação (CV), mínimo e máximo de cada métrica. Os existentes
  contam como repetições as linhas duplicadas de algumas execuções (ACI 1 vCPU: n = 6 em vez de 3); as médias são as
  mesmas e o `n` correto está em `consolidado/estatisticas.csv`;
- `environment.txt`: energia, versões e hardware no momento do teste;
- `bgload.csv`: carga das outras aplicações abertas durante o teste;
- `costs.csv` (Azure): duração e custo estimado.

Nomes de máquina, endereços de rede, caminhos pessoais e identificadores de contas foram substituídos
por marcadores (`<repo>`, `<mac>`, `<removida>`…). Os valores medidos não foram alterados.
