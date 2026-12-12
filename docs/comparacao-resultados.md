# Comparação de resultados

Gerado por `python3 scripts/analise.py` a partir dos logs originais. **Não editar à mão.** Todos os valores são de medições existentes (históricas); nenhuma foi alterada ou removida.

## Tabela 1 — Resultados absolutos (protocolo do projeto 1; média ± desvio-padrão)

| Métrica | Unid. | Nativo atual | Nativo anterior | Docker 2 CPU/4 GB | Proxmox | VMware | ACI 2 vCPU/4 GB |
|---|---|---|---|---|---|---|---|
| CPU 1 thread | ev/s | 1 489 ± 0,583 | 775,1 ± 0,712 | 1 489 ± 0,398 | 1 421 ± 42,25 | 1 382 ± 35,91 | 1 147 ± 22,41 |
| CPU 2 threads | ev/s | 2 977 ± 4,31 | 1 855 ± 541,7 | 2 978 ± 3,00 | 2 840 ± 16,12 | 2 686 ± 4,08 | 1 156 ± 23,19 |
| sysbench memory 1 KiB¹ | MiB/s | 9 581 ± 547,7 | 8 803 ± 1 793 | 9 762 ± 352,5 | 8 187 ± 220,1 | 8 704 ± 313,7 | 7 645 ± 89,84 |
| Leitura seq. 1 MiB | MiB/s | 688,7 ± 0,953 | 572,6 ± 5,56 | 689,3 ± 0,855 | 690,7 ± 3,05 | 1 485 ± 29,86 | 541,7 ± 266,0 |
| Escrita seq. 1 MiB | MiB/s | 757,1 ± 2,09 | 662,3 ± 9,14 | 769,2 ± 6,04 | 502,4 ± 234,6 | 1 265 ± 6,48 | 68,00 ± 1,27 |
| Latência leitura | ms | 1,45 ± 0,002 | 1,74 ± 0,017 | 1,45 ± 0,002 | 1,45 ± 0,010 | 0,670 ± 0,010 | 2,87 ± 2,83 |
| Latência escrita | ms | 1,32 ± 0,004 | 1,45 ± 0,020 | 1,30 ± 0,010 | 2,49 ± 1,44 | 0,780 ± 0,000 | 14,71 ± 0,275 |

¹ Um único bloco de 1 KiB na cache; **não mede largura de banda da RAM** (ver [validacao-cientifica.md](validacao-cientifica.md)). Proxmox e VMware: apenas agregados de `results/vm_project1.csv`. O nativo atual não tem limites (22 threads, 30 GiB).

## Tabela 2 — Desempenho relativo ao nativo atual (%)

Maior-é-melhor: `100 × ambiente / nativo`. Latência: `100 × nativo / ambiente`.

| Métrica | Nativo anterior | Docker 2 CPU/4 GB | Proxmox | VMware | ACI 2 vCPU/4 GB |
|---|---|---|---|---|---|
| CPU 1 thread | 52,0 | 99,9 | 95,4 | 92,8 | 77,0 |
| CPU 2 threads | 62,3 | 100,1 | 95,4 | 90,2 | 38,8 |
| sysbench memory 1 KiB¹ | 91,9 | 101,9 | 85,5 | 90,8 | 79,8 |
| Leitura seq. 1 MiB | 83,1 | 100,1 | 100,3 | 215,6 | 78,7 |
| Escrita seq. 1 MiB | 87,5 | 101,6 | 66,4 | 167,1 | 9,0 |
| Latência leitura (latência) | 83,3 | 100,1 | 100,1 | 216,6 | 50,5 |
| Latência escrita (latência) | 91,0 | 101,6 | 53,0 | 169,2 | 9,0 |

## Tabela 3 — Overhead e aumento de latência (%)

Overhead: `100 × (1 − ambiente/nativo)`. Aumento de latência: `100 × (ambiente/nativo − 1)`. Valores negativos = melhor que o nativo. **Só o Docker é uma comparação de overhead no mesmo hardware**; as colunas das VMs e do ACI misturam hardware, armazenamento, SO anfitrião e data.

| Métrica | Nativo anterior | Docker 2 CPU/4 GB | Proxmox | VMware | ACI 2 vCPU/4 GB |
|---|---|---|---|---|---|
| CPU 1 thread — overhead | 48,0 | 0,1 | 4,6 | 7,2 | 23,0 |
| CPU 2 threads — overhead | 37,7 | -0,1 | 4,6 | 9,8 | 61,2 |
| sysbench memory 1 KiB¹ — overhead | 8,1 | -1,9 | 14,5 | 9,2 | 20,2 |
| Leitura seq. 1 MiB — overhead | 16,9 | -0,1 | -0,3 | -115,6 | 21,3 |
| Escrita seq. 1 MiB — overhead | 12,5 | -1,6 | 33,6 | -67,1 | 91,0 |
| Latência leitura — aumento de latência | 20,0 | -0,1 | -0,1 | -53,8 | 97,8 |
| Latência escrita — aumento de latência | 9,9 | -1,6 | 88,6 | -40,9 | 1 014,1 |

## Tabela 4 — Estatística descritiva e IC 95 %

IC 95 % com t de Student sobre as repetições. As repetições são consecutivas na mesma sessão: o IC descreve a variabilidade dentro da sessão, não entre dias ou máquinas. «Atípicos» são assinalados (z modificado > 3,5 e > 5 % da mediana) e **não foram removidos**.

