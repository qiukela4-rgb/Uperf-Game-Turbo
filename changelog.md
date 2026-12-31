# 更新日志

## 1.52-hyperos3-mtk-fix.3（perapp 修复）

【修复】

- ✅ 新增 `script/perapp_watch.sh`，仅作为 Scene 未安装/未启用时的兜底；Scene 启用时不启动
- ✅ 兜底使用 `/dev/cpuset/top-app/tasks` 扫描，避免每 2 秒 `dumpsys`；支持包名级规则
- ✅ 2 个采样周期防抖；SoC ≥82°C 回 `balance`，降到 76°C 恢复
- ✅ 保留 `perapp_watch_force` 调试开关；模块默认仍为 `* balance`，Scene 是主触发链路
- ✅ 恢复官方 1.52 完整兼容层：`libsysinfo` 202 条平台映射、126 份平台配置
- ✅ 恢复 `soc_model`、`sun/canoe/art/rk30sdk` 等平台分支；保留 `sdm8g3q` 6 核配置
- ✅ 修复 `t310.json` 的 `gtmain.touch` 引用不存在的 `c2`
- ✅ `setup.sh` 恢复 `ro.board.platform` / `ro.product.board` 大小写归一化
- ✅ 新增通用版资产，默认 `UPERF_KEEP_VENDOR_POWER_HAL=0`，面向非 MTK/HyperOS 设备

## 1.52-hyperos3-mtk-fix.2（维护修复）

【修复】

- ✅ 修复 `sdm210.json` 损坏导致 uperf 无法启动（重建为合法 JSON）
- ✅ 修复 `mtd8300.json` 的 `meta.name` 复制错误
- ✅ `perapp_powermode.txt` 默认档从 `performance` 改为 `balance`，避免新装用户全局高性能耗电
- ✅ 统一 `config/` 与 `magisk/config/`，新增 `tools/sync_configs.py`
- ✅ 修复 `lock()` 使用未定义 `$p`、`platform_special.sh` 使用未定义 `$CPU`
- ✅ 修复 `wait_until_login()` 在 /sdcard 异常时的无限循环；安装备份改为时间戳
- ✅ 修复 `miui_migt.sh` 缓存目录逻辑、`miui_check()` 版本判断
- ✅ 删除顶层与 `script/` 重复的 14 个死文件
- ✅ `[uperf-compat]` 改为 `UPERF_KEEP_VENDOR_POWER_HAL` 开关（默认保留厂商服务）
- ✅ 新增 `tools/validate_configs.py` 配置校验器和 `tools/package_module.py` 打包器
- ✅ 发布包默认排除 `system/vendor` 覆盖（避免清空 MTK Power HAL 场景表导致 mtkScnHanler 满核）
- ✅ 修复安装脚本 `getevent` 在无人按键时无限阻塞
- ✅ 修复 `version.json` 的 zipUrl（改为真实 release 资产地址）
- ✅ 安装脚本移除旧版 Game Turbo 1.35 横幅

## Uperf-Game-Turbo1.52

【更新内容】

- ✅ 新增部分平台配置
- ✅ 优化处理器识别逻辑，修复平台匹配错误
- ✅ 优化模块安装流程及设备信息处理
- ✅ 更新内置线程优化模块
- ✅ 修复部分脚本调用问题
- ✅ 优化系统节点与文件权限处理
- ✅ 优化性能服务启停流程
- ✅ 尝试修复与部分系统应用的冲突问题
- ✅ 季节性性能释放策略调整

【Update Details】

- ✅ Added configurations for new platforms
- ✅ Improved processor identification logic and fixed platform matching errors
- ✅ Optimized module installation flow and device information handling
- ✅ Updated the built-in thread optimization module
- ✅ Fixed several script invocation issues
- ✅ Improved system node and file permission handling
- ✅ Optimized performance service start/stop workflow
- ✅ Attempted to fix conflicts with certain system apps
- ✅ Adjusted seasonal performance scaling strategy
