#!/bin/sh
# 轻量 Shell 单元测试：验证平台识别与 MIUI 检测（mock getprop，不依赖真机）
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0

assert_eq() {
    # $1=actual $2=expected $3=case name
    if [ "$1" = "$2" ]; then
        echo "PASS: $3"
    else
        echo "FAIL: $3 (expected [$2], got [$1])"
        FAIL=1
    fi
}

# mock getprop：libsysinfo.sh 只调用 getprop 和 /sys 读取，这里只测不依赖 /sys 的路径
getprop() {
    case "$1" in
        ro.miui.ui.version.name) echo "V816.0.1.0" ;;
        ro.soc.model) echo "SM8650Q" ;;
        *) echo "" ;;
    esac
}

# shellcheck disable=SC1090
. "$ROOT/magisk/script/libsysinfo.sh"

assert_eq "$(get_config_name mt6895)" "mtd8100" "mt6895 -> mtd8100"
assert_eq "$(get_config_name msm8909)" "sdm210" "msm8909 -> sdm210"
assert_eq "$(get_config_name pineapple)" "sdm8g3q" "pineapple + SM8650Q -> sdm8g3q"
assert_eq "$(get_config_name definitely-not-a-soc)" "unsupported" "unknown -> unsupported"
assert_eq "$(miui_check)" "true" "HyperOS version detected as MIUI/HyperOS"

# 空版本号场景
getprop() {
    case "$1" in
        ro.miui.ui.version.name) echo "" ;;
        *) echo "" ;;
    esac
}
assert_eq "$(miui_check)" "false" "empty MIUI version -> false"

exit "$FAIL"