| Métrica | Ambiente | n | Média | Mediana | DP | CV % | Mín. | Máx. | IC 95 % | Atípicos |
|---|---|---|---|---|---|---|---|---|---|---|
| CPU 1 thread | Nativo atual | 5 | 1 489 | 1 490 | 0,583 | 0,04 | 1 489 | 1 490 | [1 489; 1 490] | 0 |
| CPU 1 thread | Nativo anterior | 5 | 775,1 | 775,1 | 0,712 | 0,09 | 774,2 | 776,0 | [774,2; 776,0] | 0 |
| CPU 1 thread | Docker 2 CPU/4 GB | 5 | 1 489 | 1 488 | 0,398 | 0,03 | 1 488 | 1 489 | [1 488; 1 489] | 0 |
| CPU 1 thread | Proxmox | 5 | 1 421 | — | 42,25 | 2,97 | — | — | [1 368; 1 473] | — |
| CPU 1 thread | VMware | 5 | 1 382 | — | 35,91 | 2,60 | — | — | [1 337; 1 427] | — |
| CPU 1 thread | ACI 2 vCPU/4 GB | 5 | 1 147 | 1 161 | 22,41 | 1,95 | 1 114 | 1 165 | [1 119; 1 175] | 0 |
| CPU 2 threads | Nativo atual | 5 | 2 977 | 2 976 | 4,31 | 0,14 | 2 973 | 2 984 | [2 971; 2 982] | 0 |
| CPU 2 threads | Nativo anterior | 5 | 1 855 | 1 546 | 541,7 | 29,21 | 1 542 | 2 795 | [1 182; 2 527] | 2 |
| CPU 2 threads | Docker 2 CPU/4 GB | 5 | 2 978 | 2 977 | 3,00 | 0,10 | 2 976 | 2 983 | [2 975; 2 982] | 0 |
| CPU 2 threads | Proxmox | 5 | 2 840 | — | 16,12 | 0,57 | — | — | [2 820; 2 860] | — |
| CPU 2 threads | VMware | 5 | 2 686 | — | 4,08 | 0,15 | — | — | [2 681; 2 691] | — |
| CPU 2 threads | ACI 2 vCPU/4 GB | 5 | 1 156 | 1 146 | 23,19 | 2,01 | 1 143 | 1 197 | [1 127; 1 185] | 0 |
| sysbench memory 1 KiB¹ | Nativo atual | 5 | 9 581 | 9 328 | 547,7 | 5,72 | 8 945 | 10 227 | [8 901; 10 261] | 0 |
| sysbench memory 1 KiB¹ | Nativo anterior | 5 | 8 803 | 9 743 | 1 793 | 20,37 | 5 700 | 9 923 | [6 577; 11 029] | 2 |
| sysbench memory 1 KiB¹ | Docker 2 CPU/4 GB | 5 | 9 762 | 9 982 | 352,5 | 3,61 | 9 375 | 10 042 | [9 324; 10 199] | 2 |
| sysbench memory 1 KiB¹ | Proxmox | 5 | 8 187 | — | 220,1 | 2,69 | — | — | [7 914; 8 461] | — |
| sysbench memory 1 KiB¹ | VMware | 5 | 8 704 | — | 313,7 | 3,60 | — | — | [8 315; 9 093] | — |
| sysbench memory 1 KiB¹ | ACI 2 vCPU/4 GB | 5 | 7 645 | 7 619 | 89,84 | 1,18 | 7 549 | 7 786 | [7 534; 7 757] | 0 |
| Leitura seq. 1 MiB | Nativo atual | 5 | 688,7 | 689,1 | 0,953 | 0,14 | 687,7 | 689,8 | [687,6; 689,9] | 0 |
| Leitura seq. 1 MiB | Nativo anterior | 5 | 572,6 | 571,9 | 5,56 | 0,97 | 565,6 | 581,1 | [565,7; 579,5] | 0 |
| Leitura seq. 1 MiB | Docker 2 CPU/4 GB | 5 | 689,3 | 689,0 | 0,855 | 0,12 | 688,8 | 690,8 | [688,2; 690,3] | 0 |
| Leitura seq. 1 MiB | Proxmox | 5 | 690,7 | — | 3,05 | 0,44 | — | — | [686,9; 694,5] | — |
| Leitura seq. 1 MiB | VMware | 5 | 1 485 | — | 29,86 | 2,01 | — | — | [1 448; 1 522] | — |
| Leitura seq. 1 MiB | ACI 2 vCPU/4 GB | 5 | 541,7 | 542,9 | 266,0 | 49,11 | 126,6 | 778,7 | [211,5; 872,0] | 0 |
| Escrita seq. 1 MiB | Nativo atual | 5 | 757,1 | 757,2 | 2,09 | 0,28 | 754,2 | 759,2 | [754,5; 759,7] | 0 |
| Escrita seq. 1 MiB | Nativo anterior | 5 | 662,3 | 662,3 | 9,14 | 1,38 | 651,8 | 676,0 | [651,0; 673,7] | 0 |
| Escrita seq. 1 MiB | Docker 2 CPU/4 GB | 5 | 769,2 | 768,9 | 6,04 | 0,79 | 761,8 | 777,4 | [761,7; 776,7] | 0 |
| Escrita seq. 1 MiB | Proxmox | 5 | 502,4 | — | 234,6 | 46,69 | — | — | [211,2; 793,6] | — |
| Escrita seq. 1 MiB | VMware | 5 | 1 265 | — | 6,48 | 0,51 | — | — | [1 257; 1 273] | — |
| Escrita seq. 1 MiB | ACI 2 vCPU/4 GB | 5 | 68,00 | 67,88 | 1,27 | 1,87 | 66,30 | 69,67 | [66,42; 69,58] | 0 |
| Latência leitura | Nativo atual | 5 | 1,45 | 1,45 | 0,002 | 0,14 | 1,45 | 1,45 | [1,45; 1,45] | 0 |
| Latência leitura | Nativo anterior | 5 | 1,74 | 1,74 | 0,017 | 0,97 | 1,72 | 1,76 | [1,72; 1,76] | 0 |
| Latência leitura | Docker 2 CPU/4 GB | 5 | 1,45 | 1,45 | 0,002 | 0,14 | 1,45 | 1,45 | [1,45; 1,45] | 0 |
| Latência leitura | Proxmox | 5 | 1,45 | — | 0,010 | 0,69 | — | — | [1,44; 1,46] | — |
| Latência leitura | VMware | 5 | 0,670 | — | 0,010 | 1,49 | — | — | [0,658; 0,682] | — |
| Latência leitura | ACI 2 vCPU/4 GB | 5 | 2,87 | 1,84 | 2,83 | 98,57 | 1,28 | 7,90 | [-0,642; 6,38] | 1 |
| Latência escrita | Nativo atual | 5 | 1,32 | 1,32 | 0,004 | 0,27 | 1,32 | 1,33 | [1,32; 1,32] | 0 |
| Latência escrita | Nativo anterior | 5 | 1,45 | 1,45 | 0,020 | 1,40 | 1,42 | 1,47 | [1,43; 1,48] | 0 |
| Latência escrita | Docker 2 CPU/4 GB | 5 | 1,30 | 1,30 | 0,010 | 0,79 | 1,29 | 1,31 | [1,29; 1,31] | 0 |
| Latência escrita | Proxmox | 5 | 2,49 | — | 1,44 | 57,83 | — | — | [0,702; 4,28] | — |
| Latência escrita | VMware | 5 | 0,780 | — | 0,000 | 0,00 | — | — | [0,780; 0,780] | — |
| Latência escrita | ACI 2 vCPU/4 GB | 5 | 14,71 | 14,73 | 0,275 | 1,87 | 14,35 | 15,08 | [14,36; 15,05] | 0 |

