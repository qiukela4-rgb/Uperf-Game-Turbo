#!/system/bin/sh
#
# Copyright (C) 2021-2022 Matt Yang
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

# Runonce after boot, to speed up the transition of power modes in powercfg

BASEDIR="$(dirname $(readlink -f "$0"))"
. $BASEDIR/pathinfo.sh
. $BASEDIR/libcommon.sh
. $BASEDIR/libpowercfg.sh
. $BASEDIR/libcgroup.sh

# ============================================================
# 厂商 Power/Thermal HAL 兼容开关
# 1 = 保留厂商服务（HyperOS 3 / MTK mtkScnHanler 修复，针对性版本默认）
# 0 = 恢复上游行为：停止/杀死厂商 Power HAL、Thermal HAL 服务（通用版本默认）
# 优先级：环境变量 > $USER_PATH/keep_vendor_power_hal 文件 > 版本默认值
# ============================================================
KEEP_VENDOR_DEFAULT=1
[ -f "$SCRIPT_PATH/generic_variant" ] && KEEP_VENDOR_DEFAULT=0
UPERF_KEEP_VENDOR_POWER_HAL="${UPERF_KEEP_VENDOR_POWER_HAL:-$(cat "$USER_PATH/keep_vendor_power_hal" 2>/dev/null || echo "$KEEP_VENDOR_DEFAULT")}"
case "$UPERF_KEEP_VENDOR_POWER_HAL" in
    0|1) ;;
    *) UPERF_KEEP_VENDOR_POWER_HAL=1 ;;
esac

unify_cgroup() {
    # clear top-app
    if [ -f /dev/cpuset/top-app/tasks ]; then
        for p in $(cat /dev/cpuset/top-app/tasks); do
            echo $p >/dev/cpuset/foreground/tasks
        done
    fi

    # unused
    rmdir /dev/cpuset/foreground/boost

    # work with uperf/ContextScheduler
    change_task_cgroup "surfaceflinger" "" "cpuset"
    change_task_cgroup "system_server" "foreground" "cpuset"
    change_task_cgroup "netd|allocator" "foreground" "cpuset"
    change_task_cgroup "hardware.media.c2|vendor.mediatek.hardware" "background" "cpuset"
    change_task_cgroup "aal_sof|kfps|dsp_send_thread|vdec_ipi_recv|mtk_drm_disp_id|disp_feature|hif_thread|main_thread|rx_thread|ged_" "background" "cpuset"
    change_task_cgroup "pp_event|crtc_" "background" "cpuset"
}

unify_sched() {
    # clear stune & uclamp
    for d in /dev/stune/*/; do
        lock_val "0" $d/schedtune.boost
        lock_val "0" $d/schedtune.prefer_idle
    done
    for d in /dev/cpuctl/*/; do
        lock_val "0" $d/cpu.uclamp.min
        lock_val "0" $d/cpu.uclamp.latency_sensitive
    done

    for d in kernel walt; do
        mask_val "0" /proc/sys/$d/sched_force_lb_enable
    done
}

unify_devfreq() {
    for df in /sys/class/devfreq; do
        for d in $df/*cpubw $df/*gpubw $df/*llccbw $df/*cpu-cpu-llcc-bw $df/*cpu-llcc-ddr-bw $df/*cpu-llcc-lat $df/*llcc-ddr-lat $df/*cpu-ddr-latfloor $df/*cpu-l3-lat $df/*cdsp-l3-lat $df/*cdsp-l3-lat $df/*cpu-ddr-qoslat $df/*bpu-ddr-latfloor $df/*snoc_cnoc_keepalive; do
            lock_val "9999000000" "$d/max_freq"
        done
    done
    for d in DDR LLCC L3; do
        lock_val "9999000000" "/sys/devices/system/cpu/bus_dcvs/$d/*/max_freq"
    done
}

unify_lpm() {
    # Qualcomm enter C-state level 3 took ~500us
    lock_val "0" /sys/module/lpm_levels/parameters/lpm_ipi_prediction
    lock_val "0" /sys/module/lpm_levels/parameters/lpm_prediction
    lock_val "2" /sys/module/lpm_levels/parameters/bias_hyst
    for d in kernel walt; do
        mask_val "255" /proc/sys/$d/sched_busy_hysteresis_enable_cpus
        mask_val "2000000" /proc/sys/$d/sched_busy_hyst_ns
    done
}

