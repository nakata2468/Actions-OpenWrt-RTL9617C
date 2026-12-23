#!/bin/bash
#
# 基于 P3TERX/Actions-OpenWrt 模板改造
# File name: diy-part1.sh
# Description: RTL9617C OpenWrt DIY script part 1（在 feeds update 之前运行，cwd = openwrt 根目录）
#
# 本仓库（Actions-OpenWrt-RTL9617C）用途：
#   把 crysister/rtl9617c-immortalwrt（默认 master 分支，也兼容 lyq1996/rtl9617c-openwrt refactor）编成固件，内置常用插件组合：
#     - RTL9617C 全套原生 PON / PE / QoS-v2 / FXS / WFO（来自 feeds/rtl9617c）
#     - luci-app-zerotier（官方 OpenWrt luci 缺此包，从 immortalwrt/luci 稀疏拉取）+ zerotier（官方 packages feed）
#

set -o pipefail

# ---------------------------------------------------------
# 修复 apk update 报错：注释掉不存在的自定义 feed 源（幂等）
# 上游 uci-defaults/98-rtl9617c-apk-distfeeds 只注释了 rtl9617c / video，
# 但本固件额外引入的 fttr / fttr_core / rtl9617c_toys 三个 feed 的包已静态
# 编进固件镜像，官方 snapshots 服务器并未发布它们的 packages.adb（404）。
# 不注释的话，开机后 `apk update` 会因这三个源报 "wget exited with error 8"。
# 这里覆盖生成该 uci-defaults 脚本，在原有规则基础上补三条。
# ---------------------------------------------------------
# 2026-12-22 起 crysister 上游 target 更名为 taurus，lyq1996/fork 仍为 rtl9617c：按源码树自动识别
TARGET_DIR="target/linux/rtl9617c"
if [ -d "target/linux/taurus" ]; then
  TARGET_DIR="target/linux/taurus"
fi
DISTFEEDS_UCI="${TARGET_DIR}/base-files/etc/uci-defaults/98-rtl9617c-apk-distfeeds"
if [ -f "$DISTFEEDS_UCI" ]; then
  python3 - "$DISTFEEDS_UCI" <<'PY'
import sys
p = sys.argv[1]
content = r"""#!/bin/sh

distfeeds="/etc/apk/repositories.d/distfeeds.list"

if [ -f "$distfeeds" ]; then
	sed -i \
		-e 's|^\(http://.*/targets/rtl9617c/.*packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/targets/rtl9617c/.*packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/targets/taurus/.*packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/targets/taurus/.*packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/packages/[^/]*/rtl9617c/packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/packages/[^/]*/rtl9617c/packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/packages/[^/]*/taurus/packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/packages/[^/]*/taurus/packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/packages/[^/]*/video/packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/packages/[^/]*/video/packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/packages/[^/]*/fttr/packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/packages/[^/]*/fttr/packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/packages/[^/]*/fttr_core/packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/packages/[^/]*/fttr_core/packages\.adb\)$|# \1|' \
		-e 's|^\(http://.*/packages/[^/]*/rtl9617c_toys/packages\.adb\)$|# \1|' \
		-e 's|^\(https://.*/packages/[^/]*/rtl9617c_toys/packages\.adb\)$|# \1|' \
		"$distfeeds"
fi

exit 0
"""
open(p, "w", encoding="utf-8", newline="\n").write(content)
print("OK: uci-defaults 已补齐 fttr/fttr_core/rtl9617c_toys 源注释规则")
PY
else
  echo "::warning::未找到 $DISTFEEDS_UCI，跳过 apk 源修复"
fi

echo "=========================================="
echo "拉取可选插件 (diy-part1.sh - RTL9617C)"
echo "=========================================="