## Tabela 5 — CPU e escalabilidade

Entre parênteses: número de repetições.

| Métrica | Nativo | Docker | Docker volume | Docker bind | Docker 2 CPU/4 GB | ACI 1 vCPU/1,5 GB | ACI 2 vCPU/4 GB | ACI 4 vCPU/8 GB |
|---|---|---|---|---|---|---|---|---|
| sysbench CPU 1 thread (ev/s) | 1 479 ± 14,68 (5) | 1 458 ± 25,07 (5) | 1 473 ± 11,81 (5) | 1 458 ± 4,63 (5) | 1 488 ± 1,99 (5) | 1 120 ± 27,60 (3) | 1 325 ± 9,13 (3) | 1 276 ± 63,86 (3) |
| sysbench CPU 2 threads (ev/s) | — | — | — | — | 2 984 ± 1,24 (5) | — | 1 368 ± 20,88 (3) | — |
| sysbench CPU 4 threads (ev/s) | — | — | — | — | — | — | — | 2 804 ± 9,20 (3) |
| sysbench CPU 22 threads (ev/s) | 19 617 ± 35,22 (5) | 19 538 ± 136,5 (5) | 19 586 ± 12,17 (5) | 19 607 ± 10,15 (5) | — | — | — | — |
| stress-ng cpu (bogo-ops/s) | 28 946 ± 497,0 (5) | 28 626 ± 128,8 (5) | 28 611 ± 60,22 (5) | 28 616 ± 206,3 (5) | 6 297 ± 32,48 (5) | 802,2 ± 46,49 (3) | 945,3 ± 5,26 (3) | 1 929 ± 11,11 (3) |

| Ambiente | Threads | Speedup | Eficiência paralela % |
|---|---|---|---|
| Nativo | 22 | 13,27 | 60,3 |
| Docker | 22 | 13,40 | 60,9 |
| ACI 2 vCPU | 2 | 1,03 | 51,6 |
| ACI 4 vCPU | 4 | 2,20 | 54,9 |

Nos núcleos híbridos do 155H as threads não são equivalentes, pelo que a eficiência não é comparável à de uma máquina homogénea.

Rampa de *workers* do stress-ng em container (bogo-ops/s totais):

| Workers | bogo-ops/s | Speedup | Eficiência % |
|---|---|---|---|
| 1 | 2 891 ± 282,3 | 1,00 | 100,0 |
| 2 | 6 129 ± 30,07 | 2,12 | 106,0 |
| 4 | 11 863 ± 268,5 | 4,10 | 102,6 |
| 6 | 17 206 ± 55,35 | 5,95 | 99,2 |
| 8 | 21 682 ± 163,1 | 7,50 | 93,8 |
| 12 | 25 024 ± 109,0 | 8,66 | 72,1 |
| 16 | 28 427 ± 103,4 | 9,83 | 61,5 |
| 22 | 26 770 ± 73,25 | 9,26 | 42,1 |

