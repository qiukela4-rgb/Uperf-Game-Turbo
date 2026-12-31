#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""把 magisk/ 打成可刷入的 Magisk/KernelSU 模块 zip。

默认生成“针对性安全版”：排除 system/vendor 覆盖文件，避免覆盖 MTK Power HAL
场景表导致 mtkScnHanler 满核；powercfg_once.sh 默认保留厂商 Power/Thermal HAL。

用法:
    python tools/package_module.py                       # 针对性版（MT6895/HyperOS 3）
    python tools/package_module.py --generic             # 非针对性通用版（厂商服务默认按上游处理）
    python tools/package_module.py --with-vendor-overlay # 保留 vendor 覆盖（仅调试）

输出:
    dist/Uperf_Game_Turbo-<version>.zip
    dist/Uperf_Game_Turbo-<generic-version>.zip
    dist/Uperf_Game_Turbo-<version>-with-vendor-overlay.zip（仅调试）
"""
import argparse
import hashlib
import json
import os
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MAGISK = os.path.join(ROOT, "magisk")
DIST = os.path.join(ROOT, "dist")

REQUIRED = [
    "META-INF/com/google/android/update-binary",
    "META-INF/com/google/android/updater-script",
    "module.prop",
    "customize.sh",
    "service.sh",
    "post-fs-data.sh",
    "uninstall.sh",
    "script/initsvc.sh",
    "script/setup.sh",
    "script/powercfg_once.sh",
    "bin/uperf",
    "bin/busybox/busybox",
    "config/perapp_powermode.txt",
]

TEXT_EXTS = {".sh", ".prop", ".json", ".txt", ".md"}

VENDOR_OVERLAY = {
    "system/vendor/etc/powercontable.xml",
    "system/vendor/etc/powerscntbl.xml",
    "system/vendor/etc/power_app_cfg.xml",
    "system/vendor/lib64/libthermalclient.so",
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--generic", action="store_true",
                    help="非针对性通用版：powercfg_once 默认走上游 0，不打包 vendor 覆盖")
    ap.add_argument("--with-vendor-overlay", action="store_true",
                    help="保留 system/vendor 覆盖（不推荐，可能触发 mtkScnHanler 满核）")
    args = ap.parse_args()
    if args.generic and args.with_vendor_overlay:
        print("FAIL: --generic 与 --with-vendor-overlay 不能同时使用")
        return 1
    no_vendor = not args.with_vendor_overlay

    version_json = json.load(open(os.path.join(ROOT, "version.json"), encoding="utf-8"))
    version = version_json["version"]
    generic_version = version.replace("-hyperos3-mtk", "-generic")
    if args.generic:
        out_version = generic_version
        suffix = ""
    elif args.with_vendor_overlay:
        out_version = version
        suffix = "-with-vendor-overlay"
    else:
        out_version = version
        suffix = ""
    out_name = "Uperf_Game_Turbo-%s%s.zip" % (out_version, suffix)
    os.makedirs(DIST, exist_ok=True)
    out_path = os.path.join(DIST, out_name)

    missing = [f for f in REQUIRED if not os.path.exists(os.path.join(MAGISK, f))]
    if missing:
        print("FAIL: 缺少必需文件:")
        for f in missing:
            print("  -", f)
        return 1

    count = 0
    excluded = 0
    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as z:
        for dirpath, dirnames, filenames in os.walk(MAGISK):
            dirnames[:] = sorted(d for d in dirnames if d not in (".git", "__pycache__"))
            for fn in sorted(filenames):
                full = os.path.join(dirpath, fn)
                rel = os.path.relpath(full, MAGISK).replace(os.sep, "/")
                if no_vendor and rel in VENDOR_OVERLAY:
                    excluded += 1
                    continue
                if os.path.splitext(fn)[1].lower() in TEXT_EXTS:
                    with open(full, "rb") as f:
                        data = f.read().replace(b"\r\n", b"\n").replace(b"\r", b"\n")
                    if args.generic and rel == "module.prop":
                        lines = []
                        for line in data.splitlines():
                            if line.startswith(b"name="):
                                line = b"name=Uperf Game Turbo (Generic Fix)"
                            elif line.startswith(b"version="):
                                line = b"version=" + generic_version.encode()
                            elif line.startswith(b"description="):
                                line = ("description=Uperf Game Turbo 1.52 通用修复版"
                                        "（非针对性，不针对 MTK/HyperOS 3）。"
                                        "非官方版本。Fork of https://github.com/yinwanxi/Uperf-Game-Turbo").encode("utf-8")
                            lines.append(line)
                        data = b"\n".join(lines) + b"\n"
                    z.writestr(rel, data)
                else:
                    z.write(full, rel)
                count += 1
        if args.generic:
            # 让 powercfg_once.sh 知道自己是通用版，默认保留厂商服务的值为 0
            z.writestr("script/generic_variant", b"")
            count += 1

    data = open(out_path, "rb").read()
    print("PASS: %s" % out_path)
    print("文件数: %d（排除 %d 个 vendor 覆盖文件）" % (count, excluded))
    print("大小: %d 字节" % len(data))
    print("SHA256: %s" % hashlib.sha256(data).hexdigest())
    return 0


if __name__ == "__main__":
    sys.exit(main())