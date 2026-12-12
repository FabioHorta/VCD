"""Cliente mínimo da API do Docker, pelo socket Unix e só com a biblioteca padrão.

O utilizador tem de estar no grupo docker. Os containers deste projeto levam a etiqueta `vcd`.
"""
import http.client
import json
import socket

SOCK = "/var/run/docker.sock"


class _Unix(http.client.HTTPConnection):
    """Ligação HTTP por socket Unix: é assim que o comando `docker` fala com o daemon."""

    def connect(self):
        """Abre o socket AF_UNIX em vez de uma ligação TCP."""
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(SOCK)


def api(method, path):
    """Pedido à API REST do Docker; devolve o JSON da resposta (None se vazia). Erros HTTP dão RuntimeError."""
    c = _Unix("localhost", timeout=30)
    try:
        c.request(method, path)
        r = c.getresponse()
        raw = r.read()
    finally:
        c.close()
    if r.status >= 400:
        raise RuntimeError(f"docker {method} {path}: {r.status} {raw[:200]!r}")
    return json.loads(raw) if raw else None


def containers(label=None, todos=False):
    """Containers ativos (ou todos), filtrados por etiqueta. Como: endpoint /containers/json com `filters`."""
    flt = json.dumps({"label": [label]} if label else {}, separators=(",", ":"))
    return api("GET", f"/containers/json?all={str(todos).lower()}&filters={flt}")
