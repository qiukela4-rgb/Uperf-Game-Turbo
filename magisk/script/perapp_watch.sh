#!/system/bin/sh
# 仅作为 Scene（com.omarea.vtools）未安装/未启用时的兜底。
# Scene 启用时不启动，避免与 Scene 的 powercfg 名单双写。
# 兜底能力：包名级 perapp_powermode.txt 规则；不支持 Scene 的 Activity 级映射。
# 关闭方式：创建 /sdcard/Android/yc/uperf/perapp_watch_disable
# 强制测试：创建 /sdcard/Android/yc/uperf/perapp_watch_force

USER_PATH=/sdcard/Android/yc/uperf
RULE_FILE="$USER_PATH/perapp_powermode.txt"
CUR_FILE="$USER_PATH/cur_powermode.txt"
LOG_FILE="$USER_PATH/perapp_watch.log"
STATE_FILE=/data/local/tmp/uperf_perapp_watch.state
PID_FILE=/data/local/tmp/uperf_perapp_watch.pid
SCENE_PKG=com.omarea.vtools
TEMP_LIMIT=82000
TEMP_RECOVER=76000

[ -f "$USER_PATH/perapp_watch_disable" ] && exit 0

# 等待 boot_completed，避免开机早期 package manager 尚未可用
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 120 ]; do
    sleep 2
    i=$((i + 1))
done

scene_enabled() {
    pm list packages -e 2>/dev/null | grep -q "^package:${SCENE_PKG}$"
}

if [ ! -f "$USER_PATH/perapp_watch_force" ] && scene_enabled; then
    echo "$(date +%H:%M:%S) scene enabled, skip fallback watcher" >> "$LOG_FILE"
    exit 0
fi

# 防止 service.sh 与手动启动产生多个 watcher
if [ -f "$PID_FILE" ]; then
    old_pid=$(cat "$PID_FILE" 2>/dev/null | tr -d '\r\n')
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null \
        && tr '\0' ' ' < "/proc/$old_pid/cmdline" 2>/dev/null | grep -q 'perapp_watch.sh'; then
        exit 0
    fi
    rm -f "$PID_FILE"
fi
printf '%s\n' "$$" > "$PID_FILE"
trap 'rm -f "$PID_FILE"' EXIT INT TERM

while [ ! -f "$RULE_FILE" ]; do
    sleep 3
done

# 重启后清理上次 watcher 留在 performance 的状态，避免一直高功耗
if [ -f "$STATE_FILE" ]; then
    last_state=$(cat "$STATE_FILE" 2>/dev/null | tr -d '\r\n')
    cur_state=$(cat "$CUR_FILE" 2>/dev/null | tr -d '\r\n')
    if [ -n "$last_state" ] && [ "$cur_state" = "$last_state" ]; then
        printf 'auto\n' > "$CUR_FILE"
    fi
    rm -f "$STATE_FILE"
fi

get_soc_temp() {
    for z in /sys/class/thermal/thermal_zone*; do
        t=$(cat "$z/type" 2>/dev/null)
        if [ "$t" = "soc_max" ]; then
            cat "$z/temp" 2>/dev/null
            return
        fi
    done
}

# 从 top-app cgroup 找命中了 perapp 规则的进程包名（只支持包名级）
get_top_rule_pkg() {
    for pid in $(cat /dev/cpuset/top-app/tasks 2>/dev/null); do
        cmd=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null | head -n1)
        cmd=${cmd%%:*}
        [ -n "$cmd" ] || continue
        mode=$(awk -v p="$cmd" '$1==p {print $2; exit}' "$RULE_FILE" 2>/dev/null)
        if [ -n "$mode" ]; then
            printf '%s\n' "$cmd"
            return
        fi
    done
    printf '\n'
}

managed=1
last=$(cat "$CUR_FILE" 2>/dev/null | tr -d '\r\n')
[ -n "$last" ] || last=auto
if [ "$last" != "auto" ]; then
    managed=0
fi

thermal=0
pending=""
pending_count=0

while :; do
    sleep 2
    cur=$(cat "$CUR_FILE" 2>/dev/null | tr -d '\r\n')
    [ -n "$cur" ] || cur=auto

    # 外部手动切档：尊重手动选择，直到重新写 auto 才恢复托管
    if [ "$cur" != "$last" ]; then
        last="$cur"
        if [ "$cur" = "auto" ]; then
            managed=1
        else
            managed=0
        fi
    fi
    [ "$managed" = "1" ] || continue

    pkg=$(get_top_rule_pkg)
    mode=$(awk -v p="$pkg" '$1==p {print $2; exit}' "$RULE_FILE" 2>/dev/null)
    [ -n "$mode" ] || mode=auto

    # 温度保护：重载档超过阈值回 balance，降到恢复阈值后再允许
    if [ "$mode" = "performance" ] || [ "$mode" = "fast" ]; then
        temp=$(get_soc_temp)
        if [ "$thermal" = "1" ]; then
            if [ -n "$temp" ] && [ "$temp" -lt "$TEMP_RECOVER" ]; then
                thermal=0
            else
                mode=balance
            fi
        elif [ -n "$temp" ] && [ "$temp" -ge "$TEMP_LIMIT" ]; then
            thermal=1
            mode=balance
            echo "$(date +%H:%M:%S) thermal=$temp -> balance" >> "$LOG_FILE"
        fi
    fi

    # 2 个采样周期防抖，避免前台切换边界抖动
    if [ "$mode" = "$cur" ]; then
        pending=""
        pending_count=0
        continue
    fi
    if [ "$mode" = "$pending" ]; then
        pending_count=$((pending_count + 1))
    else
        pending="$mode"
        pending_count=1
    fi
    if [ "$pending_count" -ge 2 ]; then
        printf '%s\n' "$mode" > "$CUR_FILE"
        printf '%s\n' "$mode" > "$STATE_FILE"
        echo "$(date +%H:%M:%S) pkg=$pkg -> $mode" >> "$LOG_FILE"
        last="$mode"
        pending=""
        pending_count=0
    fi
done