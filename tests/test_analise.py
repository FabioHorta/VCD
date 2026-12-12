"""Testes das estatísticas: repetições duplicadas, valores em falta, unidades e integridade dos originais.

Uso: python3 -m unittest discover -s tests
"""
import hashlib
import math
import sys
import unittest
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RAIZ / "scripts"))
import analise  # noqa: E402
from summarize import agregar_repeticoes, ler_linha, resumir  # noqa: E402


def m(valor, rep="1", unidade="ev/s", ficheiro="a.log"):
    return {"label": "x", "test": "cpu", "metric": "v", "rep": rep, "value": valor, "unit": unidade, "file": ficheiro}


class Medicoes(unittest.TestCase):
    def test_linha_valida(self):
        self.assertEqual(ler_linha("10:00 RESULT,h,1,cpu,v,2.5,ev/s")["value"], 2.5)

    def test_em_falta_nao_e_zero(self):
        for valor in ("", "null", "nan", "inf", "abc"):
            self.assertIsNone(ler_linha(f"RESULT,h,1,cpu,v,{valor},ev/s"), valor)
        self.assertIsNone(ler_linha("RESULT,h,1,cpu,v,1"))

    def test_repeticao_duplicada_conta_uma_vez(self):
        medicoes = [m(10), m(20), m(30, rep="2"), m(50, rep="2")]
        self.assertEqual(resumir(medicoes)[0]["n"], 2)
        self.assertEqual(resumir(medicoes)[0]["mean"], 27.5)
        self.assertEqual(sum(agregar_repeticoes(medicoes)[1].values()), 2)

    def test_mesma_repeticao_em_ficheiros_diferentes_sao_distintas(self):
        self.assertEqual(resumir([m(1, ficheiro="a.log"), m(2, ficheiro="b.log")])[0]["n"], 2)

    def test_unidades_inconsistentes(self):
        with self.assertRaises(ValueError):
            resumir([m(1), m(2, rep="2", unidade="MB/s")])

    def test_n_um_nao_tem_desvio(self):
        r = resumir([m(5)])[0]
        self.assertIsNone(r["stdev"])
        self.assertIsNone(r["cv"])


class Estatistica(unittest.TestCase):
    def test_descritiva_e_intervalo(self):
        e = analise.estatisticas([10, 12, 14])
        self.assertEqual((e["mean"], e["median"], e["sd"]), (12, 12, 2))
        self.assertAlmostEqual(e["hi"] - e["mean"], 4.303 * 2 / math.sqrt(3))

    def test_sem_intervalo_com_menos_de_tres(self):
        self.assertIsNone(analise.estatisticas([1, 2])["lo"])

    def test_atipico_assinalado_mas_nao_removido(self):
        v = [100, 101, 99, 100, 300]
        e = analise.estatisticas(v)
        self.assertEqual((e["outliers"], e["n"], e["max"]), (1, 5, 300))

    def test_repeticoes_em_falta(self):
        t = {("c", "l", "t", "a"): {"n": 5}, ("c", "l", "t", "b"): {"n": 3}}
        self.assertEqual(analise.repeticoes_em_falta(t)[0][4:], ("b", "5", "3"))

    def test_conta_a_execucao_mais_recente(self):
        t = {("local/20270101", "h", "cpu", "v"): 2, ("local/20260101", "h", "cpu", "v"): 1}
        self.assertEqual(analise.Dados(t).e("local", "h", "v"), 2)


class Projeto(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.medicoes, cls.tabela, cls.verif, cls.ficheiros = analise.calcular()

    def test_originais_intactos(self):
        linhas = (RAIZ / "results/consolidado/SHA256SUMS_originais").read_text().splitlines()
        self.assertGreater(len(linhas), 100)
        for linha in linhas:
            soma, nome = linha.split(None, 1)
            f = RAIZ / nome.lstrip("*")
            self.assertEqual(hashlib.sha256(f.read_bytes()).hexdigest(), soma, nome)

    def test_summaries_originais_reproduzidos(self):
        self.assertEqual([v for v in self.verif if v[0] in ("media-diferente", "sem-logs")], [])

    def test_ficheiros_gerados_estao_atualizados(self):
        for nome, texto in self.ficheiros.items():
            self.assertEqual((RAIZ / nome).read_text(), texto, f"{nome}: correr scripts/analise.py")

    def test_nativo_anterior_bruto_coincide_com_o_agregado(self):
        vm = analise.ler_vm()
        for (c, label, _, metrica), e in self.tabela.items():
            if label == "p1-nativo-anterior":
                self.assertAlmostEqual(e["mean"], vm[("p1-nativo", metrica)]["mean"], delta=0.01, msg=metrica)


if __name__ == "__main__":
    unittest.main()
