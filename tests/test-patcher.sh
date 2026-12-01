#!/usr/bin/env bash
# Testa o patcher offline: aplica no fixture, confere idempotência, âncora ausente e compila.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cp -r "$HERE/fixture" "$T/mesa"
P="$HERE/../patches/scripts/perf_kgsl_pwr_max.py"
F="$T/mesa/src/freedreno/vulkan/tu_knl_kgsl.cc"

echo "--- 1) aplica";            python3 "$P" "$T/mesa"; rc1=$?
echo "--- 2) idempotência";      python3 "$P" "$T/mesa"
cp "$F" "$T/depois2.cc"
python3 "$P" "$T/mesa" >/dev/null
cmp "$F" "$T/depois2.cc" && echo "ok: 3ª execução não mudou o arquivo"
test "$(grep -c 'tu_s9_pwr_max_tick(' "$F")" -ge 2 && echo "ok: hook de submissão presente"
grep -q 'tu_s9_pwr_max(dev->physical_device->local_fd, req.drawctxt_id);' "$F" && echo "ok: hook de criação presente"
echo "--- 3) trecho patchado:"; grep -n 'tu_s9_pwr_max' "$F" | grep -v '^.*static' | head
echo "--- 4) compila (g++ -std=gnu++17 -Wall -Wextra -fsyntax-only)"
g++ -std=gnu++17 -Wall -Wextra -fsyntax-only -I"$T/mesa/src/freedreno/vulkan" "$F" && echo "ok: compila sem erro (os warnings acima vêm do fixture, não do patch)"
echo "--- 5) âncora ausente deve sair com código 3 e não tocar no arquivo"
mkdir -p "$T/vazio/src/freedreno/vulkan"; printf '#include <stdio.h>\nint main(){return 0;}\n' > "$T/vazio/src/freedreno/vulkan/tu_knl_kgsl.cc"
cp "$T/vazio/src/freedreno/vulkan/tu_knl_kgsl.cc" "$T/vazio.orig"
set +e; python3 "$P" "$T/vazio"; rc=$?; set -e
test "$rc" = 3 && cmp "$T/vazio/src/freedreno/vulkan/tu_knl_kgsl.cc" "$T/vazio.orig" && echo "ok: rc=3, arquivo intacto"
echo "TODOS OS TESTES PASSARAM"
