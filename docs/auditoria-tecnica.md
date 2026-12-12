# Auditoria técnica, científica e metodológica

Commit analisado: `7251b510bc81a311954b5eddcde459d723bce8ac` (`main`). Correções no ramo `auditoria/rigor-cientifico`.
Data: 12/12/2026. Nenhum ficheiro de medições ou log existente foi alterado; nenhum benchmark foi repetido para
substituir resultados; nada foi executado no Azure.

## Apreciação geral

As medições do container face ao nativo são reprodutíveis: **todas as médias dos `summary.csv` coincidem com o
recálculo a partir dos logs**, e a conclusão principal (container sem limites ≈ nativo) sustenta-se. Os problemas estavam
sobretudo na **interpretação**: várias afirmações causais sem medição, comparações entre condições diferentes tratadas
como equivalentes e alguns números ou descrições errados.

## Problemas encontrados

### Gravidade alta (afetam conclusões)

| # | Problema | Impacto | Correção |
|---|---|---|---|
| A1 | «Todos com 2 CPUs e 4 GB»: o nativo não tinha limites | a base de comparação não é igual | texto corrigido; configurações controladas acrescentadas (por medir) |
| A2 | Disco do VMware «lido da cache do host», sem saber onde estava o disco virtual | causa não demonstrada | passa a inconclusivo |
| A3 | ACI: «2 vCPU são as duas threads SMT do mesmo núcleo» e «disco remoto» como factos | hipóteses apresentadas como factos | reescrito como hipótese |
| A4 | `sysbench memory` com 1 KiB apresentado como memória | mede cache, não RAM | rotulado; teste mantido |
| A5 | «16 GB de memória em uso» no teste sob carga; `--vm-bytes` é o total: foram 4 GB | descrição falsa da carga | corrigido no texto e no `carga.sh` |
| A6 | Frequência do teste térmico lida depois de parar a carga | conclusão sobre a frequência inválida | código corrigido; texto retirado |
| A7 | «A GPU não usa núcleos CPU»: o clpeak usa cerca de um | premissa falsa na explicação térmica | corrigido; potência fica como hipótese |
| A8 | «O sock confirma o efeito da bridge»: o sock usa loopback dentro do container | causa errada | frase retirada |
| A9 | «Confirmam as conclusões de Louro» nas quatro categorias | não se verifica em ficheiros nem no Geekbench | «concordam em parte» |
| A10 | «Disco ACI 10–100× mais lento»: a leitura sequencial é 1,3× | exagero | separado por operação |

### Gravidade média (dados, código, segurança)

| # | Problema | Impacto | Correção |
|---|---|---|---|
| M1 | Com `THREADS=1`, o mesmo teste corria duas vezes por repetição (ACI 1 vCPU: n = 6 em vez de 3) | n inflacionado; médias quase iguais | `bench.sh` corrigido; `summarize.py` agrega por repetição |
| M2 | Métricas em falta desenhadas como zero nas figuras | zero falso | passam a não ser desenhadas |
| M3 | Painel aceitava POST de outros sites (CSRF) e lançava containers | qualquer página aberta no browser podia lançar cargas | valida `Content-Type`, `Origin` e `Host` |
| M4 | Ficheiros temporários do fio com nomes fixos | colisões; podiam sobrepor um ficheiro existente | `mktemp` e limpeza em interrupções |
| M5 | Erros do fio escondidos (`2>/dev/null`) | falhas silenciosas | mostrados no log |
| M6 | Sem validação de `REPS`, `DURATION`, `THREADS` | execuções vazias ou inválidas | recusadas |
| M7 | Scripts do ACI sem tempo limite nem deteção de `Failed`; falha a apagar silenciosa | custos sem controlo | tempo limite (6 h) e avisos |
| M8 | Preços do ACI cerca de 4 % acima da tabela atual | custos ligeiramente sobrestimados | atualizados (os `costs.csv` antigos mantêm-se) |
| M9 | `local_suite.sh stress-scale` aceitava containers sem resultado | agregado subestimado sem aviso | passa a falhar |
| M10 | Logs sem cpuset, afinidade, governor, `cpu.stat` | causas não verificáveis | passam a ser registados |
| M11 | Dados brutos do nativo do projeto 1 fora do repositório | não verificável | acrescentados em `results/projeto1-anterior/` |

### Gravidade baixa (texto)

- Dockerfile descrito com «cinco instruções» (são nove).
- Carga de fundo «0,5–3,8 % de um núcleo»: as médias são 0,8–4 %, com picos muito superiores.
- «99,6–100 % do nativo em CPU»: com 1 thread vai até 98,6 %.
- GPU «diferenças abaixo de 0,1 %»: só no cálculo e memória; transferências até 4 %.
- Afirmações sem medição: «a VM demorava dezenas de segundos a arrancar», «o resto do sistema não é afetado», «um
  container com 512 usa tudo», «900× mais memória».