# 修复 crysister/rtl9617c-immortalwrt 上游 image/Makefile 中的包名拼写错误：
# net/conntrack-tools 只产出 conntrack / conntrackd，没有名为 conntrack-tools 的包，
# 在 PER_DEVICE_ROOTFS=y 下会导致最后 apk 组装 rootfs 报 "conntrack-tools (no such package)"。
IMG_MK="${TARGET_DIR}/image/Makefile"
if [ -f "$IMG_MK" ] && grep -qw 'conntrack-tools' "$IMG_MK"; then
  sed -i 's/\bconntrack-tools\b/conntrack/g' "$IMG_MK"
  echo "✅ 已修正 $IMG_MK 中的 conntrack-tools -> conntrack"
fi

# ---------------------------------------------------------
# 按机型硬件能力注入功能包（无 WiFi / 无电话 / 无 FTTR 的机型不带对应包）
#
# 上游 image/Makefile 已用 DEVICE_PACKAGES 把 WiFi 限定在带无线的机型；
# 这里把同样按硬件裁剪的 FXS 扩展包和 FTTR 包补进对应机型的 DEVICE_PACKAGES：
#   - FXS：仅带电话口的机型，补 kmod-sound-core / H.248 / LuCI / 中文
#   - FTTR：仅天邑 TYFZA1 四款（2.5G/4GE × FPGA/ASIC），补 openwrt-fttr + LuCI + 驱动
# 无 WiFi / 无电话 / 无 FTTR 的机型不会从全局配置继承这些包。
# 旧 fork（如 jsntit）没有汇总变量时跳过并发出 warning。
# ---------------------------------------------------------
if [ -f "$IMG_MK" ]; then
  PYTHONIOENCODING=utf-8 python3 - "$IMG_MK" <<'PY'
import re
import sys

path = sys.argv[1]
s = open(path, encoding="utf-8").read()

if "RTL9617C_FXS_PACKAGES :=" not in s:
    print("::warning::源码 image/Makefile 没有 RTL9617C_FXS_PACKAGES，跳过按机型功能包注入")
    sys.exit(2)

FTTR_VAR = "RTL9617C_TYFZA1_FTTR_PACKAGES"

if FTTR_VAR not in s:
    m = re.search(
        r"(?m)^RTL9617C_FXS_PACKAGES[ \t]*:=[ \t]*\\\n"
        r"[ \t]*audio-support kmod-rtl9617c-fxs rtl9617c-fxs-tools[ \t]*$",
        s,
    )
    if not m:
        print("::error::RTL9617C_FXS_PACKAGES 定义与预期不符，无法注入机型功能包")
        sys.exit(1)
    replacement = (
        "RTL9617C_FXS_PACKAGES := \\\n"
        "\taudio-support kmod-sound-core kmod-rtl9617c-fxs rtl9617c-fxs-tools \\\n"
        "\trtl9617c-fxs-h248 luci-app-rtl9617c-fxs luci-i18n-rtl9617c-fxs-zh-cn\n"
        "\n"
        "RTL9617C_TYFZA1_FTTR_PACKAGES := \\\n"
        "\topenwrt-fttr luci-app-fttr kmod-tyfza1-cane-fpga\n"
    )
    s = s[:m.start()] + replacement + s[m.end():]

FTTR_DEVICES = [
    "tianyi_tyfza1_2p5g",
    "tianyi_tyfza1_4ge",
    "tianyi_tyfza1_2p5g_asic",
    "tianyi_tyfza1_4ge_asic",
]

for dev in FTTR_DEVICES:
    start = s.find(f"define Device/{dev}\n")
    if start < 0:
        print(f"::error::image/Makefile 缺少 Device/{dev} 定义")
        sys.exit(1)
    end = s.find("\nendef", start)
    if end < 0:
        print(f"::error::image/Makefile Device/{dev} 缺少 endef")
        sys.exit(1)
    block = s[start:end]
    if FTTR_VAR in block:
        continue
    m = re.search(r"(?m)^[ \t]*DEVICE_PACKAGES[ \t]*:=[^\n]*", block)
    if not m:
        print(f"::error::image/Makefile Device/{dev} 缺少 DEVICE_PACKAGES")
        sys.exit(1)
    line = m.group(0).rstrip()
    if line.endswith("\\"):
        line = line[:-1].rstrip() + f" $({FTTR_VAR}) \\"
    else:
        line += f" $({FTTR_VAR})"
    block = block[:m.start()] + line + block[m.end():]
    s = s[:start] + block + s[end:]

