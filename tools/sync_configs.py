#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 config/ 下的平台配置同步到 magisk/config/。

用法:
    python tools/sync_configs.py           # 同步
    python tools/sync_configs.py --check   # 只检查是否一致，不写入

规则:
    - config/ 是唯一配置源（除 README.md、template.json）
    - magisk/config/ 是 Magisk 打包快照，不允许手工修改
"""
import argparse
import filecmp
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "config")
DST = os.path.join(ROOT, "magisk", "config")
EXCLUDE = {"README.md", "template.json"}


def platform_files():
    return sorted(
        f for f in os.listdir(SRC)
        if os.path.isfile(os.path.join(SRC, f)) and f not in EXCLUDE
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="只检查，不写入")
    args = ap.parse_args()

    files = platform_files()
    if not files:
        print("FAIL: config/ 下没有可同步的配置")
        return 1

    missing, diff = [], []
    for f in files:
        s = os.path.join(SRC, f)
        d = os.path.join(DST, f)
        if not os.path.exists(d):
            missing.append(f)
        elif not filecmp.cmp(s, d, shallow=False):
            diff.append(f)

    if args.check:
        if missing or diff:
            print("FAIL: config/ 与 magisk/config/ 不一致")
            for f in missing:
                print("  缺少:", f)
            for f in diff:
                print("  不同:", f)
            return 1
        print("PASS: %d 个配置一致" % len(files))
        return 0

    os.makedirs(DST, exist_ok=True)
    for f in files:
        shutil.copy2(os.path.join(SRC, f), os.path.join(DST, f))
    # 清理打包目录里已经不在源目录中的旧平台文件
    removed = []
    for f in os.listdir(DST):
        if f.endswith(".json") and f not in files:
            os.remove(os.path.join(DST, f))
            removed.append(f)
    print("同步完成: %d 个文件" % len(files))
    if removed:
        print("清理旧文件:", ", ".join(removed))
    return 0


if __name__ == "__main__":
    sys.exit(main())