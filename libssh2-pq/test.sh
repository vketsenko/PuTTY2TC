#!/usr/bin/env bash
# Tests a libssh2.dll with the real Total Commander SFTP plugin (sftpplug.wfx64), without Windows:
# the plugin runs under Wine, driven by test-host.c, against a local OpenSSH server. See README.md.
#
# Runs in WSL / Ubuntu 24.04 without root. Run build.sh first: this script uses its work folder
# (cross-compiler, OpenSSL tarball, plugin package, the DLL).
#
# Usage:   test.sh [work-folder] [dll]     (defaults: ~/.cache/libssh2-pq and <work-folder>/out/libssh2.dll)
# Exit code 0 = every case passed.
#
# Settings (environment variables): OPENSSL_VER, OPENSSH_VER, PORT_PQ, PORT_DEF
set -euo pipefail

OPENSSL_VER=${OPENSSL_VER:-3.5.10}
OPENSSH_VER=${OPENSSH_VER:-10.2p1}     # the version of Ubuntu 26.04
PORT_PQ=${PORT_PQ:-22022}              # test server that allows only post-quantum key exchange
PORT_DEF=${PORT_DEF:-22023}            # test server with OpenSSH's default settings

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
W=$(realpath -m "${1:-${XDG_CACHE_HOME:-$HOME/.cache}/libssh2-pq}")
DLL=$(realpath -m "${2:-$W/out/libssh2.dll}")
export TMPDIR="$W/tmp"
export PATH="$W/mingw/usr/bin:$PATH"

[ -x "$W/mingw/usr/bin/x86_64-w64-mingw32-gcc" ] || { echo "No cross-compiler in $W - run build.sh first"; exit 2; }
[ -f "$W/dl/openssl-$OPENSSL_VER.tar.gz" ]      || { echo "No OpenSSL tarball in $W/dl - run build.sh first"; exit 2; }
[ -f "$W/dl/sftpplug.zip" ]                      || { echo "No plugin package in $W/dl - run build.sh first"; exit 2; }
[ -f "$DLL" ]                                    || { echo "DLL not found: $DLL"; exit 2; }