# 自检：功能包分组与机型硬件能力必须一一对应，防止上游改动机型表后悄悄串台
CAPS = {
    "FXS": (
        "RTL9617C_FXS_PACKAGES",
        {
            "youhua_pt1500_h10_2p5g",
            "youhua_pt1570_h10_cu_2p5g",
            "youhua_pt1570_h10_ct_2p5g",
            "tianyi_tyfza1_2p5g",
            "tianyi_tyfza1_4ge",
            "tianyi_tyfza1_2p5g_asic",
            "tianyi_tyfza1_4ge_asic",
        },
    ),
    "WIFI": (
        "RTL9617C_WIFI_PACKAGES",
        {
            "youhua_pt1570_h10_cu_2p5g",
            "youhua_pt1570_h10_ct_2p5g",
            "tianyi_tyfza1_2p5g",
            "tianyi_tyfza1_4ge",
            "tianyi_tyfza1_2p5g_asic",
            "tianyi_tyfza1_4ge_asic",
            "tianyi_tyfca1_2p5g",
            "youhua_pt1570_r10_4ge",
        },
    ),
    "FTTR": (
        FTTR_VAR,
        set(FTTR_DEVICES),
    ),
}

blocks = {}
for m in re.finditer(r"(?ms)^define Device/([A-Za-z0-9_]+)\n(.*?)^endef", s):
    blocks[m.group(1)] = m.group(2)
if not blocks:
    print("::error::image/Makefile 中没有解析到任何 Device 定义")
    sys.exit(1)

for label, (var, expected) in CAPS.items():
    actual = {dev for dev, blk in blocks.items() if var in blk}
    missing = expected - actual
    extra = actual - expected
    if missing or extra:
        print(f"::error::image/Makefile {label} 机型分组与预期不符")
        if missing:
            print("::error::  缺少:", " ".join(sorted(missing)))
        if extra:
            print("::error::  多出:", " ".join(sorted(extra)))
        sys.exit(1)

open(path, "w", encoding="utf-8", newline="\n").write(s)
print("✅ 已按机型注入 FXS/FTTR 功能包，并完成 WiFi/FXS/FTTR 机型分组自检")
PY
  rc=$?
  if [ "$rc" -eq 2 ]; then
    echo "⚠️  跳过按机型功能包注入（源码结构不同）"
  elif [ "$rc" -ne 0 ]; then
    exit 1
  fi
fi

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

clone() {  # clone <url> <dir> [branch]
  local url="$1" dir="$2" br="$3"
  [ -d "$dir" ] && { echo "已存在，跳过: $dir"; return 0; }
  echo "--- git clone $url -> $dir ---"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" 2>&1 | tail -3
  else
    git clone --depth 1 "$url" "$dir" 2>&1 | tail -3
  fi
  if [ -d "$dir" ]; then
    echo "✅ 克隆成功: $dir"
    return 0
  fi
  echo "::error::克隆失败: $url"
  return 1
}

# ---------------------------------------------------------
# FTTR feeds（设备：天邑 TYFZA1 / RTL9617C）
#
# 1) fengUi/PonWRT-TYFZA1-FTTR：只保留 tyfza1-fttr-olt（当前默认关闭，
#    留着方便切换）。它与下面两个包都会装 luci-app-fttr.json，不能同时开；
#    其余 4 个目录要么不是独立 OpenWrt 包，要么与新 feed 同名，全部清掉。
# 2) LazuliKao/openwrt-fttr @ feat/tianyi-tyfza1：Rust 后端 + TYFZA1 FPGA 驱动
# 3) crysister/luci-app-rtl9617c-fttr @ package：配套 LuCI 控制中心
# 这两个分支正是 crysister/rtl9617c-packages 里的子模块指向版本。
# ---------------------------------------------------------
FTTR_FEED="${GITHUB_WORKSPACE:-$PWD}/fttr-feed"
if [ ! -d "$FTTR_FEED" ]; then
  if ! clone https://github.com/fengUi/PonWRT-TYFZA1-FTTR.git "$FTTR_FEED" main; then
    echo "::error::FTTR feed 源码拉取失败"
    exit 1
  fi
