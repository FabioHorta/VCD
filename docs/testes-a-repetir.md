# Testes a repetir


A campanha recomendada, com escritas limitadas, está em [campanha-d.md](campanha-d.md).
Nada disto foi executado na auditoria: as medições abaixo estão **em falta**. Por ordem de prioridade.

## Antes de qualquer repetição

```bash
cd VCD
scripts/build_push.sh                     # reconstrói a imagem local com o bench.sh corrigido (não publica nada)
powerprofilesctl set performance          # portátil à corrente, bateria >= 80 %, outras aplicações fechadas
```

Cada execução cria uma pasta nova em `results/`; não apagar as antigas. No fim:

```bash
python3 scripts/analise.py && python3 -m unittest discover -s tests
```

## 1. Disco das VMs (resultado inconclusivo do VMware e instável do Proxmox)

Dentro de **cada** VM, com o repositório copiado para lá (e `sysbench fio jq` instalados):

```bash
TESTS=p1 REPS=10 P1_DISK_DURATION=60 P1_PAUSE=5 P1_TESTS="disco_leitura disco_escrita" \
  LABEL=p1-vmware FIO_DIR="$HOME" bash bench/bench.sh | tee p1-vmware-disco.log     # no Proxmox: LABEL=p1-proxmox
```

Registar também, **no anfitrião**: em que disco físico está o ficheiro do disco virtual (`.vmdk`, `.qcow2`, LV), o
controlador virtual (SCSI, SATA, NVMe), o modo de cache (Proxmox: `qm config <id>`) e o formato. Sem isto o resultado
continua a não ser interpretável. Guardar os logs em `results/projeto1-vm/<data>/` (entram em
`estatisticas.csv`; as tabelas continuam a usar `vm_project1.csv` até serem atualizadas em `scripts/analise.py`).

## 2. Perfil de armazenamento (nativo, depois em VM)

```bash
sudo apt install -y fio iozone3 jq
TAMANHO=16G REPS=5 FERRAMENTA=ambas LABEL=nativo scripts/storage_suite.sh          # ~2-3 h
```

Usar `TAMANHO` pelo menos igual ao dobro da RAM (64G no portátil) se se quiser medir o disco com cache; 16G chega para
os ensaios diretos. O ficheiro é criado num diretório temporário e apagado no fim.

## 3. CPU e memória em condições iguais (nativo vs. container)

```bash
P1_CONFIGS="nativo-limitado docker-2cpu-4g nativo-cpuset docker-cpuset" P1_DURATION=600 REPS=5 scripts/p1_suite.sh   # ~11 h
P1_DURATION=60 P1_CONFIGS="nativo-limitado docker-2cpu-4g nativo-cpuset docker-cpuset" scripts/p1_suite.sh           # versão curta, ~1h15
```

Para separar o efeito do tempo, repetir noutro dia e alternar a ordem das configurações.

## 4. Geekbench: quota contra cpuset

A causa da diferença (2243 contra 3946) não está demonstrada. Repetir `scripts/geekbench.sh` com as quatro
configurações na mesma sessão e registar o `cpu.stat` do cgroup do container (`nr_throttled`, `throttled_usec`) antes e
depois da execução com `--cpus=2`. **Atenção:** o Geekbench gratuito publica os resultados na internet.

## 5. Azure (gasta crédito: só com autorização de quem paga)

O ACI usa a imagem publicada `1.1`, anterior às correções. Para medir com o `bench.sh` atual é preciso publicar uma
imagem nova, decisão do grupo:

```bash
docker login
DOCKERHUB_USER=<user> HUB_TAG=1.2 scripts/build_push.sh                          # PUBLICA no Docker Hub
for i in 1 2 3 4 5; do                                                            # 5 instâncias independentes, ~0,17 USD cada
  DOCKERHUB_USER=<user> HUB_TAG=1.2 REPS=3 cloud/azure_aci.sh
done
az group delete -n vcd-rg -y
```

Os logs passam a registar quotas, cpuset, irmãs SMT visíveis e `cpu.stat`. Correr um tamanho de cada vez (na campanha
original, 1 vCPU, 2 vCPU e os testes do projeto 1 correram em simultâneo). A análise usa só a execução mais recente
nas tabelas; a variação entre instâncias tem de ser comparada em `results/consolidado/estatisticas.csv`.

## 6. Menores

| O quê | Porquê | Comando |
|---|---|---|
| Carga térmica | a frequência foi lida depois da carga | `scripts/stress_suite.sh thermal` |
| Sob carga de GPU, com telemetria | a causa da descida da CPU é hipótese | `scripts/stress_suite.sh underload` |
| Densidade e escalabilidade | uma só execução | repetir 3 vezes `scripts/stress_suite.sh density` e `scripts/local_suite.sh stress-scale` |
| Isolamento, memória | CV de 78 % | `scripts/stress_suite.sh isolation` |
| Wi-Fi | diferenças dentro do ruído | `UDP_BW=10M scripts/net_lan.sh cliente <IP>`, com mais repetições (`REPS=10`) ou por cabo |
| IOzone e rede como na dissertação | só se se quiser comparar diretamente | ver [validacao-cientifica.md](validacao-cientifica.md) |
