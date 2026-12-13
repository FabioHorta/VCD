# Alterações ao relatório

Pela ordem das secções da versão atual do grupo. Esta lista substitui os blocos enviados antes.
As figuras estão em `results/validacao/figs/` (copiar os PDF para a pasta `figs/` do LaTeX).
Os números saem de `scripts/analise_extra.py` e `scripts/analise_campanha.py`.

Se houver limite de páginas, as figuras essenciais são `iozone_ops`, `migracao` e `vm_aninhada`; `ram_nucleos`,
`energia` e `cache` podem ficar só em texto.

---

## Resumo (acrescentar no fim)

```latex
Acrescentámos uma campanha de validação com as operações do IOzone, núcleos de
memória, Docker dentro de uma VM e migração de um serviço num Docker Swarm de dois
nós virtuais.
```

## II.C — Trabalhos relacionados (substituir as duas últimas frases)

Sai: «A escolha de sysbench e fio preserva … A alta disponibilidade e a migração entre nós ficaram fora do
âmbito deste projeto.»

```latex
A série principal usa sysbench e fio, para manter a ligação ao projeto 1. Numa
campanha de validação aproximámos os ensaios de [5]: executámos as nove operações
do IOzone, medimos a memória com núcleos do tipo Copy, Scale, Add e Triad, corremos
Docker dentro de uma VM e medimos a migração de um serviço num Docker Swarm. A alta
disponibilidade sobre hardware físico ficou fora do âmbito.
```

## II — subsecções novas (depois de «A. Containers e Docker»)

```latex
\subsection{Hipervisores}
Um hipervisor de tipo~1 executa diretamente sobre o hardware, enquanto um de tipo~2
executa sobre um sistema operativo anfitrião, o que acrescenta uma camada entre o
hardware e a máquina virtual [5, cap.~2]. Na classificação apresentada em [5], o
Hyper-V, o KVM e o Proxmox VE são de tipo~1 e o VMware Workstation, o VirtualBox e
o QEMU de tipo~2. Em qualquer dos casos, cada máquina virtual executa o seu próprio
kernel. Nos nossos ensaios de virtualização aninhada usámos QEMU com aceleração KVM.

\subsection{Segurança}
A diferença de arquitetura tem consequências no isolamento [5, sec.~2.9]. Os
containers partilham o kernel do anfitrião, pelo que uma falha do kernel, por
exemplo na pilha de rede, pode afetar todos os containers. Numa máquina virtual, a
falha do kernel convidado fica confinada a essa máquina, embora uma vulnerabilidade
no hipervisor ou nos seus controladores possa afetar o anfitrião. Ambas as
abordagens permitem limitar recursos para conter ataques de exaustão. O acesso ao
grupo \texttt{docker} deve ficar reservado a utilizadores de confiança [9]. Não
realizámos ensaios de segurança.
```

## III.F — correção

«16 GB de memória em uso» → **«4 GB de memória em uso»**.

## III — subsecção nova (no fim da metodologia)

```latex
\subsection{Campanha de validação}
Repetimos ensaios no mesmo portátil, com perfil \emph{performance}. CPU e memória
correram 60~s (5 repetições) em quatro configurações: nativo e container, cada um
com quota de 2~CPUs ou com afinidade a dois núcleos. O disco foi medido com fio em
ficheiros de 16~GiB (nativo e Docker) e 64~GiB (nativo), com acesso direto e com
\emph{page cache}; a leitura fria foi confirmada pelos bytes lidos do dispositivo.

Executámos as nove operações do IOzone com dois processos de 256~MiB cada e registos
de 1~MiB (5 repetições), no nativo, em Docker e no ACI com 2~vCPU e 4~GB. O comando
indicado em [5], \texttt{iozone -t 2}, usa por omissão ficheiros de 512~KiB, que
ficam em cache. Em vez do RAMspeed usámos um programa próprio com os núcleos Copy,
Scale, Add e Triad em inteiros e em vírgula flutuante, com 2 threads; os valores não
são comparáveis com os do RAMspeed ou do STREAM originais.

Para a virtualização aninhada e a migração criámos duas máquinas virtuais QEMU/KVM
(2~vCPU, 4~GB, Ubuntu 26.04) no mesmo portátil. Excluímos da análise as medições
perturbadas por atualizações automáticas, variação de frequência ou cache não
controlada, mantidas nos registos.
```

## Tabela II — legenda (acrescentar)

```latex
Mem.: escrita sysbench com blocos de 1~KiB, que mede sobretudo a cache do processador.
```

## V.A — substituir o parágrafo «Efeito do perfil energético»

