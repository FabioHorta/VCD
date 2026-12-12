"""Testes dos scripts e do painel, sem medições reais (o sysbench é substituído por um falso)."""
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(RAIZ / "scripts"), str(RAIZ / "dashboard")]
import server  # noqa: E402


class Bench(unittest.TestCase):
    def correr(self, **env):
        with tempfile.TemporaryDirectory() as d:
            falso = Path(d, "sysbench")
            falso.write_text("#!/bin/sh\necho 'events per second: 100.0'\n")
            falso.chmod(0o755)
            ambiente = {**os.environ, "PATH": f"{d}:{os.environ['PATH']}", "TESTS": "cpu", "REPS": "2",
                        "DURATION": "1", "FIO_DIR": d, "LABEL": "t", **env}
            return subprocess.run(["bash", str(RAIZ / "bench/bench.sh")], env=ambiente, cwd=d,
                                  capture_output=True, text=True, timeout=60)

    def medicoes(self, p):
        return [linha.split(",")[2:5] for linha in p.stdout.splitlines() if linha.startswith("RESULT,")]

    def test_um_thread_nao_duplica(self):
        r = self.medicoes(self.correr(THREADS="1"))
        self.assertEqual([x[0] for x in r], ["1", "2"])

    def test_dois_threads(self):
        self.assertEqual(len(self.medicoes(self.correr(THREADS="2"))), 4)

    def test_regista_o_proprio_cgroup_e_os_cpus(self):
        saida = self.correr(THREADS="1").stdout
        proprio = Path("/sys/fs/cgroup" + Path("/proc/self/cgroup").read_text().strip().split("::")[-1], "memory.max")
        if proprio.is_file():
            self.assertIn(f"### cgroup_memory.max={proprio.read_text().strip()}", saida)
        with open("/proc/self/status") as f:
            permitidos = next(x.split()[1] for x in f if x.startswith("Cpus_allowed_list"))
        p = subprocess.run(["taskset", "-c", permitidos.split(",")[0].split("-")[0], "bash", "-c",
                            f'eval "$(sed -n \'/^cpus_usados()/,/^}}/p\' "{RAIZ}/bench/bench.sh")"; cpus_usados'],
                           capture_output=True, text=True, timeout=30)
        self.assertRegex(p.stdout, r"cpus_usados=cpu\d+:nucleo=\d+")

    def test_argumentos_invalidos(self):
        for nome, valor in (("REPS", "0"), ("REPS", "abc"), ("DURATION", "-1"), ("THREADS", "0")):
            p = self.correr(**{nome: valor})
            self.assertEqual(p.returncode, 2, f"{nome}={valor}: {p.stderr}")


class Armazenamento(unittest.TestCase):
    SCRIPT = str(RAIZ / "scripts/storage_suite.sh")

    def test_recusa_dispositivos_e_ficheiros(self):
        for alvo in ("/dev", "/dev/null", "/etc/hostname"):
            p = subprocess.run(["bash", self.SCRIPT, alvo], capture_output=True, text=True, timeout=30)
            self.assertEqual(p.returncode, 2, alvo)

    def test_tamanho_invalido(self):
        p = subprocess.run(["bash", self.SCRIPT, str(RAIZ)], env={**os.environ, "TAMANHO": "8X"},
                           capture_output=True, text=True, timeout=30)
        self.assertEqual(p.returncode, 2)

    def test_atividade_fisica_do_disco(self):
        p = subprocess.run(["bash", "-c", f'source "{self.SCRIPT}" "{RAIZ}" >/dev/null; fisico "100 200" "2148 4296" 1; '
                            'echo; fisico "100 200" "2148 4296" 2; echo; [[ -n $(setores) ]] && echo ok'],
                           env={**os.environ, "TAMANHO": "16M"}, capture_output=True, text=True, timeout=30)
        self.assertEqual(p.stdout.split(), ["1.0", "2.0", "ok"], p.stderr)

    def test_parser_iozone(self):
        saida = ("\tChildren see throughput for  1 initial writers \t=  100.50 kB/sec\n"
                 "\tChildren see throughput for  1 freaders \t=  200.00 kB/sec\n"
                 "\tParent sees throughput for  1 freaders \t=  199.00 kB/sec\n")
        p = subprocess.run(["bash", "-c", f'source "{self.SCRIPT}" "{RAIZ}" >/dev/null; LABEL=x; parse_iozone 1 direct'],
                           input=saida, env={**os.environ, "TAMANHO": "16M"}, capture_output=True, text=True, timeout=30)
        self.assertEqual(p.stdout.splitlines(), [
            "RESULT,x,1,storage,iozone_direct_initial_writers_kBps,100.50,kB/s",
            "RESULT,x,1,storage,iozone_buffered_stdio_freaders_kBps,200.00,kB/s"], p.stderr)


class EsperaAci(unittest.TestCase):
    """aci_terminou com um `az` falso: nunca contacta o Azure."""

    def codigo(self, estado, timeout="100"):
        script = (f'az() {{ printf "%s\\n" {estado}; }}; RG=x; source cloud/azure_comum.sh; '
                  f'ACI_TIMEOUT={timeout}; aci_terminou g')
        return subprocess.run(["bash", "-c", script], cwd=RAIZ, capture_output=True, text=True, timeout=30).returncode

    def test_estados(self):
        self.assertEqual(self.codigo("Terminated Succeeded"), 0)
        self.assertEqual(self.codigo("Terminated Failed"), 0)     # terminou: há logs para recolher
        self.assertEqual(self.codigo("Running Succeeded"), 1)

    def test_falha_e_tempo_limite_saem_com_erro(self):
        p = subprocess.run(["bash", "-c", 'az() { echo Failed; }; RG=x; source cloud/azure_comum.sh; '
                            'aci_terminou g || true; echo continuou'], cwd=RAIZ, capture_output=True, text=True, timeout=30)
        self.assertNotIn("continuou", p.stdout)
        self.assertNotEqual(self.codigo("Running Succeeded", timeout="0"), 0)


class Painel(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.s = ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
        cls.porta = cls.s.server_address[1]
        threading.Thread(target=cls.s.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.s.shutdown()
        cls.s.server_close()

    def codigo(self, **cabecalhos):
        # caminho inexistente: nunca lança containers, só interessa se o pedido passa o filtro de origem
        pedido = urllib.request.Request(f"http://127.0.0.1:{self.porta}/api/control/inexistente",
                                        data=json.dumps({}).encode(), headers=cabecalhos, method="POST")
        try:
            return urllib.request.urlopen(pedido, timeout=10).status
        except urllib.error.HTTPError as e:
            return e.code

    def test_outra_origem_e_recusada(self):
        self.assertEqual(self.codigo(**{"Content-Type": "application/json", "Origin": "http://mau.example"}), 403)
        self.assertEqual(self.codigo(**{"Content-Type": "text/plain"}), 403)
        self.assertEqual(self.codigo(**{"Content-Type": "application/json", "Host": "mau.example"}), 403)

    def test_a_propria_pagina_passa(self):
        origem = f"http://127.0.0.1:{self.porta}"
        self.assertNotEqual(self.codigo(**{"Content-Type": "application/json", "Origin": origem}), 403)


if __name__ == "__main__":
    unittest.main()
