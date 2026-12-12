# Referência técnica

Detalhe dos scripts. Para repetir os testes, começar pelo [README](../README.md).

- [Como funciona](#como-funciona) · [Configurações Docker](#configurações-docker) · [Stress](#cenários-de-stress)
- [GPU](#gpu) · [Azure](#azure) · [Painel](#painel-ao-vivo) · [Figuras e relatório](#figuras-e-relatório)
- [Adaptar a outro CPU](#adaptar-a-outro-cpu) · [Metodologia](#metodologia) · [Problemas comuns](#problemas-comuns)

## Como funciona

1. Uma suite de `scripts/` corre o `bench.sh` no host ou dentro de um container.
2. O `bench.sh` chama as ferramentas (sysbench, fio, iperf3, stress-ng, curl) e escreve uma linha por medição:
   `RESULT,config,rep,teste,métrica,valor,unidade`.
3. O `summarize.py` agrega essas linhas em `summary.csv`, e o `report_figs.py` faz as figuras.

O comportamento controla-se por variáveis de ambiente, descritas no início de cada script. As principais são
`REPS` (repetições), `DURATION` (segundos por teste) e `TESTS` (lista de testes). Exemplo:

```bash
docker run --rm -e TESTS=cpu,mem -e REPS=1 -e DURATION=5 vcd-bench:1.0
```

| Teste | Ferramenta | Mede |
|---|---|---|
| `cpu` | sysbench | eventos/s com 1 thread e com todas |
| `mem`, `ram` | sysbench, stress-ng | débito de leitura/escrita, STREAM, erros de memória |
| `fileio` | fio (`O_DIRECT`) | disco sequencial (1 MiB) e aleatório (4 KiB) |
| `net` | iperf3 | TCP nos dois sentidos, RTT, jitter e perda UDP |
| `inet` | curl | download, upload, latência e DNS |
| `stress` | stress-ng | CPU, memória, disco, trocas de contexto, sockets, fork |
| `p1` | sysbench, fio | os testes das VMs do projeto 1 |

## Configurações Docker

`scripts/local_suite.sh [config ...]`

| Configuração | O que isola |
|---|---|
| `host` | nativo, a referência |
| `docker-default` | disco em overlayfs (camada gravável) e rede bridge |
| `docker-volume` | volume do Docker, sem overlayfs |
| `docker-bind` | pasta do host montada no container |
| `docker-hostnet` | `--network host`, sem NAT nem veth |
| `docker-limited` | `--cpus=2 --memory=4g`, como as VMs do projeto 1 (`LIMIT_CPUS`, `LIMIT_MEM`) |
| `startup` | tempo de um `docker run` completo, 20 vezes |
| `stress-scale` | 1, 2, 4, 8 e 16 containers em simultâneo |
| `stress-noisy` | `docker-limited` com um vizinho a correr stress-ng |

`CARGA=cpu50 scripts/local_suite.sh` corre tudo com uma carga de fundo. Os tipos de carga estão em `scripts/carga.sh`,
que também se pode usar sozinho: `scripts/carga.sh mem 60` ocupa a memória durante 60 s.

## Cenários de stress

`scripts/stress_suite.sh [cenário ...]`

| Cenário | O que mede |
|---|---|
| `underload` | benchmarks completos com o sistema sob carga de CPU, memória, disco, GPU ou tudo junto |
| `cpuramp` | de 1 worker até todos os CPUs |
| `cpuset` | um worker num núcleo P, E e LP-E |
| `cpulimit` | `--cpus` de 0,5 a 8: a quota é cumprida? |
| `shares` | dois containers em contenção com `--cpu-shares` 1024 e 512 |
| `oom` | alocar 256, 448 e 640 MiB com `--memory=512m` |
| `pids` | fork storm com e sem `--pids-limit=64` |
| `iothrottle` | `--device-read/write-bps` a 200 e 50 MB/s |
| `netpar` | iperf3 entre containers com 1, 4, 8 e 16 fluxos |
| `isolation` | container limitado a 2 CPUs ao lado de um vizinho ruidoso |
| `density` | 10, 50 e 100 containers: arranque e memória |
| `thermal` | carga total durante 180 s |

## GPU

Mede com o clpeak (OpenCL) o pico de cálculo, a largura de banda, as transferências, a latência e o
comportamento sob carga contínua. Sem GPU Intel ou NVIDIA, a suite termina sem medir nada.

```bash
sudo apt install -y clpeak clinfo intel-opencl-icd     # para o teste nativo
scripts/gpu_suite.sh
```

**Intel:** funciona sem mais configuração (`--device /dev/dri`).

**NVIDIA:** o `nvidia-smi` tem de funcionar no host. Se falhar, falta o driver ou a GPU está desligada pelo
modo de poupança de energia. Com Secure Boot é preciso o módulo assinado; no nosso caso (driver 595):

```bash
sudo apt install -y linux-modules-nvidia-595-open-generic && sudo reboot
```

O NVIDIA Container Toolkit (`--gpus all`) é usado se estiver instalado. Sem ele, o `gpu_args.sh` passa os
dispositivos `/dev/nvidia*` e as bibliotecas do driver ao container. Foi assim que medimos.

## Azure

1. Criar conta em [Azure for Students](https://azure.microsoft.com/free/students) (email da universidade, sem cartão).
2. Instalar a CLI: `curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash`
   (se o repositório ainda não suportar a versão do Ubuntu: `sudo apt install azure-cli`).
3. `az login` e `az provider register -n Microsoft.ContainerInstance`.
4. `cloud/azure_aci.sh` e/ou `cloud/azure_p1.sh`. Cada script apaga os seus containers no fim, mesmo com erro.
5. No fim, `az group delete -n vcd-rg -y` para garantir que nada fica a gastar crédito.

- `RequestDisallowedByAzure`: a subscrição de estudante só permite algumas regiões. Escolher outra com
  `LOC=francecentral` (ou `norwayeast`, `switzerlandnorth`, `germanywestcentral`).
- Para usar a própria imagem: `docker login`, `DOCKERHUB_USER=<user> scripts/build_push.sh` e
  `DOCKERHUB_USER=<user> cloud/azure_aci.sh`.
- Os preços estão em `cloud/azure_comum.sh` (consultados a 12/12/2026) e devem ser confirmados para a região. Os
  `costs.csv` já existentes foram calculados com os preços anteriores, cerca de 4 % mais altos.

## Painel ao vivo

```bash
python3 dashboard/server.py      # só enquanto o terminal estiver aberto
scripts/site.sh                  # ou como serviço, arranca ao iniciar sessão (parar: scripts/site.sh stop)
```

Em <http://localhost:8080> mostra a CPU, a memória, a GPU e os containers ao vivo e compara todas as
configurações. Também permite ligar cargas, medir sob carga e lançar qualquer suite (com a opção "ensaio
rápido"). Só aceita ligações deste PC, porque os botões lançam containers.

`/snapshot.html` dá uma página autónoma com os dados, e `/api/results.csv` exporta as medições.
`DOCKERHUB_USER=<user> cloud/azure_painel.sh` publica essa versão, sem botões, no Azure (~0,03 USD/hora;
apagar com `cloud/azure_painel.sh apagar`).

## Figuras e relatório

```bash
python3 -m venv .venv && .venv/bin/pip install matplotlib
.venv/bin/python scripts/report_figs.py          # summary.csv -> report/figs/

# compilar sem instalar LaTeX (a imagem ocupa vários GB)
cd report && docker run --rm -u $(id -u):$(id -g) -v "$PWD":/w -w /w texlive/texlive:latest-full \
  sh -c 'pdflatex main.tex && pdflatex main.tex'
```

As figuras usam as execuções de `results/<suite>/<data>/`; se houver duas com a mesma configuração, conta a mais
recente. Os ensaios (`RAPIDO=1`) e as medições feitas no painel ficam em `results/ensaios` e `results/ui` e não entram.

## Perfil de armazenamento

`scripts/storage_suite.sh [pasta]` é um perfil **adicional** (não substitui o `fio` das suites): ficheiro de tamanho
configurável, I/O direto e com cache em separado, sequencial e aleatório, percentis de latência, escrita persistente
(`fdatasync`) e várias profundidades. Só cria e apaga ficheiros num diretório temporário dentro da pasta indicada;
recusa dispositivos e `tmpfs`.

```bash
scripts/storage_suite.sh                              # 8 GiB, 5 repetições, em results/
TAMANHO=16G FERRAMENTA=ambas scripts/storage_suite.sh /caminho/no/disco/a/medir
```

## Análise

`python3 scripts/analise.py` recalcula as estatísticas a partir dos logs para `results/consolidado/` e gera
[comparacao-resultados.md](comparacao-resultados.md). Com `--verificar`, só confirma que os `summary.csv` originais
coincidem com o recálculo.

## Configurações controladas do projeto 1

Além de `docker-2cpu-4g` e `nativo`, `P1_CONFIGS` aceita `nativo-limitado` (quota de 2 CPUs e 4 GB por `systemd`),
`nativo-cpuset` e `docker-cpuset` (CPUs de `CPUSET`, por omissão 1,3). Ainda não foram medidas.

## Adaptar a outro CPU

Os valores por omissão são os do nosso Intel Core Ultra 7 155H (6 núcleos P, 8 E, 2 LP-E, 22 threads).
Ver a topologia com `lscpu -e=CPU,CORE,MAXMHZ` e ajustar:

| Script | Variável | Significado |
|---|---|---|
| `geekbench.sh` | `CPUSET=1,3` | dois CPUs de núcleos físicos **diferentes** |
| `stress_suite.sh cpuset` | `P_CPU=1 E_CPU=12 LPE_CPU=20` | um CPU de cada tipo; os que não existirem são saltados |
| `stress_suite.sh shares` | `SHARES_CPUS=2-5` | núcleos onde os dois containers competem |
| `carga.sh` | `MEM_TOTAL=4G` | memória **total** da carga (no máximo metade da RAM do PC, repartida por 4 workers) |

## Metodologia

- 5 repetições por teste nas suites principais e 3 nas de stress, GPU e Azure, com média, desvio-padrão e CV.
- O disco é medido com `O_DIRECT`, que contorna a page cache do sistema que corre o fio, mas não a cache do anfitrião
  de uma VM nem a do dispositivo.
- O `sysbench memory` (blocos de 1 MiB na suite, 1 KiB no `p1`) mede a cache; a largura de banda da RAM é o STREAM.
- Comparar sempre com o nativo **da mesma execução**: a CPU varia 2 a 4 % entre dias.
- As suites registam o ambiente e a carga das outras aplicações, e recusam medir num disco ligado em USB 2.0.
- Uma execução perturbada é repetida inteira; ver [arquivo/](../arquivo/README.md).

## Problemas comuns

| Mensagem | Solução |
|---|---|
| `sem acesso ao Docker` | `sudo usermod -aG docker $USER` e voltar a iniciar sessão |
| `falta a imagem …` ou `não corresponde aos ficheiros atuais` | `scripts/build_push.sh` |
| `o disco está em USB 2.0` | ligar o disco numa porta USB 3, ou `IGNORAR_USB=1` para medir na mesma |
| `à espera: corrente=0 bateria=…` | ligar o portátil à corrente (`MIN_BATTERY=0` para não esperar pela carga) |
| porta 5210 ocupada | `HOST_PORT=<outra> scripts/local_suite.sh` |
