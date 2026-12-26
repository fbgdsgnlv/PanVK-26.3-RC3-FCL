#!/bin/bash
set -euxo pipefail

{
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl git xz-utils unzip \
    build-essential meson ninja-build pkg-config bison flex \
    python3 python3-mako python3-packaging python3-yaml \
    clang-21 llvm-21-dev libclang-21-dev libclc-21-dev libllvmspirvlib-21-dev \
    spirv-tools glslang-tools \
    libdrm-dev libexpat1-dev zlib1g-dev libudev-dev \
    libxcb1-dev libx11-dev libx11-xcb-dev libxshmfence-dev \
    libxcb-dri3-dev libxcb-present-dev libxcb-randr0-dev \
    libxcb-xfixes0-dev libxcb-shm0-dev libxcb-sync-dev
} > /tmp/apt.log 2>&1 || { echo "APT FAILED"; tail -n 60 /tmp/apt.log; exit 1; }
echo "apt OK"

cd /tmp
curl -fsSL --retry 5 -o ndk.zip https://dl.google.com/android/repository/android-ndk-r31-beta1-linux-x86_64.zip
unzip -q ndk.zip
test -x /tmp/android-ndk-r31-beta1/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android29-clang
export ANDROID_NDK_ROOT=/tmp/android-ndk-r31-beta1
echo "ndk OK"

{
  cd /tmp
  rm -rf src
  git clone --depth 1 --branch panvk-kbase-v26.3.1 --filter=blob:none --sparse https://github.com/zenithblue-oss/panvk-kbase-android.git src
  cd src
  git sparse-checkout set scripts patches profiles meson docs
  curl -fL --retry 5 -o /tmp/mesa.tar.gz "https://gitlab.freedesktop.org/mesa/mesa/-/archive/5a07217f034b3e50d8c7c7794f97a2df1742613b/mesa-5a07217f034b3e50d8c7c7794f97a2df1742613b.tar.gz"
  tar -tzf /tmp/mesa.tar.gz | head -1
  mkdir -p work/mesa
  tar -xzf /tmp/mesa.tar.gz -C work/mesa --strip-components=1
  curl -fL --retry 5 -o /tmp/016.patch https://raw.githubusercontent.com/Llerey/panvk-kbase-android/panvk-kbase-v0.1.0-rc3-fcl1.2/patches/android/016-native-buffer-dma-buf-import.patch
  curl -fL --retry 5 -o /tmp/112.patch https://raw.githubusercontent.com/Llerey/panvk-kbase-android/panvk-kbase-v0.1.0-rc3-fcl1.2/patches/csf-v11/112-kbase-native-buffer-release-sync.patch
  test -s /tmp/016.patch
  test -s /tmp/112.patch
} > /tmp/fetch.log 2>&1 || { echo "FETCH FAILED"; tail -n 80 /tmp/fetch.log; exit 1; }
echo "fetch OK"

{
  cd /tmp/src
  ./scripts/apply-patches.sh --profile g615-v11-csf
  git -C work/mesa apply --recount -v /tmp/016.patch
  git -C work/mesa apply --recount -v /tmp/112.patch
  python3 - <<'PY'
p = "work/mesa/src/panfrost/vulkan/panvk_cmd_pool.c"
t = open(p).read()
t = t.replace("#define PANVK_CMD_POOL_BO_POOLS 6",
              "#define PANVK_CMD_POOL_BO_POOLS 5", 1)
old = ("   out[3] = &pool->gs_bo_pool;\n"
       "   out[4] = &pool->tls_bo_pool;\n"
       "   out[5] = &pool->tls_big_bo_pool;")
new = ("   out[3] = &pool->tls_bo_pool;\n"
       "   out[4] = &pool->tls_big_bo_pool;")
assert old in t
open(p, "w").write(t.replace(old, new, 1))
print("patched panvk_cmd_pool.c (skip jm-v7-wip gs pool)")
PY
} > /tmp/apply.log 2>&1 || { echo "APPLY FAILED"; tail -n 80 /tmp/apply.log; exit 1; }
echo "apply OK"

{
  cd /tmp/src
  export PANVK_JOBS=4
  ./scripts/build-android.sh --profile g615-v11-csf --api 29
} > /tmp/build.log 2>&1 || { echo "BUILD FAILED"; tail -n 120 /tmp/build.log; exit 1; }
echo "build OK"
ls -lh /tmp/src/dist/android-g615-v11-csf/libvulkan_panfrost.so
