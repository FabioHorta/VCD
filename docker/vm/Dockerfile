# QEMU/KVM num container, para correr máquinas virtuais sem instalar nada no anfitrião (usa --device /dev/kvm).
FROM ubuntu:26.04
RUN apt-get update && apt-get install -y --no-install-recommends qemu-system-x86 qemu-utils \
      cloud-image-utils openssh-client ca-certificates curl && rm -rf /var/lib/apt/lists/*