## Tabela 6 — Memória

O `sysbench memory` desta suite usa um bloco de 1 MiB partilhado, que cabe na cache do CPU (o protocolo do projeto 1 usa 1 KiB, Tabela 1); o STREAM do stress-ng é a medida de largura de banda da RAM.

| Métrica | Nativo | Docker | Docker volume | Docker bind | Docker 2 CPU/4 GB | ACI 1 vCPU/1,5 GB | ACI 2 vCPU/4 GB | ACI 4 vCPU/8 GB |
|---|---|---|---|---|---|---|---|---|
| sysbench 1 MiB leitura, 1 thread (MiB/s, cache) | 59 869 ± 2 097 (5) | 61 311 ± 1 772 (5) | 58 929 ± 1 781 (5) | 59 690 ± 2 033 (5) | 61 479 ± 897,3 (5) | 41 308 ± 1 508 (3) | 46 442 ± 649,3 (3) | 44 570 ± 170,2 (3) |
| sysbench 1 MiB escrita, 1 thread (MiB/s, cache) | 47 935 ± 2 323 (5) | 48 282 ± 3 178 (5) | 48 203 ± 3 667 (5) | 48 760 ± 3 328 (5) | 49 360 ± 2 704 (5) | 23 914 ± 788,6 (3) | 27 215 ± 308,4 (3) | 27 053 ± 170,2 (3) |
| sysbench 4 KiB aleatório (MiB/s, cache) | 4 876 ± 243,0 (5) | 4 758 ± 229,2 (5) | 4 933 ± 182,3 (5) | 4 825 ± 203,7 (5) | 4 845 ± 170,2 (5) | 3 068 ± 86,39 (3) | 3 410 ± 101,0 (3) | 3 427 ± 44,17 (3) |
| STREAM leitura 1 thread (MB/s) | 20 004 ± 53,73 (5) | 19 854 ± 103,7 (5) | 19 886 ± 64,53 (5) | 20 010 ± 128,9 (5) | 20 034 ± 123,3 (5) | 14 210 ± 1 224 (3) | 15 296 ± 950,4 (3) | 13 566 ± 345,3 (3) |
| STREAM escrita 1 thread (MB/s) | 13 336 ± 35,84 (5) | 13 236 ± 69,15 (5) | 13 258 ± 43,01 (5) | 13 340 ± 85,95 (5) | 13 356 ± 82,16 (5) | 9 473 ± 815,8 (3) | 10 197 ± 633,6 (3) | 9 044 ± 230,2 (3) |
| STREAM leitura 2 threads (MB/s) | — | — | — | — | 30 887 ± 43,76 (5) | — | 21 523 ± 992,2 (3) | — |
| STREAM leitura 22 threads (MB/s) | 65 106 ± 388,9 (5) | 65 523 ± 766,7 (5) | 65 357 ± 1 038 (5) | 64 672 ± 131,5 (5) | — | — | — | — |
| STREAM escrita 22 threads (MB/s) | 43 404 ± 259,3 (5) | 43 682 ± 511,1 (5) | 43 571 ± 692,2 (5) | 43 115 ± 87,67 (5) | — | — | — | — |

## Tabela 7 — Armazenamento (fio, `--direct=1`, `libaio`, ficheiro de 1 GB; sequencial 1 MiB com QD16, aleatório 4 KiB com QD32)

`direct=1` contorna a page cache do sistema que corre o fio, não a cache do anfitrião numa VM nem a do dispositivo. O ACI não usa o mesmo dispositivo que o portátil.

