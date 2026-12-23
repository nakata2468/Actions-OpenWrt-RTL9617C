# Actions-OpenWrt-RTL9617C

用 GitHub Actions 编译 **Realtek RTL9617C（Taurus）** 10G-PON 光猫的原生 OpenWrt 固件（Linux 6.18）。

默认使用 [`crysister/rtl9617c-immortalwrt`](https://github.com/crysister/rtl9617c-immortalwrt)（ImmortalWrt 树，默认分支 `master`）作为编译源码，同时兼容切换至上游 [`lyq1996/rtl9617c-openwrt`](https://github.com/lyq1996/rtl9617c-openwrt)（原生 OpenWrt，分支 `refactor`）；两者均已内置 [`crysister/rtl9617c-packages`](https://github.com/crysister/rtl9617c-packages) 聚合源。本仓库在保留 RTL9617C 全套原生硬件卸载的基础上，内置 frpc、zerotier、UPnP 等常用插件与 IPTV 列表定制，并按机型硬件能力裁剪 WiFi / FXS / FTTR 功能包，与 Airoha AN758x 仓库（[`jsntit/Actions-OpenWrt-Pon`](https://github.com/jsntit/Actions-OpenWrt-Pon)）完全解耦，独立享有 10 GB Actions 缓存与独立 Release 管理。

一共三个 workflow，各管一件事：

| Workflow | 干什么 | 什么时候用 |
|---|---|---|
| **Toolchain Builder** | 只编工具链（约 20~40 分钟），结果存进缓存 | 上游升了 GCC / 改了 `toolchain/`，或者想提前把工具链准备好 |
| **RTL9617C OpenWrt Builder** | 编固件并发布 Release（tag 前缀 `rtl9617c-`） | **每次 push 到任意分支自动触发**；也可手动触发并指定参数 |
| **Update Checker** | 每 6 小时自动检查 `lyq1996/rtl9617c-openwrt@refactor` 新提交并提醒（不自动触发构建） | 自动巡检或手动检查上游更新 |

工具链编一次可以一直复用，固件构建会自动跳过那一段。两者通过**工具链指纹**（`.github/scripts/toolchain-fingerprint.sh`）对上同一份缓存。

> **fork 使用提示**：GitHub 默认不会运行 fork 里的 workflow；首次使用请到 **Actions** 页面点击启用（本仓库已启用）。`Update Checker` 在 fork 中若显示 Disabled，需要时可在 Actions 页面单独启用。

---

## 快速开始

### 平时编固件

**push 到仓库任意分支时会自动运行**（按下面的默认参数构建并发布 Release）。需要指定其他机型/源码时，再手动触发：

1. 打开仓库的 **Actions** 页面，左侧选 **RTL9617C OpenWrt Builder**
2. 点 **Run workflow**，核对参数（默认分支 `main`）：
   - **source**：默认 `crysister/rtl9617c-immortalwrt`（也可选 `lyq1996/rtl9617c-openwrt` 或 `fork`）
   - **branch**：默认 `auto`，**按 `source` 自动切换**（`crysister` → `master`，`lyq1996`/`fork` → `refactor`），无需手动修改；需要编指定分支时才手填覆盖
   - **soc**：`rtl9617c`
   - **profile**：下拉选机型；选 `all` = 所选源码支持的全部机型一起编
   - **profile_custom**：一般留空；需要临时覆盖上面的选择时填写，当前仍需属于 workflow 的 `ALLOWED` 列表（上游新增机型要同步更新 workflow 选项与 `ALLOWED`）
   - **config_file**：`auto`（自动加载 `configs/rtl9617c.config`）
   - **reuse_toolchain**：`true`（默认）= 命中缓存跳过工具链；`false` = 强制重编工具链
3. 跑完后在 **Releases** 里下载 `sysupgrade.itb` / `-recovery.itb`，或在本轮 Actions 页面底部下载 Artifacts

### 想单独先把工具链编好

1. Actions 页面左侧选 **Toolchain Builder**
2. 点 **Run workflow**（在默认分支 `main` 上运行，缓存可被全仓库所有分支共享）：
   - **source / branch**：与固件构建保持一致（`branch` 保持 `auto` 即可按 `source` 自动匹配）
   - **soc**：`rtl9617c`
   - **force_rebuild**：`false`（默认）= 已有缓存则跳过；`true` = 强制重编
3. 编完缓存就存好了，之后跑 **RTL9617C OpenWrt Builder** 会自动命中

---

## 支持机型表

均采用 `<target>/generic` + `PER_DEVICE_ROOTFS=y`（2026-12-22 起默认源码 `crysister/rtl9617c-immortalwrt` 的 target 已更名为 `taurus`，`lyq1996`/`fork` 仍为 `rtl9617c`，构建时自动识别），构建系统会按机型自动合入 `target/linux/<target>/image/Makefile` 中定义的专属驱动包：

| `profile` | 型号 | 硬件与专属包说明 |
|---|---|---|
| `youhua_pt1500_h10_2p5g` | 友华 Youhua PT1500-H10 (2.5G) | 10G PON + 2.5G 口 + **原生 ARM64 FXS 电话口**（`image/Makefile` + `diy-part1.sh` 按机型并入 `kmod-sound-core`、FXS 驱动/工具、LuCI 中文包与 H.248 网关；无 WiFi） |
| `youhua_pt1500_h01_2p5g` | 友华 Youhua PT1500-H01 (2.5G) | 10G PON + 2.5G 口，无电话口精简版 |
| `youhua_pt1570_h10_cu_2p5g` | 友华 Youhua PT1570-H10-CU (2.5G) | 10G PON + 2.5G 口 + **Wi-Fi 6 WFO 硬件加速** + **原生 ARM64 FXS 电话口**（WiFi 与 FXS 包由 `image/Makefile` 按机型并入） |
| `tianyi_tyfza1_2p5g` | 天邑 Tianyi TYFZA1 (2.5G) | 10G PON + 2.5G 口 + **Wi-Fi 6 WFO 硬件加速** + **原生 ARM64 FXS 电话口与 H.248 语音网关** + **FTTR**（WiFi/FXS/FTTR 包按机型并入；FXS 扩展包与 FTTR 包由 `diy-part1.sh` 注入；与复古 56k 拨号包互斥） |
| `tianyi_tyfca1_2p5g` | 天邑 Tianyi TYFCA1 (2.5G) | 2026-12 新增机型，RTL9607DM GPON ONT + 2.5G 口 + Wi-Fi 6；SPI-NAND 仅 IO0/IO1 接线、PON 激光使能走 switch GPIO 139 |
| `youhua_pt1570_r10_4ge` | 友华 Youhua PT1570-R10 (4GE) | 10G PON + 4 个千兆网口 + **Wi-Fi 6 WFO 硬件加速**，无电话口 |
| `tianyi_tyfza1_4ge` | 天邑 Tianyi TYFZA1 (4GE FPGA) | 4GE 版 TYFZA1，Wi-Fi 6 WFO + FXS/H.248 + FTTR |
| `tianyi_tyfza1_2p5g_asic` | 天邑 Tianyi TYFZA1 (2.5G ASIC) | ASIC / UMM1001M 版 TYFZA1，Wi-Fi 6 WFO + FXS/H.248 + FTTR |
| `tianyi_tyfza1_4ge_asic` | 天邑 Tianyi TYFZA1 (4GE ASIC) | 4GE ASIC / UMM1001M 版 TYFZA1，Wi-Fi 6 WFO + FXS/H.248 + FTTR |
| `all` | 以上全部机型 | 一次编译所选源码支持的全部 RTL9617C 机型 |

> 注：2026-12 上游两边机型表已对齐，以上 9 款在 `lyq1996/rtl9617c-openwrt` 与 `crysister/rtl9617c-immortalwrt` 均有定义，不再区分源码限制。`fork` 源码不做机型限制，请自行确认设备表。

> **功能包按机型裁剪**：WiFi（`wpad-mbedtls` + `kmod-rtw89-*` + `kmod-rtl9617c-wfo`）只进带无线的机型；FXS 电话（`kmod-sound-core` + FXS 驱动/工具 + H.248 + LuCI）只进带电话口的机型；FTTR（`openwrt-fttr` + `luci-app-fttr` + `kmod-tyfza1-cane-fpga`）只进天邑 TYFZA1 四款机型。由 `image/Makefile` 的 `DEVICE_PACKAGES` 控制，`diy-part1.sh` 负责补齐 FXS 扩展包和 FTTR 包并做分组自检。

---

## 内置能力与插件

### 1. RTL9617C 原生硬件栈（来自主仓与 `feeds/rtl9617c`）

- **10G-PON 原生协议栈**：`rtl9617c-pon-control`（C11 + Rust OMCI/OAM）+ `luci-app-rtl9617c-pon`（光功率 DDMI 遥测、LOID/SN 认证、CPU 调频、IPTV & 组播页）
- **双核 800 MHz PE0/PE1 协处理器卸载**：`rtl9617c-pe-offload` + `luci-app-rtl9617c-pe`（FQ-CoDel / IPSec ESP / SRv6 / IPTV 组播硬件直发 / 闲时自动关钟省电）
- **智能硬件流控与首包 DPI（v2）**：`luci-app-rtl9617c-qos-v2`（TLS/QUIC SNI 首包识别、8-VoQ 硬件队列、POL2 硬件限速与流量审计；与 v1 `luci-app-rtl9617c-qos` 互斥）
- **硬件转发与网络基础**：L2/L3 FE 流表卸载（`kmod-nf-flow`、`kmod-nft-offload`、`kmod-nf-conntrack-bridge`、`kmod-nft-tproxy`）、`kmod-wireguard`、`kmod-tcp-bbr`、`kmod-sched-cake`
- **状态页温度挂件**：`luci-app-rtl9617c-status-temp`（来自 `rtl9617c_toys` feed），在 LuCI「状态 → 总览」插入 SoC 温度行；若 `autocore` / `tempinfo` 已显示温度会自动去重，无需给 `feeds/luci` 打补丁。上游已弃用旧的 `apply-luci-patches.sh` 方案。

### 2. 附加插件组合

| 插件 | 本体 / 关键依赖 | 来源说明 |
|---|---|---|
| `luci-app-frpc` | `frpc` | 官方 OpenWrt `luci` / `packages` feed |
| `luci-app-zerotier` | `zerotier` | `zerotier` 来自官方 `packages`；官方 `luci` 缺界面，由 `diy-part1.sh` 从 `immortalwrt/luci` 稀疏拉取并修正 `luci.mk` 路径 |
| `luci-app-upnp` | `miniupnpd` | 官方 OpenWrt `luci` / `packages` feed |

> 若将 `source` 切换为 `crysister/rtl9617c-immortalwrt`（其 feeds 自带 `immortalwrt/luci`），`diy-part1.sh` 会自动检测并跳过重复克隆 `luci-app-zerotier`，避免重名包冲突。

### 3. IPTV 与组播说明

- **已自带**：内核 `rtl9617c-fe` 硬件组播转发、PE 协处理器 IPTV 组播直发、`luci-app-rtl9617c-pon` 内置「IPTV & 组播」页面（查看 OLT 组播通道、开关网桥 IGMP snooping / querier），以及随 `files/` 打入固件的 `/www/iptv.m3u8`（访问 `http://192.168.1.1/iptv.m3u8`）。
- **IPTV v2 融合套件**：`luci-app-rtl9617c-iptv-v2`（上游 2026-12-10 新增）集成 PE 0-CPU M2U 多播保活 + `rtl9617c-iptv-msd`（FCC 快速换台 / RTSP 转 HTTP 单播）。默认的 `WITH_RTP2HTTPD` 可选依赖已显式关闭——`rtp2httpd` 只在 ImmortalWrt packages feed 存在，`lyq1996` 原生源码的官方 feed 没有，为保证两种源码都能编译，保持关闭。
- **未默认预装**：不包含 `udpxy` / `luci-app-udpxy` 和 `igmpproxy`；如有需要可在 `configs/rtl9617c.config` 中追加对应包（官方 OpenWrt feeds 均有提供）。

---

## 目录说明

| 路径 | 作用 |
|---|---|
| `.github/workflows/openwrt-builder.yml` | **固件构建**（拉源码 → `diy-part1.sh` → feeds 与 submodule → 配置 → 校验关键包 → 工具链/下载缓存 → 编译 → 发布 Release） |
| `.github/workflows/toolchain-builder.yml` | **工具链构建**（只编 `tools/` + 工具链并存缓存） |
| `.github/workflows/update-checker.yml` | 上游提交定时巡检（每 6 小时检查，只发 Summary 提醒，不自动触发构建） |
| `.github/actions/build-env/action.yml` | 宿主机编译环境准备（apt 依赖 + `clang`/`lld`/`llvm` + Rust `aarch64-unknown-linux-musl` + 时区 + `/workdir`） |
| `.github/scripts/toolchain-fingerprint.sh` | **工具链指纹算法**，两个构建 workflow 共用 |
| `.github/required-packages.txt` | `defconfig` 后的必选包与禁装包（`!` 前缀）硬校验清单 |
| `configs/rtl9617c.config` | RTL9617C 基准配置（公共套件 + 中文 LuCI + 附加插件组合） |
| `configs/release.config` | 额外网络增强包（BBR / CAKE / flow offload / WireGuard / tproxy / UPnP 等），自动叠加 |
| `diy-part1.sh` | feeds update 前按需拉取 `luci-app-zerotier` 到 `package/custom`；修正 `image/Makefile` 并按机型注入 FXS / FTTR 功能包 |
| `diy-part2.sh` | 配置加载后设置默认时区 `Asia/Shanghai` 并校验 `files/www/iptv.m3u8` |
| `files/www/iptv.m3u8` | 自定义 IPTV 直播列表，打包至固件 `/www/iptv.m3u8` |
| `.config` | 旧版兜底配置；workflow 的 `config_file=auto` 会优先使用 `configs/rtl9617c.config` |

---

## 客制化与编译依赖注意点

### 1. 默认值策略（`diy-part2.sh`）

| 项目 | 行为 |
|---|---|
| 时区 | 修改为 **Asia/Shanghai (`CST-8`)** |
| IPTV 列表 | 校验并带入 `/www/iptv.m3u8` |
| 默认 LAN / 主机名 / 版本号 | 保持上游默认（`192.168.1.1` / `OpenWrt`） |
| CPU 默认频率 | 遵循上游首启脚本默认锁定 **1000 MHz**（稳定性优先，可在 LuCI 中按需调整 OPP 档位） |

### 2. RTL9617C 专属宿主机工具链依赖（已在 `build-env` 自动配置）

- **Rust `cargo` + `aarch64-unknown-linux-musl`**：`rtl9617c-pon-control` 编译原生 Rust OMCI 库所需。
- **`clang` + `lld` + `llvm`**：`rtl9617c-wfo-firmware` 每次构建从源码实时编译 Taroko MIPS32 无线卸载固件 `pe-radio.bin` 所需。

### 3. 缓存机制

- **工具链缓存（`toolchain-v3-<fingerprint>`）**：缓存 `staging_dir/host`、`staging_dir/toolchain-*`、`build_dir/toolchain-*`、`build_dir/host` 四块目录，并在恢复后将戳记统一推进到未来 6 小时，确保命中后真正跳过 tools 与工具链编译（省 20~40 分钟）。
- **下载缓存（`dl-<hash>`）**：只对 `.config` 中非注释生效行做 `LC_ALL=C sort | md5sum` 计算 key，避免 feeds 包增删导致缓存频繁失效；清理残缺文件限定在 `dl/` 顶层，避免误删 `dl/go-mod-cache/`。

---

## 关联仓库

- [jsntit/Actions-OpenWrt-Pon](https://github.com/jsntit/Actions-OpenWrt-Pon) —— Airoha AN7581 / AN7583（`pbs05/ponwrt`）独立编译仓库

## 致谢

- [lyq1996/rtl9617c-openwrt](https://github.com/lyq1996/rtl9617c-openwrt) —— RTL9617C 原生 Linux 6.18 OpenWrt 主树
- [crysister/rtl9617c-packages](https://github.com/crysister/rtl9617c-packages) —— RTL9617C 全栈硬件卸载、PON/PE/QoS-v2/FXS（含 H.248 语音网关）/WFO/FTTR 软件包源
- [LazuliKao/openwrt-fttr](https://github.com/LazuliKao/openwrt-fttr/tree/main) —— TYFZA1 Rust FTTR 后端 + Cane 2.5G FPGA 驱动（`main`，TYFZA1 优化已合入）
- [crysister/luci-app-rtl9617c-fttr](https://github.com/crysister/luci-app-rtl9617c-fttr/tree/package) —— 配套 FTTR LuCI 控制中心
- [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) —— GitHub Actions workflow 模板

## License

[MIT](./LICENSE)
