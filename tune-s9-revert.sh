#!/system/bin/sh
# Desfaz o tune-s9.sh restaurando os valores originais guardados.
SAVE="${SAVE:-/data/local/tmp/tune-s9.saved}"
[ -s "$SAVE" ] || { echo "nada a reverter ($SAVE vazio ou ausente); reinicie o celular se precisar"; exit 0; }
while IFS='=' read -r f v; do
  [ -w "$f" ] && echo "$v" > "$f" && echo "ok   $f = $v" || echo "skip $f"
done < "$SAVE"
rm -f "$SAVE"
echo "revertido."
