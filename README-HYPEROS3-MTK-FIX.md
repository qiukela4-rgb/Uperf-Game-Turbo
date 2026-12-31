# HyperOS 3.0 / MTK mtkScnHanler 兼容修复

> **维护者**：qiukela4-rgb（独立 fork，**非官方版本**）。原模块作者：Matt Yang（yc9559）；上游改版：yinwanxi（吟惋兮）。

本仓库是 [yinwanxi/Uperf-Game-Turbo](https://github.com/yinwanxi/Uperf-Game-Turbo)（基于 [yc9559/uperf](https://github.com/yc9559/uperf)）的一个 fork，用于修复在 **MediaTek MT6895（天玑 8100）+ HyperOS 3.0（Android 15）** 上启用 uperf 后 `mtkScnHanler` 线程 100% 单核死循环的问题。

> 版本 **1.52-hyperos3-mtk-fix.3** 在此基础上做了配置与脚本质量修复，详见下方“v3/v2 维护修复清单”。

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

核心修改在 `magisk/script/powercfg_once.sh`：

- 新增 `UPERF_KEEP_VENDOR_POWER_HAL` 开关，默认值为 `1`：保留厂商 Power/Thermal HAL，不再执行上述停止/杀进程操作
- 保留 uperf 的全部用户态调频逻辑（触摸/滑动 Hint、频率表、cgroup、GPU/DDR 等）
- 如需恢复上游行为，把 `0` 写入 `/sdcard/Android/yc/uperf/keep_vendor_power_hal` 后重启，或设置同名环境变量
- **发布 zip 默认排除 `system/vendor` 覆盖**（`powercontable.xml`、`powerscntbl.xml`、`power_app_cfg.xml` 和空的 `libthermalclient.so`），避免再次清空 MTK Power HAL 场景表；仅 `tools/package_module.py --with-vendor-overlay` 才生成带覆盖的调试包

## v2 维护修复清单

- 修复 `sdm210.json` 的 JSON 结构损坏（原文件 `msm8909` 平台会启动失败）
- 修复 `mtd8300.json` 的 `meta.name`（原为 mtd8100 的复制残留）
- `perapp_powermode.txt` 默认档从 `* performance` 改为 `* balance`
- 统一 `config/` 与 `magisk/config/`，新增 `tools/sync_configs.py`
- 修复 `libcommon.sh` 的 `lock()` 未定义 `$p`、`platform_special.sh`/`powercfg_once.sh` 的未定义 `$CPU`
- 修复 `wait_until_login()` 的无限循环风险（300 秒上限），安装备份改为时间戳
- 修复 `miui_migt.sh` 缓存目录先建后删的错误、`miui_check()` 的版本判断
- 删除模块根目录与 `script/` 重复的 14 个死文件，避免改错文件
- 新增 `tools/validate_configs.py`（配置静态校验）与 `tools/package_module.py`（模块打包）
- 打包器默认生成“无 vendor 覆盖”的安全版，`--with-vendor-overlay` 仅用于调试
- 修复 `setup.sh` 的 `getevent` 阻塞（安装时无人按键会卡死）
- 修复 `version.json` 的 `zipUrl` 指向真实 release 资产

## v3 perapp 兜底（仅 Scene 未启用时）

- 新增 `magisk/script/perapp_watch.sh`，但**只作为 Scene 的兜底**：`com.omarea.vtools`（Scene）已安装且启用时 watcher 直接退出，不参与切档
- 仅在 Scene 未安装/未启用时，watcher 才用 `/dev/cpuset/top-app/tasks` + `/proc/<pid>/cmdline` 扫描前台包名（不再每 2 秒 `dumpsys`）
- 能力边界：只支持 `perapp_powermode.txt` 的**包名级**规则，不支持 Scene `powercfg.xml` 的 Activity 级映射、`igoned`/`standby`/`pedestal` 等模式
- 2 个采样周期防抖；SoC ≥82°C 自动回 `balance`，降到 76°C 以下恢复
- `service.sh` 启动 watcher；模块默认仍为 `* balance`，Scene 是主触发链路
- 调试时可创建 `/sdcard/Android/yc/uperf/perapp_watch_force` 强制启用 watcher；生产不要创建
- 恢复官方 1.52 完整兼容层：`libsysinfo` **202 条平台映射**、**126 份平台配置**
- 恢复 `soc_model`、`sun/canoe/art/rk30sdk` 等分支；`sdm8g3q` 对应 SM8650Q 6 核机型
- 通用版默认 `UPERF_KEEP_VENDOR_POWER_HAL=0`，不针对 MTK/HyperOS 3
- 已知：`mtd1100`、`sdm650` 两个映射在官方 1.52 发布包中也没有对应配置

## 验证结果（MT6895 / HyperOS 3.0）

| 项目 | 修改前 | 修改后 |
|---|---|---|
| `mtkScnHanler` | 97.9%~103% 单核 | **0.0%** |
| SoC 温度 | 71.8 °C | 40~53 °C（日常） |
| B 站信息流 | 卡顿 | 90~115 FPS |
| 拼多多信息流 | 卡顿 | 117~119 FPS |
| 原神 | 卡顿/黑屏 | 58~60 FPS |

## 安装

1. 使用 Magisk / KernelSU 刷入 `dist/Uperf_Game_Turbo-1.52-hyperos3-mtk-fix.3.zip`
2. 或只替换现有模块中的 `script/powercfg_once.sh`（注意是 `script/` 目录下的那份，不是模块根目录）
3. 重启后检查 `/sdcard/Android/yc/uperf/uperf_log.txt` 与 `initsvc.log`

## 回退

- 恢复原版 `script/powercfg_once.sh` 并重启；或
- 保留本修复脚本，但创建 `/sdcard/Android/yc/uperf/keep_vendor_power_hal` 并写入 `0`（恢复上游停止/杀服务行为）；或
- 创建 `/data/adb/modules/uperf/disable` 后重启，完全禁用模块。

## 说明

- 本修改仅为特定平台兼容性修复，不改变 uperf 的调频策略。
- 使用风险自负；请优先支持原作者：
  - [yc9559/uperf](https://github.com/yc9559/uperf)
  - [yinwanxi/Uperf-Game-Turbo](https://github.com/yinwanxi/Uperf-Game-Turbo)