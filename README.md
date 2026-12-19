# TYFZA1 port layer in this tree

This repository is [openwrt/openwrt](https://github.com/openwrt/openwrt) `main`
at the commit pinned by [PonWRT-TYFZA1](https://github.com/LeoooChen/PonWRT-TYFZA1),
with that port applied as ordinary commits, so a plain `make` builds the
Tianyi TYFZA1 (Realtek RTL9617C) firmware. `PROVENANCE` next to this file
lists the two upstream commits.

The port itself is a layer of patches, an overlay and scripts that its
`build.sh` assembles at build time. This tree contains what those scripts
produce:

- the port's OpenWrt patches, the `target/linux/rtl9617c` overlay, its three
  packages and the patches it adds to core packages;
- `package/luci-theme-argon` at the commit the port pins;
- `feeds.conf.default` with the packages and luci commits the port pins, plus
  the routing, telephony and video feeds of the base tree;
- `target/linux/rtl9617c/tyfza1-port/`, the port helpers that the image and
  package Makefiles call. They keep the directory layout of the port so the
  scripts are unchanged;
- `package/tyfza1-runtime-firmware`, which downloads the vendor firmware the
  port extracts from the stock image.

## What is not committed

- **Vendor firmware** (PON SerDes microcode, Wi-Fi firmware and RF tables).
  It keeps Realtek's licence, so `tyfza1-runtime-firmware` downloads the
  port's `tyfza1-runtime-inputs` bundle at `make download` time and checks its
  hash.
- **The FIT signing key.** The bootloader only boots FIT images signed with
  Realtek's verification key, which the port publishes a link to.
  `scripts/prepare-signing-keys.sh` fetches it into `dl/tyfza1-fit-keys` when
  the image is built and checks the hash the port publishes. Set
  `TYFZA1_SIGNING_KEYS` to a directory with your own `dev.key` and `dev.crt`
  to sign differently.
- **The port's feed patches.** Feeds are separate repositories, so the patches
  live in `tyfza1-port/port/` and `scripts/feeds` reapplies them after every
  feeds update, before indexing.

## Building

```sh
cp target/linux/rtl9617c/tyfza1-port/tyfza1.config .config
```

The seed config is that file: the port's own configuration for the TYFZA1,
as its build scripts write it. Then:

```sh
./scripts/feeds update -a && ./scripts/feeds install -a
make defconfig
make download -j"$(nproc)"
make -j"$(nproc)"
```

The host needs Clang and LLVM 18 with `lld` (BPF programs, via
`CONFIG_BPF_TOOLCHAIN_HOST_PATH`), Rust with the `aarch64-unknown-linux-musl`
target (the OMCI engine of `tyfza1-pon-control`), `u-boot-tools` for `mkimage`
with signing support, and `device-tree-compiler` for `fdtget`.
`.github/workflows/build.yml` has the complete dependency list and is the
acceptance build.

## Updating

The `generator` branch holds the script that creates this tree from one
PonWRT-TYFZA1 commit. Run it again for a new port commit and replace or add
to `master` as you prefer; every file it writes is deterministic, and it stops
when an upstream change makes one of its edits ambiguous.

## The generator branch

`master` is generated. This branch holds what generates it:

- `flatten.sh` builds a new tree from one PonWRT-TYFZA1 commit and one
  `luci-theme-argon` checkout.
- `publish.sh` turns that tree into the next `master` commit.
- `edits.py` holds every edit to upstream files, the feed list and the seed
  config; it stops when an anchor no longer matches.
- `tree/` holds the files this repository adds on its own.

```sh
GIT_AUTHOR_NAME=... GIT_COMMITTER_NAME=... sh flatten.sh port argon work
sh publish.sh work publish https://github.com/johnnywongxy/openwrt-tyfza1.git
git -C publish push origin master
```
