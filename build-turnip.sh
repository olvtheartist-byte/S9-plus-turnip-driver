#!/usr/bin/env bash
# Compila o driver Turnip (Mesa/freedreno Vulkan) para Adreno 630 (S9+ / SD845), Android aarch64 via KGSL.
# Uso: bash build-turnip.sh   (Ubuntu 22.04/24.04 x86_64, ou GitHub Actions)
# Variáveis: MESA_REF (branch/tag/commit/latest-stable/previous-stable), MESA_REPO, NDK_VER, SDK_VER, NDK_ROOT, JOBS
#   VARIANT   base | perf   (padrão base). perf = base + pedido de GPU PWR_MAX ao KGSL (sem root)
#   CPU_FLAG  padrão -mcpu=cortex-a75 (Kryo 385 Gold). Se der SIGILL: CPU_FLAG=-mtune=cortex-a75
#   LTO       auto | 1 | 0   (auto = tenta ThinLTO e cai pra sem LTO se o link falhar)
#   PERF_STRICT  padrão 1: a variante perf falha se o patch PWR_MAX não encaixar no Mesa
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MESA_REPO="${MESA_REPO:-https://gitlab.freedesktop.org/mesa/mesa.git}"
MESA_REF="${MESA_REF:-main}"
NDK_VER="${NDK_VER:-r27c}"
SDK_VER="${SDK_VER:-29}"                    # Android 10 (API 29) = base segura para o S9+
VARIANT="${VARIANT:-base}"
CPU_FLAG="${CPU_FLAG:--mcpu=cortex-a75}"
LTO="${LTO:-auto}"
WORK="${WORK:-$HERE/work}"
OUT="${OUT:-$HERE/out}"
JOBS="${JOBS:-$(nproc)}"
case "$VARIANT" in base|perf) ;; *) echo "VARIANT inválida: $VARIANT (use base ou perf)"; exit 1 ;; esac

log(){ printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

log "1/6 Dependências do host (variante: $VARIANT)"
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo apt-get install -y git curl unzip zip ccache patchelf build-essential pkg-config \
    ninja-build python3-pip python3-mako python3-yaml glslang-tools bison flex
fi
python3 -m pip install --user --break-system-packages -U meson mako pyyaml packaging 2>/dev/null \
  || python3 -m pip install --user -U meson mako pyyaml packaging
export PATH="$HOME/.local/bin:$PATH"

log "2/6 Android NDK"
mkdir -p "$WORK" "$OUT"
NDK_DIR="${NDK_ROOT:-${ANDROID_NDK_LATEST_HOME:-}}"
if [ -z "$NDK_DIR" ] || [ ! -d "$NDK_DIR" ]; then
  cd "$WORK"
  if [ ! -d "android-ndk-$NDK_VER" ]; then
    curl -fL -o ndk.zip "https://dl.google.com/android/repository/android-ndk-$NDK_VER-linux.zip"
    unzip -q ndk.zip
  fi
  NDK_DIR="$WORK/android-ndk-$NDK_VER"
fi
BIN="$NDK_DIR/toolchains/llvm/prebuilt/linux-x86_64/bin"
[ -x "$BIN/aarch64-linux-android$SDK_VER-clang" ] || { echo "NDK inválido: $NDK_DIR"; exit 1; }

log "3/6 Mesa ($MESA_REF)"
cd "$WORK"
if [ ! -d mesa ]; then git clone --filter=blob:none "$MESA_REPO" mesa; fi
git -C mesa fetch --all --tags -q
if [ "$MESA_REF" = "latest-stable" ]; then
  MESA_REF="$(git -C mesa tag -l 'mesa-[0-9]*.[0-9]*.[0-9]*' | grep -v -- '-rc' | sort -V | tail -1)"
  echo "latest-stable = $MESA_REF"
fi
if [ "$MESA_REF" = "previous-stable" ]; then
  TAGS="$(git -C mesa tag -l 'mesa-[0-9]*.[0-9]*.[0-9]*' | grep -v -- '-rc' | sort -V)"
  LAST_MINOR="$(echo "$TAGS" | tail -1 | sed -E 's/^(mesa-[0-9]+\.[0-9]+)\..*/\1/')"
  MESA_REF="$(echo "$TAGS" | grep -v "^${LAST_MINOR}\." | tail -1)"
  echo "previous-stable = $MESA_REF"
fi
git -C mesa checkout -f "$MESA_REF"
git -C mesa reset --hard "origin/$MESA_REF" 2>/dev/null || true
MESA_VER="$(cat mesa/VERSION)"
MESA_SHA="$(git -C mesa rev-parse --short HEAD)"

log "4/6 Patches (variante $VARIANT)"
PATCH_LOG="$(mktemp)"
bash "$HERE/tools/apply-patches.sh" "$WORK/mesa" "$VARIANT" 2>&1 | tee "$PATCH_LOG"
APPLIED="$(sed -n 's/^APPLIED=//p' "$PATCH_LOG" | tail -1)"; APPLIED="${APPLIED:-0}"

log "5/6 Configurar e compilar"
cat > "$WORK/android-aarch64.ini" <<CROSS
[binaries]
ar = '$BIN/llvm-ar'
c = ['ccache', '$BIN/aarch64-linux-android$SDK_VER-clang']
cpp = ['ccache', '$BIN/aarch64-linux-android$SDK_VER-clang++', '-fno-exceptions', '-fno-unwind-tables', '-fno-asynchronous-unwind-tables', '-static-libstdc++']
c_ld = 'lld'
cpp_ld = 'lld'
strip = '$BIN/llvm-strip'
pkg-config = ['env', 'PKG_CONFIG_LIBDIR=NDKDIR/pkgconfig', '/usr/bin/pkg-config']

[built-in options]
c_args = ['-O3', '$CPU_FLAG', '-w']
cpp_args = ['-O3', '$CPU_FLAG', '-w', '-Wno-c++11-narrowing']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
CROSS

cd "$WORK/mesa"
if [ ! -f subprojects/libdrm.wrap ]; then
  meson wrap install libdrm
fi

build_with() {  # $1 = true|false (LTO)
  rm -rf build-a630
  local lto_args=(-Db_lto=false)
  [ "$1" = "true" ] && lto_args=(-Db_lto=true -Db_lto_mode=thin)
  meson setup build-a630 \
    --cross-file "$WORK/android-aarch64.ini" \
    --force-fallback-for=libdrm \
    -Dbuildtype=release -Db_ndebug=true -Dstrip=true "${lto_args[@]}" \
    -Dplatforms=android -Dplatform-sdk-version="$SDK_VER" -Dandroid-stub=true \
    -Dandroid-libbacktrace=disabled \
    -Dgallium-drivers= -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl \
    -Dvulkan-beta=true -Degl=disabled -Dgbm=disabled -Dglx=disabled \
    -Dxmlconfig=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
  && ninja -C build-a630 -j"$JOBS"
}

LTO_USED="$LTO"
case "$LTO" in
  1|true)  build_with true;  LTO_USED=thin ;;
  0|false) build_with false; LTO_USED=off ;;
  *)       if build_with true; then LTO_USED=thin; else
             echo "AVISO: ThinLTO falhou, recompilando sem LTO"; build_with false; LTO_USED=off; fi ;;