fi
if [ -d "$FTTR_FEED/fttr" ]; then
  rm -rf "$FTTR_FEED/fttr/luci-app-fttr-src" \
         "$FTTR_FEED/fttr/tyfza1-fttr-ni" \
         "$FTTR_FEED/fttr/luci-app-fttr" \
         "$FTTR_FEED/fttr/openwrt-fttr"
  if ! grep -q 'src-link fttr ' feeds.conf.default; then
    echo "src-link fttr $FTTR_FEED/fttr" >> feeds.conf.default
    echo "✅ 已追加 FTTR feed: $FTTR_FEED/fttr"
  fi
  echo "   FTTR 可用包: $(find "$FTTR_FEED/fttr" -mindepth 1 -maxdepth 1 -type d -printf '%f ' 2>/dev/null)"
else
  echo "::error::$FTTR_FEED/fttr 不存在，FTTR feed 未添加"
  exit 1
fi

FTTR_CORE_FEED="${GITHUB_WORKSPACE:-$PWD}/fttr_core-feed"
# 上游 rtl9617c-packages 已把 openwrt-fttr 子模块分支从 feat/tianyi-tyfza1
# 切到 main（TYFZA1 优化已合入 main 并带安全加固），这里跟随保持一致。
if ! clone https://github.com/LazuliKao/openwrt-fttr.git "$FTTR_CORE_FEED" main; then
  echo "::error::openwrt-fttr (main) 拉取失败"
  exit 1
fi
if [ -f "$FTTR_CORE_FEED/fttr/Makefile" ] && [ -f "$FTTR_CORE_FEED/tyfza1-cane-fpga/Makefile" ]; then
  if ! grep -q 'src-link fttr_core ' feeds.conf.default; then
    echo "src-link fttr_core $FTTR_CORE_FEED" >> feeds.conf.default
    echo "✅ 已追加 FTTR core feed: $FTTR_CORE_FEED"
  fi
else
  echo "::error::openwrt-fttr 缺少 fttr/Makefile 或 tyfza1-cane-fpga/Makefile"
  exit 1
fi

FTTR_LUCI_FEED="${GITHUB_WORKSPACE:-$PWD}/fttr_luci-feed"
if ! clone https://github.com/crysister/luci-app-rtl9617c-fttr.git "$FTTR_LUCI_FEED" package; then
  echo "::error::luci-app-rtl9617c-fttr (package) 拉取失败"
  exit 1
fi
if [ -f "$FTTR_LUCI_FEED/Makefile" ]; then
  if ! grep -q 'src-link fttr_luci ' feeds.conf.default; then
    echo "src-link fttr_luci $FTTR_LUCI_FEED" >> feeds.conf.default
    echo "✅ 已追加 FTTR LuCI feed: $FTTR_LUCI_FEED"
  fi
else
  echo "::error::$FTTR_LUCI_FEED/Makefile 不存在"
  exit 1
fi

# ---------------------------------------------------------
# 插件开关
# ---------------------------------------------------------
ADD_ZEROTIER_LUCI=true  # luci-app-zerotier（若上游 feeds 已用 immortalwrt/luci 则自动跳过防撞车）

ADD_PASSWALL2=false     # luci-app-passwall2
ADD_OPENCLASH=true      # luci-app-openclash（用户指定启用；依赖 Ruby，编译较慢）
ADD_MOSDNS=false        # luci-app-mosdns
ADD_LUCKY=false         # luci-app-lucky（DDNS + socat）

USES_IMMORTAL_LUCI=false
if [ -f feeds.conf.default ] && grep -qi 'immortalwrt/luci' feeds.conf.default; then
  USES_IMMORTAL_LUCI=true
  echo "ℹ️ 检测到上游 feeds 使用 immortalwrt/luci（自带 luci-app-zerotier）"
fi

