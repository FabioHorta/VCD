# Execuções descartadas

Execuções que **não** entram no relatório, guardadas para se poder confirmar porque foram repetidas.
Nem o painel nem as figuras leem esta pasta.

| Pasta | Porque foi descartada | Repetida em |
|---|---|---|
| `perfil-energia-misturado/` | 27/11: o perfil de energia do portátil mudou entre testes, o que altera a frequência da CPU | `results/local`, `results/stress` |
| `parcial-2dez/` | 2/12: ensaio no Azure com uma imagem Ubuntu 24.04 (a versão final usa 26.04, igual ao host) e um teste do projeto 1 interrompido | `results/azure`, `results/projeto1` |
| `usb2-3dez/` | 3/12: o SSD externo do sistema arrancou em USB 2.0 (480 Mb/s); todos os testes de disco ficaram limitados a ~40 MiB/s. Os logs estão aqui completos; em `results/` ficaram só as métricas não afetadas (CPU, memória, RAM, rede, internet) | `results/local/20261203-012615`, `results/projeto1/20261203-010426` |
| `geekbench-perfil-balanced/` | 8/12: a meio do teste o perfil de energia passou a *balanced* e o browser foi aberto; a 3.ª repetição caiu para 1309 pontos single-core | `results/geekbench/run3-cpuset` |
| `lan-wifi-falhas-intermitentes/` | 11/12: 5 dos 15 testes UDP e 2 dos 15 TCP falharam por Wi-Fi; o `bench.sh` passou a repetir até 3 vezes | `results/lan/20261211-123310-srvwsl` |