echo "== 1/5 Wine"
WINELIB="$W/wine/usr/lib"
if [ ! -x "$WINELIB/wine/wine64" ]; then
  mkdir -p "$W/winedebs" "$W/wine"
  (cd "$W/winedebs" && apt-get download wine64 libwine libz-mingw-w64)
  for d in "$W"/winedebs/*.deb; do dpkg -x "$d" "$W/wine"; done
  # Ubuntu's "wineserver" is a wrapper script with /usr paths; use the binary next to it
  mv "$WINELIB/wine/wineserver" "$WINELIB/wine/wineserver.orig"
  ln -s wineserver64 "$WINELIB/wine/wineserver"
  # Wine's user32.dll needs zlib1.dll
  cp "$W/wine/usr/x86_64-w64-mingw32/lib/zlib1.dll" "$WINELIB/x86_64-linux-gnu/wine/x86_64-windows/zlib1.dll"
fi
export WINEPREFIX="$W/wineprefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
unset DISPLAY WAYLAND_DISPLAY WINEDLLPATH
WINE="$WINELIB/wine/wine64"
if [ ! -f "$WINEPREFIX/drive_c/windows/system32/zlib1.dll" ]; then
  "$WINE" cmd /c exit > "$W/tmp/wineboot.log" 2>&1 || true      # creates the Wine profile
  [ -d "$WINEPREFIX/drive_c/windows/system32" ] || { echo "Wine could not create its profile, see $W/tmp/wineboot.log"; exit 1; }
  cp "$W/wine/usr/x86_64-w64-mingw32/lib/zlib1.dll" "$WINEPREFIX/drive_c/windows/system32/zlib1.dll"
fi

echo "== 2/5 OpenSSL $OPENSSL_VER (static, Linux) for the test server"
if [ ! -f "$W/prefix-nat-$OPENSSL_VER/lib/libcrypto.a" ]; then
  mkdir -p "$W/build-nat"
  tar xzf "$W/dl/openssl-$OPENSSL_VER.tar.gz" -C "$W/build-nat"
  (cd "$W/build-nat/openssl-$OPENSSL_VER"
   ./Configure --prefix="$W/prefix-nat-$OPENSSL_VER" --libdir=lib \
      no-shared no-tests no-docs no-apps no-autoload-config no-engine no-module > "$W/build-nat/configure.log"
   make -j"$(nproc)" > "$W/build-nat/make.log" 2>&1
   make install_sw >> "$W/build-nat/make.log" 2>&1)
fi

echo "== 3/5 OpenSSH $OPENSSH_VER test server"
OSSH="$W/ossh-$OPENSSH_VER"
if [ ! -x "$OSSH/sbin/sshd" ]; then
  [ -f "$W/dl/openssh-$OPENSSH_VER.tar.gz" ] || \
    curl -fsSL -o "$W/dl/openssh-$OPENSSH_VER.tar.gz" "https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-$OPENSSH_VER.tar.gz"
  mkdir -p "$W/build-ossh" "$W/ossh-empty"
  tar xzf "$W/dl/openssh-$OPENSSH_VER.tar.gz" -C "$W/build-ossh"
  (cd "$W/build-ossh/openssh-$OPENSSH_VER"
   LIBS="-ldl -lpthread" ./configure --prefix="$OSSH" --with-privsep-path="$W/ossh-empty" \
      --with-ssl-dir="$W/prefix-nat-$OPENSSL_VER" --without-zlib --without-pam > "$W/build-ossh/configure.log" 2>&1
   make -j"$(nproc)" > "$W/build-ossh/make.log" 2>&1
   make install-nokeys >> "$W/build-ossh/make.log" 2>&1)
fi

echo "== 4/5 test run"
RUN="$W/test/run-$(date +%Y%m%d-%H%M%S)"
K="$RUN/keys"
mkdir -p "$K" "$RUN/data" "$RUN/plugin"
python3 -I -c "import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$W/dl/sftpplug.zip" "$RUN/plugin"
x86_64-w64-mingw32-gcc -O1 -Wall -o "$RUN/host.exe" "$HERE/test-host.c"
head -c 3000001 /dev/urandom > "$RUN/local.bin"

"$OSSH/bin/ssh-keygen" -q -t ed25519 -N "" -f "$K/host_ed25519"
"$OSSH/bin/ssh-keygen" -q -t rsa -b 3072 -N "" -f "$K/host_rsa"
"$OSSH/bin/ssh-keygen" -q -t rsa -b 3072 -m PEM -N "" -f "$K/client_rsa.pem"     # "BEGIN RSA PRIVATE KEY"
"$OSSH/bin/ssh-keygen" -q -t ed25519 -N "" -f "$K/client_ed25519"
cat "$K/client_rsa.pem.pub" "$K/client_ed25519.pub" > "$K/authorized_keys"
chmod 600 "$K/authorized_keys"

sshd_conf() {   # port, extra line
  cat > "$RUN/sshd_$1.conf" <<EOF
Port $1
ListenAddress 127.0.0.1
HostKey $K/host_ed25519
HostKey $K/host_rsa
PidFile $RUN/sshd_$1.pid
AuthorizedKeysFile $K/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
StrictModes no
Subsystem sftp internal-sftp
LogLevel VERBOSE
$2
EOF
}
sshd_conf "$PORT_PQ" "KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com"
sshd_conf "$PORT_DEF" ""

PIDS=()
stop_servers() { [ ${#PIDS[@]} -eq 0 ] || kill "${PIDS[@]}" 2>/dev/null || true; }
trap stop_servers EXIT
for p in "$PORT_PQ" "$PORT_DEF"; do
  "$OSSH/sbin/sshd" -D -e -f "$RUN/sshd_$p.conf" > "$RUN/sshd_$p.log" 2>&1 &
  PIDS+=($!)
done
for p in "$PORT_PQ" "$PORT_DEF"; do
  ok=0
  for _ in $(seq 1 30); do
    if (echo > "/dev/tcp/127.0.0.1/$p") 2>/dev/null; then ok=1; break; fi
    sleep 0.3
  done
  [ "$ok" = 1 ] || { echo "The test server on port $p did not start, see $RUN/sshd_$p.log"; exit 1; }
done

win() { printf 'Z:%s' "${1//\//\\}"; }       # Linux path -> path as Wine sees it
REMOTE=${RUN#/}/data; REMOTE=${REMOTE//\//\\}
FAILED=0
printf '\n%-34s %-8s %s\n' "case" "result" "key exchange"

run_case() {   # name, dll, port, private key, expected key exchange ("-" = the connection must fail)
  local name=$1 dll=$2 port=$3 key=$4 expect=$5 dir="$RUN/$1" log="$RUN/$1.log" kex result
  mkdir -p "$dir/64" "$dir/ini"
  cp "$RUN/plugin/sftpplug.wfx64" "$dir/"
  cp "$dll" "$dir/64/libssh2.dll"
  printf '[test]\r\nserver=127.0.0.1:%s\r\nuser=%s\r\npubkeyfile=%s\r\nprivkeyfile=%s\r\ndetailedlog=1\r\n' \
    "$port" "$(id -un)" "$(win "$key.pub")" "$(win "$key")" > "$dir/ini/sftpplug.ini"
  (cd "$dir" && timeout 150 "$WINE" "$RUN/host.exe" "$(win "$dir/sftpplug.wfx64")" "$(win "$dir/ini")" test "$REMOTE" \
      "$(win "$RUN/local.bin")" "$(win "$RUN/back_$name.bin")" > "$log" 2>&1) || true
  kex=$(grep -a -o 'Key exchange method: [^[:space:]]*' "$log" | head -1 | cut -d' ' -f4 || true)
  if [ "$expect" = "-" ]; then
    if grep -a -q 'RESULT: OK' "$log"; then result=FAIL; else result=pass; kex="(refused, as expected)"; fi
  elif grep -a -q 'RESULT: OK' "$log" && [ "$kex" = "$expect" ] && cmp -s "$RUN/local.bin" "$RUN/back_$name.bin"; then
    result=pass
  else
    result=FAIL
  fi
  [ "$result" = pass ] || FAILED=1
  printf '%-34s %-8s %s\n' "$name" "$result" "${kex:-none}"
}

OFFICIAL="$RUN/plugin/64/libssh2.dll"
run_case official-dll_default-server  "$OFFICIAL" "$PORT_DEF" "$K/client_ed25519" curve25519-sha256
run_case official-dll_pq-only-server  "$OFFICIAL" "$PORT_PQ"  "$K/client_ed25519" -
run_case new-dll_default-server       "$DLL"      "$PORT_DEF" "$K/client_rsa.pem" mlkem768x25519-sha256
run_case new-dll_pq-only_rsa-pem-key  "$DLL"      "$PORT_PQ"  "$K/client_rsa.pem" mlkem768x25519-sha256
run_case new-dll_pq-only_ed25519-key  "$DLL"      "$PORT_PQ"  "$K/client_ed25519" mlkem768x25519-sha256

echo
echo "== 5/5 result"
echo "DLL tested: $DLL"
echo "            sha256 $(sha256sum "$DLL" | cut -d' ' -f1)"
echo "Logs:       $RUN"
if [ "$FAILED" = 0 ]; then echo "ALL PASSED"; else echo "FAILED - read the .log file of the failed case"; exit 1; fi