# ---------------------------------------------------------
# luci-app-zerotier（官方 OpenWrt luci 无此包，从 immortalwrt/luci 稀疏拉取）
# ⚠ 必须将 Makefile 里的 `include ../../luci.mk` 改为 `include $(TOPDIR)/feeds/luci/luci.mk`
# ---------------------------------------------------------
if [ "$ADD_ZEROTIER_LUCI" = "true" ]; then
  if [ "$USES_IMMORTAL_LUCI" = "true" ]; then
    echo "⏭️ 跳过 clone luci-app-zerotier（immortalwrt/luci feed 已自带，避免重名包冲突）"
  else
    ZT_TMP="$(mktemp -d)/immortal-luci"
    echo "--- sparse clone immortalwrt/luci applications/luci-app-zerotier ---"
    if git clone --depth 1 --filter=blob:none --sparse -b master https://github.com/immortalwrt/luci "$ZT_TMP" 2>&1 | tail -3 \
       && git -C "$ZT_TMP" sparse-checkout set applications/luci-app-zerotier \
       && [ -f "$ZT_TMP/applications/luci-app-zerotier/Makefile" ]; then
      rm -rf "$PKG_DIR/luci-app-zerotier"
      cp -r "$ZT_TMP/applications/luci-app-zerotier" "$PKG_DIR/luci-app-zerotier"
      sed -i 's|include \.\./\.\./luci\.mk|include $(TOPDIR)/feeds/luci/luci.mk|' "$PKG_DIR/luci-app-zerotier/Makefile"
      if grep -q '\.\./\.\./luci\.mk' "$PKG_DIR/luci-app-zerotier/Makefile"; then
        echo "::error::luci-app-zerotier Makefile 里的 ../../luci.mk 替换失败"
        exit 1
      fi
      echo "✅ 已就绪: luci-app-zerotier（luci.mk 路径已修正）"
    else
      echo "::error::luci-app-zerotier 拉取失败"
      rm -rf "$ZT_TMP"
      exit 1
    fi
    rm -rf "$ZT_TMP"
  fi
fi

# ---------------------------------------------------------
# Vantage 全套（用户指定，2026-12-21 升级）：
#   作者 anothaDev 官方仓库一次拉全 6 个包 —— 主题 + 实时仪表盘 + 4 个可选扩展：
#     luci-theme-vantage        主题外壳
#     luci-app-vantage          实时仪表盘（admin/dashboard 落地页、流动网络图）
#     luci-app-vantage-aps      多 AP 展示（SSH 配对）
#     luci-app-vantage-traffic  按设备流量（实验性）
#     luci-app-vantage-tailscale Tailscale 状态磁贴（只读，不装 tailscale）
#     luci-app-vantage-updater  LuCI 内从签名源升级 Vantage 包
# 之前从 kenzok8 源只拉了主题，缺仪表盘；改用官方仓库保证主题与 app 同版本 1.4.1。
# 官方 Makefile 的 include 是智能判断（若在 luci 树内用 ../../luci.mk，
# 否则用 $(TOPDIR)/feeds/luci/luci.mk），放在 package/custom 下自动走后者，无需改写。
# ---------------------------------------------------------
ADD_VANTAGE=true
VANTAGE_PKGS="luci-theme-vantage luci-app-vantage luci-app-vantage-aps luci-app-vantage-traffic luci-app-vantage-tailscale luci-app-vantage-updater"
if [ "$ADD_VANTAGE" = "true" ]; then
  VT_TMP="$(mktemp -d)/vantage"
  echo "--- sparse clone anothaDev/luci-theme-vantage (6 packages) ---"
  if git clone --depth 1 --filter=blob:none --sparse -b main https://github.com/anothaDev/luci-theme-vantage.git "$VT_TMP" 2>&1 | tail -3 \
     && git -C "$VT_TMP" sparse-checkout set $VANTAGE_PKGS; then
    missing=""
    for p in $VANTAGE_PKGS; do
      [ -f "$VT_TMP/$p/Makefile" ] || missing="$missing $p"
    done
    if [ -n "$missing" ]; then
      echo "::error::Vantage 源码结构变化，缺少包:$missing"
      rm -rf "$VT_TMP"
      exit 1
    fi
    for p in $VANTAGE_PKGS; do
      rm -rf "$PKG_DIR/$p"
      cp -r "$VT_TMP/$p" "$PKG_DIR/$p"
      echo "✅ 已就绪: $p"
    done
  else
    echo "::error::anothaDev/luci-theme-vantage 拉取失败"
    rm -rf "$VT_TMP"
    exit 1
  fi
  rm -rf "$VT_TMP"