| Métrica | Nativo | Docker | Docker volume | Docker bind | Docker 2 CPU/4 GB | ACI 1 vCPU/1,5 GB | ACI 2 vCPU/4 GB | ACI 4 vCPU/8 GB |
|---|---|---|---|---|---|---|---|---|
| Leitura seq. 1 MiB (MiB/s) | 1 015 ± 1,83 (5) | 1 015 ± 0,422 (5) | 1 015 ± 0,152 (5) | 1 015 ± 0,045 (5) | 1 015 ± 0,286 (5) | 772,4 ± 16,17 (3) | 770,0 ± 31,79 (3) | 788,4 ± 0,935 (3) |
| Leitura seq. 1 MiB (IOPS) | 1 015 ± 1,83 (5) | 1 015 ± 0,422 (5) | 1 015 ± 0,152 (5) | 1 015 ± 0,045 (5) | 1 015 ± 0,286 (5) | 772,4 ± 16,17 (3) | 770,0 ± 31,79 (3) | 788,4 ± 0,935 (3) |
| Leitura seq. 1 MiB (µs) | 15 739 ± 29,01 (5) | 15 728 ± 7,78 (5) | 15 727 ± 3,70 (5) | 15 728 ± 1,29 (5) | 15 729 ± 4,13 (5) | 20 689 ± 431,0 (3) | 20 775 ± 877,8 (3) | 20 266 ± 21,39 (3) |
| Escrita seq. 1 MiB (MiB/s) | 948,2 ± 11,96 (5) | 938,7 ± 12,41 (5) | 951,9 ± 11,27 (5) | 956,4 ± 12,95 (5) | 948,7 ± 10,35 (5) | 92,69 ± 0,958 (3) | 95,06 ± 0,453 (3) | 96,62 ± 0,369 (3) |
| Escrita seq. 1 MiB (IOPS) | 948,2 ± 11,96 (5) | 938,7 ± 12,41 (5) | 951,9 ± 11,27 (5) | 956,4 ± 12,95 (5) | 948,7 ± 10,35 (5) | 92,69 ± 0,958 (3) | 95,06 ± 0,453 (3) | 96,62 ± 0,369 (3) |
| Escrita seq. 1 MiB (µs) | 16 808 ± 208,1 (5) | 16 974 ± 230,0 (5) | 16 740 ± 195,9 (5) | 16 666 ± 226,9 (5) | 16 801 ± 182,1 (5) | 172 472 ± 1 779 (3) | 168 183 ± 791,5 (3) | 165 454 ± 630,1 (3) |
| Leitura aleat. 4 KiB (MiB/s) | 225,6 ± 0,786 (5) | 225,9 ± 0,421 (5) | 225,5 ± 0,302 (5) | 225,0 ± 0,506 (5) | 225,4 ± 0,300 (5) | 128,5 ± 8,19 (3) | 145,9 ± 5,38 (3) | 147,0 ± 1,37 (3) |
| Leitura aleat. 4 KiB (IOPS) | 57 758 ± 201,1 (5) | 57 829 ± 107,9 (5) | 57 733 ± 77,43 (5) | 57 608 ± 129,5 (5) | 57 695 ± 76,70 (5) | 32 907 ± 2 097 (3) | 37 361 ± 1 378 (3) | 37 639 ± 350,6 (3) |
| Leitura aleat. 4 KiB (µs) | 551,3 ± 1,92 (5) | 550,5 ± 1,26 (5) | 551,5 ± 0,730 (5) | 552,8 ± 1,34 (5) | 552,0 ± 0,752 (5) | 966,4 ± 59,87 (3) | 847,6 ± 31,94 (3) | 842,2 ± 8,56 (3) |
| Escrita aleat. 4 KiB (MiB/s) | 251,7 ± 1,60 (5) | 254,6 ± 1,59 (5) | 251,7 ± 2,10 (5) | 252,0 ± 1,50 (5) | 252,1 ± 1,16 (5) | 2,06 ± 0,066 (3) | 2,15 ± 0,007 (3) | 2,15 ± 0,007 (3) |
| Escrita aleat. 4 KiB (IOPS) | 64 448 ± 409,8 (5) | 65 169 ± 407,1 (5) | 64 438 ± 537,6 (5) | 64 522 ± 384,2 (5) | 64 549 ± 297,3 (5) | 528,1 ± 16,78 (3) | 550,4 ± 1,73 (3) | 551,5 ± 1,72 (3) |
| Escrita aleat. 4 KiB (µs) | 492,6 ± 3,23 (5) | 487,9 ± 3,07 (5) | 492,6 ± 4,05 (5) | 491,9 ± 2,94 (5) | 491,8 ± 2,27 (5) | 60 620 ± 1 951 (3) | 58 124 ± 182,3 (3) | 58 002 ± 181,5 (3) |

## Tabela 8 — Rede

Cada bloco tem um **caminho diferente** e não se compara com os outros.

**8a. No próprio portátil** (nativo: loopback; bridge: container↔container):

| Métrica | Nativo (loopback) | Docker bridge | Docker host net | Docker 2 CPU bridge |
|---|---|---|---|---|
| TCP envio (Mbit/s) | 84 074 ± 1 299 (5) | 78 843 ± 2 018 (5) | 83 008 ± 1 879 (5) | 78 551 ± 2 284 (5) |
| TCP receção (Mbit/s) | 84 090 ± 1 658 (5) | 77 456 ± 1 735 (5) | 82 324 ± 1 350 (5) | 78 589 ± 2 406 (5) |
| RTT TCP (µs) | 20,00 ± 1,22 (5) | 15,00 ± 0,707 (5) | 19,00 ± 0,000 (5) | 15,00 ± 0,707 (5) |
| Retransmissões | 0,200 ± 0,447 (5) | 19,20 ± 42,93 (5) | 0,000 ± 0,000 (5) | 0,000 ± 0,000 (5) |
| Jitter UDP (ms) | 0,003 ± 0,001 (5) | 0,001 ± 0,000 (5) | 0,003 ± 0,000 (5) | 0,001 ± 0,000 (5) |
| Perdas UDP (%) | 0,001 ± 0,003 (5) | 0,004 ± 0,005 (5) | 0,003 ± 0,004 (5) | 0,005 ± 0,007 (5) |

**8b. Dois computadores, Wi-Fi 2,4 GHz:**

| Métrica | LAN nativo | LAN bridge | LAN host net |
|---|---|---|---|
| TCP envio (Mbit/s) | 24,68 ± 2,99 (5) | 23,77 ± 3,77 (5) | 26,39 ± 2,10 (5) |
| TCP receção (Mbit/s) | 26,58 ± 3,85 (5) | 26,98 ± 4,85 (5) | 30,00 ± 1,23 (5) |
| RTT TCP (µs) | 43 330 ± 5 622 (5) | 67 362 ± 5 447 (5) | 49 361 ± 7 550 (5) |
| Retransmissões | 5,00 ± 7,97 (5) | 8,80 ± 8,76 (5) | 1,20 ± 1,30 (5) |
| Jitter UDP (ms) | 1,10 ± 0,315 (5) | 1,14 ± 0,306 (5) | 0,776 ± 0,278 (5) |
| Perdas UDP (%) | 0,000 ± 0,000 (5) | 0,000 ± 0,000 (5) | 0,000 ± 0,000 (5) |

