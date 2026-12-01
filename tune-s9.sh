#!/system/bin/sh
# SÓ COM ROOT. Fixa a GPU no clock máximo e o cluster GRANDE da CPU em "performance".
# Guarda os valores originais e permite voltar sem reiniciar: sh tune-s9-revert.sh
# (reiniciar o celular também reverte tudo).
#
# Mudanças em relação à versão anterior:
#  - NÃO desliga mais o throttling térmico (podia causar desligamento súbito e dano à bateria;
#    o S9+ reduz clock por temperatura de qualquer forma, e clock estável rende mais que pico).
#  - Só o cluster grande (Cortex-A75) vai pra "performance"; o pequeno continua no governor
#    normal e não gasta orçamento térmico à toa.
K="${KGSL:-/sys/class/kgsl/kgsl-3d0}"
CF="${CPUFREQ:-/sys/devices/system/cpu/cpufreq}"
SAVE="${SAVE:-/data/local/tmp/tune-s9.saved}"
[ -f "$SAVE" ] || : > "$SAVE"

w() {  # w <arquivo> <valor>  (guarda o original só na primeira vez)
  f="$1"; v="$2"
  if [ ! -w "$f" ]; then echo "skip $f"; return; fi
  grep -q "^$f=" "$SAVE" 2>/dev/null || echo "$f=$(cat "$f")" >> "$SAVE"
  echo "$v" > "$f" && echo "ok   $f = $v"
}

MAX=$(cat "$K/devfreq/max_freq" 2>/dev/null)
[ -n "$MAX" ] && w "$K/devfreq/min_freq" "$MAX"
w "$K/force_clk_on" 1
w "$K/force_bus_on" 1
w "$K/force_rail_on" 1
w "$K/idle_timer" 10000
w "$K/devfreq/governor" performance

best=0; bigp=""
for p in "$CF"/policy*; do
  m=$(cat "$p/cpuinfo_max_freq" 2>/dev/null)
  [ -n "$m" ] || continue
  if [ "$m" -gt "$best" ]; then best="$m"; bigp="$p"; fi
done
[ -n "$bigp" ] && w "$bigp/scaling_governor" performance

echo "feito. Para voltar: sh tune-s9-revert.sh"
