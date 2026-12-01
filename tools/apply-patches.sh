#!/usr/bin/env bash
# Aplica patches no Mesa: patches/*.patch (git apply --3way) e patches/scripts/*.py.
#   common_*.py roda sempre; <variante>_*.py só na variante pedida (base|perf).
# Uso: apply-patches.sh <dir-do-mesa> <variante>
# Saída: imprime "APPLIED=<n>" no fim. Falha (exit 1) se um .patch não encaixar, se um script
# errar, ou se um perf_*.py não encontrar a âncora e PERF_STRICT=1 (padrão).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MESA="${1:?uso: apply-patches.sh <dir-do-mesa> <variante>}"
VARIANT="${2:?variante: base|perf}"
PERF_STRICT="${PERF_STRICT:-1}"
APPLIED=0
shopt -s nullglob

for p in "$ROOT"/patches/*.patch; do
  echo "patch  $(basename "$p")"
  git -C "$MESA" apply --3way "$p"
  APPLIED=$((APPLIED + 1))
done

for s in "$ROOT"/patches/scripts/common_*.py "$ROOT"/patches/scripts/"${VARIANT}"_*.py; do
  [ -f "$s" ] || continue
  name="$(basename "$s")"
  echo "script $name"
  set +e; python3 "$s" "$MESA"; rc=$?; set -e
  case "$rc" in
    0) APPLIED=$((APPLIED + 1)) ;;
    3) echo "AVISO: $name não encontrou a âncora (o Mesa mudou); nada foi alterado por ele"
       if [ "${name#perf_}" != "$name" ] && [ "$PERF_STRICT" = "1" ]; then
         echo "ERRO: variante perf sem o patch de PWR_MAX seria igual à base. Abortando."
         echo "      (PERF_STRICT=0 ignora isto; veja patches/README.md para reancorar)"
         exit 1
       fi ;;
    *) echo "ERRO: $name falhou (código $rc)"; exit 1 ;;
  esac
done
echo "APPLIED=$APPLIED"
