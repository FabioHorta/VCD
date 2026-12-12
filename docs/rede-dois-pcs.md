# Teste de rede entre dois PCs

Mede a rede **real** entre duas máquinas, como Louro fez entre dois servidores. O segundo PC só corre o
iperf3 em modo servidor; todos os containers correm no PC de teste (cliente).

```
 PC de teste (cliente)                            segundo PC (servidor)
 nativo / bridge+NAT / rede do host  ── Wi-Fi ──  iperf3 -s, porta 5201
```

**Como fizemos:** a eduroam não deixa dois clientes ligarem-se diretamente, por isso ligámos os dois PCs
ao hotspot de um telemóvel (2,4 GHz). O segundo PC era um Lenovo com Windows e Ubuntu em WSL2.

## 1. Rede comum

Ligar os dois PCs ao mesmo router doméstico ou ao mesmo hotspot.

## 2. Segundo PC (servidor)

Escolher o caso que se aplica.

**Linux**

```bash
sudo apt install -y iperf3
sudo ufw allow 5201        # só se a firewall estiver ativa
iperf3 -s
```

**Windows com WSL2.** Por omissão o WSL está atrás de um NAT e não é alcançável de fora.

1. No ficheiro `C:\Users\<utilizador>\.wslconfig`:
   ```ini
   [wsl2]
   networkingMode=mirrored
   ```
2. No PowerShell **como administrador**:
   ```powershell
   wsl --shutdown
   Set-NetFirewallHyperVVMSetting -Name '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}' -DefaultInboundAction Allow
   ```
3. No Ubuntu do WSL, os mesmos comandos do caso Linux.

**Windows sem WSL.** Com o iperf3 para Windows, no PowerShell como administrador:

```powershell
New-NetFirewallRule -DisplayName iperf3 -Direction Inbound -Protocol TCP -LocalPort 5201 -Action Allow
New-NetFirewallRule -DisplayName iperf3 -Direction Inbound -Protocol UDP -LocalPort 5201 -Action Allow
iperf3.exe -s
```

**Descobrir o IP do servidor:** em Linux ou WSL, `ip route get 1.1.1.1` (o valor depois de `src`); em
Windows, `ipconfig`, no adaptador Wi-Fi (não nos `vEthernet`).

## 3. PC de teste (cliente)

```bash
iperf3 -c <IP-do-servidor> -t 2                              # confirmar que liga
UDP_BW=10M scripts/net_lan.sh cliente <IP-do-servidor> wsl   # ~15 a 25 min
```

O último argumento é só uma etiqueta para os resultados. Faz 5 repetições, alternando nativo, container
em bridge e container com `--network host`, e mede TCP nos dois sentidos, RTT, jitter e perda UDP.

- `UDP_BW` deve ficar abaixo da capacidade da rede: `10M` num hotspot de 2,4 GHz, `100M` num bom Wi-Fi.
- Durante o teste não usar os PCs e manter o ecrã do telemóvel ligado.
- Resultados em `results/lan/<data>-srv<etiqueta>/summary.csv`.

Os nossos valores TCP (envio / receção, em Mbit/s): nativo 24,7 / 26,6; bridge 23,8 / 27,0; rede do host
26,4 / 30,0. As diferenças são do canal Wi-Fi, não do Docker.

## 4. No fim

Desfazer no segundo PC: parar o `iperf3` (Ctrl-C), apagar a linha `networkingMode` do `.wslconfig` e, no
PowerShell como administrador:

```powershell
Set-NetFirewallHyperVVMSetting -Name '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}' -DefaultInboundAction NotConfigured
Remove-NetFirewallRule -DisplayName iperf3
```

## Problemas comuns

| Sintoma | Causa provável |
|---|---|
| `não responde (firewall?)` | porta 5201 fechada no servidor, IP errado ou PCs em redes diferentes |
| IP do servidor começado por 172. | WSL ainda em modo NAT: falta `networkingMode=mirrored` ou `wsl --shutdown` |
| perda UDP muito alta | `UDP_BW` acima da capacidade da rede |
