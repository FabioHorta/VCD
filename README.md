# Desempenho de containers Docker: local, cloud e máquinas virtuais

Projeto 2 de VCD · Universidade da Beira Interior · 2026
**Fabio Horta · Daniel Almeida · Sofia Ferreira · Benedita Rodrigues**

📄 [Relatório (PDF)](report/main.pdf) · 📊 [Resultados](results/) · 🔧 [Referência técnica](docs/referencia.md) · 📡 [Teste com dois PCs](docs/rede-dois-pcs.md)

Quanto custa correr um programa num container em vez de diretamente no PC, numa máquina virtual ou na
cloud? Este repositório tem tudo o que é preciso para repetir as medições do relatório: **o mesmo script**
([bench/bench.sh](bench/bench.sh)) corre no sistema nativo, em Docker e no Azure.

![Montagem experimental](report/figs/arquitetura.png)

## Resultados principais

Valores em percentagem do nativo, medidos no mesmo portátil:

| | Container Docker | VM Proxmox | VM VMware | Azure (2 vCPU) |
|---|:---:|:---:|:---:|:---:|
| CPU, 1 thread | **99,9 %** | 95,4 % | 92,8 % | 77,0 % |
| CPU, 2 threads | **100,1 %** | 95,4 % | 90,2 % | 38,8 % |
| sysbench *memory*, 1 KiB (cache, não RAM) | **101,9 %** | 85,5 % | 90,8 % | 79,8 % |

<sub>Testes iguais aos do projeto 1. Container, VMs e Azure com 2 CPUs e 4 GB; o nativo sem limites (22 threads, 30 GiB).
As VMs foram medidas no projeto 1, noutra data, e não foram remedidas: só a coluna do Docker compara o mesmo hardware
e a mesma sessão. O disco e a discussão estão no relatório, em [docs/comparacao-resultados.md](docs/comparacao-resultados.md)
(todas as tabelas) e em [docs/limitacoes-experimentais.md](docs/limitacoes-experimentais.md).</sub>

## Demonstração

Um container no PC e outro no Azure (ambos com 2 CPUs e 4 GB) correm o mesmo teste ao mesmo tempo, e o painel do
projeto desenha as medições dos dois em direto. Clicar na imagem para ver o vídeo (2 min, sem som).

[![Vídeo: o mesmo teste no PC e no Azure](docs/demonstracao.jpg)](docs/demonstracao.mp4)

<sub>Laranja: PC. Verde: Azure. É uma só repetição curta, para demonstração: os valores a considerar são os da tabela acima e os do relatório.</sub>

## Como repetir os testes