esac

log "6/6 Empacotar (formato AdrenoTools)"
PKG="$WORK/pkg"; rm -rf "$PKG"; mkdir -p "$PKG"
LIB="$(find build-a630 -name 'libvulkan_freedreno.so' | head -n1)"
[ -n "$LIB" ] || { echo "ERRO: libvulkan_freedreno.so não foi gerada"; exit 1; }
cp "$LIB" "$PKG/vulkan.adreno.so"
patchelf --set-soname vulkan.adreno.so "$PKG/vulkan.adreno.so"

SIZE_BEFORE="$(stat -c %s "$PKG/vulkan.adreno.so")"
"$BIN/llvm-strip" --strip-all "$PKG/vulkan.adreno.so"   # o build antigo saía com debug_info (~11 MB)
echo "strip: $SIZE_BEFORE -> $(stat -c %s "$PKG/vulkan.adreno.so") bytes"

if "$BIN/llvm-nm" -D "$PKG/vulkan.adreno.so" | grep -q vk_icdGetInstanceProcAddr; then
  echo "OK: entrada ICD encontrada"
else
  echo "ERRO: vk_icdGetInstanceProcAddr ausente, o driver não carregaria"; exit 1
fi

TAG=""
if [ "$VARIANT" = "perf" ]; then
  if grep -aq TU_S9_PWR_MAX_V1 "$PKG/vulkan.adreno.so"; then
    echo "OK: marcador PWR_MAX presente no binário"
    TAG=" [perf]"
  elif [ "${PERF_STRICT:-1}" = "1" ]; then
    echo "ERRO: variante perf sem o marcador PWR_MAX no binário"; exit 1
  else
    echo "AVISO: sem marcador PWR_MAX; este zip é igual à base"
    TAG=" [perf SEM patch]"
  fi
fi

DATE="$(date +%Y%m%d)"
cat > "$PKG/meta.json" <<META
{
  "schemaVersion": 1,
  "name": "Turnip A630 Mesa $MESA_VER ($MESA_SHA)$TAG",
  "description": "Turnip para Adreno 630 (Snapdragon 845 / Galaxy S9+). Variante $VARIANT. Build $DATE. $CPU_FLAG, LTO=$LTO_USED, patches=$APPLIED.",
  "author": "turnip-s9plus-kit",
  "packageVersion": "3",
  "vendor": "Mesa",
  "driverVersion": "Vulkan Mesa $MESA_VER",
  "minApi": 28,
  "libraryName": "vulkan.adreno.so"
}
META

ZIP="$OUT/turnip-a630-mesa${MESA_VER}-${MESA_SHA}-${DATE}-${VARIANT}.zip"
rm -f "$ZIP"
(cd "$PKG" && zip -9 "$ZIP" vulkan.adreno.so meta.json)
log "PRONTO: $ZIP"
