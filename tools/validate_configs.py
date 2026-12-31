#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Uperf v3 配置静态校验器（仅标准库，可在 Windows/Android 上运行）。

用法:
    python tools/validate_configs.py [--strict]

检查项:
    1. JSON 语法与顶层结构
    2. 模块组合、preset 档位与场景完整性
    3. preset 参数、sysfs knob、sched 规则的交叉引用
    4. cpu 参数是否落在 config/README.md 声明的范围内
    5. meta.name 是否与文件名明显不符
    6. config/ 与 magisk/config/ 是否同步
    7. libsysinfo.sh 中映射了但缺少 JSON 的平台（warning）
    8. perapp_powermode.txt 默认规则与离屏规则

--strict 时 warning 也按失败处理。
"""
import argparse
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CFG_SRC = os.path.join(ROOT, "config")
CFG_PKG = os.path.join(ROOT, "magisk", "config")

REQUIRED_TOP = ("meta", "modules", "initials", "presets")
REQUIRED_MODULES = {"switcher", "atrace", "log", "input", "sfanalysis", "cpu", "sysfs", "sched"}
REQUIRED_PRESETS = {"balance", "powersave", "performance", "fast"}
SCENES = ["*", "idle", "touch", "trigger", "gesture", "junk", "switch"]

# config/README.md 声明的范围。999 在 fast/performance 中作为“不限制”使用，单独放行。
RANGES = {
    "baseSampleTime": (0.01, 0.5),
    "baseSlackTime": (0.01, 0.5),
    "latencyTime": (0.0, 10.0),
    "slowLimitPower": (0.05, 999.0),
    "fastLimitPower": (0.05, 999.0),
    "fastLimitCapacity": (0.0, 999.0),
    "fastLimitRecoverScale": (0.1, 10.0),
    "predictThd": (0.1, 1.0),
    "margin": (0.0, 1.0),
    "burst": (0.0, 1.0),
}

META_EXPECT = {
    "mtd8100": "Dimensity 8000/8100/8200(mt6895)",
    "mtd8300": "Dimensity 8300(mt6897)",
}


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def check_json(name, d, errors, warnings):
    for k in REQUIRED_TOP:
        if k not in d:
            errors.append("%s: 缺少顶层字段 %s" % (name, k))
            return

    modules = d.get("modules") or {}
    if not isinstance(modules, dict):
        errors.append("%s: modules 不是对象" % name)
        return
    missing_mods = REQUIRED_MODULES - set(modules)
    if missing_mods:
        errors.append("%s: 缺少模块 %s" % (name, sorted(missing_mods)))

    # meta 名称
    expect = META_EXPECT.get(os.path.splitext(name)[0])
    if expect and expect not in str(d.get("meta", {}).get("name", "")):
        errors.append("%s: meta.name 与文件名不符（期望包含 %r，实际 %r）"
                      % (name, expect, d.get("meta", {}).get("name")))

    presets = d.get("presets") or {}
    missing_presets = REQUIRED_PRESETS - set(presets)
    if missing_presets:
        errors.append("%s: 缺少档位 %s" % (name, sorted(missing_presets)))
    for pname, pval in presets.items():
        if not isinstance(pval, dict):
            errors.append("%s: preset[%s] 不是对象" % (name, pname))
            continue
        missing_scenes = [s for s in SCENES if s not in pval]
        if missing_scenes:
            errors.append("%s: preset[%s] 缺少场景 %s" % (name, pname, missing_scenes))

    # 模块引用
    def check_params(where, params):
        if not isinstance(params, dict):
            errors.append("%s: %s 不是对象" % (name, where))
            return
        for k, v in params.items():
            if "." not in k:
                continue
            prefix = k.split(".", 1)[0]
            if prefix not in modules:
                errors.append("%s: %s 引用不存在模块 %s" % (name, where, prefix))
            mod_name, param = k.split(".", 1)
            if mod_name == "cpu" and param in RANGES and isinstance(v, (int, float)):
                lo, hi = RANGES[param]
                if v == 999 and param in ("fastLimitRecoverScale", "slowLimitPower",
                                          "fastLimitPower", "fastLimitCapacity"):
                    continue
                if not (lo <= v <= hi):
                    msg = "%s: %s %s=%s 超出文档范围 [%s,%s]（按 warning 处理，可能是作者有意取值）" % (name, where, k, v, lo, hi)
                    if msg not in warnings:
                        warnings.append(msg)

    for pname, pval in presets.items():
        for scene, params in pval.items():
            check_params("preset[%s][%s]" % (pname, scene), params)

    # sysfs knob 引用
    sysfs = modules.get("sysfs", {})
    knobs = (sysfs.get("knob") or {}) if isinstance(sysfs, dict) else {}
    if not isinstance(knobs, dict):
        errors.append("%s: sysfs.knob 不是对象" % name)
        knobs = {}
    for pname, pval in presets.items():
        for scene, params in pval.items():
            if not isinstance(params, dict):
                continue
            for k in params:
                if k.startswith("sysfs."):
                    knob = k.split(".", 1)[1]
                    if knob not in knobs:
                        errors.append("%s: preset[%s][%s] 引用未定义 knob %s"
                                      % (name, pname, scene, knob))

    # sched 引用
    sched = modules.get("sched", {})
    if isinstance(sched, dict) and sched.get("enable"):
        cpumask = sched.get("cpumask") or {}
        aff = sched.get("affinity") or {}
        prio = sched.get("prio") or {}
        for cname, cval in aff.items():
            for scene, mask in cval.items():
                if mask and mask not in cpumask:
                    errors.append("%s: sched.affinity[%s].%s 引用未定义 cpumask %r"
                                  % (name, cname, scene, mask))
        for rule in sched.get("rules") or []:
            for tr in rule.get("rules") or []:
                if tr.get("ac") and tr["ac"] not in aff:
                    errors.append("%s: sched 规则 %s 引用未定义 affinity %s"
                                  % (name, rule.get("name"), tr["ac"]))
                if tr.get("pc") and tr["pc"] not in prio:
                    errors.append("%s: sched 规则 %s 引用未定义 prio %s"
                                  % (name, rule.get("name"), tr["pc"]))


def check_config_dir(where, errors, warnings):
    files = sorted(glob.glob(os.path.join(where, "*.json")))
    checked = 0
    for path in files:
        name = os.path.basename(path)
        if name == "template.json":
            continue
        checked += 1
        try:
            d = load(path)
        except Exception as e:
            errors.append("%s: JSON 解析失败: %s" % (name, e))
            continue
        check_json(name, d, errors, warnings)
    return checked


def check_sync(errors):
    src_files = {f for f in os.listdir(CFG_SRC)
                 if f.endswith(".json") and f not in ("template.json", "README.md")}
    pkg_files = {f for f in os.listdir(CFG_PKG) if f.endswith(".json")}
    for f in sorted(src_files - pkg_files):
        errors.append("magisk/config 缺少 %s" % f)
    for f in sorted(pkg_files - src_files):
        errors.append("magisk/config 多出 %s（不在 config/ 源目录）" % f)
    for f in sorted(src_files & pkg_files):
        a = os.path.join(CFG_SRC, f)
        b = os.path.join(CFG_PKG, f)
        if open(a, "rb").read() != open(b, "rb").read():
            errors.append("config 与 magisk/config 不一致: %s" % f)


def check_perapp(errors):
    for where in (CFG_SRC, CFG_PKG):
        path = os.path.join(where, "perapp_powermode.txt")
        if not os.path.exists(path):
            errors.append("缺少 %s" % path)
            continue
        lines = [l.strip() for l in open(path, encoding="utf-8") if l.strip() and not l.strip().startswith("#")]
        if not any(l.startswith("* ") for l in lines):
            errors.append("%s: 缺少默认规则（* mode）" % path)
        if not any(l.startswith("- ") for l in lines):
            errors.append("%s: 缺少离屏规则（- mode）" % path)
        for l in lines:
            parts = l.split()
            if len(parts) != 2:
                errors.append("%s: 非法行 %r" % (path, l))
            elif parts[1] not in ("auto", "balance", "powersave", "performance", "fast"):
                errors.append("%s: 未知档位 %r" % (path, parts[1]))


def check_platform_map(warnings):
    path = os.path.join(ROOT, "magisk", "script", "libsysinfo.sh")
    if not os.path.exists(path):
        return
    txt = open(path, encoding="utf-8").read()
    names = set(re.findall(r'\)\s*echo\s+"([A-Za-z0-9+._-]+)"', txt))
    files = {os.path.splitext(os.path.basename(f))[0]
             for f in glob.glob(os.path.join(CFG_PKG, "*.json"))}
    missing = sorted(n for n in names if n not in files and n != "unsupported")
    if missing:
        warnings.append("libsysinfo.sh 映射了 %d 个缺少 JSON 的平台: %s"
                        % (len(missing), ", ".join(missing)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict", action="store_true", help="warning 也视为失败")
    args = ap.parse_args()

    errors, warnings = [], []
    n1 = check_config_dir(CFG_SRC, errors, warnings)
    n2 = check_config_dir(CFG_PKG, errors, warnings)
    check_sync(errors)
    check_perapp(errors)
    check_platform_map(warnings)

    print("配置校验: config/ %d 个，magisk/config/ %d 个" % (n1, n2))
    if warnings:
        print("\nWARN (%d):" % len(warnings))
        for w in warnings:
            print("  -", w)
    if errors:
        print("\nFAIL (%d):" % len(errors))
        for e in errors[:80]:
            print("  -", e)
        if len(errors) > 80:
            print("  ... 其余 %d 项省略" % (len(errors) - 80))
        return 1
    if args.strict and warnings:
        print("\nFAIL: --strict 模式下存在 warning")
        return 1
    print("\nPASS: 配置全部通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())