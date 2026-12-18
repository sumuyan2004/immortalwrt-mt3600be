# GL.iNet GL-MT3600BE (Beryl 7) — ImmortalWrt 云编译项目

本项目基于最新版 **ImmortalWrt (`master` / Linux 6.18)**，通过 **GitHub Actions** 为 **GL.iNet GL-MT3600BE（MT7987A + MT7990 Wi-Fi 7）** 云编译定制固件，集成以下五大核心特性：

1. **修复增强版 `mt76` (`mt7996e` / MT7990) 开源无线驱动**
2. **GL-MT3600BE 散热风扇控制（自定义多点散热曲线 + 手动定速调速 + 实时 RPM/双传感器监控）**
3. **GL-MT3600BE 物理按钮控制（侧面拨动开关 GPIO 3 + Reset 1–4 秒短按）**
4. **MediaTek MT7987A 硬件 QoS（PPE + 32 队列 QDMA 硬件整形 HQoS，附带可选 SQM/CAKE）**
5. **网络连接数统计（实时 Conntrack 终端排行与趋势图 + Collectd 历史曲线 + nlbwmon 流量统计）**

---

## 一、核心技术细节与硬件适配说明

### 1. `mt76` 开源无线驱动修复（基线：ImmortalWrt `master` `d51a5f8f`）
ImmortalWrt `master` 现已合入 `UNI_ALL_STA_TXRX_RATE` 完整 TX 速率解析、`UNI_ALL_STA_TXRX_AIR_TIME`、MT7990 RRO v3.1 配置及 `MT7990` 全路径复位；本项目在其基础上补充了 **4 项尚未合入上游的精准修复补丁**（位于 `patches/mt76/`）：
- `950-mt7996-fix-ps-sync-bitmap-for-non-mlo-and-twt.patch`：修复 `UNI_PS_MULTI_CLIENT_INFO_BITMAP` 仅处理 MLO 客户端且绕过 TWT 保护的问题，避免休眠中的非 MLO 手机/IoT 客户端断流踢线（对应 `openwrt/mt76` Issue #1196）。
- `951-mt7996-use-irqsave-for-reg-lock.patch`：将 `mt7996/mmio.c` 中重映射寄存器访问锁 `dev->reg_lock` 改为 `spin_lock_irqsave`，避免硬中断/SER 恢复场景下死锁。
- `952-mt7996-fix-mt7990-wed-txfree-ring-config.patch`：修复 `mt7996_mmio_wed_init()` 中 MT7990 误用 MT7992 WA 队列的问题，正确映射至 `MT7990_RXQ_TXFREE0/1` 及中断位。
- `953-mt7996-clear-vht-beamformee-sts-mask.patch`：更新 VHT Beamformee STS 能力前先清空旧掩码位。
- **首次启动无线优化**（`files/etc/uci-defaults/99-mt3600be-defaults`）：默认对 5 GHz 射频关闭 MU-BF（保留 SU-BF 与 eBF），规避 `mt76 d51a5f8f` 在 Wi-Fi 6 客户端接入 5 GHz Wi-Fi 7 BSS 时 eBF 停滞掉速的问题（Issue #1220），可在 LuCI 无线高级设置中随时修改。

### 2. 散热风扇控制 (`luci-app-mt3600be-fan`)
- 菜单位置：**系统 → 散热风扇控制**
- 精准适配 GL-MT3600BE 硬件：PWM1（20 kHz）控制转速、GPIO 6 3.3V 供电、GPIO 5 测速信号读取实时 **RPM**，同时读取 CPU (`thermal_zone0`) 与 MT7990 2.4G/5G (`mt7996_phy0.0/1`) 双传感器温度。
- 自动接管内核 `thermal_zone0/policy`（运行时切至 `user_space` 防止内核 `step_wise` 覆盖自定义 PWM；关闭或切换回内核模式时自动恢复 `step_wise`）。
- 支持 **自定义多点散热曲线（实时 SVG 曲线图 + 工作点绿点）**、**温度迟滞防抖**、**启转补偿脉冲**、**手动转速滑块即时生效**，以及 **高温强制满速安全保护（默认 ≥88°C 强制 100%）**。

### 3. 物理按钮控制 (`luci-app-mt3600be-button`)
- 菜单位置：**系统 → 物理按钮控制**
- 支持 **侧面物理拨动开关（`BTN_0` / GPIO 3）** 的开启位（ON）与关闭位（OFF）独立绑定动作，并支持开机同步物理开关状态、状态灯闪烁反馈与 LuCI 实时查看拨片位置及一键测试。
- 支持 **Reset 按钮（GPIO 4）短按 1–4 秒** 绑定自定义功能；原生 `<1s` 短按重启与 `≥5s` 长按恢复出厂设置保持完全不变，不与 `base-files` 冲突，确保救砖安全。
- 内置动作：开关/切换全部 Wi-Fi、状态指示灯、风扇强冷 100%/温控曲线、指定 WireGuard/VPN 接口、硬件 QoS 开关、自定义 Shell 命令。