**8c. ACI ↔ servidor iperf3 na mesma região:**

| Métrica | ACI 1 vCPU | ACI 2 vCPU | ACI 4 vCPU |
|---|---|---|---|
| TCP envio (Mbit/s) | 4 275 ± 534,9 (3) | 4 468 ± 334,2 (3) | 4 969 ± 737,9 (3) |
| TCP receção (Mbit/s) | 4 470 ± 477,8 (3) | 4 148 ± 1 233 (3) | 4 593 ± 334,8 (3) |
| RTT TCP (µs) | 2 832 ± 226,3 (3) | 3 131 ± 265,7 (3) | 2 940 ± 179,0 (3) |
| Retransmissões | 444,7 ± 193,5 (3) | 433,3 ± 274,1 (3) | 547,0 ± 332,6 (3) |
| Jitter UDP (ms) | — | — | — |
| Perdas UDP (%) | — | — | — |

**8d. Acesso à Internet** (depende da ligação e do servidor remoto):

| Métrica | Nativo | Docker | ACI 1 vCPU | ACI 2 vCPU | ACI 4 vCPU |
|---|---|---|---|---|---|
| Internet download (Mbit/s) | 223,9 ± 6,69 (5) | 224,5 ± 5,21 (5) | 1 761 ± 172,6 (3) | 1 952 ± 1 215 (3) | 1 888 ± 163,6 (3) |
| Internet upload (Mbit/s) | 106,1 ± 7,12 (5) | 109,3 ± 1,18 (5) | 412,8 ± 36,42 (3) | 763,2 ± 486,3 (3) | 249,7 ± 214,3 (3) |
| Latência TCP (ms) | 9,59 ± 1,13 (5) | 9,12 ± 0,127 (5) | 2,37 ± 0,587 (3) | 1,86 ± 0,032 (3) | 1,98 ± 0,071 (3) |

**8e. VM ↔ anfitrião (projeto 1, só agregados; Gbit/s):**

| Ambiente | Envio | Receção |
|---|---|---|
| Proxmox | 74,68 ± 1,03 | 76,56 ± 3,32 |
| VMware | 1,69 ± 0,040 | 5,27 ± 1,29 |

## Tabela 9 — GPU (clpeak)

| Métrica | Nativo | Container | Container sob stress de CPU | Δ container/nativo % | Δ stress/container % |
|---|---|---|---|---|---|
| nvidia sp_GFLOPS | 15 601 ± 38,61 | 15 597 ± 33,70 | 15 437 ± 68,21 | -0,0 | -1,0 |
| nvidia dp_GFLOPS | 251,9 ± 0,000 | 251,8 ± 0,085 | 250,3 ± 0,156 | -0,0 | -0,6 |
| nvidia int_GIOPS | 7 998 ± 2,52 | 7 991 ± 13,61 | 7 823 ± 60,67 | -0,1 | -2,1 |
| nvidia mem_GBps | 246,4 ± 0,010 | 246,4 ± 0,021 | 246,4 ± 0,010 | -0,0 | -0,0 |
| nvidia h2d_GBps | 7,75 ± 0,017 | 7,75 ± 0,006 | 5,73 ± 0,944 | 0,0 | -26,1 |
| nvidia d2h_GBps | 7,77 ± 0,015 | 7,75 ± 0,012 | 5,24 ± 0,707 | -0,2 | -32,4 |
| nvidia launch_latency_us | 5,94 ± 0,036 | 5,82 ± 0,056 | 6,46 ± 0,180 | -2,0 | 10,9 |
| intel sp_GFLOPS | 3 157 ± 0,286 | 3 157 ± 0,060 | 2 959 ± 7,53 | 0,0 | -6,3 |
| intel hp_GFLOPS | 6 275 ± 1,47 | 6 275 ± 0,821 | 5 834 ± 137,2 | 0,0 | -7,0 |
| intel int_GIOPS | 930,9 ± 22,51 | 919,6 ± 3,23 | 865,7 ± 6,40 | -1,2 | -5,9 |
| intel mem_GBps | 91,08 ± 0,032 | 91,11 ± 0,036 | 81,49 ± 3,20 | 0,0 | -10,6 |
| intel h2d_GBps | 20,86 ± 0,633 | 21,70 ± 0,575 | 15,84 ± 1,91 | 4,0 | -27,0 |
| intel d2h_GBps | 18,83 ± 0,465 | 19,30 ± 0,455 | 14,48 ± 1,29 | 2,5 | -25,0 |
| intel launch_latency_us | 56,27 ± 1,31 | 55,64 ± 2,31 | 70,66 ± 3,30 | -1,1 | 27,0 |

Na latência de lançamento um valor maior é pior. n = 3.

## Tabela 10 — Geekbench 6.7.2

| Ambiente | Single-core | % nativo | Multi-core | % nativo | Multi/single |
|---|---|---|---|---|---|
| Nativo | 2 290 ± 49,60 | 100,0 | 12 842 ± 290,6 | 100,0 | 5,61 |
| Docker | 2 295 ± 29,30 | 100,2 | 12 713 ± 40,43 | 99,0 | 5,54 |
| Docker `--cpus=2` | 2 325 ± 53,63 | 101,5 | 2 243 ± 29,44 | 17,5 | 0,96 |
| Docker cpuset 2 núcleos P | 2 206 ± 21,08 | 96,3 | 3 946 ± 122,1 | 30,7 | 1,79 |