```latex
\textbf{Efeito do perfil energético.} Com uma thread, a média nativa passou de 775
para 1489 eventos/s (+92,2\%). Face à referência original, o Proxmox e o VMware
apresentavam vantagens aparentes de 83,3\% e 78,3\%; face à nova referência, ficaram
4,6\% e 7,2\% abaixo (com duas threads, 4,6\% e 9,8\%). Num ensaio posterior no mesmo
portátil obtivemos 775,0 eventos/s em poupança de energia e 1482 em desempenho, o
que reproduz o valor original. Com duas threads, as três primeiras repetições
originais (1542 a 1546) também coincidem com a poupança de energia (1550). Isto
indica fortemente que o perfil explica a diferença, embora não tenha ficado
registado nos dados originais.

\begin{figure}[t]
\centering\includegraphics[width=\columnwidth]{figs/energia.pdf}
\caption{Sysbench CPU por perfil de energia e nativo do projeto 1 (mediana; as
barras vão do mínimo ao máximo).}
\end{figure}
```

## V.B — CPU com Geekbench (acrescentar)

```latex
\begin{table}[t]
\centering
\caption{Geekbench 6: subpontuações de inteiros e vírgula flutuante (média de 3 rep.)}
\begin{tabular}{lrrrr}
\toprule
 & \multicolumn{2}{c}{1 núcleo} & \multicolumn{2}{c}{Vários núcleos}\\
Ambiente & Int. & V.F. & Int. & V.F.\\
\midrule
Nativo & 2259 & 2350 & 12\,188 & 14\,154\\
Container & 2279 & 2325 & 12\,005 & 14\,142\\
\texttt{--cpus=2} & 2277 & 2417 & 2310 & 2124\\
\texttt{--cpuset-cpus} (2) & 2142 & 2333 & 3773 & 4294\\
\bottomrule
\end{tabular}
\end{table}

A vantagem da afinidade sobre a quota observada no Geekbench não apareceu no
sysbench com 1 e 2 threads.
```

## V — subsecção nova (depois de «B. CPU com Geekbench 6»)

```latex
\subsection{Quota, afinidade e memória}
Com os mesmos limites, container e nativo diferiram no máximo 0,23\% em CPU (1489 a
1493 eventos/s com uma thread e 2979 a 2986 com duas). A escolha entre quota e
afinidade não teve efeito relevante, e os valores a 60~s não diferiram de forma
detetável dos obtidos a 600~s. No teste STREAM com 2 instâncias, a leitura rondou
31,3~GB/s e a escrita 20,8~GB/s, com as quatro configurações dentro de 1,2\%; estes
valores não são comparáveis com os 65~GB/s obtidos com 22 threads.

Nos núcleos Copy, Scale, Add e Triad (Fig.~\ref{fig:ram}), o container diferiu no
máximo 2\% do nativo. No ACI, os débitos ficaram 8 a 10\% abaixo do portátil em Copy
e Scale e 20 a 24\% abaixo em Add e Triad. Trata-se de processadores diferentes,
pelo que a diferença não mede o custo do serviço.

\begin{figure}[t]
\centering\includegraphics[width=\columnwidth]{figs/ram_nucleos.pdf}
\caption{Débito de memória com 2 threads (média de 5 rep., IC 95\%).}
\label{fig:ram}
\end{figure}
```

## V — depois de «C. Configurações Docker: disco e rede»

```latex
\subsection{Cache, IOzone e disco}
\textbf{Influência da cache.} Com fio, container e nativo coincidiram nas leituras
diretas sequenciais de 16~GiB (1015 contra 1014~MiB/s com fila 32). Reler um
ficheiro de 16~GiB, menor do que a RAM, foi 12,5 vezes mais rápido (1014 para
12\,701~MiB/s). Com 64~GiB não houve ganho (1016 para 1019~MiB/s). Ensaios com
ficheiros pequenos medem sobretudo a memória.

\textbf{Operações do IOzone.} Com acesso direto, as nove operações diferiram no
máximo 1\% entre nativo e Docker (Fig.~\ref{fig:iozone}). Com \emph{page cache}, a
diferença ficou abaixo de 4\%, exceto na leitura inversa (+6\%) e na leitura com
saltos (−8\%), que tiveram maior dispersão. No ACI, as leituras diretas atingiram
1289 a 1348~MiB/s (991 a 1000 no portátil), mas as escritas diretas ficaram em 72 a
83~MiB/s (930 a 954 no portátil) e a carga mista em 387~MiB/s. O armazenamento do
serviço e o do portátil são diferentes, e não observámos o dispositivo físico do
ACI.

\textbf{fio e IOzone.} Na leitura fria de 16~GiB coincidiram (1014 e 1016~MiB/s). Nos
restantes acessos diretos sequenciais diferiram até 7\%. As diferenças foram maiores
nas escritas aleatórias (até 30\%) e nas leituras servidas pela cache (até 13\%).

\begin{figure}[t]
\centering\includegraphics[width=\columnwidth]{figs/iozone_ops.pdf}
\caption{Nove operações do IOzone (2 processos de 256~MiB; média de 5 rep., IC 95\%;
escala logarítmica).}
\label{fig:iozone}
\end{figure}

\begin{figure}[t]
\centering\includegraphics[width=\columnwidth]{figs/cache.pdf}
\caption{Leitura sequencial com \emph{page cache}: 1.ª e 2.ª passagem (fio, nativo).}
\end{figure}
```

