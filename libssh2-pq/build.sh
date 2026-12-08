#!/usr/bin/env bash
# Builds a 64-bit libssh2.dll (libssh2 + OpenSSL, statically linked) for the Total Commander SFTP plugin,
# so that the plugin offers the post-quantum key exchange mlkem768x25519-sha256, and packs it into an
# installable plugin zip. See README.md.
#
# Runs in WSL / Ubuntu 24.04 without root: the mingw-w64 cross-compiler comes from Ubuntu's packages via
# "apt-get download" and is only unpacked into the work folder.
#
# Usage:   build.sh [work-folder]                (default: ~/.cache/libssh2-pq; about 1 GB, 2.6 GB after test.sh)
#          Keep the work folder on a Linux file system, not under /mnt/<Windows drive>.
# Result:  <work-folder>/out/libssh2.dll
#          <work-folder>/out/sftpplug_<version>_pq.zip
#
# Settings (environment variables):
#   OPENSSL_VER   OpenSSL release, 3.5.0 or newer (ML-KEM needs 3.5)
#   LIBSSH2_REF   libssh2 commit, tag or branch
#   PLUGIN_URL    the official 64-bit SFTP plugin package
set -euo pipefail

OPENSSL_VER=${OPENSSL_VER:-3.5.10}
LIBSSH2_REF=${LIBSSH2_REF:-53eafb186f8f2dc10600e36059f04e442821f746}   # master of 2026-12-07, tested
PLUGIN_URL=${PLUGIN_URL:-https://www.totalcommander.ch/win/fs/sftpplug.zip}

W=$(realpath -m "${1:-${XDG_CACHE_HOME:-$HOME/.cache}/libssh2-pq}")
mkdir -p "$W"/{debs,mingw,dl,tmp,out}
export TMPDIR="$W/tmp"

echo "== 1/5 cross-compiler"
if [ ! -x "$W/mingw/usr/bin/x86_64-w64-mingw32-gcc" ]; then
  (cd "$W/debs" && apt-get download gcc-mingw-w64-x86-64-win32 gcc-mingw-w64-x86-64-win32-runtime \
     gcc-mingw-w64-base binutils-mingw-w64-x86-64 mingw-w64-x86-64-dev mingw-w64-common)
  for d in "$W"/debs/*.deb; do dpkg -x "$d" "$W/mingw"; done
  ln -sf x86_64-w64-mingw32-gcc-win32 "$W/mingw/usr/bin/x86_64-w64-mingw32-gcc"
fi
export PATH="$W/mingw/usr/bin:$PATH"

echo "== 2/5 OpenSSL $OPENSSL_VER (static, Windows x64)"
if [ ! -f "$W/dl/openssl-$OPENSSL_VER.tar.gz" ]; then
  (cd "$W/dl"
   curl -fsSLO "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER/openssl-$OPENSSL_VER.tar.gz"
   curl -fsSLO "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER/openssl-$OPENSSL_VER.tar.gz.sha256")
fi
[ "$(cut -d' ' -f1 "$W/dl/openssl-$OPENSSL_VER.tar.gz.sha256")" = "$(sha256sum "$W/dl/openssl-$OPENSSL_VER.tar.gz" | cut -d' ' -f1)" ] \
  || { echo "OpenSSL tarball hash mismatch"; exit 1; }
if [ ! -f "$W/prefix-win-$OPENSSL_VER/lib/libcrypto.a" ]; then
  mkdir -p "$W/build-win"
  tar xzf "$W/dl/openssl-$OPENSSL_VER.tar.gz" -C "$W/build-win"
  (cd "$W/build-win/openssl-$OPENSSL_VER"
   ./Configure mingw64 --cross-compile-prefix=x86_64-w64-mingw32- --prefix="$W/prefix-win-$OPENSSL_VER" --libdir=lib \
      no-shared no-tests no-docs no-apps no-autoload-config no-engine no-module > "$W/build-win/configure.log"
   make -j"$(nproc)" > "$W/build-win/make.log" 2>&1
   make install_sw >> "$W/build-win/make.log" 2>&1)
fi

echo "== 3/5 libssh2 $LIBSSH2_REF"
if [ ! -d "$W/libssh2/.git" ]; then
  git clone -q https://github.com/libssh2/libssh2.git "$W/libssh2"
else
  git -C "$W/libssh2" fetch -q origin
fi
git -C "$W/libssh2" checkout -q --detach "$LIBSSH2_REF"
git -C "$W/libssh2" log -1 --format='   commit %H %cI'

cat > "$W/mingw64.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_C_COMPILER $W/mingw/usr/bin/x86_64-w64-mingw32-gcc)
set(CMAKE_RC_COMPILER $W/mingw/usr/bin/x86_64-w64-mingw32-windres)
set(CMAKE_AR $W/mingw/usr/bin/x86_64-w64-mingw32-ar)
set(CMAKE_RANLIB $W/mingw/usr/bin/x86_64-w64-mingw32-ranlib)
set(CMAKE_FIND_ROOT_PATH $W/prefix-win-$OPENSSL_VER $W/mingw/usr/x86_64-w64-mingw32)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
EOF

# libssh2 switches these off by default since 1.11.2, so they are switched back on:
#   LIBSSH2_MD5_ENABLE        REQUIRED. The plugin identifies a server by the MD5 fingerprint of its host key
#                             (libssh2_hostkey_hash MD5). Without it every connection fails right after the
#                             handshake.
#   LIBSSH2_RSA_SHA1_ENABLE,  SHA-1 RSA host key and HMAC-SHA1, the only choice of old servers (OpenSSH 5.x,
#   LIBSSH2_HMAC_SHA1_ENABLE  CentOS 6). Remove these two once such hosts are gone.
B="$W/lb-win-$(date +%Y%m%d-%H%M%S)"
cmake -S "$W/libssh2" -B "$B" -DCMAKE_TOOLCHAIN_FILE="$W/mingw64.cmake" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_FLAGS="-DLIBSSH2_MD5_ENABLE -DLIBSSH2_RSA_SHA1_ENABLE -DLIBSSH2_HMAC_SHA1_ENABLE" \
  -DBUILD_SHARED_LIBS=ON -DBUILD_STATIC_LIBS=OFF -DCRYPTO_BACKEND=OpenSSL \
  -DOPENSSL_ROOT_DIR="$W/prefix-win-$OPENSSL_VER" -DOPENSSL_USE_STATIC_LIBS=ON \
  -DENABLE_ZLIB_COMPRESSION=OFF -DENABLE_DEBUG_LOGGING=ON -DBUILD_EXAMPLES=OFF -DBUILD_TESTING=OFF \
  -DCMAKE_SHARED_LINKER_FLAGS="-static-libgcc -Wl,--nxcompat -Wl,--dynamicbase -Wl,--high-entropy-va" > "$B.configure.log"
cmake --build "$B" -j"$(nproc)" > "$B.build.log" 2>&1
x86_64-w64-mingw32-strip --strip-unneeded "$B/src/libssh2.dll"
cp "$B/src/libssh2.dll" "$W/out/libssh2.dll"

echo "== 4/5 checks"
[ "$(strings -n 8 "$W/out/libssh2.dll" | grep -cx "mlkem768x25519-sha256")" -ge 1 ] || { echo "ML-KEM is missing from the DLL"; exit 1; }
echo "   depends on: $(x86_64-w64-mingw32-objdump -p "$W/out/libssh2.dll" | awk '/DLL Name/{print $3}' | sort -u | tr '\n' ' ')"

echo "== 5/5 plugin package"
[ -f "$W/dl/sftpplug.zip" ] || curl -fsSL -o "$W/dl/sftpplug.zip" "$PLUGIN_URL"
python3 -I - "$W/dl/sftpplug.zip" "$W/out/libssh2.dll" "$W/out" <<'EOF'
import re, sys, time, zipfile
src, dll, outdir = sys.argv[1:4]
zin = zipfile.ZipFile(src)
if '64/libssh2.dll' not in zin.namelist():
    sys.exit("the plugin package has no 64/libssh2.dll - its layout changed, check it by hand")
m = re.search(r'(?im)^version=(\S+)', zin.read('pluginst.inf').decode('latin-1'))
ver = m.group(1) if m else 'unknown'
dst = f"{outdir}/sftpplug_{ver}_pq.zip"
with zipfile.ZipFile(dst, 'w', zipfile.ZIP_DEFLATED) as zout:
    for i in zin.infolist():
        if i.filename == '64/libssh2.dll':
            ni = zipfile.ZipInfo(i.filename, time.localtime()[:6])
            ni.compress_type = zipfile.ZIP_DEFLATED
            ni.external_attr = i.external_attr
            zout.writestr(ni, open(dll, 'rb').read())
        else:
            zout.writestr(i, zin.read(i.filename))
print(f"   plugin version {ver}")
EOF

echo
sha256sum "$W"/out/libssh2.dll "$W"/out/sftpplug_*_pq.zip
echo "Next: test.sh $W"
