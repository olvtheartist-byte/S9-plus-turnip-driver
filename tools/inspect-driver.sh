#!/usr/bin/env bash
# Mostra o que um vulkan.adreno.so realmente contém (strip, compilador, flags, patch PWR_MAX).
# Uso: bash tools/inspect-driver.sh vulkan.adreno.so
set -euo pipefail
SO="${1:?uso: inspect-driver.sh vulkan.adreno.so}"
file "$SO"
echo "--- compilador:";   readelf -p .comment "$SO" 2>/dev/null | head -3 || true
echo "--- debug_info?";   readelf -S "$SO" | grep -q debug_info && echo "SIM (nao stripado)" || echo "nao"
echo "--- patch PWR_MAX:"; grep -aq TU_S9_PWR_MAX_V1 "$SO" && echo "PRESENTE (variante perf)" || echo "ausente (variante base)"
echo "--- TU_DEBUG:";     strings -n 4 "$SO" | grep -xE 'sysmem|gmem|forcebin|nobin|noubwc|nolrz|nolrzfc|nomultipos|noconcurrentresolves|noconcurrentunresolves|flushall|syncdraw|perf|perfc|startup|layout|rast_order|unaligned_store|push_consts_per_stage|hiprio|dynamic|3d_load' | sort -u | tr '\n' ' '; echo
echo "--- autotune:";     strings -n 4 "$SO" | grep -E '^TU_AUTOTUNE_(ALGO|FLAGS)=(prefer_gmem|prefer_sysmem|big_gmem)$' | sort -u
echo "--- cache de shader:"; strings -n 4 "$SO" | grep -E '^MESA_SHADER_CACHE_(DIR|MAX_SIZE|DISABLE)$' | sort -u | tr '\n' ' '; echo
