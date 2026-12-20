# TYFZA1 port layer in this tree

This repository is [openwrt/openwrt](https://github.com/openwrt/openwrt) `main`
at the commit pinned by [PonWRT-TYFZA1](https://github.com/LeoooChen/PonWRT-TYFZA1),
with that port applied as ordinary commits, so a plain `make` builds the
Tianyi TYFZA1 (Realtek RTL9617C) firmware. `target/linux/rtl9617c/tyfza1-port/PROVENANCE`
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
  port extracts from the stock image;
- `rust-toolchain.toml`, the Rust toolchain and target the port's release
  workflow pins. `tyfza1-pon-control` takes the first `cargo` on `PATH`, so the
  pin has to be in the tree for every build to compile its OMCI engine alike.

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

The seed config is `target/linux/rtl9617c/tyfza1-port/tyfza1.config`: the
port's own configuration for the TYFZA1, as its build scripts write it.

```sh
cp target/linux/rtl9617c/tyfza1-port/tyfza1.config .config
./scripts/feeds update -a
./scripts/feeds install -a
make defconfig
rustup show active-toolchain >/dev/null 2>&1 || rustup toolchain install
make download -j"$(nproc)"
make -j"$(nproc)"
```

The host needs Clang and LLVM 18 with `lld` (BPF programs, via
`CONFIG_BPF_TOOLCHAIN_HOST_PATH`), the Rust toolchain of `rust-toolchain.toml`
(the OMCI engine of `tyfza1-pon-control`), `u-boot-tools` for `mkimage`
with signing support, and `device-tree-compiler` for `fdtget`.
`.github/actions/acceptance` has the complete dependency list.

## Updating

`master` is generated; nothing is ever merged into it. To follow a new
PonWRT-TYFZA1 commit, run **Update from upstream** under Actions and give the
branch, tag or commit to apply. The workflow generates the tree with the
`generator` branch, builds it, and only then advances `master`. It stops with a
message when `master` already holds that upstream state, and it fails without
touching `master` when an upstream change makes one of the generator's edits
ambiguous or the tree does not build. Builds that track `master` pick the new
commit up on their next run. A push from the workflow does not start **Build
firmware** again, because the update run already is that build.

## The generator branch

`generator` holds what produces `master`:

- `flatten.sh` builds a new tree from one PonWRT-TYFZA1 checkout and one
  `luci-theme-argon` checkout.
- `publish.sh` puts that tree into the next commit on `master`.
- `edits.py` holds every edit to upstream files, the feed list, the seed
  config and `rust-toolchain.toml`; it stops when an anchor no longer matches.
- `tree/` holds the files this repository adds on its own, including the
  workflows.

When **Update from upstream** stops at an anchor, update `edits.py` on this
branch for the new upstream layout and run the workflow again. The same steps
from a shell with Git, rsync and Python 3:

```sh
GIT_AUTHOR_NAME=... GIT_COMMITTER_NAME=... sh flatten.sh port argon work
sh publish.sh work publish https://github.com/johnnywongxy/openwrt-tyfza1.git
git -C publish push origin master
```
