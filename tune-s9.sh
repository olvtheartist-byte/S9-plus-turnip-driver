#!/system/bin/sh
# SÓ COM ROOT.  Uso:  sh tune-s9.sh        -> trava GPU/CPU no máximo
#                     sh tune-s9.sh restore -> devolve os valores originais
# O S9+ vai reduzir clock por temperatura de qualquer forma; isso só evita o "sobe e desce" do governor.
K=/sys/class/kgsl/kgsl-3d0
BAK=/data/local/tmp/s9_tune.bak

w(){ if [ -w "$1" ]; then
       [ "$MODE" = "tune" ] && echo "$1 $(cat "$1" 2>/dev/null)" >> "$BAK"
       echo "$2" > "$1" && echo "ok   $1 = $2"
     else echo "skip $1"; fi; }

if [ "$1" = "restore" ]; then
  [ -f "$BAK" ] || { echo "nada para restaurar"; exit 1; }
  while read -r f v; do [ -w "$f" ] && echo "$v" > "$f" && echo "restaurado $f = $v"; done < "$BAK"
  rm -f "$BAK"; echo "feito."; exit 0
fi

MODE=tune; rm -f "$BAK"
MAX=$(cat $K/devfreq/max_freq 2>/dev/null)
[ -n "$MAX" ] && w $K/devfreq/min_freq "$MAX"
w $K/force_clk_on 1
w $K/force_bus_on 1
w $K/force_rail_on 1
w $K/idle_timer 10000
w $K/throttling 0
w $K/devfreq/governor performance
for p in /sys/devices/system/cpu/cpufreq/policy*; do w $p/scaling_governor performance; done
echo "feito. Para reverter: sh tune-s9.sh restore (ou reinicie)."