disable_hotplug() {
    # Exynos hotplug
    mutate "0" /sys/power/cpuhotplug/enabled
    mutate "0" /sys/devices/system/cpu/cpuhotplug/enabled

    # turn off msm_thermal
    lock_val "0" /sys/module/msm_thermal/core_control/enabled
    lock_val "N" /sys/module/msm_thermal/parameters/enabled

    # 3rd
    lock_val "0" /sys/kernel/intelli_plug/intelli_plug_active
    lock_val "0" /sys/module/blu_plug/parameters/enabled
    lock_val "0" /sys/devices/virtual/misc/mako_hotplug_control/enabled
    lock_val "0" /sys/module/autosmp/parameters/enabled
    lock_val "0" /sys/kernel/zen_decision/enabled

    # stop sched core_ctl
    set_corectl_param "enable" "0:0 6:0 7:0"

    # bring all cores online
    for i in 0 1 2 3 4 5 6 7 8 9; do
        lock_val "1" /sys/devices/system/cpu/cpu$i/online
    done
}

disable_kernel_boost() {
    # Qualcomm
    lock_val "0" "/sys/devices/system/cpu/cpu_boost/*"
    lock_val "0" "/sys/devices/system/cpu/cpu_boost/parameters/*"
    lock_val "0" "/sys/module/cpu_boost/parameters/*"
    lock_val "0" "/sys/module/msm_performance/parameters/*"
    lock_val "0" "/sys/kernel/msm_performance/parameters/*"
    lock_val "0" "/proc/sys/walt/input_boost/*"

    # no msm_performance limit
    set_cpufreq_min "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"
    set_cpufreq_max "0:9999000 1:9999000 2:9999000 3:9999000 4:9999000 5:9999000 6:9999000 7:9999000"

    # MediaTek
    # policy_status
    # [0] PPM_POLICY_PTPOD: Meature PMIC buck currents
    # [1] PPM_POLICY_UT: Unit test
    # [2] PPM_POLICY_FORCE_LIMIT: enabled
    # [3] PPM_POLICY_PWR_THRO: enabled
    # [4] PPM_POLICY_THERMAL: enabled
    # [5] PPM_POLICY_DLPT: Power measurment and power budget managing
    # [6] PPM_POLICY_HARD_USER_LIMIT: enabled
    # [7] PPM_POLICY_USER_LIMIT: enabled
    # [8] PPM_POLICY_LCM_OFF: disabled
    # [9] PPM_POLICY_SYS_BOOST: disabled
    # [10] PPM_POLICY_HICA: ?
    # Usage: echo <policy_idx> <1(enable)/0(disable)> > /proc/ppm/policy_status
    # use cpufreq interface with PPM_POLICY_HARD_USER_LIMIT enabled, thanks to helloklf@github
    lock_val "1" /proc/ppm/enabled
    for i in 0 1 2 3 4 5 6 7 8 9 10; do
        lock_val "$i 0" /proc/ppm/policy_status
    done
    lock_val "6 1" /proc/ppm/policy_status
    lock_val "enable 0" /proc/perfmgr/tchbst/user/usrtch
    lock "/proc/ppm/policy/*"
    lock "/proc/ppm/*"
    lock_val "0" "/sys/module/mtk_fpsgo/parameters/boost_affinity*"
    lock_val "0" "/sys/module/fbt_cpu/parameters/boost_affinity*"
    lock_val "9999000" "/sys/kernel/fpsgo/fbt/limit_*"
    lock_val "0" /sys/kernel/fpsgo/fbt/switch_idleprefer
    lock_val "1" /proc/perfmgr/syslimiter/syslimiter_force_disable
    lock_val "300" /sys/kernel/fpsgo/fbt/thrm_temp_th
    lock_val "-1" /sys/kernel/fpsgo/fbt/thrm_limit_cpu
    lock_val "-1" /sys/kernel/fpsgo/fbt/thrm_sub_cpu

    # Samsung
    mutate "0" "/sys/class/input_booster/*"

    # Oneplus
    lock_val "N" "/sys/module/control_center/parameters/*"
    lock_val "0" /sys/module/aigov/parameters/enable
    lock_val "0" "/sys/module/houston/parameters/*"
    # OnePlus opchain always pins UX threads on the big cluster
    lock_val "0" /sys/module/opchain/parameters/chain_on

    # 3rd
    lock_val "0" "/sys/kernel/cpu_input_boost/*"
    lock_val "0" "/sys/module/cpu_input_boost/parameters/*"
    lock_val "0" "/sys/module/dsboost/parameters/*"
    lock_val "0" "/sys/module/devfreq_boost/parameters/*"
}

