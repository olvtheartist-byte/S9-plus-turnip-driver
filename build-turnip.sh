#!/usr/bin/env bash
# Compila o driver Turnip (Mesa/freedreno Vulkan) para Adreno 630 (S9+ / SD845), Android aarch64 via KGSL.
# Uso: bash build-turnip.sh   (Ubuntu 22.04/24.04 x86_64, ou GitHub Actions)
# Variáveis: MESA_REF (branch/tag/commit), MESA_REPO, NDK_VER, SDK_VER, NDK_ROOT, JOBS
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MESA_REPO="${MESA_REPO:-https://gitlab.freedesktop.org/mesa/mesa.git}"
MESA_REF="${MESA_REF:-main}"
NDK_VER="${NDK_VER:-r27c}"
SDK_VER="${SDK_VER:-29}"          # Android 10 (API 29) = base segura para o S9+
WORK="${WORK:-$HERE/work}"
OUT="${OUT:-$HERE/out}"
JOBS="${JOBS:-$(nproc)}"
log(){ printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

log "1/6 Dependências do host"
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

log "4/6 Patches locais (patches/*.patch)"
shopt -s nullglob
for p in "$HERE"/patches/*.patch; do
  echo "aplicando $(basename "$p")"
  git -C mesa apply --3way "$p"
done
shopt -u nullglob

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
c_args = ['-O3', '-mtune=cortex-a75', '-w']
cpp_args = ['-O3', '-mtune=cortex-a75', '-w', '-Wno-c++11-narrowing']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
CROSS

cd "$WORK/mesa"
# libdrm: o Mesa atual exige o pacote; compilamos como subprojeto para Android
if [ ! -f subprojects/libdrm.wrap ]; then
  meson wrap install libdrm
fi
rm -rf build-a630
meson setup build-a630 \
  --cross-file "$WORK/android-aarch64.ini" \
  --force-fallback-for=libdrm \
  -Dbuildtype=release -Db_lto=false -Dstrip=true \
  -Dplatforms=android -Dplatform-sdk-version="$SDK_VER" -Dandroid-stub=true \
  -Dandroid-libbacktrace=disabled \
  -Dgallium-drivers= -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl \
  -Dvulkan-beta=true -Degl=disabled -Dgbm=disabled -Dglx=disabled \
  -Dxmlconfig=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled
ninja -C build-a630 -j"$JOBS"

log "6/6 Empacotar (formato AdrenoTools)"
PKG="$WORK/pkg"; rm -rf "$PKG"; mkdir -p "$PKG"
LIB="$(find build-a630 -name 'libvulkan_freedreno.so' | head -n1)"
cp "$LIB" "$PKG/vulkan.adreno.so"
patchelf --set-soname vulkan.adreno.so "$PKG/vulkan.adreno.so"
DATE="$(date +%Y%m%d)"
cat > "$PKG/meta.json" <<META
{
  "schemaVersion": 1,
  "name": "Turnip A630 Mesa $MESA_VER ($MESA_SHA)",
  "description": "Turnip otimizado para Adreno 630 (Snapdragon 845 / Galaxy S9+). Build $DATE.",
  "author": "turnip-s9plus-kit",
  "packageVersion": "1",
  "vendor": "Mesa",
  "driverVersion": "Vulkan Mesa $MESA_VER",
  "minApi": 28,
  "libraryName": "vulkan.adreno.so"
}
META
# checagem de sanidade: o driver precisa exportar a entrada do loader Vulkan
if "$BIN/llvm-nm" -D "$PKG/vulkan.adreno.so" | grep -q vk_icdGetInstanceProcAddr; then
  echo "OK: entrada ICD encontrada"
else
  echo "AVISO: vk_icdGetInstanceProcAddr não encontrado no .so"
fi
ZIP="$OUT/turnip-a630-mesa${MESA_VER}-${MESA_SHA}-${DATE}.zip"
(cd "$PKG" && zip -9 "$ZIP" vulkan.adreno.so meta.json)
log "PRONTO: $ZIP"