fi

# ---------------------------------------------------------
# passwall2
# ---------------------------------------------------------
if [ "$ADD_PASSWALL2" = "true" ]; then
  clone https://github.com/Openwrt-Passwall/openwrt-passwall2 "$PKG_DIR/openwrt-passwall2" main
  clone https://github.com/xiaorouji/openwrt-passwall-packages "$PKG_DIR/openwrt-passwall-packages" main
fi

# ---------------------------------------------------------
# openclash
# ---------------------------------------------------------
if [ "$ADD_OPENCLASH" = "true" ]; then
  echo "::warning::OpenClash 依赖 Ruby，编译耗时较长"
  if ! clone https://github.com/vernesong/OpenClash "$PKG_DIR/OpenClash" master; then
    echo "::error::OpenClash 源码拉取失败"
    exit 1
  fi
  if [ ! -d "$PKG_DIR/OpenClash/luci-app-openclash" ]; then
    echo "::error::OpenClash 源码结构变化：找不到 luci-app-openclash 目录"
    exit 1
  fi
  rm -rf "$PKG_DIR/luci-app-openclash"
  mv "$PKG_DIR/OpenClash/luci-app-openclash" "$PKG_DIR/luci-app-openclash"
  rm -rf "$PKG_DIR/OpenClash"
  echo "✅ 已就绪: luci-app-openclash"
fi

# ---------------------------------------------------------
# mosdns
# ---------------------------------------------------------
if [ "$ADD_MOSDNS" = "true" ]; then
  MD_TMP="$(mktemp -d)/mosdns"
  if clone https://github.com/sbwml/luci-app-mosdns "$MD_TMP" v5 \
     && [ -f "$MD_TMP/luci-app-mosdns/Makefile" ]; then
    rm -rf "$PKG_DIR/luci-app-mosdns" "$PKG_DIR/geo2txt"
    cp -r "$MD_TMP/luci-app-mosdns" "$PKG_DIR/"
    if [ -f "$MD_TMP/geo2txt/Makefile" ]; then
      cp -r "$MD_TMP/geo2txt" "$PKG_DIR/"
      echo "✅ 已拷贝: geo2txt（luci-app-mosdns 依赖）"
    fi
    echo "✅ 已拷贝: luci-app-mosdns（本体用 feeds）"
  else
    echo "::error::luci-app-mosdns 拉取失败或结构变化"
  fi
  rm -rf "$MD_TMP"
fi

# --- lucky ---
if [ "$ADD_LUCKY" = "true" ]; then
  clone https://github.com/sirpdboy/luci-app-lucky "$PKG_DIR/luci-app-lucky" main
fi

# ---------------------------------------------------------
# 校验：默认开启的插件必须拉到，否则 defconfig 会静默剔除
# ---------------------------------------------------------
if [ "$USES_IMMORTAL_LUCI" != "true" ]; then
  if [ "$ADD_ZEROTIER_LUCI" = "true" ] && [ ! -f "$PKG_DIR/luci-app-zerotier/Makefile" ]; then
    echo "::error::luci-app-zerotier 未拉到"
    exit 1
  fi
fi
# Vantage 全套来自外部源，与 luci feed 来源无关，校验必须无条件执行
if [ "$ADD_VANTAGE" = "true" ]; then
  for p in $VANTAGE_PKGS; do
    if [ ! -f "$PKG_DIR/$p/Makefile" ]; then
      echo "::error::$p 未拉到"
      exit 1
    fi
  done
fi

echo "=========================================="
echo "diy-part1.sh 完成"
echo "=========================================="