disable_userspace_boost() {
    # xiaomi vip-task scheduler override
    chmod 0000 /dev/migt
    for f in /sys/module/migt/parameters/*; do
        chmod 0000 $f
    done

    # xiaomi perfservice
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        stop vendor.perfservice
        stop miuibooster
    fi
    # stop vendor.miperf

    # brain service maybe not smart
    stop oneplus_brain_service 2>/dev/null

    # Qualcomm perfd
    stop perfd 2>/dev/null

    # Qualcomm&MTK perfhal
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        perfhal_stop
    fi

    # libperfmgr
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        stop vendor.power-hal-1-0
        stop vendor.power-hal-1-1
        stop vendor.power-hal-1-2
        stop vendor.power-hal-1-3
        stop vendor.power-hal-aidl
    fi
}

restart_userspace_boost() {
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        # Qualcomm&MTK perfhal
        perfhal_start

        # libperfmgr
        start vendor.power-hal-1-0
        start vendor.power-hal-1-1
        start vendor.power-hal-1-2
        start vendor.power-hal-1-3
        start vendor.power-hal-aidl
    fi
}

disable_userspace_thermal() {
    # yes, let it respawn
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        killall mi_thermald
    fi
    # prohibit mi_thermald use cpu thermal interface
    for i in 0 2 4 6 7; do
        local maxfreq="$(cat /sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq 2>/dev/null)"
        [ -n "$maxfreq" ] && [ "$maxfreq" -gt "0" ] && lock_val "cpu$i $maxfreq" /sys/devices/virtual/thermal/thermal_message/cpu_limits
    done
}

restart_userspace_thermal() {
    # yes, let it respawn
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        killall mi_thermald
    fi
}

mkdir -p "$USER_PATH"
clear_log
exec 1>$LOG_FILE
# exec 2>&1
echo "PATH=$PATH"
echo "sh=$(which sh)"

# set permission
disable_kernel_boost
disable_hotplug
unify_sched
unify_devfreq
unify_lpm

disable_userspace_thermal
restart_userspace_thermal
disable_userspace_boost
restart_userspace_boost

# unify value
disable_kernel_boost
disable_hotplug
unify_sched
unify_devfreq
unify_lpm


BASEDIR="$(dirname "$(readlink -f "$0")")"
. "$BASEDIR"/pathinfo.sh
. "$BASEDIR"/libcommon.sh
. "$BASEDIR"/libpowercfg.sh
. "$BASEDIR"/libcgroup.sh
. "$BASEDIR"/libsysinfo.sh


if [ "$(is_mtk)" == "true" ]; then
   
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        stop vendor.thermal-hal-2-0.mtk
    fi

    lock_val "0" /sys/module/mtk_core_ctl/parameters/policy_enable

    if [ -d "/proc/gpufreqv2" ]; then
      
        lock_val "disable" /proc/gpufreqv2/aging_mode
        
        lock_val "stop 1" /proc/mtk_batoc_throttling/battery_oc_protect_stop
        
        for i in $(seq 0 10); do
            lock_val "$i 0 0" /proc/gpufreqv2/limit_table
        done
        lock_val "1 1 1" /proc/gpufreqv2/limit_table
        lock_val "3 1 1" /proc/gpufreqv2/limit_table
    
        lock_val "0" /sys/kernel/fpsgo/fbt/thrm_enable
        lock_val "300000" /sys/kernel/fpsgo/fbt/thrm_temp_th
    elif [ -d "/proc/gpufreq" ]; then
        lock_val "0" /sys/module/cache_ctl/parameters/enable
        lock_val "0" /proc/gpufreq/gpufreq_aging_enable
        lock /sys/devices/system/cpu/sched/set_sched_isolation
        for i in $(seq 0 9); do
            lock_val "0" "/sys/devices/system/cpu/cpu$i/sched_load_boost"
            lock_val "$i" /sys/devices/system/cpu/sched/set_sched_deisolation
        done

        #force use ppm
        echo "force uperf use PPM"
        lock_val "0 3200000" /proc/ppm/policy/hard_userlimit_max_cpu_freq
        lock_val "0 3200000" /proc/ppm/policy/hard_userlimit_min_cpu_freq
        lock_val "1 3200000" /proc/ppm/policy/hard_userlimit_max_cpu_freq
        lock_val "1 3200000" /proc/ppm/policy/hard_userlimit_min_cpu_freq
        lock_val "2 3200000" /proc/ppm/policy/hard_userlimit_max_cpu_freq
        lock_val "2 3200000" /proc/ppm/policy/hard_userlimit_min_cpu_freq
        echo "killing gpu thermal"
        for i in $(seq 0 8); do
            lock_val "$i 0 0" /proc/gpufreq/gpufreq_limit_table
        done
        lock_val "1 1 1" /proc/gpufreq/gpufreq_limit_table
        # MTK-EARA
        lock_val "0" /sys/kernel/eara_thermal/enable
        lock_val "0" /proc/wmt_tm/tx_thro
        lock_val "-1" /proc/wmt_tm/tx_thro_limit

        lock_val "0" /sys/kernel/fpsgo/fbt/thrm_enable
        lock_val "300000" /sys/kernel/fpsgo/fbt/thrm_temp_th
    fi
    if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
        killall -9 vendor.mediatek.hardware.mtkpower@1.0-service
    fi
fi

stop vendor_tcpdump
if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
    stop miuibooster
fi
stop mcd_service

if [ "$UPERF_KEEP_VENDOR_POWER_HAL" != "1" ]; then
    killall -9 mi_thermald
fi