| O que tem | O que pode correr | Onde está explicado |
|---|---|---|
| 💻 **Um PC** | CPU, memória, disco, rede interna, stress, limites, GPU, Geekbench | [passos 1 a 3](#1-preparar-o-pc-10-min) |
| 💻💻 **Dois PCs** na mesma rede | o mesmo + rede real (Wi-Fi ou cabo) | [passo 4](#4-com-dois-pcs-rede-real) |
| ☁️ **Conta Azure** (opcional) | os mesmos testes na cloud | [passo 5](#5-na-cloud-opcional) |

Precisa de Ubuntu ou Debian (testado em Ubuntu 26.04), 8 GB de RAM e 15 GB livres em disco.

### 1. Preparar o PC (~10 min)

```bash
# Docker (saltar se já estiver instalado)
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker $USER && newgrp docker

# ferramentas para os testes nativos (nos containers já vêm na imagem)
sudo apt install -y git sysbench fio iperf3 stress-ng jq curl python3 iw

# o projeto e as imagens (só ficam neste PC, nada é publicado)
git clone https://github.com/FabioHorta/VCD.git && cd VCD
scripts/build_push.sh
```

### 2. Ensaio rápido (~4 min)

Confirma que tudo funciona, com o teste nativo e um container:

```bash
RAPIDO=1 scripts/local_suite.sh host docker-default
```

No fim aparece `Resultados em results/ensaios/local/<data> (summary.csv)`. Para ver os testes a correr em
gráficos, abrir outro terminal com `python3 dashboard/server.py` e ir a <http://localhost:8080>.

### 3. Testes completos, num só PC

> **Antes de medir:** ligar o portátil à corrente, correr `powerprofilesctl set performance`,
> fechar as outras aplicações e não usar o PC. Fora do perfil `performance` a CPU pode render bastante menos.

| Comando | O que mede | Tempo |
|---|---|---|
| `scripts/local_suite.sh` | nativo e 6 configurações Docker: CPU, memória, disco, rede, internet, arranque | ~3 h |
| `scripts/stress_suite.sh` | 12 cenários: sistema sob carga, limites de CPU/memória/disco, isolamento, densidade | ~3 h |
| `P1_CONFIGS="docker-2cpu-4g nativo" scripts/p1_suite.sh` | os testes feitos às VMs do projeto 1 | ~5h30 |
| `scripts/geekbench.sh` | Geekbench 6, nativo e em container | ~1h15 |
| `scripts/gpu_suite.sh` | GPU Intel e/ou NVIDIA ([requisitos](docs/referencia.md#gpu)) | ~45 min |

Correm por qualquer ordem, um de cada vez; com `RAPIDO=1` à frente, qualquer um faz só um ensaio curto. Para os correr todos seguidos:

```bash
RAPIDO=1 SKIP=geekbench scripts/run_all.sh    # tudo em versão curta, para ver funcionar (~1 h)
scripts/run_all.sh                            # tudo a sério (~13 h)
```

- Os valores absolutos dependem do PC; o que se compara com o relatório é a **percentagem do nativo**.
- O Geekbench gratuito precisa de internet e **publica cada resultado** em browser.geekbench.com.
- Alguns parâmetros são do nosso CPU (núcleos P/E); para outro, ver
  [docs/referencia.md](docs/referencia.md#adaptar-a-outro-cpu).

### 4. Com dois PCs (rede real)

Os testes acima nunca saem do PC. Para medir a rede a sério, um segundo PC faz de **servidor** e o PC de
teste é o **cliente**. Os dois têm de estar na mesma rede. A eduroam não serve, porque impede a ligação
direta entre PCs; nós usámos o hotspot de um telemóvel.

```bash
# no segundo PC (servidor)
sudo apt install -y iperf3 && iperf3 -s

# no PC de teste (cliente), com o IP do segundo PC
UDP_BW=10M scripts/net_lan.sh cliente <IP-do-servidor>      # ~15 a 25 min
```

Compara nativo, container com rede bridge e container com rede do host. Se o segundo PC tiver
**Windows** (foi o nosso caso, um Lenovo), seguir [docs/rede-dois-pcs.md](docs/rede-dois-pcs.md).

### 5. Na cloud (opcional)

Precisa de conta Azure e **gasta crédito** (estimámos cerca de 0,50 USD para a nossa campanha). Não é preciso
publicar nada: o Azure usa a imagem que já está no Docker Hub.

```bash
az login
cloud/azure_aci.sh                     # 1, 2 e 4 vCPU
cloud/azure_p1.sh                      # testes iguais às VMs do projeto 1 (~2h45)
az group delete -n vcd-rg -y           # no fim, apagar tudo
```

Instalação da Azure CLI e erros comuns em [docs/referencia.md](docs/referencia.md#azure).

## Estrutura do projeto

```
bench/        os benchmarks, iguais no nativo, em Docker e na cloud
  bench.sh      CPU, memória, disco, rede, internet, stress
  gpu.sh        GPU (OpenCL)
docker/       Dockerfile das imagens vcd-bench e vcd-gpu
scripts/      uma suite por conjunto de testes
  build_push.sh     constrói as imagens
  local_suite.sh    nativo vs. configurações Docker
  stress_suite.sh   stress, limites e isolamento
  p1_suite.sh       testes do projeto 1
  geekbench.sh      Geekbench 6
  gpu_suite.sh      GPU            (gpu_args.sh: dá a placa a um container)
  carga.sh          cargas de fundo (CPU, memória, disco, rede, GPU)
  net_lan.sh        rede entre dois PCs
  run_all.sh        tudo seguido
  summarize.py      logs -> summary.csv
  analise.py        recalcula todas as estatísticas e tabelas a partir dos logs
  storage_suite.sh  perfil de validação do disco (fio/IOzone, percentis de latência)
  report_figs.py    summary.csv -> figuras do relatório
  site.sh           instala o painel como serviço
  comum.sh          funções partilhadas (bgload.sh: regista as outras aplicações abertas)
cloud/        Azure Container Instances (testes e painel público)
dashboard/    painel web ao vivo: server.py (dados), control.py (botões),
              docker_api.py (cliente Docker), index.html (página)
results/      medições usadas no relatório
tests/        testes automáticos (python3 -m unittest discover -s tests)
arquivo/      execuções descartadas e o motivo
report/       relatório em LaTeX (modelo IEEE)
docs/         documentação detalhada e vídeo de demonstração
```

## Auditoria dos resultados

| Documento | Conteúdo |
|---|---|
| [docs/auditoria-tecnica.md](docs/auditoria-tecnica.md) | problemas encontrados, gravidade, correções e perguntas prováveis na defesa |
| [docs/validacao-cientifica.md](docs/validacao-cientifica.md) | comparação com documentação, artigos e a dissertação de base |
| [docs/comparacao-resultados.md](docs/comparacao-resultados.md) | 16 tabelas geradas a partir dos logs |
| [docs/limitacoes-experimentais.md](docs/limitacoes-experimentais.md) | o que estes dados não permitem concluir |
| [docs/testes-a-repetir.md](docs/testes-a-repetir.md) | medições em falta e comandos exatos |

```bash
python3 scripts/analise.py                  # regenera estatísticas e tabelas
python3 -m unittest discover -s tests       # testes, incluindo a integridade dos dados originais
```

## Base do trabalho

A metodologia parte da dissertação de A. Louro, *Comparação do Desempenho de Infraestruturas
Virtualizadas de Elevada Disponibilidade Usando Hypervisors Nativos ou Containers*, UBI, 2018
([uBibliorum](https://ubibliorum.ubi.pt/handle/10400.6/9837)).
