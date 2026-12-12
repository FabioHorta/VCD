# Campanha D: validação com escritas limitadas

Estado em 12/12/2026: preparada e ensaiada com ficheiros de dezenas de MiB. **A campanha completa não foi executada.**

```bash
scripts/campanha_d.sh
```

`PLANO=1 scripts/campanha_d.sh` mostra cada teste com volumes e duração sem escrever nada.

## SSD

| Campo | Valor | Origem |
|---|---|---|
| Modelo reportado | SanDisk «Extreme 55AE» (USB 0781:55ae) | `lsusb`, `/sys` |
| Modelo comercial | provavelmente SDSSDE61-2T00 (Extreme Portable V2) | inferido do identificador USB, não confirmado |
| Firmware | 3008 (revisão comunicada por USB; a do disco interno é desconhecida) | `/sys` |
| Capacidade | 2 000,4 GB | `/sys/block` |
| Interface | USB 3.2 a 10 Gbit/s, controlador `uas` | `/sys` |
| TBW | **não encontrado** em fontes do fabricante | página do produto e ficha técnica |
| Escritas acumuladas | ≥ 7,56 TiB neste sistema de ficheiros | `/sys/fs/ext4/sda3/lifetime_write_kbytes` |
| Erros do sistema de ficheiros | 0 | `/sys/fs/ext4/sda3/errors_count` |
| SMART, desgaste, temperatura, erros de integridade do SSD | **não lidos** (exigem `sudo`; o SSD não expõe sensor) | — |