- «Uma VM tem núcleos virtuais próprios» (os vCPU são threads do host).
- ACI «uma aplicação com duas threads corre quase tão depressa em 1 vCPU» (82 %, instâncias diferentes).

## Alterações ao projeto

| Ficheiros | Alteração |
|---|---|
| `bench/bench.sh`, `scripts/{carga,comum,bgload,local_suite,stress_suite,p1_suite}.sh`, `cloud/azure_comum.sh` | correções acima |
| `scripts/summarize.py`, `scripts/report_figs.py` | agregação, dados em falta, rótulos |
| `dashboard/server.py` | proteção dos POST |
| `scripts/analise.py`, `scripts/storage_suite.sh`, `tests/` | novos |
| `results/consolidado/`, `results/projeto1-anterior/` | novos (derivados e cópia dos dados brutos) |
| `report/main.tex`, `main.pdf`, `figs/vms.*`; `README.md`; `docs/`; `results/README.md` | interpretação corrigida |

**Compatibilidade:** o formato `RESULT,...` e os `summary.csv` mantêm-se. Os `summary.csv` antigos não foram
regenerados. A imagem publicada `vcd-bench:1.1` é anterior a estas correções; a imagem local tem de ser reconstruída
(`scripts/build_push.sh`).

## Testes executados

| Verificação | Resultado |
|---|---|
| `python3 -m unittest discover -s tests` | 25 testes, todos passam: duplicados, `THREADS=1`, dados em falta, unidades, n, argumentos, parser do IOzone, CSRF, espera do ACI com um `az` falso, integridade SHA-256, coerência dos ficheiros gerados |
| `bash -n` | sem erros |
| ShellCheck (`-S warning`) | só avisos já existentes (variáveis usadas por `source`) |
| `bench.sh` novo num container (`cpu,p1,mem,ram,fileio`, 1 s) | corre; sem duplicados; STREAM vazio a 1 s e preenchido a 5 s |
| `storage_suite.sh` com fio e IOzone (ficheiro de 16 MB) | corre e limpa o diretório temporário |
| Relatório | compila sem erros, 8 páginas |

**Não testados:** as alterações em `cloud/*.sh` contra o Azure real (só a espera, com um `az` falso), `stress_suite.sh`, `local_suite.sh`, `p1_suite.sh`
(incluindo as configurações novas), `bgload.sh` e `comum.sh` numa execução completa.

## Resultados

- **Coerentes:** container sem limites ≈ nativo (CPU, STREAM, disco, GPU); limites de `--cpus`, memória, PIDs e I/O
  respeitados; degradação com vizinho ruidoso (CPU e rede).
- **Suspeitos ou inconclusivos:** disco do VMware; escrita do Proxmox (CV 47 %); nativo anterior a 2 threads; «memória»
  por sysbench; disco e escala do ACI; memória da vítima no isolamento (CV 78 %).
- **A repetir:** ver [testes-a-repetir.md](testes-a-repetir.md).
- **Literatura e dissertação:** ver [validacao-cientifica.md](validacao-cientifica.md).
- **Tabelas:** ver [comparacao-resultados.md](comparacao-resultados.md).

## Perguntas prováveis na defesa

**Porque é que o container é «igual» ao nativo?** São processos do mesmo kernel; os cgroups contabilizam e limitam, não
emulam. Medimos diferenças de 1–2 %, dentro da variabilidade. Isso não é um teste formal de equivalência.

**O Docker chegou a ser mais rápido que o nativo?** Há médias ligeiramente acima (memória +1,9 %, escrita +1,6 %),
menores do que a variação entre repetições ou entre dias. Não se conclui que seja mais rápido.

**As VMs perdem 5–15 % por causa da virtualização?** É o que se mediu face ao nativo atual, mas as VMs são de outra data
e não foram remedidas. É indicativo.

**Porque lê o VMware a 1,5 GB/s?** Não sabemos. Não registámos onde estava o disco virtual nem a cache do anfitrião.

**O `--cpus=2` é o mesmo que ter 2 CPUs?** Não: é uma quota de tempo que pode ser gasta em quaisquer núcleos. O cpuset
fixa-os. No Geekbench multi-core a diferença foi de 2243 para 3946; o *throttling* é a explicação provável, não medida.

**O vosso teste de memória mede a RAM?** O sysbench não (cabe na cache). O STREAM do stress-ng aproxima-se (≈65 GB/s).

**Porque é o ACI tão lento a escrever?** Não determinámos. Pode ser armazenamento remoto ou um limite da plataforma.

**2 vCPU no ACI é um núcleo?** Os números são compatíveis (1,03× com 2 threads), mas o ACI não expõe a topologia.

**Porque não se comparam os vossos valores de disco com os de Louro ou de outros grupos?** `iozone -t 2` usa ficheiros
de 512 kB e mede a cache; nós usamos `O_DIRECT`.

**Como sabem que não alteraram os resultados?** Há somas SHA-256 de todos os ficheiros originais em
`results/consolidado/` e um teste que as verifica; as estatísticas são regeneradas por um único script.