A execução com cpuset foi feita cerca de 40 min depois das outras, numa pasta separada.

## Tabela 11 — Stress e isolamento

**11a. Vítima com vizinho ruidoso** (% da vítima sozinha; CV % entre parênteses):

| Vítima | sem vizinho | cpu | vm | hdd | sock |
|---|---|---|---|---|---|
| CPU | 100 (1) | 77 (13) | 91 (1) | 98 (0) | 76 (8) |
| Memória (sysbench 1 MiB, cache) | 100 (0) | 39 (78) | 96 (3) | 100 (0) | 56 (33) |
| IOPS | 100 (0) | 75 (17) | 99 (0) | 93 (4) | 96 (0) |
| Rede | 100 (1) | 30 (6) | 96 (5) | 103 (1) | 50 (6) |

**11b. Desempenho sob carga** (% do sistema em repouso):

| Métrica | idle | cpu50 | cpu100 | mem | io | gpu | all |
|---|---|---|---|---|---|---|---|
| CPU 1 thread | 100 | 82 | 91 | 94 | 99 | 73 | 48 |
| CPU 22 threads | 100 | 55 | 52 | 97 | 99 | 67 | 34 |
| sysbench 1 MiB leitura 22 threads | 100 | 49 | 28 | 79 | 91 | 72 | 18 |
| Leitura seq. | 100 | 100 | 100 | 100 | 96 | 100 | 96 |
| IOPS escrita aleat. | 100 | 93 | 59 | 98 | 7 | 98 | 6 |
| TCP | 100 | 45 | 31 | 91 | 98 | 72 | 27 |

**11c. Limites de recursos:**

| Ensaio | Resultado | n |
|---|---|---|
| --cpus=0.5: bogo-ops/s por CPU | 1 692 ± 81,58 | 3 |
| --cpus=1: bogo-ops/s por CPU | 1 577 ± 85,82 | 3 |
| --cpus=2: bogo-ops/s por CPU | 1 460 ± 26,52 | 3 |
| --cpus=4: bogo-ops/s por CPU | 1 457 ± 99,18 | 3 |
| --cpus=8: bogo-ops/s por CPU | 1 408 ± 6,86 | 3 |
| cpuset núcleo P | 3 352 ± 1,88 | 3 |
| cpuset núcleo E | 3 179 ± 18,40 | 3 |
| cpuset núcleo LPE | 2 137 ± 4,53 | 3 |
| cpu-shares 1024/512 | 2,09 ± 0,153 | 3 |
| io.max none: read MiB/s | 1 014 ± 3,00 | 3 |
| io.max none: write MiB/s | 958,0 ± 0,203 | 3 |
| io.max 200mb: read MiB/s | 200,7 ± 0,035 | 3 |
| io.max 200mb: write MiB/s | 200,7 ± 0,028 | 3 |
| io.max 50mb: read MiB/s | 49,97 ± 0,008 | 3 |
| io.max 50mb: write MiB/s | 49,98 ± 0,006 | 3 |
| limite 512 MiB, aloca 256M: OOM kills | 0,000 ± 0,000 | 3 |
| limite 512 MiB, aloca 448M: OOM kills | 0,000 ± 0,000 | 3 |
| limite 512 MiB, aloca 640M: OOM kills | 218,3 ± 63,51 | 3 |
| pids-limit none: fork bogo-ops/s | 36 678 ± 1 441 | 3 |
| pids-limit 64: fork bogo-ops/s | 6 699 ± 474,7 | 3 |

## Tabela 12 — Azure Container Instances: 1, 2 e 4 vCPU

Uma instância por tamanho: a diferença entre tamanhos inclui o CPU físico atribuído a cada instância.

| Métrica | ACI 1 vCPU/1,5 GB | ACI 2 vCPU/4 GB | ACI 4 vCPU/8 GB |
|---|---|---|---|
| CPU 1 thread (ev/s) | 1 120 ± 27,60 (3) | 1 325 ± 9,13 (3) | 1 276 ± 63,86 (3) |
| CPU 2 threads (ev/s) | — | 1 368 ± 20,88 (3) | — |
| CPU 4 threads (ev/s) | — | — | 2 804 ± 9,20 (3) |
| stress-ng cpu | 802,2 ± 46,49 (3) | 945,3 ± 5,26 (3) | 1 929 ± 11,11 (3) |
| STREAM leitura 1 thread (MB/s) | 14 210 ± 1 224 (3) | 15 296 ± 950,4 (3) | 13 566 ± 345,3 (3) |
| Leitura seq. (MiB/s) | 772,4 ± 16,17 (3) | 770,0 ± 31,79 (3) | 788,4 ± 0,935 (3) |
| IOPS escrita aleat. | 528,1 ± 16,78 (3) | 550,4 ± 1,73 (3) | 551,5 ± 1,72 (3) |

## Tabela 13 — Custo e desempenho por preço (ACI)

Preço de tabela em 2026-12-12 (Spain Central, Linux): 0,0466 USD/vCPU·h e 0,00511 USD/GB·h. Não são valores faturados.

