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

# MR author: railjty
USER_PATH=/sdcard/Android/yc/uperf

wait_until_login() {
    # 最多等待 300 秒，避免 /sdcard 权限异常时无限循环
    local i=0
    while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 300 ]; do
        sleep 1
        i=$((i + 1))
    done
    if [ "$i" -ge 300 ]; then
        return 1
    fi

    # we doesn't have the permission to rw "/sdcard" before the user unlocks the screen
    local test_file="/sdcard/Android/.PERMISSION_TEST"
    i=0
    true >"$test_file"
    while [ ! -f "$test_file" ] && [ "$i" -lt 300 ]; do
        true >"$test_file"
        sleep 1
        i=$((i + 1))
    done
    if [ "$i" -ge 300 ]; then
        return 1
    fi
    rm -f "$test_file"
    return 0
}

on_remove() {
    # 等待失败时不删除用户配置，避免误删
    wait_until_login || return 1

    # keep user perapp config
    if [ -f "$USER_PATH/perapp_powermode.txt" ]; then
        cp -af "$USER_PATH/perapp_powermode.txt" /sdcard/
        rm -rf "$USER_PATH"
        mkdir -p "$USER_PATH"
        mv /sdcard/perapp_powermode.txt "$USER_PATH/"
    fi

    rm -f /data/powercfg*
}

# do not block boot
(on_remove &)