### 4. MediaTek MT7987A 硬件 QoS (`luci-app-mtk-hqos` + 内核补丁 `990`)
- 菜单位置：**网络 → 硬件 QoS (HQoS)**
- **真正基于芯片硬件引擎实现（非软件假冒）**：
  - 结合 ImmortalWrt Linux 6.18 已内置的 MT7987A NETSYS v3.1 32 队列 QDMA 分页、`TPORT_IDX=1` 及 `FLOW_ACTION_PRIORITY` 流表优先级透传，内核补丁 `patches/kernel-6.18/990-net-ethernet-mtk_eth_soc-add-hqos-support.patch` 新增 `/sys/kernel/debug/mtk_hqos/{enable,queues}`，直接编程 MT7987A 的 `MTK_QTX_SCH_*_V3` 硬件最小保障/最大限速/WFQ 权重寄存器。
  - 在 `firewall4` 转发钩子（`priority 0`）之前通过 `nftables` 表 `inet mtk_hqos`（`priority -5`）按 IP/CIDR、MAC、协议、端口、DSCP 打标 `meta priority set 1:<class>`，使同一连接的上行（WAN `eth0` / SCH0 队列 `Q4..Q15`）与下行（LAN `eth1` / SCH1 队列 `Q20..Q31`）均以 **2.5GbE 线速、近 0% CPU 占用** 走 PPE + QDMA 硬件整形。
- **诚实说明（Wi-Fi 下行场景）**：
  - QDMA 硬件队列作用于以太网出口（**所有 WAN 上行 [含 Wi-Fi→外网] + 所有有线 LAN 下行**）。
  - 对于 **外网→Wi-Fi 无线下行**，流量经 PPE 直接发往无线侧，系统会自动同步标记 IPv4/IPv6 DSCP 以保留 Wi-Fi WMM 空口优先级；若宽带带宽在 500 Mbps 以内且希望强软件入向队列管理，固件也同时预装了 **SQM QoS (`luci-app-sqm` + `CAKE`)** 可按需启用。

### 5. 网络连接数统计 (`luci-app-conntrack-stats` + `luci-app-statistics` + `nlbwmon`)
- **实时统计**：**状态 → 网络连接数统计** — 实时展示 `nf_conntrack` 当前连接数/上限占用率（默认提升上限至 `65536`）、TCP/UDP/ICMP 与 TCP 状态分布、PPE/Flowtable 硬件卸载流数、3 分钟实时波动折线图，以及 **按终端 IP/主机名实时连接数排行（支持搜索、排序与暂停刷新）**。
- **历史曲线**：**状态 → 统计图表 → Conntrack**（已默认启用 `collectd-mod-conntrack` 与 `collectd-mod-thermal`）。
- **终端流量统计**：**服务 → 带宽监控 (`nlbwmon`)**。

---

## 二、GitHub Actions 云编译步骤

1. 在 GitHub 上新建一个仓库（公开或私有均可），将本目录全部文件推送至仓库根目录：
   ```bash
   cd immortalwrt-mt3600be # 即本目录
   git init -b main
   git add .
   git commit -m "Initial GL-MT3600BE ImmortalWrt cloud build setup"
   git remote add origin https://github.com/<你的用户名>/<你的仓库名>.git
   git push -u origin main
   ```
2. 进入 GitHub 仓库的 **Actions** 页面 → 选择 **Build ImmortalWrt for GL-MT3600BE** → 点击右侧 **Run workflow**。
3. 可按需勾选选项：
   - `immortalwrt_branch`：保持 `master`（Linux 6.18，原生支持 GL-MT3600BE）
   - `enable_mt76_patches`：`true`（应用修复后的 `mt76` 补丁）
   - `enable_hqos_patch`：`true`（应用 MT7987A 硬件 QoS 内核补丁）
   - `enable_ccache`：`true`（启用编译缓存，首次约 40–60 分钟，后续增量约 12–20 分钟）
   - `publish_release`：`true`（编译完成后自动发布至仓库 **Releases** 页面）
4. 工作流内置了 **前置补丁校验步骤**（`make target/linux/prepare` 与 `make package/kernel/mt76/prepare`），若将来 ImmortalWrt 上游大幅更新导致补丁偏移，几分钟内即可快速暴露，不会浪费一整小时编译时间。

---

## 三、刷机与升级注意事项

- 编译产出的升级固件为：`immortalwrt-mediatek-filogic-glinet_gl-mt3600be-squashfs-sysupgrade.bin`。
- **从 GL.iNet 原厂固件或 QWRT 跨固件刷入本 ImmortalWrt 固件时，严禁保留配置！**
  - 可在 GL.iNet U-Boot Web 恢复界面（按住 Reset 通电至指示灯闪烁后访问 `192.168.1.1`）直接刷入 `sysupgrade.bin`，或在 OpenWrt/ImmortalWrt 后台勾选 **不保留配置** 刷写。
- 首次启动默认地址：`https://192.168.1.1`（或 `http://192.168.1.1`），默认用户 `root`，无密码，默认中文界面，且已默认开启 Firewall4 硬件流卸载（PPE）。
- 后续若需从本固件升级到新编译版本，可正常勾选 **保留配置**。

---

## 四、目录结构

```text
.
├── .github/workflows/build-mt3600be.yml   # GitHub Actions 云编译工作流
├── configs/mt3600be.config                # GL-MT3600BE 精简 defconfig 配置种子
├── patches/
│   ├── mt76/                              # mt7996/MT7990 无线驱动修复补丁 (950-953)
│   └── kernel-6.18/                       # MT7987A PPE+QDMA 硬件 QoS 内核补丁 (990)
├── packages/
│   ├── luci-app-mt3600be-fan/             # 散热风扇控制（曲线 + 手动 + RPM）
│   ├── luci-app-mt3600be-button/          # 物理按钮与侧面开关控制
│   ├── luci-app-mtk-hqos/                 # MT7987A 硬件 QoS (HQoS) 管理界面
│   └── luci-app-conntrack-stats/          # 实时网络连接数统计界面
├── files/etc/uci-defaults/                # 首次启动默认优化脚本
└── scripts/customize.sh                   # 云编译前补丁与插件注入脚本
```
