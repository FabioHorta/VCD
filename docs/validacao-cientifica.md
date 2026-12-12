# Validação científica

Consultas feitas em dezembro de 2026. Distingue-se o que é **tendência** (compatível com a literatura) do que é
**comparável** (mesmas condições). Nenhuma das fontes permite comparar valores absolutos com os nossos.

## 1. Documentação oficial

| Afirmação verificada | Fonte |
|---|---|
| `--cpus` é um teto de tempo de CPU; `--cpuset-cpus` restringe os núcleos; `--cpu-shares` só atua em contenção | [Docker: resource constraints](https://docs.docker.com/engine/containers/resource_constraints/) |
| `cpu.max`, `cpu.stat`, `memory.max` | [Linux: cgroup v2](https://docs.kernel.org/admin-guide/cgroup-v2.html) |
| No sysbench 1.0.20, com o âmbito `global` por omissão, há um único buffer partilhado do tamanho do bloco | [sb_memory.c](https://raw.githubusercontent.com/akopytov/sysbench/1.0.20/src/tests/memory/sb_memory.c) |
| O ACI isola cada grupo ao nível do hypervisor; a documentação consultada não diz nada sobre SMT nem sobre o armazenamento da camada de escrita | [ACI: overview](https://learn.microsoft.com/en-us/azure/container-instances/container-instances-overview), [container groups](https://learn.microsoft.com/en-us/azure/container-instances/container-instances-container-groups) |
| Em VMs do Azure o SMT pode ser desativado (não se pode presumir que 1 vCPU = 1 thread SMT) | [VM customization](https://learn.microsoft.com/en-us/azure/virtual-machines/vm-customization) |
| Preços do ACI | [Azure Retail Prices API](https://prices.azure.com/api/retail/prices?$filter=serviceName%20eq%20%27Container%20Instances%27%20and%20armRegionName%20eq%20%27spaincentral%27) |
| `direct=1`, `ioengine`, `iodepth`, latências do fio | [fio](https://fio.readthedocs.io/en/latest/fio_doc.html) |
| Intel Core Ultra 7 155H: três tipos de núcleo | [Intel](https://www.intel.com/content/www/us/en/products/sku/236847/specifications.html) |

## 2. Artigos

### Felter, Ferreira, Rajamony, Rubio — ISPASS 2015

[Relatório completo (IBM RC25482)](https://people.computing.clemson.edu/~jmarty/projects/lowLatencyNetworking/papers/TGIF-middleware/AnupdatedPerfAnalysisofContainersandVMs.pdf),
DOI 10.1109/ISPASS.2015.7095802.

- **Hardware:** IBM x3650 M4, 2× Xeon E5-2665, 256 GB; Ubuntu 13.10, kernel 3.11, Docker 1.0, QEMU 1.5. Containers sem
  limites, VMs com 32 vCPU; médias de 10 execuções.
- **Resultados:** compressão PXZ: Docker −4 %, KVM −22 % (−18 % afinado); Linpack: Docker 0 %, KVM −17 % (−2 % afinado);
  STREAM: diferenças até 3 %; fio (`O_DIRECT`, 16 GB, armazenamento flash externo): sequencial quase sem overhead, KVM
  com metade das IOPS aleatórias e 2 a 3 vezes a latência de leitura; MySQL: Docker até 2 %, KVM mais de 40 %; AUFS e
  NAT com overhead próprio.
- **Face a este trabalho:** concordam em tendência (container ≈ nativo em CPU, STREAM e disco). Não comparável em
  valores: servidor contra portátil, software de 2014, FlashSystem contra SSD USB. Sobre o AUFS nada se pode concluir do
  overlayfs a partir do nosso teste, que não exercita o *copy-up*.

### GhatrehSamani et al. — *The Art of CPU-Pinning*, 2020

[arXiv 2006.02055](https://arxiv.org/abs/2006.02055). Dell R830, 112 threads, Docker 19.03. Com quota («vanilla»), os
containers pequenos num host grande têm o maior overhead; fixar CPUs reduz-no, sobretudo em cargas com I/O.
**Compatível** com o que vimos no Geekbench (quota 2243, cpuset 3946), com cargas e hardware diferentes. Não demonstra
a causa no nosso caso.

### Li, Kihl, Lu, Andersson — 2017

[arXiv 1708.01388](https://arxiv.org/pdf/1708.01388). VMware Workstation 12 e Docker num portátil Core 2 Duo, 3 GB,
disco mecânico. O overhead depende da funcionalidade e da tarefa, e o hypervisor nem sempre é pior. Comparabilidade
**muito baixa**.

### Outros

- Morabito, Kjällman, Komu, IC2E 2015, pp. 386–393 (DOI 10.1109/IC2E.2015.74): **só o resumo foi consultado**; não se
  citam números.
- Tarasov et al., HotOS 2011, [*Benchmarking File System Benchmarking*](https://www.usenix.org/conference/hotosxiii/benchmarking-file-system-benchmarking-it-rocket-science):
  um benchmark de ficheiros mede coisas diferentes (cache, memória, disco) conforme o tamanho e o modo de I/O; é a
  razão para não comparar IOzone com fio sem igualar essas condições.

## 3. Dissertação de base (A. Louro, UBI, 2018)

[uBibliorum](https://ubibliorum.ubi.pt/handle/10400.6/9837). Lida a partir do PDF.

### Condições

| | Louro | Este trabalho |
|---|---|---|
| Hardware | 2 nós i7-7700, 16 GB, HDD SATA; FreeNAS | portátil Core Ultra 7 155H, 32 GB, SSD USB 10 Gbit/s |
| Hypervisor | Hyper-V (Failover Cluster); nó KVM para o «Docker nested» | Proxmox e VMware (projeto 1); ACI |
| Containers | Docker Swarm (API 1.25), host Fedora 25, imagem Ubuntu 16.04 | Docker 29, host e imagem Ubuntu 26.04 |
| CPU | Geekbench 4 | Geekbench 6 e sysbench |
| Memória | RAMspeed 1.1.1 (Windows) e 3.5.0 (Linux), `-b 3` e `-b 6` | stress-ng stream e sysbench |
| Disco | `iozone -t 2` | fio |
| Rede | iperf3 3.5, TCP com `-w 20K`, UDP por omissão (≈1 Mbit/s) | iperf3 3.20, janela automática |
| Repetições e dispersão | não são indicadas nos resultados | 3 a 5, com desvio-padrão |

### CPU (Tabela 4.1, Geekbench 4)

| Ambiente | Pontuação | Relativo |
|---|---|---|
| Windows nativo | 3265 | 100 % (ref. Windows) |
| VM Windows (Hyper-V) | 3190 | 97,7 % do Windows nativo |
| Linux nativo | 3665 | 100 % (ref. Linux) |
| VM Linux (Hyper-V) | 3015 | 82,3 % do Linux nativo |
| Docker | 4677 | 127,6 % do Linux nativo |
| Docker nested (KVM) | 4577 | 97,9 % do Docker; 124,9 % do Linux nativo |

No nosso caso (Geekbench 6): container 100,2 % (single) e 99,0 % (multi) do nativo. Não reproduzimos um container mais
rápido do que o nativo. A dissertação atribui a vantagem às bibliotecas próprias do container; com host Fedora e imagem
Ubuntu, parte da diferença pode vir das bibliotecas e compiladores, e não da virtualização.

### Ficheiros (figura 4.1; valores lidos do gráfico, aproximados)

Leitura: Linux nativo ≈ 4100 MB/s, Docker ≈ 3300, nested ≈ 1800, VM Linux ≈ 800, VM Windows ≈ 500.

Um disco SATA de 7200 rpm não lê a milhares de MB/s. O comando `iozone -t 2`, sem `-s` nem `-r`, usa **um ficheiro de
512 kB por processo, em registos de 4 kB** (confirmado com o IOzone 3.508; a dissertação usou a 3.478), sem `-I`: os
valores refletem sobretudo a page cache, ou seja, memória. Explica também porque não são comparáveis com os nossos
1015 MiB/s de fio com `O_DIRECT`. O `storage_suite.sh` separa os dois casos (`direct` e `buffered`).

### Memória (figura 4.2; aproximado)

RAMspeed, média de inteiros: nativo ≈ 10 200 MB/s (Linux), Docker ≈ 10 150, nested ≈ 9700, VM Windows ≈ 8000, VM Linux
≈ 5500. **Concorda** com o nosso STREAM: container ≈ nativo (65 GB/s com 22 threads; o valor absoluto reflete outro
hardware e outra ferramenta).

### Rede (figuras 4.3 e 4.4, valores indicados nos gráficos)

| Caminho (entre nós físicos) | TCP (Mbit/s) | Jitter (ms) |
|---|---|---|
| Windows nativo | 273 | 0,077 |
| Linux nativo | 313 | 0,033 |
| VM Windows | 207 | 0,391 |
| VM Linux | 222 | 0,432 |
| Docker (D1–D2) | 273 | 0,085 |

Face ao Linux nativo, o Docker ficou em 87 % do débito e as VMs Linux em 71 %. A janela TCP fixa de 20 KB
provavelmente limitou o débito (hipótese: a ligação dos nós não é indicada junto aos resultados). Os nossos testes
locais (≈80 Gbit/s) não passam por rede física e o Wi-Fi (≈25 Mbit/s) é outro meio: só a **ordem** (nativo ≥ container
em bridge) é comparável, e por Wi-Fi nem essa é detetável.

### IOzone externo (tabela de outro grupo, unidades em 10³ kB/s)

A tabela (Host, KVM, VMware, Docker, ACI) mostra o ACI acima do host em quase todas as operações (p. ex. leitura 7368
contra 4778) e VMs acima do host em várias. Sem o comando, o tamanho do ficheiro, o modo de I/O e o hardware não se pode
dizer que esteja errada nem compará-la: são compatíveis com medições servidas por cache. A nossa campanha usa `O_DIRECT`
e um só thread e mede outra coisa. Para uma comparação, correr
`FERRAMENTA=iozone scripts/storage_suite.sh`, que mede com e sem `-I` e acrescenta `fsync` ao tempo (`-e -c`).

### Conclusões de Louro face às nossas

| Conclusão de Louro | Estado |
|---|---|
| Docker supera o hypervisor em CPU | Concordante (container ≥ VMs do projeto 1), com hypervisores diferentes |
| Docker supera o hypervisor em memória | Concordante no STREAM só entre container e nativo; as VMs não têm STREAM. O sysbench de 1 KiB não mede RAM |
| Docker supera o hypervisor em ficheiros | Não verificável: o VMware mediu mais, por razões não esclarecidas; Proxmox igual em leitura |
| Docker supera o hypervisor em rede | Parcial: bridge ≈ Proxmox; muito acima do VMware, por caminhos não idênticos |
| Containers isolam menos | Concordante; aqui medido (vizinho ruidoso) |
| Migração mais rápida | Não testado |