| Tamanho | USD/h | Threads | sysbench CPU (ev/s) | ev/s por USD/h | STREAM MB/s por USD/h |
|---|---|---|---|---|---|
| 1 vCPU/1,5 GB | 0,0543 | 1 | 1 120 | 20 636 | 261 864 |
| 2 vCPU/4 GB | 0,1136 | 2 | 1 368 | 12 036 | 134 600 |
| 4 vCPU/8 GB | 0,2273 | 4 | 2 804 | 12 336 | 59 688 |

Não há custo por hora do portátil nem das VMs, por isso não se calcula preço/desempenho local.

## Tabela 14 — Comparação com a literatura

Síntese; detalhe, ligações e a dissertação de Louro em [validacao-cientifica.md](validacao-cientifica.md).

| Fonte | O que mediu | Resultado relevante | Este trabalho | Comparabilidade |
|---|---|---|---|---|
| Felter et al., ISPASS 2015 | Docker 1.0 e KVM, 2×Xeon E5-2665 | Docker ≈ nativo em CPU, STREAM e disco; KVM −2 % a −22 % em CPU | Docker ≈ nativo em CPU, STREAM e disco sem limites | Média (tendência) |
| GhatrehSamani et al., 2020 | Quota vs *pinning*, servidor de 112 threads | Containers pequenos com quota têm o maior overhead; o *pinning* reduz | Geekbench multi: quota 2226–2277, cpuset 3808–4024 | Média |
| Li et al., 2017 | VMware Workstation 12 e Docker, portátil com HDD | O overhead depende da tarefa | Idem | Muito baixa |
| Louro, UBI 2018 | Hyper-V e Docker Swarm, i7-7700 com HDD | Docker > Hyper-V nas quatro categorias | Parcialmente concordante | Baixa |

## Tabela 15 — Esperado e observado

| Observação | Expectativa | Classificação | Nota |
|---|---|---|---|
| CPU: Docker sem limites ≈ nativo | Sim | Coerente | |
| STREAM e disco: Docker sem limites ≈ nativo | Sim | Coerente | Diferenças dentro da variabilidade |
| `--cpus` limita o débito proporcionalmente | Sim | Coerente | 0,5–8 CPUs |
| Geekbench multi muito mais baixo com quota do que com cpuset | Possível | Plausível | Causa não demonstrada (sem `cpu.stat`) |
| Bridge custa alguns % a débitos altos | Sim | Coerente | Não detetável por Wi-Fi |
| VMware lê/escreve mais depressa que o nativo | Não | Anómalo / Inconclusivo | Localização do disco virtual não documentada; repetir |
| Proxmox escrita 502 ± 235 MiB/s | Não | Requer repetição | CV 46,7 % |
| Nativo anterior 2 threads 1855 ± 542 ev/s | Não | Anómalo | Frequência limitada no início da sessão; há nova medição |
| sysbench «memória» com 1 KiB | Não mede RAM | Inconclusivo como métrica de RAM | |
| ACI escrita muito mais lenta que o SSD local | Plausível | Inconclusivo quanto à causa | Uma instância; CV 49–99 % |
| ACI 2 vCPU ≈ 1 thread de 1 vCPU em 2 threads | Plausível se forem threads SMT | Plausível, não demonstrado | |
| GPU em container ≈ nativo | Sim | Coerente | |
| GPU sob stress de CPU com transferências mais lentas | Plausível | Plausível | |
| Vizinho ruidoso degrada CPU e rede da vítima | Sim | Coerente (CPU, rede) | Memória: CV 78 %, inconclusivo |

## Tabela 16 — Índices globais (nativo = 100)

Média geométrica de razões de desempenho (maior é melhor). Hierárquico, para não contar duas vezes métricas redundantes: CPU = G(1 thread, 2 ou N threads); CPU+memória = G(CPU, memória); armazenamento = G(débitos); global = G(CPU, memória, armazenamento), com pesos iguais. Latências e IOPS ficam de fora (redundantes com o débito) e a rede também (caminhos não equivalentes). «Só comparáveis» exclui métricas com CV > 20 % no ambiente ou na referência, o sysbench de 1 KiB como memória e o disco quando o dispositivo ou o caminho não é o mesmo (VMs e ACI).

No protocolo do projeto 1 a «memória» é o sysbench de 1 KiB (cache); na suite local é o STREAM. Os índices resumem estas cargas neste hardware: **não são uma classificação universal**.

| Protocolo | Ambiente | CPU | CPU+mem | Armaz. | Global | Global só comparáveis |
|---|---|---|---|---|---|---|
| projeto1 | Docker 2 CPU/4 GB | 100,0 | 100,9 | 100,8 | 100,9 | 100,4 |
| projeto1 | Proxmox | 95,4 | 90,3 | 81,6 | 87,3 | 95,4 |
| projeto1 | VMware | 91,5 | 91,2 | 189,8 | 116,4 | 91,5 |
| projeto1 | ACI 2 vCPU/4 GB | 54,7 | 66,1 | 26,6 | 48,8 | 54,7 |
| local | Docker (suite local) | 99,1 | 99,5 | 100,1 | 99,7 | 99,7 |
| local | Docker volume (suite local) | 99,7 | 99,8 | 100,1 | 99,9 | 99,9 |
| local | Docker bind (suite local) | 99,3 | 99,5 | 100,2 | 99,7 | 99,7 |

Para as VMs e o ACI, «só comparáveis» reduz-se à CPU, e mesmo essa razão mistura o hardware virtual ou físico atribuído com o custo da virtualização.
