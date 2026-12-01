#!/usr/bin/env bash
# Turnip (Mesa freedreno Vulkan) para Adreno 630 (S9+ / SD845) — Android aarch64 via KGSL.
# Uso: bash build-turnip.sh   (Ubuntu 22.04/24.04 x86_64 ou GitHub Actions)
# Variáveis: MESA_REF (branch/tag/SHA ou "known-good"), MESA_REPO, NDK_VER, SDK_VER, NDK_ROOT, JOBS
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MESA_REPO="${MESA_REPO:-https://gitlab.freedesktop.org/mesa/mesa.git}"
MESA_REF="${MESA_REF:-known-good}"
KNOWN_GOOD="5da990e6fff"          # commit que já compilou com sucesso (Mesa 27.0.0-devel)
[ "$MESA_REF" = "known-good" ] && MESA_REF="$KNOWN_GOOD"
NDK_VER="${NDK_VER:-r27c}"
SDK_VER="${SDK_VER:-29}"          # Android 10 (API 29) = base segura p/ S9+
WORK="${WORK:-$HERE/work}"
OUT="${OUT:-$HERE/out}"
JOBS="${JOBS:-$(nproc)}"
log(){ printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die(){ printf '\n\033[1;31mERRO: %s\033[0m\n' "$*" >&2; exit 1; }

log "1/7 Dependências do host"
if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo apt-get install -y git curl unzip zip ccache patchelf build-essential pkg-config \
    ninja-build python3-pip python3-mako python3-yaml glslang-tools bison flex
fi
python3 -m pip install --user --break-system-packages -U meson mako pyyaml packaging 2>/dev/null \
  || python3 -m pip install --user -U meson mako pyyaml packaging
export PATH="$HOME/.local/bin:$PATH"
export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"; export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-2G}"

log "2/7 Android NDK"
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
[ -x "$BIN/aarch64-linux-android$SDK_VER-clang" ] || die "NDK inválido: $NDK_DIR"

log "3/7 Mesa ($MESA_REF)"
cd "$WORK"
[ -d mesa ] || git clone --filter=blob:none "$MESA_REPO" mesa
git -C mesa fetch --all --tags -q
git -C mesa checkout -f "$MESA_REF"
git -C mesa reset --hard "origin/$MESA_REF" 2>/dev/null || true   # só vale p/ branch
git -C mesa clean -fdq
MESA_VER="$(cat mesa/VERSION)"
MESA_SHA="$(git -C mesa rev-parse --short=11 HEAD)"
echo "Mesa $MESA_VER @ $MESA_SHA"

log "4/7 Patches locais (patches/*.patch)"
shopt -s nullglob
for p in "$HERE"/patches/*.patch; do
  echo "verificando $(basename "$p")"
  if git -C mesa apply --check --3way "$p" 2>/dev/null; then
    git -C mesa apply --3way "$p"; echo "  aplicado"
  else
    [ "${PATCH_SOFT:-0}" = "1" ] && { echo "  FALHOU (ignorado, PATCH_SOFT=1)"; continue; }
    die "patch $(basename "$p") não aplica neste commit do Mesa. Use MESA_REF=known-good ou refaça o patch."
  fi
done
shopt -u nullglob

log "5/7 Configurar"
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
c_args = ['-O3', '-g0', '-mtune=cortex-a75', '-ffunction-sections', '-fdata-sections']
cpp_args = ['-O3', '-g0', '-mtune=cortex-a75', '-ffunction-sections', '-fdata-sections']
c_link_args = ['-Wl,--gc-sections', '-Wl,--icf=safe', '-Wl,-O2', '-Wl,--as-needed']
cpp_link_args = ['-Wl,--gc-sections', '-Wl,--icf=safe', '-Wl,-O2', '-Wl,--as-needed']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8'
endian = 'little'
CROSS

cd "$WORK/mesa"
rm -rf build-a630
meson setup build-a630 \
  --cross-file "$WORK/android-aarch64.ini" \
  -Dbuildtype=release -Db_lto=true -Db_ndebug=true -Ddebug=false -Dstrip=true \
  -Dplatforms=android -Dplatform-sdk-version="$SDK_VER" -Dandroid-stub=true \
  -Dandroid-libbacktrace=disabled \
  -Dgallium-drivers= -Dvulkan-drivers=freedreno -Dfreedreno-kmds=kgsl \
  -Dvulkan-beta=true -Degl=disabled -Dgbm=disabled -Dglx=disabled \
  -Dxmlconfig=disabled -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled

log "6/7 Compilar"
ninja -C build-a630 -j"$JOBS"
ccache -s 2>/dev/null | head -n 8 || true

log "7/7 Empacotar (AdrenoTools) + verificar"
PKG="$WORK/pkg"; rm -rf "$PKG"; mkdir -p "$PKG"
LIB="$(find build-a630 -name 'libvulkan_freedreno.so' | head -n1)"
[ -n "$LIB" ] || die "libvulkan_freedreno.so não encontrada"
cp "$LIB" "$PKG/vulkan.adreno.so"
# strip explícito: o -Dstrip=true do meson só age no 'install', não no arquivo de build
"$BIN/llvm-strip" --strip-all "$PKG/vulkan.adreno.so"
patchelf --set-soname vulkan.adreno.so "$PKG/vulkan.adreno.so"

RE="$BIN/llvm-readelf"
"$RE" -S "$PKG/vulkan.adreno.so" | grep -q '\.debug_' && die "ainda há seções de debug no .so"
"$RE" -d "$PKG/vulkan.adreno.so" | grep -q 'vulkan.adreno.so' || die "SONAME incorreto"
grep -aq 'TU_DEBUG' "$PKG/vulkan.adreno.so" || die "binário não parece ser o Turnip"
echo "Tamanho final: $(du -h "$PKG/vulkan.adreno.so" | cut -f1)"
echo "Dependências:"; "$RE" -d "$PKG/vulkan.adreno.so" | grep NEEDED

DATE="$(date +%Y%m%d)"
cat > "$PKG/meta.json" <<META
{
  "schemaVersion": 1,
  "name": "Turnip A630 Mesa $MESA_VER ($MESA_SHA)",
  "description": "Turnip para Adreno 630 (SD845 / Galaxy S9+). Build $DATE, -O3 + LTO, sem debug.",
  "author": "turnip-s9plus-kit",
  "packageVersion": "2",
  "vendor": "Mesa",
  "driverVersion": "Vulkan Mesa $MESA_VER",
  "minApi": 28,
  "libraryName": "vulkan.adreno.so"
}
META
ZIP="$OUT/turnip-a630-mesa${MESA_VER}-${MESA_SHA}-${DATE}.zip"
rm -f "$ZIP"; (cd "$PKG" && zip -9 "$ZIP" vulkan.adreno.so meta.json)
(cd "$OUT" && sha256sum "$(basename "$ZIP")" | tee "$(basename "$ZIP").sha256")
log "PRONTO: $ZIP"
