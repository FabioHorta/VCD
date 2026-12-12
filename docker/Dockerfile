# Imagem de benchmarking para o projeto VCD (Docker local + cloud)
# Build:  docker build -t vcd-bench:1.0 -f docker/Dockerfile .      (ou scripts/build_push.sh)
# Uso:    docker run --rm -e TESTS=cpu,mem -e REPS=1 vcd-bench:1.0   (variáveis em bench/bench.sh)
# 26.04 LTS = mesmo Ubuntu do host e das VMs do projeto 1 (mesmas versões de sysbench/fio)
FROM ubuntu:26.04

ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends sysbench fio iperf3 stress-ng jq ca-certificates curl gawk \
 && rm -rf /var/lib/apt/lists/*

COPY bench/bench.sh /usr/local/bin/bench.sh
RUN chmod +x /usr/local/bin/bench.sh && mkdir -p /data

WORKDIR /data
ENV FIO_DIR=/data
EXPOSE 5201
ENTRYPOINT ["/usr/local/bin/bench.sh"]