Um revendedor indica 1 200 TBW ([portablessds.com](https://portablessds.com/products/sandisk-extreme-portable-2tb)); não é fonte
oficial e a mesma página contradiz o fabricante na garantia. As escritas do `ext4` contam só esta partição e não são
escritas na NAND.

Para ler o SMART (a ponte USB pode não o permitir):
`sudo apt install smartmontools && sudo smartctl -x -d sat /dev/sda`

## Porque é que os ensaios curtos escreveram tanto

Medido: 15,2 GiB (ensaio curto do projeto 1) e 108,8 GiB (ensaios local, stress e campanha em miniatura).

- Os ensaios de escrita do fio eram `time_based`: escreviam durante duração + rampa à velocidade do disco,
  qualquer que fosse o tamanho do ficheiro. Na miniatura (2 s + 5 s) isso deu cerca de 28 GiB por execução, em
  três execuções (estimativa a partir dos débitos registados: ~83 GiB).
- O restante vem dos ensaios local (ficheiros de 1 GiB, escrita durante 5 s) e do `stress-ng --hdd`; não foi
  medido em separado.
- Projeto 1: 4 configurações × (128 MiB + 5 s a ~750 MiB/s) ≈ 15,1 GiB, coincide com o medido.

## Testes (5 repetições salvo indicação)

Os volumes de escrita são os pedidos aos programas; os de leitura em ensaios temporizados são estimativas.

| Teste | Configuração | n | min | Leitura GiB | Escrita GiB | Objetivo | Porque entra |
|---|---|---|---|---|---|---|---|
| Perfil de energia | sysbench, 1 e 2 threads, 30 s, power-saver e performance | 3 | 7 | 0 | ~0 | efeito do perfil | a causa no projeto 1 ficou por demonstrar |
| CPU e memória | sysbench 1 e 2 threads e memória, 60 s; 4 configurações | 5 | 68 | 0 | 2,5 | quota contra afinidade | comparação com o projeto 1 |
| RAM (STREAM) | stress-ng, 1 e 2 instâncias, 20 s; 4 configurações | 5 | 16 | 0 | 0 | débito da RAM | o teste de memória do projeto 1 cabe na cache |
| Preparação | fio 16 GiB nativo e Docker, IOzone 16 GiB, fio 2 e 64 GiB | 1 | 3 | 0 | 114 | criar os ficheiros; escrita sustentada | feitos uma vez e reutilizados |
| Leitura direta 16 GiB | nativo e Docker; seq. 1 MiB e aleat. 4 KiB; filas 1 e 32 | 5 | 17 | 502 | 0 | desempenho do disco | Docker contra nativo |
| Leitura com cache 16 GiB | nativo e Docker; fria, segunda passagem, aleatória | 5 | 9 | 167 | 0 | influência da cache | ficheiro menor do que a RAM |
| Escrita direta 16 GiB | 2 GiB seq. (filas 1, 32); 0,25 e 1 GiB aleat. | 5 | 4 | 0 | 52,5 | escrita sem cache | direto contra buffered |
| Escrita com cache 16 GiB | 2 GiB seq. e 0,25 GiB aleat., com `end_fsync` | 5 | 1 | 0 | 22,5 | escrita com cache | direto contra buffered |
| Escrita persistente | `fdatasync`: 1 GiB (1 MiB) e 64 MiB (4 KiB) | 5 | 2 | 0 | 10,6 | custo de persistir | relevante para bases de dados |
| IOzone leitura 16 GiB | direto e buffered, leitura e releitura | 5 | 6 | 320 | 0 | fio contra IOzone | ficheiro lido do disco |
| fio contra IOzone 2 GiB | 1 MiB, síncrono, fila 1, direto e buffered | 5 | 6 | 100 | 100 | fio contra IOzone | parâmetros iguais nos dois |
| Leitura 64 GiB | nativo; direta, fria, segunda passagem, aleatória | 5 | 23 | 894 | 0 | influência da cache | ficheiro com mais do dobro da RAM |
| **Total** | | | **~2 h 45** | **~1 980** | **302** | | |

Com arrefecimentos, contar com 3 a 3 h 30. O Geekbench fica de fora (`scripts/validacao_final.sh geekbench`; a
versão gratuita publica os resultados online).

## Comparação das opções

| Opção | Conteúdo | Duração estimada | Escrita estimada |
|---|---|---|---|
| A | tudo, 16 e 64 GiB por tempo | 6 h a 6 h 30 | ~3 TiB |
| B | A sem 64 GiB | ~5 h | ~1,7 TiB |
| C | energia, CPU/memória (120 s) e Geekbench | ~3 h 30 | ~2,5 GiB |
| **D** | esta | 3 h a 3 h 30 | **302 GiB** |
| D + `IOZONE64=1` | D com IOzone a 64 GiB | ~3 h 45 | 366 GiB |

## Escritas: pedidas, observadas, NAND

- **Pedidas**: `--io_size` do fio e tamanho dos ficheiros (tabela acima).
- **Observadas**: `*_disco_escrito_MiB`, de `/proc/diskstats`, por operação; incluem a atividade do sistema.
  No ensaio em miniatura coincidiram com as pedidas.
- **NAND**: não mensuráveis neste SSD sem atributos SMART do fabricante.

## Salvaguarda

Limite de 500 GiB com 25 GiB de margem (o script pára aos 475). Antes de cada operação verifica se cabe o
planeado mais 10 %; durante a operação lê o disco a cada segundo e interrompe-a no limite, ou se uma operação de
disco escrever muito mais do que o previsto. O contador persiste entre relançamentos.

## Compromissos científicos

- As escritas repetidas têm 2 GiB: medem débito de curta duração. A escrita sustentada só tem n = 1 (preparação,
  com registo por segundo no nativo).
- As escritas repetidas são reescritas de um ficheiro existente, sem alocação de blocos novos.
- CPU e memória com 60 s em vez dos 600 s do projeto 1. Ponte: o `docker-2cpu-4g` histórico usa a mesma
  configuração; se a média diferir mais de 3 %, repetir essa configuração com `P1_DURATION=600`.
- IOzone só com escrita, leitura e acesso aleatório (`-i 0 1 2`); as restantes operações ficam por medir e não há
  IOzone no Docker.
- O IOzone escreve um padrão constante e o fio dados aleatórios.
- Não foram executados a etapa de energia nem os ficheiros com o tamanho real.