## V.E — correção

«A ocupação de 16 GB de memória» → **«A ocupação de 4 GB de memória»**.

## V — duas subsecções novas (depois de «J. GPU em containers» ou antes de «K. Cloud e custos»)

```latex
\subsection{Docker dentro de uma máquina virtual}
Comparámos a VM em execução nativa, o Docker dentro da VM e o Docker no anfitrião,
todos com 2 CPUs e 4~GB (Fig.~\ref{fig:vm}). Em CPU as diferenças foram inferiores a
0,4\% e nos núcleos de memória a 1\%. Na VM, a memória medida com sysbench ficou cerca
de 14\% abaixo do Docker no anfitrião (IC 95\%: 4 a 24\%) e a leitura sequencial
direta cerca de 5\% abaixo. Dentro da VM, não detetámos diferenças entre o Docker e
a execução nativa nestes testes. No IOzone (3 repetições), a maioria dos acessos
diretos ficou dentro de 2\% entre ambos; várias medições com cache e as escritas
aleatórias diretas tiveram dispersão elevada ou diferenças que não sabemos explicar,
pelo que não tiramos conclusões sobre elas.

\begin{figure}[t]
\centering\includegraphics[width=\columnwidth]{figs/vm_aninhada.pdf}
\caption{VM e Docker dentro da VM em percentagem do Docker no anfitrião (média de
5 rep.).}
\label{fig:vm}
\end{figure}

\subsection{Migração no Docker Swarm}
Num Swarm de dois nós virtuais, colocámos em \emph{drain} o nó que alojava um serviço
e medimos o tempo até a nova tarefa ficar em execução no outro nó. Em 10 migrações, a
média foi de 3,72~s (3,63 a 3,77) e o porto publicado ficou indisponível 2,56~s
(2,38 a 2,75). O Swarm pára a tarefa e cria outra, pelo que não há conservação do
estado em memória. Louro [5] mediu 6,79~s com containers aninhados e 5,94~s sobre
máquinas físicas. Os nossos dois nós estavam no mesmo portátil, com outro hardware,
imagem e método de medição, pelo que os valores apenas indicam a mesma ordem de
grandeza.

\begin{figure}[t]
\centering\includegraphics[width=\columnwidth]{figs/migracao.pdf}
\caption{Migração do serviço em 10 repetições.}
\end{figure}
```

## V.K — Estimativa de custo (acrescentar no fim)

```latex
Os ensaios de IOzone e de memória da campanha de validação no ACI acrescentaram
cerca de 0,023~USD, estimados da mesma forma.
```

Opcional: os preços usados estão cerca de 4 % acima dos consultados a 12/12/2026 (0,054, 0,114 e 0,227 USD/h
em vez de 0,057, 0,119 e 0,238). Atualizar ou indicar a data dos preços.

## VI — Comparação com Louro (acrescentar)

```latex
Na campanha de validação, o Docker e o nativo ficaram próximos nas operações do
IOzone e nos núcleos de memória. A migração de um serviço demorou poucos segundos,
como em [5]. Não repetimos a comparação com o Hyper-V nem a migração de máquinas
virtuais, pelo que não confirmamos a vantagem relativa aí observada.
```

## VII — Ameaças à validade (acrescentar)

A frase sobre a «ausência de contadores físicos e de controlo uniforme da cache» passa a referir-se só às
séries anteriores.

```latex
\textbf{Campanha de validação.} O teste de RAM com duas instâncias atingiu
95~$^\circ$C com \emph{throttling} térmico, semelhante nas quatro configurações. O
IOzone usou ficheiros que cabem na RAM e, com \emph{page cache}, mede sobretudo a
memória. As duas máquinas virtuais correram no mesmo portátil, sem rede física nem
armazenamento partilhado. O ensaio de escrita do fio não foi repetido dentro da VM.
Não testámos Windows, Hyper-V nem um cluster de alta disponibilidade.
```

## VIII — Conclusões (acrescentar antes do parágrafo do trabalho futuro)

```latex
A campanha de validação reforça a proximidade entre Docker e execução nativa: até
0,23\% em CPU, 2\% nos núcleos de memória e 1\% nas operações diretas do IOzone. A
máquina virtual penalizou sobretudo a memória medida com sysbench e a leitura de
disco, sem efeito detetável em CPU. No Swarm de dois nós virtuais, um serviço voltou
a ficar em execução noutro nó em menos de 4~s.
```
