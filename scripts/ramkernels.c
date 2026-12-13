/* Débito de memória com as operações Copy, Scale, Add e Triad, em inteiros (64 bits) e em vírgula
 * flutuante (double): as que a dissertação de referência mediu com o RAMspeed (INTmem e FLOATmem).
 * NÃO é o RAMspeed nem o STREAM oficial: é uma implementação própria, para comparar ambientes entre si.
 * Compilar:  gcc -O2 -fno-tree-vectorize -fopenmp -static ramkernels.c -o ramkernels
 * Uso:       OMP_NUM_THREADS=2 ./ramkernels <label> <repetições> [MiB por vetor] [passagens]
 * Cada repetição faz uma passagem de aquecimento (descartada) e depois as passagens medidas; emite a
 * média do débito em MB/s (1 MB = 1e6 bytes) numa linha RESULT.
 */
#include <omp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define MEDIR(tipo, nome, bytes, corpo)                                              \
    do {                                                                             \
        double t0 = omp_get_wtime();                                                 \
        _Pragma("omp parallel for schedule(static)") for (size_t i = 0; i < n; i++) corpo; \
        if (p > 0) soma[tipo][nome] += (bytes) / (omp_get_wtime() - t0) / 1e6;       \
    } while (0)

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "uso: %s <label> <reps> [MiB] [passagens]\n", argv[0]); return 2; }
    const char *label = argv[1];
    int reps = atoi(argv[2]);
    size_t mib = argc > 3 ? strtoul(argv[3], 0, 10) : 256;
    int passagens = argc > 4 ? atoi(argv[4]) : 10;
    size_t n = mib * 1024 * 1024 / 8;
    if (reps < 1 || passagens < 1 || n == 0) { fprintf(stderr, "argumentos inválidos\n"); return 2; }

    int64_t *ia = malloc(n * 8), *ib = malloc(n * 8), *ic = malloc(n * 8);
    double *fa = malloc(n * 8), *fb = malloc(n * 8), *fc = malloc(n * 8);
    if (!ia || !ib || !ic || !fa || !fb || !fc) { fprintf(stderr, "sem memória\n"); return 1; }
#pragma omp parallel for schedule(static)
    for (size_t i = 0; i < n; i++) { ia[i] = 1; ib[i] = 2; ic[i] = 0; fa[i] = 1.0; fb[i] = 2.0; fc[i] = 0.0; }

    static const char *tipos[] = {"int", "float"}, *nomes[] = {"copy", "scale", "add", "triad"};
    volatile int64_t ik = 3;
    volatile double fk = 3.0;
    printf("### ramkernels threads=%d MiB_por_vetor=%zu passagens=%d\n", omp_get_max_threads(), mib, passagens);
    for (int r = 1; r <= reps; r++) {
        double soma[2][4] = {{0}};
        int64_t k = ik;
        double q = fk;
        for (int p = 0; p <= passagens; p++) {
            MEDIR(0, 0, 2.0 * 8 * n, ic[i] = ia[i]);
            MEDIR(0, 1, 2.0 * 8 * n, ib[i] = k * ic[i]);
            MEDIR(0, 2, 3.0 * 8 * n, ic[i] = ia[i] + ib[i]);
            MEDIR(0, 3, 3.0 * 8 * n, ia[i] = ib[i] + k * ic[i]);
            MEDIR(1, 0, 2.0 * 8 * n, fc[i] = fa[i]);
            MEDIR(1, 1, 2.0 * 8 * n, fb[i] = q * fc[i]);
            MEDIR(1, 2, 3.0 * 8 * n, fc[i] = fa[i] + fb[i]);
            MEDIR(1, 3, 3.0 * 8 * n, fa[i] = fb[i] + q * fc[i]);
            /* repõe os valores para não haver overflow ao longo das passagens */
#pragma omp parallel for schedule(static)
            for (size_t i = 0; i < n; i++) { ia[i] = 1; fa[i] = 1.0; }
        }
        for (int t = 0; t < 2; t++)
            for (int m = 0; m < 4; m++)
                printf("RESULT,%s,%d,ram,%s_%s_MBps,%.1f,MB/s\n", label, r, tipos[t], nomes[m], soma[t][m] / passagens);
        fflush(stdout);
    }
    /* usar os resultados impede o compilador de eliminar os ciclos */
    fprintf(stderr, "verificação: %lld %.0f\n", (long long)(ia[n / 2] + ib[n / 2] + ic[n / 2]), fa[n / 2] + fb[n / 2] + fc[n / 2]);
    return 0;
}
