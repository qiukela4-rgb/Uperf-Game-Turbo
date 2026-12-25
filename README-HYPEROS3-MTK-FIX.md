# HyperOS 3.0 / MTK mtkScnHanler 兼容修复

> **维护者**：qiukela4-rgb（独立 fork，**非官方版本**）。原模块作者：Matt Yang（yc9559）；上游改版：yinwanxi（吟惋兮）。

本仓库是 [yinwanxi/Uperf-Game-Turbo](https://github.com/yinwanxi/Uperf-Game-Turbo)（基于 [yc9559/uperf](https://github.com/yc9559/uperf)）的一个 fork，用于修复在 **MediaTek MT6895（天玑 8100）+ HyperOS 3.0（Android 15）** 上启用 uperf 后 `mtkScnHanler` 线程 100% 单核死循环的问题。

## 问题现象

启用 uperf 1.52 后：

- `vendor.mediatek.hardware.mtkpower@1.0-service` 的 `mtkScnHanler` 线程持续 97%~103% 单核占用（累计可达数百分钟 CPU 时间）
- 系统卡顿、掉帧
- 输入无响应（ANR：`Input dispatching timed out (PointerEventDispatcher0 waited 13413ms for MotionEvent)`）
- 黑屏 / 重启
- SoC 温度可达 71.8°C

## 根因

`magisk/script/powercfg_once.sh` 在开机时会直接操作 MTK 电源/温控服务：

```sh
killall -9 vendor.mediatek.hardware.mtkpower@1.0-service
stop vendor.power-hal-1-0
stop vendor.power-hal-1-1
stop vendor.power-hal-1-2
stop vendor.power-hal-1-3
stop vendor.power-hal-aidl
perfhal_stop
stop vendor.thermal-hal-2-0.mtk
killall mi_thermald
```

这些操作在 HyperOS 3.0 上会破坏 MTK Power HAL 的状态，导致 `mtkScnHanler` 进入纯用户态自旋（`/proc/<tid>/syscall` 持续 `running`，`voluntary_ctxt_switches=1`），直到重启才恢复。

已验证：移除 `system/vendor/etc` 的场景表覆盖后问题仍复现，说明与 vendor 文件无关；停掉 uperf 进程后仍满核，说明是启动脚本的持久修改。

## 修改内容

只修改 `magisk/script/powercfg_once.sh`：

- 注释掉上述 MTK 电源/温控服务的启停与杀进程操作
- 保留 uperf 的全部用户态调频逻辑（触摸/滑动 Hint、频率表、cgroup、GPU/DDR 等）
- `platform_special.sh` 未做改动

## 验证结果（MT6895 / HyperOS 3.0）

| 项目 | 修改前 | 修改后 |
|---|---|---|
| `mtkScnHanler` | 97.9%~103% 单核 | **0.0%** |
| SoC 温度 | 71.8 °C | 40~53 °C（日常） |
| B 站信息流 | 卡顿 | 90~115 FPS |
| 拼多多信息流 | 卡顿 | 117~119 FPS |
| 原神 | 卡顿/黑屏 | 58~60 FPS |

## 安装

按 [yinwanxi/Uperf-Game-Turbo](https://github.com/yinwanxi/Uperf-Game-Turbo) 的方式安装 uperf 模块，然后用本仓库的 `magisk/script/powercfg_once.sh` 替换模块目录内的同名文件，重启即可。

## 回退

恢复原版 `magisk/script/powercfg_once.sh` 并重启，或创建 `/data/adb/modules/uperf/disable` 后重启。

## 说明

- 本修改仅为特定平台兼容性修复，不改变 uperf 的调频策略。
- 使用风险自负；请优先支持原作者：
  - [yc9559/uperf](https://github.com/yc9559/uperf)
  - [yinwanxi/Uperf-Game-Turbo](https://github.com/yinwanxi/Uperf-Game-Turbo)