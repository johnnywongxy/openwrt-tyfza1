#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Apply the maintained edits to the flattened tree and write its seed config.

Usage: edits.py <tree> <openwrt-commit> <port-commit> <version> <port-checkout>
Every replacement below must match exactly once, so a changed upstream file
stops the generator instead of producing a silently different tree.
"""
import re
import sys
from pathlib import Path

tree = Path(sys.argv[1])
port_commit, version = sys.argv[3], sys.argv[4]
target = tree / "target/linux/rtl9617c"
helpers = target / "tyfza1-port"
HELPERS = "$(TOPDIR)/target/linux/rtl9617c/tyfza1-port"


def replace_once(path, old, new):
    text = path.read_text(encoding="utf-8")
    found = text.count(old)
    if found != 1:
        raise SystemExit(f"{path}: expected one occurrence of {old!r}, found {found}")
    path.write_text(text.replace(old, new), encoding="utf-8")


# --- image Makefile: helpers and signing keys inside the tree, firmware package ---
image = target / "image/Makefile"
replace_once(image,
             "TYFZA1_PROJECT ?= $(abspath $(TOPDIR)/../..)\n",
             f"TYFZA1_PROJECT ?= {HELPERS}\n")
replace_once(image,
             "TYFZA1_SIGNING_KEYS ?= $(TYFZA1_PROJECT)/evidence/rtl-workspace/private/tyfza1-build-keys\n",
             "TYFZA1_SIGNING_KEYS ?= $(TOPDIR)/dl/tyfza1-fit-keys\n")
replace_once(image,
             "define Build/tyfza1-ubi-fit\n",
             "define Build/tyfza1-ubi-fit\n"
             "\tsh $(TYFZA1_PROJECT)/scripts/prepare-signing-keys.sh $(TYFZA1_SIGNING_KEYS)\n")
replace_once(image,
             "  DEVICE_PACKAGES := kmod-rtl-ax-ap tyfza1-pon-control",
             "  DEVICE_PACKAGES := tyfza1-runtime-firmware kmod-rtl-ax-ap tyfza1-pon-control")

# --- base-files.mk: the port installs the subscriber configuration through files/
# with mode 0600 (port/tools/install_runtime_inputs.py); git cannot store a mode. ---
replace_once(target / "base-files.mk",
             "\t) > $(1)\nendef\n",
             "\t) > $(1)\nendef\n"
             "\n"
             "\n"
             "# The port installs the subscriber configuration with mode 0600; git cannot\n"
             "# store a file mode, so base-files restores it.\n"
             "define Package/base-files/install-target\n"
             "\tchmod 0600 $(1)/etc/config/pon\n"
             "endef\n")

# --- rust-toolchain.toml: the port's release workflow compiles the Rust part of
# tyfza1-pon-control with one pinned toolchain. The package takes the first cargo
# on PATH, so without the pin in the tree every build follows the rustup default. ---
workflow = (Path(sys.argv[5]) / ".github/workflows/build-release.yml").read_text(encoding="utf-8")
channels = set(re.findall(r"(?m)^\s*rustup toolchain install (\S+) --profile", workflow))
targets = set(re.findall(r"rustup target add --toolchain \S+ (\S+)", workflow))
if len(channels) != 1 or not targets:
    raise SystemExit("the port's release workflow no longer pins one Rust toolchain")
(tree / "rust-toolchain.toml").write_text(
    "# PonWRT-TYFZA1's release workflow compiles the OMCI engine of\n"
    "# tyfza1-pon-control with this toolchain.\n"
    "[toolchain]\n"
    f'channel = "{channels.pop()}"\n'
    f"targets = [{', '.join(f'"{target}"' for target in sorted(targets))}]\n"
    'profile = "minimal"\n', encoding="utf-8")

# --- package/Makefile: the kmod repository hook inside the install recipe needs
# the helper directory. The default must stay outside the recipe. ---
package_makefile = (tree / "package/Makefile").read_text(encoding="utf-8")
hook = "ifneq ($(TYFZA1_PROJECT),)\n\tsh \"$(TYFZA1_PROJECT)/scripts/embed_kmods.sh\""
if package_makefile.count(hook) != 1:
    raise SystemExit("package/Makefile: the port's kmod repository hook changed")
replace_once(tree / "package/Makefile",
             "curdir:=package\n",
             "curdir:=package\n"
             "\n"
             "# FIT signing and the embedded kmod repository helpers live inside this tree.\n"
             f"TYFZA1_PROJECT ?= {HELPERS}\n")

# --- scripts/feeds: the feeds are separate repositories, so their patches are
# reapplied after every update instead of being committed ---
feeds = tree / "scripts/feeds"
replace_once(feeds,
             "\tforeach my $name (@index_feeds) {\n",
             "\t# TYFZA1 port: apply the port's feed patches before indexing.\n"
             "\tif (not $opts{i} and -d 'feeds/packages' and -d 'feeds/luci') {\n"
             "\t\tsystem(\"sh $ENV{TOPDIR}/target/linux/rtl9617c/tyfza1-port/scripts/apply-feed-patches.sh\") == 0 or do {\n"
             "\t\t\twarn \"failed to apply the TYFZA1 feed patches\\n\";\n"
             "\t\t\t$failed=1;\n"
             "\t\t};\n"
             "\t}\n"
             "\tforeach my $name (@index_feeds) {\n")

# --- feeds.conf.default: the port pins packages and luci; the port's feed
# patches only apply to those commits ---
MIRRORS = {
    "https://git.openwrt.org/feed/packages.git": "https://github.com/openwrt/packages.git",
    "https://git.openwrt.org/project/luci.git": "https://github.com/openwrt/luci.git",
}
lines = ["# packages and luci are pinned by PonWRT-TYFZA1; its feed patches under",
         "# target/linux/rtl9617c/tyfza1-port/ apply to exactly these commits."]
for line in (helpers / "port/feeds.conf").read_text(encoding="utf-8").splitlines():
    line = line.split("#", 1)[0].strip()
    if line:
        kind, name, location = line.split()
        repository, commit = location.split("^", 1)
        lines.append(f"{kind} {name} {MIRRORS.get(repository, repository)}^{commit}")
lines.append("src-git routing https://github.com/openwrt/routing.git")
lines.append("src-git telephony https://github.com/openwrt/telephony.git")
lines.append("src-git video https://github.com/openwrt/video.git")
(tree / "feeds.conf.default").write_text("\n".join(lines) + "\n", encoding="utf-8")


# --- seed config: what build.sh and sync-overlay.sh write to .config ---
def option_of(line):
    selected = re.fullmatch(r"(CONFIG_[^=]+)=.*", line)
    disabled = re.fullmatch(r"# (CONFIG_\S+) is not set", line)
    return (selected or disabled)[1] if (selected or disabled) else None


config = []
for line in (helpers / "port/configs/tyfza1-boot.config").read_text(encoding="utf-8").splitlines():
    config.append(line)


def drop(option):
    config[:] = [line for line in config if option_of(line) != option]


for option in ("CONFIG_VERSIONOPT", "CONFIG_VERSION_NUMBER", "CONFIG_VERSION_REPO",
               "CONFIG_SIGNED_PACKAGES", "CONFIG_SIGN_EACH_PACKAGE"):
    drop(option)
config += [f'CONFIG_VERSION_NUMBER="{version}"', "CONFIG_VERSIONOPT=y",
           'CONFIG_VERSION_REPO="https://downloads.openwrt.org/snapshots"',
           "CONFIG_SIGNED_PACKAGES=y", "CONFIG_SIGN_EACH_PACKAGE=y"]
for setting in (helpers / "port/configs/tyfza1-compat.config").read_text(encoding="utf-8").splitlines():
    selected = re.fullmatch(r"(CONFIG_PACKAGE_[^=]+)=([ymn])", setting)
    disabled = re.fullmatch(r"# (CONFIG_PACKAGE_\S+) is not set", setting)
    if selected:
        if selected[2] == "m" and any(line == selected[1] + "=y" for line in config):
            continue
        drop(selected[1])
    elif disabled:
        drop(disabled[1])
    else:
        continue
    config.append(setting)
# build.sh selects the host LLVM for BPF when /usr/lib/llvm-18 exists.
if not any(re.fullmatch(r"CONFIG_BPF_TOOLCHAIN_\w+=y", line) for line in config):
    drop("CONFIG_DEVEL")
    config += ["CONFIG_DEVEL=y", "CONFIG_BPF_TOOLCHAIN_HOST=y",
               'CONFIG_BPF_TOOLCHAIN_HOST_PATH="/usr/lib/llvm-18"']
# "make defconfig" drops options this OpenWrt no longer defines; the port's
# boot config still lists kernel options that main removed (IKCONFIG). Kernel
# options are all defined inside the tree, so only they can be checked here;
# package options come from feeds and generated Kconfig.
kernel_options = set()
for path in tree.rglob("*.in"):
    if path.is_file() and ".git" not in path.parts:
        kernel_options.update(re.findall(r"(?m)^\s*(?:menu)?config\s+(KERNEL_[A-Z0-9_]+)", path.read_text(encoding="utf-8", errors="replace")))
stale = [line for line in config
         if (option := option_of(line)) and option.startswith("CONFIG_KERNEL_")
         and option[7:] not in kernel_options]
config = [line for line in config if line not in stale]
if stale:
    print("left out kernel options the tree does not define: " + ", ".join(option_of(line) for line in stale))
(helpers / "tyfza1.config").write_text("\n".join(config) + "\n", encoding="utf-8")

# --- provenance ---
(helpers / "PROVENANCE").write_text(
    f"openwrt {sys.argv[2]}\nponwrt-tyfza1 {port_commit}\nversion {version}\n", encoding="utf-8")
print(f"seed config: {len(config)} lines; feeds: {len(lines) - 2} feeds")
