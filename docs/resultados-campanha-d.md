# Resultados da campanha D

Executada em 13/12/2026 (03:18 às 06:17), `IOZONE64=1`, kernel 7.0.0-44, 368 GiB escritos. Dados em
`results/validacao/campanha_d/`; números reproduzíveis com `scripts/analise_campanha.py`.

## Validade

| Ocorrência | Tratamento |
|---|---|
| Energia, `power-saver`, volta 3: CPU a 4,8 GHz a meio da medição, com o perfil registado em `quiet` (causa não apurada) | excluída (n = 2) |
| Docker 16 GiB, voltas 2 e 4: leitura «quente» veio do disco. São as voltas em que o Docker correu logo após o IOzone, que deixara 16 GiB na cache (explicação provável; defeito do desenho) | excluídas (n = 3) |
| Atualizações automáticas (06:10–06:14), com kernel novo | excluídas as leituras IOzone 64 GiB afetadas (direto n = 2, buffered n = 1) |
| RAM com 2 instâncias: 94–95 °C e throttling térmico | afeta de forma semelhante as quatro configurações; valores obtidos no limite térmico |
| Linha «ERRO: orçamento» das 13:17 em `progresso.log`, depois de «Feito» | escrita por um teste unitário (já corrigido); não é da campanha |
| Tentativas de energia interrompidas | guardadas em `energia-incompleto-*`, não usadas |

Na etapa de CPU: perfil `performance`, até 93 °C, throttling térmico residual. A quota travou o processo nas
duas configurações limitadas (`cpu.stat`), como esperado.

## CPU e memória (n = 5, 60 s)

| Configuração | 1 thread (ev/s) | 2 threads (ev/s) | Memória (MiB/s) |
|---|---|---|---|
| nativo, quota | 1490,7 | 2978,9 | 9619 |
| Docker, quota | 1489,1 | 2981,3 | 10131 |
| nativo, afinidade | 1490,9 | 2985,5 | 9968 |
| Docker, afinidade | 1492,5 | 2983,1 | 9942 |

- CPU: Docker contra nativo e quota contra afinidade diferem no máximo 0,23 %. Alguns intervalos excluem zero,
  mas a diferença não tem significado prático.
- Memória: diferenças até 5,3 %, sem padrão consistente entre os dois pares; o teste cabe na cache do CPU.
- STREAM: leitura ~31,3 GB/s e escrita ~20,8 GB/s com 2 instâncias; configurações dentro de 1,2 %.

### 60 s contra os 600 s históricos (`docker-2cpu-4g`)

| Métrica | 600 s | 60 s | Diferença | IC 95 % (Welch) |
|---|---|---|---|---|
| 1 thread | 1488,6 | 1489,1 | +0,04 % | −0,13 a +0,21 % |
| 2 threads | 2978,3 | 2981,3 | +0,10 % | −0,03 a +0,23 % |
| memória | 9762 | 10131 | +3,8 % | −0,9 a +8,4 % |

Não há diferença detetável; não é necessário repetir com 600 s.

## Perfil de energia e o nativo do projeto 1

| | 1 thread | 2 threads |
|---|---|---|
| `power-saver` (n = 2) | 775,0 | 1550,0 |
| `performance` (n = 3) | 1482,2 | 2973,1 |
| nativo do projeto 1 | 775,1 (cinco valores entre 774 e 776) | 1545, 1546, 1542, 1846, 2795 |

O nativo do projeto 1 coincide com o `power-saver` de hoje em 1 thread e nas três primeiras repetições de 2
threads; depois sobe, como se o estado de energia tivesse mudado. Isto sustenta fortemente que foi medido em
poupança de energia. **Não o prova**: o perfil não foi registado na altura. A vantagem das VMs sobre o nativo no
projeto 1 não deve ser apresentada como efeito da virtualização. Contra o nativo com quota de hoje, o Proxmox fica
−4,7 % (1 e 2 threads) e o VMware −7,3 % e −9,8 %, com a ressalva de serem sessões e condições diferentes.

## Disco: Docker contra nativo (16 GiB, MiB/s)

| Ensaio | Nativo | Docker |
|---|---|---|
| leitura seq. direta, fila 32 | 1015 | 1014 |
| leitura seq. direta, fila 1 | 698 | 700 |
| leitura aleatória direta 4 KiB, fila 32 | 226 | 226 |
| escrita seq. direta, fila 1 | 789 | 790 |
| escrita seq. direta, fila 32 | 721 | 873 (IC inclui zero) |
| escrita aleatória direta 4 KiB, fila 1 | 49,4 | 48,7 (−1,5 %) |
| escrita com `fdatasync` 1 MiB | 450 | 506 (IC inclui zero) |

Só a escrita aleatória com fila 1 tem diferença cujo intervalo exclui zero, e é de 1,5 %. Com cerca de 15
comparações, uma assim pode surgir por acaso. As escritas buffered e a de fila 32 têm CV alto (até 30 %) e não
permitem detetar diferenças pequenas.

## Influência da cache

| Leitura sequencial buffered | Fria | Segunda passagem |
|---|---|---|
| 16 GiB (menor do que a RAM) | 1014 | 12 701 (12,5 vezes) |
| 64 GiB (mais do dobro da RAM) | 1016 | 1019 (sem ganho) |

## fio contra IOzone

| Ensaio (2 GiB salvo indicação, MiB/s) | fio | IOzone |
|---|---|---|
| leitura fria, 16 GiB | 1014 | 1016 |
| leitura direta seq. | 794 | 739 |
| escrita direta seq. (reescrita) | 746 | 728 |
| leitura direta aleatória | 795 | 777 |
| escrita direta aleatória | 674 | 764 |
| leitura com cache | 12 580 | 10 882 |
| reescrita com cache | 804 | 749 |
| escrita aleatória com cache | 641 (CV 40 %) | 836 |

A ler do disco e na reescrita sequencial diferem até 7 %. Afastam-se mais na escrita aleatória (13 % direta, 30 % com
cache) e nas leituras servidas pela cache (até 13 %).

## Escrita sustentada

A criação dos ficheiros deu 452 a 495 MiB/s (16 e 64 GiB), contra cerca de 790 MiB/s nas escritas de 2 GiB.
Há uma medição por ficheiro. O esgotamento da cache SLC do SSD é uma hipótese, não verificada.

## Ainda em falta

- Geekbench (opcional; publica os resultados online).
- SMART do SSD (exige `sudo`).
- IOzone a 64 GiB ficou com poucas repetições válidas; o fio (n = 5) cobre a conclusão sobre a cache.
- O relatório (`report/`) ainda não inclui estes resultados.
