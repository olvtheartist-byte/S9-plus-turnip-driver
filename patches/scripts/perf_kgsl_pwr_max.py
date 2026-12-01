#!/usr/bin/env python3
"""
perf_kgsl_pwr_max.py  (variante PERF)

Pede ao KGSL a restrição de potência PWR_MAX (GPU nos clocks mais altos) sem root:
  1. na criação da fila (drawctxt) e
  2. de novo a cada 1000 submissões (o governor pode soltar a restrição).
Desligável em runtime com a variável de ambiente TU_S9_PWR=0 (teste A/B sem recompilar).

A ideia (PWR_MAX por contexto, reafirmado periodicamente) é a mesma usada por builds
comunitários de Turnip; esta implementação é independente. Âncoras são os nomes de ioctl
do KGSL (estáveis há anos), não linhas exatas, para sobreviver a mudanças no Mesa.

Uso: perf_kgsl_pwr_max.py <diretório-do-mesa>
Códigos de saída: 0 = aplicado ou já aplicado | 3 = âncora ausente (nada alterado) | 1 = erro
Idempotente.
"""
import pathlib
import re
import sys

MARK = "TU_S9_PWR_MAX_V1"

HELPER = r'''
/* ---- turnip-s9plus: KGSL GPU power constraint (PWR_MAX) -------------------- */
#ifndef KGSL_PROP_PWR_CONSTRAINT
#define KGSL_PROP_PWR_CONSTRAINT 0x12
#endif
#ifndef IOCTL_KGSL_SETPROPERTY
#define IOCTL_KGSL_SETPROPERTY _IOW(KGSL_IOC_TYPE, 0x32, struct kgsl_device_getproperty)
#endif

struct tu_s9_kgsl_constraint {
   unsigned int type;
   unsigned int context_id;
   void *data;
   size_t size;
};

struct tu_s9_kgsl_constraint_pwrlevel {
   unsigned int level;
};

static const char tu_s9_marker[] __attribute__((used)) = "TU_S9_PWR_MAX_V1";

static void
tu_s9_pwr_max(int fd, unsigned int context_id)
{
   static int enabled = -1;
   if (enabled < 0) {
      const char *e = getenv("TU_S9_PWR");
      enabled = !(e && e[0] == '0');
   }
   if (!enabled || fd < 0)
      return;

   struct tu_s9_kgsl_constraint_pwrlevel pwr = { 1 /* KGSL_CONSTRAINT_PWR_MAX */ };
   struct tu_s9_kgsl_constraint c = {
      1 /* KGSL_CONSTRAINT_PWRLEVEL */, context_id, &pwr, sizeof(pwr),
   };
   struct kgsl_device_getproperty prop = {
      KGSL_PROP_PWR_CONSTRAINT, &c, sizeof(c),
   };

   int ret;
   do {
      ret = ioctl(fd, IOCTL_KGSL_SETPROPERTY, &prop);
   } while (ret == -1 && (errno == EINTR || errno == EAGAIN));
   /* erro ignorado de propósito: sem suporte no kernel vira no-op */
}

static void
tu_s9_pwr_max_tick(int fd, unsigned int context_id)
{
   static unsigned int count;
   if ((__atomic_fetch_add(&count, 1, __ATOMIC_RELAXED) % 1000) == 0)
      tu_s9_pwr_max(fd, context_id);
}
/* ---------------------------------------------------------------------------- */
'''

RE_SUBMIT = re.compile(
    r'safe_ioctl\(\s*(?P<fd>[^,;]+?)\s*,\s*IOCTL_KGSL_GPU_COMMAND\s*,\s*&(?P<req>\w+)\s*\)')
RE_CREATE = re.compile(
    r'safe_ioctl\(\s*(?P<fd>[^,;]+?)\s*,\s*IOCTL_KGSL_DRAWCTXT_CREATE\s*,\s*&(?P<req>\w+)\s*\)')
RE_QID = re.compile(r'\*\s*queue_id\s*=\s*(?P<req>\w+)\.drawctxt_id\s*;')
RE_FIRST_CODE = re.compile(
    r'^(static|extern|VkResult|int|void|bool|uint\w*|struct\s+\w+\s*\{|enum|namespace|template)\b', re.M)


def log(msg):
    print(f"[pwr_max] {msg}")


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 1
    path = pathlib.Path(sys.argv[1]) / "src/freedreno/vulkan/tu_knl_kgsl.cc"
    if not path.is_file():
        log(f"ABSENT: {path} não existe (Mesa reorganizou?) - nada alterado")
        return 3
    src = path.read_text()

    if MARK in src:
        log("already: patch já presente")
        return 0

    submits = list(RE_SUBMIT.finditer(src))
    if not submits:
        log("ABSENT: nenhuma chamada IOCTL_KGSL_GPU_COMMAND encontrada - nada alterado")
        return 3

    first_code = RE_FIRST_CODE.search(src)
    head_end = first_code.start() if first_code else len(src)
    includes = list(re.finditer(r'^#include[^\n]*\n', src[:head_end], re.M))
    if not includes:
        log("ABSENT: bloco de #include não encontrado - nada alterado")
        return 3
    helper_at = includes[-1].end()

    edits = []  # (posição, texto) aplicados de trás para frente

    # hook 2 (obrigatório): antes de cada submissão
    for m in submits:
        line_start = src.rfind("\n", 0, m.start()) + 1
        indent = re.match(r'[ \t]*', src[line_start:]).group(0)
        call = f"{indent}tu_s9_pwr_max_tick({m.group('fd')}, {m.group('req')}.context_id);\n"
        edits.append((line_start, call))

    # hook 1 (melhor esforço): logo após criar o drawctxt
    created = False
    mc = RE_CREATE.search(src)
    if mc:
        mq = RE_QID.search(src, mc.end(), mc.end() + 600)
        if mq:
            line_end = src.find("\n", mq.end()) + 1
            indent = re.match(r'[ \t]*', src[src.rfind("\n", 0, mq.start()) + 1:]).group(0)
            call = f"{indent}tu_s9_pwr_max({mc.group('fd')}, {mq.group('req')}.drawctxt_id);\n"
            edits.append((line_end, call))
            created = True

    edits.append((helper_at, HELPER))
    for pos, text in sorted(edits, key=lambda e: e[0], reverse=True):
        src = src[:pos] + text + src[pos:]

    path.write_text(src)
    log(f"applied: helper + {len(submits)} ponto(s) de submissão"
        f" + {'hook de criação de fila' if created else 'sem hook de criação (só reafirmação na submissão)'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
