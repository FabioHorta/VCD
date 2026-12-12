# Limitações experimentais

O que os dados existentes **não** permitem concluir. Complementa as «Ameaças à validade» do relatório.

## Comparações entre ambientes

| Comparação | Limitação |
|---|---|
| Docker ↔ nativo atual | Mesmo hardware e sessão. O nativo não tem os limites de 2 CPU/4 GB; a quota não fixa núcleos num CPU híbrido. Na suite local, sem limites, é a comparação mais sólida. |
| VMs ↔ nativo | VMs medidas no projeto 1, noutra data e com outro sistema convidado; VMware sobre Windows. Só há média, desvio e n: não se podem verificar os dados brutos, a ordem nem os atípicos. |
| ACI ↔ local | Outro CPU (AMD EPYC 7763/9V74), outro armazenamento, outra rede. É uma comparação de **ofertas**, não de overhead do Docker. |
| Nativo projeto 1 ↔ atual | Perfil de energia diferente (não registado) e frequência alterada a meio de uma série. |
| Dissertação de Louro | Hypervisor, hardware, ferramentas e parâmetros diferentes. |

## Medições

- **Disco das VMs:** localização, cache e formato do disco virtual não registados. Os valores do VMware (1485/1265 MiB/s)
  só excedem o limite físico se o disco virtual estivesse no SSD USB, o que não se sabe.
- **Disco no geral:** fio com ficheiro de 128 MB (projeto 1) ou 1 GB (suite) e `O_DIRECT`; não mede escrita persistente
  (`fsync`) nem a cache interna do SSD esgotada.
- **«Memória» do sysbench:** 1 KiB (projeto 1) e 1 MiB (suite) cabem na cache. Só o STREAM do stress-ng se aproxima da
  RAM, e não é o STREAM oficial.
- **Quota de CPU:** não há `cpu.stat` nas execuções existentes; a penalização por *throttling* é uma explicação, não uma
  medição.
- **ACI:** uma instância por tamanho; sem registo de cgroups nem de topologia; 1 vCPU, 2 vCPU e o teste do projeto 1
  correram em simultâneo; 20 s por teste (600 s no projeto 1).
- **Térmica:** a frequência registada foi lida depois da carga e não é válida.
- **GPU sob carga:** sem telemetria de potência nesse cenário.
- **Rede:** cada suite tem um caminho diferente (loopback, bridge entre containers, VM↔anfitrião, Wi-Fi, ACI↔ACI). Os
  valores VM↔anfitrião do Proxmox foram transcritos de fotografias.
- **Custos:** estimados pela duração, não faturados.

## Estatística

- n = 5 ou 3, repetições consecutivas: o desvio-padrão e o IC 95 % não representam a variação entre dias, máquinas ou
  instâncias cloud.
- Várias observações têm n = 1 (densidade, escalabilidade, arranque total).
- Não houve aleatorização da ordem, exceto a alternância no teste Wi-Fi.
- «Sem diferença detetável» não significa equivalência: não foram feitos testes de equivalência.
- Nas execuções do ACI 1 vCPU, cada repetição correu duas vezes o teste de 1 thread; contam como uma.
- Os índices da Tabela 16 dependem das métricas escolhidas e dos pesos iguais.

## O que não foi possível validar

- Os valores brutos das VMs do projeto 1.
- O perfil de energia do projeto 1 (não está nos logs).
- A topologia física por trás dos vCPU do ACI e o tipo de armazenamento.
- As figuras da dissertação sem tabela de valores (IOzone, RAMspeed): lidas do gráfico, aproximadas.
- Morabito et al. (2015): só o resumo foi consultado.
