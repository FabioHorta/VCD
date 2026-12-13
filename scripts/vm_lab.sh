#!/usr/bin/env bash
# Laboratório com duas máquinas virtuais (2 vCPU, 4 GB, Ubuntu 26.04) em QEMU/KVM dentro de containers:
# Docker dentro de uma VM (virtualização aninhada da dissertação) e migração de um serviço num Docker Swarm
# de dois nós. As duas VMs estão no MESMO portátil: não é um cluster físico.
# Uso: scripts/vm_lab.sh up | ssh <1|2> [comando] | down
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
DIR=$PWD/results/.vm          # imagem base, discos e chave (não vai para o git)
REDE=vcdvm
IMG=ubuntu-26.04-server-cloudimg-amd64.img
URL=https://cloud-images.ubuntu.com/releases/26.04/release
erro() { echo "ERRO: $*" >&2; exit 1; }

vm_ssh() { # <1|2> [comando...]
  local n=$1; shift
  docker exec -i "vcd-vm$n" ssh -i /vm/chave -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o LogLevel=ERROR -o ConnectTimeout=5 vcd@127.0.0.1 "$@"
}

up() {
  [[ -r /dev/kvm && -w /dev/kvm ]] || erro "sem acesso a /dev/kvm"
  mkdir -p "$DIR"
  docker build -q -t vcd-vm:1 docker/vm >/dev/null
  local run=(docker run --rm --user "$(id -u):$(id -g)" -v "$DIR":/vm -w /vm vcd-vm:1)
  if [[ ! -f $DIR/$IMG ]]; then
    "${run[@]}" sh -c "curl -sSfL -o $IMG.tmp $URL/$IMG && curl -sSfL -o SHA256SUMS $URL/SHA256SUMS &&
      grep ' \*$IMG\$' SHA256SUMS | sed 's/$IMG/$IMG.tmp/' | sha256sum -c - && mv $IMG.tmp $IMG" ||
      erro "descarregar ou verificar a imagem falhou"
  fi
  [[ -f $DIR/chave ]] || ssh-keygen -q -t ed25519 -N '' -C vcd-vm -f "$DIR/chave"
  docker network inspect "$REDE" >/dev/null 2>&1 || docker network create "$REDE" >/dev/null
  local n link
  for n in 1 2; do
    cat > "$DIR/user-data$n" <<EOF
#cloud-config
hostname: no$n
users:
  - name: vcd
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys: ["$(cat "$DIR/chave.pub")"]
package_update: true
packages: [docker.io, fio, iozone3, sysbench, stress-ng, gcc, jq]
runcmd:
  - usermod -aG docker vcd
  - touch /var/tmp/pronto
EOF
    cat > "$DIR/net$n" <<EOF
version: 2
ethernets:
  ext: {match: {macaddress: "52:54:00:00:00:0$n"}, dhcp4: true}
  lab: {match: {macaddress: "52:54:00:00:01:0$n"}, addresses: [10.10.0.$n/24]}
EOF
    "${run[@]}" sh -c "cloud-localds -N net$n seed$n.iso user-data$n && qemu-img create -q -f qcow2 -b $IMG -F qcow2 disco$n.qcow2 30G"
    link="listen=:1234"; [[ $n == 1 ]] || link="connect=vcd-vm1:1234"
    docker run -d --name "vcd-vm$n" --network "$REDE" --device /dev/kvm --group-add "$(stat -c %g /dev/kvm)" \
      --user "$(id -u):$(id -g)" -v "$DIR":/vm -w /vm vcd-vm:1 \
      qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 4096 -display none -serial stdio -monitor none \
      -drive "file=disco$n.qcow2,if=virtio,cache=none" -drive "file=seed$n.iso,if=virtio,format=raw" \
      -netdev "user,id=ext,hostfwd=tcp:127.0.0.1:2222-:22" -device "virtio-net-pci,netdev=ext,mac=52:54:00:00:00:0$n" \
      -netdev "socket,id=lab,$link" -device "virtio-net-pci,netdev=lab,mac=52:54:00:00:01:0$n" >/dev/null
    sleep 3
  done
  for n in 1 2; do
    local i
    for i in $(seq 90); do vm_ssh "$n" test -f /var/tmp/pronto 2>/dev/null && break; sleep 10; done
    vm_ssh "$n" test -f /var/tmp/pronto || erro "a VM $n não ficou pronta (docker logs vcd-vm$n)"
    echo "VM $n pronta: $(vm_ssh "$n" 'uname -r; docker --version' | tr '\n' ' ')"
  done
}

down() {
  docker rm -f vcd-vm1 vcd-vm2 >/dev/null 2>&1 || true
  docker network rm "$REDE" >/dev/null 2>&1 || true
  rm -f -- "$DIR"/disco[12].qcow2 "$DIR"/seed[12].iso "$DIR"/user-data[12] "$DIR"/net[12]
}

case ${1:-} in
  up) up ;;
  ssh) shift; vm_ssh "$@" ;;
  down) down ;;
  *) erro "uso: scripts/vm_lab.sh up | ssh <1|2> [comando] | down" ;;
esac
