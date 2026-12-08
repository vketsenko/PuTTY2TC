# Post-quantum key exchange for the Total Commander SFTP plugin

The official SFTP plugin of Total Commander (3.10) cannot connect to an SSH server that allows only
post-quantum key exchange: its `libssh2.dll` stops at `curve25519-sha256`. This folder builds a replacement
`libssh2.dll` that adds `mlkem768x25519-sha256`, the default key exchange of OpenSSH 10, and packs it into an
installable copy of the plugin.

Nothing in the plugin itself is changed. The plugin loads `libssh2.dll` at run time, so replacing that one file
is enough.

| File | What it is |
|---|---|
| `build.sh` | Builds `libssh2.dll` and the installable `sftpplug_<version>_pq.zip` |
| `test.sh` | Tests a DLL with the real plugin, without Windows |
| `test-host.c` | Small stand-in for Total Commander, used by `test.sh` |

The binaries are not kept here. `build.sh` produces them in about a minute.

## Contents

1. [Install in Total Commander](#1-install-in-total-commander)
2. [Check that it works](#2-check-that-it-works)
3. [Go back to the official plugin](#3-go-back-to-the-official-plugin)
4. [What the DLL is](#4-what-the-dll-is)
5. [Build](#5-build)
6. [Test](#6-test)
7. [Update to newer versions](#7-update-to-newer-versions)
8. [Troubleshooting](#8-troubleshooting)

## 1. Install in Total Commander

You need the 64-bit Total Commander and `sftpplug_3.10_pq.zip` (from `build.sh`, or a copy somebody built).

1. Close all SFTP connections and restart Total Commander. The DLL is locked while the plugin is loaded.
2. In a file panel, go to the folder with `sftpplug_3.10_pq.zip` and press Enter on it.
3. Total Commander offers to install the plugin. Accept, and keep the folder it proposes when the plugin is
   already installed.
4. Restart Total Commander.

Saved connections are not touched: they are in `sftpplug.ini`, which the installer does not replace.

To change only the DLL of an installed plugin 3.10, copy `libssh2.dll` over `64\libssh2.dll` in the plugin
folder. The folder is shown in Configuration → Options → Plugins → File system plugins (.WFX) → Configure.

A 32-bit Total Commander keeps using the official 32-bit `libssh2.dll` from the package, so nothing changes
for it.

## 2. Check that it works

Connect to a server and read the connection log that Total Commander shows while the plugin connects. The
line to look for:

```
Key exchange method: mlkem768x25519-sha256
```

`curve25519-sha256` in that line means the old DLL is still in use (see [Troubleshooting](#8-troubleshooting)),
or the server does not offer ML-KEM (OpenSSH older than 10.0).

Two more ways to check:

- **File size.** The new `64\libssh2.dll` is about 5.3 MB. The official one is 0.55 MB.
- **Force it.** In `sftpplug.ini`, add `prefmethod0=mlkem768x25519-sha256` under the section of a connection.
  That connection then fails instead of falling back to a classic key exchange. Remove the line afterwards
  if the same connection is also used for older servers.

## 3. Go back to the official plugin

Install the official package the same way: download `sftpplug.zip` from
<https://www.ghisler.com/plugins.htm> (SFTP), restart Total Commander, press Enter on the zip, accept.

## 4. What the DLL is

| | |
|---|---|
| libssh2 | master, commit `53eafb18` of 2026-12-07 (version string `1.11.2_DEV`), unmodified |
| OpenSSL | 3.5.10 (LTS), linked in statically |
| Target | Windows x64, needs no other DLL besides Windows' own |
| Compiler | mingw-w64 gcc 13 from Ubuntu 24.04 |

libssh2 has ML-KEM only in its development branch, and only with the OpenSSL back end. The last release
(1.11.1, October 2024) does not have it, and the plugin's own DLL uses the Windows crypto back end, which
does not have it either. That is why the build pins a commit instead of a release.

Key exchange methods offered, in this order:

```
mlkem768x25519-sha256  mlkem768nistp256-sha256  mlkem1024nistp384-sha384
curve25519-sha256  ecdh-sha2-nistp256/384/521
diffie-hellman-group-exchange-sha256  -group16-sha512  -group18-sha512  -group14-sha256
```

The server picks the first method of the client's list that it also allows. A server limited to post-quantum
methods therefore gets `mlkem768x25519-sha256`; an old server still gets a classic method.

Differences from the official DLL:

| Topic | Official DLL | This DLL |
|---|---|---|
| Post-quantum key exchange | no | yes |
| zlib compression | yes | no. The compression option of a connection has no effect |
| `ssh-dss` host keys, SHA-1 key exchange, 3DES, Blowfish, RC4, CAST | yes | no |
| `ssh-rsa` host key (SHA-1), `hmac-sha1` | yes | yes, kept for old servers such as CentOS 6 |
| MD5 host key fingerprint | yes | yes, the plugin needs it (see below) |

Three build switches matter, because libssh2 now turns these features off by default:

- `LIBSSH2_MD5_ENABLE` is **required**. The plugin identifies each server by the MD5 fingerprint of its host
  key. Without the switch that call returns nothing, and every connection fails right after the handshake.
- `LIBSSH2_RSA_SHA1_ENABLE` and `LIBSSH2_HMAC_SHA1_ENABLE` keep servers with OpenSSH 5.x reachable. Remove
  both from `build.sh` when no such server is left.

## 5. Build

Requirements:

- WSL with Ubuntu 24.04 (or the same on a Linux machine), x86-64.
- `cmake`, `git`, `make`, `perl`, `gcc`, `curl`, `python3`. A standard development setup has them.
- No root. The Windows cross-compiler is downloaded from Ubuntu's package archive and unpacked into the work
  folder; nothing is installed.
- Internet access to the Ubuntu archive, github.com and totalcommander.ch.

Run:

```bash
./build.sh                 # work folder: ~/.cache/libssh2-pq
./build.sh /some/folder    # or a work folder of your choice
```

Keep the work folder on a Linux file system. Under `/mnt/c/...` the build is slow and can fail.

The script does five steps and prints a line for each:

1. Unpacks the mingw-w64 cross-compiler.
2. Downloads OpenSSL, checks its SHA-256, and builds it as a static library for Windows.
3. Clones libssh2, checks out the pinned commit, and builds `libssh2.dll`.
4. Checks that the DLL contains ML-KEM and lists the DLLs it depends on.
5. Downloads the official plugin package and writes a copy with `64\libssh2.dll` replaced.

Result, in `<work folder>/out`:

| File | Use |
|---|---|
| `sftpplug_3.10_pq.zip` | Install this in Total Commander |
| `libssh2.dll` | The DLL alone |

The first run takes one to two minutes on a fast machine, plus the downloads (about 120 MB). Later runs reuse
the compiler and OpenSSL and take a few seconds. The work folder grows to about 1 GB.

Two builds of the same sources do not give the same SHA-256, because the DLL contains a time stamp. The hash
printed at the end identifies that one build.

Settings, as environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `OPENSSL_VER` | `3.5.10` | OpenSSL release. Must be 3.5.0 or newer |
| `LIBSSH2_REF` | `53eafb18…` | libssh2 commit, tag or branch |
| `PLUGIN_URL` | totalcommander.ch | The official plugin package |

## 6. Test

`test.sh` runs the real `sftpplug.wfx64` with the DLL, so a mistake shows up before the DLL reaches Total
Commander. Always run it after a build.

```bash
./test.sh                              # tests <work folder>/out/libssh2.dll
./test.sh /some/folder                 # the same, other work folder
./test.sh /some/folder /path/to.dll    # tests another DLL
```

What it does:

1. Unpacks Wine from Ubuntu's packages into the work folder (no root, nothing installed).
2. Builds OpenSSL for Linux and with it an OpenSSH 10.2p1 server, the version of Ubuntu 26.04.
3. Starts two servers on 127.0.0.1 with throw-away keys: one that allows only post-quantum key exchange
   (port 22022) and one with OpenSSH's defaults (port 22023). Both are stopped when the script ends.
4. Compiles `test-host.c` and lets it drive the plugin under Wine: connect, accept the fingerprint, log in
   with a key, list a folder, upload a 3 MB file, download it, compare, delete.

Expected output:

```
case                               result   key exchange
official-dll_default-server        pass     curve25519-sha256
official-dll_pq-only-server        pass     (refused, as expected)
new-dll_default-server             pass     mlkem768x25519-sha256
new-dll_pq-only_rsa-pem-key        pass     mlkem768x25519-sha256
new-dll_pq-only_ed25519-key        pass     mlkem768x25519-sha256
...
ALL PASSED
```

The first two cases use the official DLL. They prove that the test setup itself works and that the first
server really refuses classic key exchange. The other three test the new DLL, with an RSA key in `.pem`
format and with an ed25519 key.

The exit code is 0 when every case passed, 1 otherwise. Each case writes a log, `<case>.log`, in the folder
named in the `Logs:` line; the plugin's own messages are in it.

The first run takes about five minutes (Wine is a 105 MB download) and brings the work folder to about
2.6 GB. Later runs take about three minutes; most of that is the case that must be refused and Wine starting
for each case.

Not covered by the test: login with a password or keyboard-interactive, SCP mode, proxy connections,
Pageant, and the 32-bit plugin. After installing a new DLL, try one real connection of each kind you use.

Ports and versions can be changed with `PORT_PQ`, `PORT_DEF`, `OPENSSH_VER` and `OPENSSL_VER`.

## 7. Update to newer versions

Reasons to rebuild: a security fix in OpenSSL or libssh2, a libssh2 release that contains ML-KEM, or a new
version of the plugin.

```bash
OPENSSL_VER=3.5.11 LIBSSH2_REF=<commit or tag> ./build.sh
OPENSSL_VER=3.5.11 ./test.sh
```

When the test passes, write the new values into the defaults at the top of `build.sh` and `test.sh`, and the
table in section 4.

- **OpenSSL:** stay on the 3.5 LTS line unless there is a reason to move. Each version gets its own folder
  in the work folder, so nothing has to be deleted.
- **libssh2:** once a release with ML-KEM exists, use its tag (the form is `libssh2-1.11.1`) instead of a
  commit. Check the release notes for features that became off by default; the plugin may need them, as
  with MD5.
- **Plugin:** the package is downloaded once and kept as `dl/sftpplug.zip` in the work folder. Delete that
  file to fetch a newer version. Step 5 of `build.sh` stops if the package no longer contains
  `64/libssh2.dll`.

If the plugin author ships a `libssh2.dll` with ML-KEM himself, this folder is no longer needed.

## 8. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Every connection fails right after "MAC (message authentication code) method…" in the log | The DLL was built without `LIBSSH2_MD5_ENABLE`. Rebuild with `build.sh` as it is here |
| The log still shows `curve25519-sha256` | The old DLL is in use. Check the size of `64\libssh2.dll` in the plugin folder (5.3 MB = new). Total Commander was not restarted before the install, or it is the 32-bit version |
| The install reports that a file cannot be overwritten | The plugin is loaded. Restart Total Commander and install before opening any SFTP connection |
| "Fingerprint changed" question on a known server | Not expected: the fingerprint is computed the same way as before. Compare it with the server's real host key before accepting |
| A connection with the compression option is slower than before | This DLL has no zlib. Nothing else is affected |
| An old server (OpenSSH 5.x) refuses the connection | It needs an algorithm that is switched off. See the switches in section 4 |
| `build.sh`: "OpenSSL tarball hash mismatch" | The download is damaged. Delete `dl/openssl-*` in the work folder and run again |
| `test.sh`: "The test server on port … did not start" | The port is taken. Set `PORT_PQ` / `PORT_DEF` to free ports |
| `test.sh`: all cases fail, including `official-dll_default-server` | The test setup is broken, not the DLL. Read `tmp/wineboot.log` in the work folder and the case logs |

## Licences

libssh2 is under the BSD 3-Clause licence, OpenSSL under the Apache Licence 2.0. The SFTP plugin belongs to
Christian Ghisler; `build.sh` downloads his package from his site and only swaps the one DLL.
