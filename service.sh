#!/system/bin/sh
# SSQ v3.4: 开机后运行 sing-box（Telegram 本地 SOCKS5 代理 127.0.0.1:7890）
export PATH=/system/bin:/system/xbin:/data/adb/ksu/bin:/data/adb/magisk:$PATH

# ColorOS 等系统会冻结后台应用的整个 cgroup。通过 KernelSU WebUI 点“重启代理”时，
# 新进程会继承 KernelSU 应用的 cgroup（/apps/uid_xxxx），离开 WebUI 几秒后连同
# sing-box 一起被冻结（API/TUN 卡死、代理断网）。这里先把自己移到根 cgroup，
# 后面拉起的 service.sh / watcher / sing-box 都会继承根 cgroup，不再被冻结。
escape_app_cgroup() {
    # Android/ColorOS 把 App 的内存/调度控制放在 v1 控制器（/dev/memcg、/dev/cpuset、/dev/cpuctl 等），
    # 旧逻辑只写 cgroup v2 的 /sys/fs/cgroup/cgroup.procs，进程仍留在 App 的 memory/cpuset 组里，
    # 锁屏几小时后会被系统按 App 组冻结/回收。这里把 v2 与 v1 全部移到根组并设为不可杀。
    for target in /sys/fs/cgroup/cgroup.procs /dev/memcg/cgroup.procs /dev/cpuset/cgroup.procs /dev/cpuctl/cgroup.procs /dev/blkio/cgroup.procs /dev/freezer/cgroup.procs; do
        if [ -w "$target" ]; then
            echo "$$" > "$target" 2>/dev/null
        fi
    done
    echo -1000 > "/proc/$$/oom_score_adj" 2>/dev/null
    return 0
}
escape_app_cgroup

MODDIR=${TGPROXY_MODDIR:-${0%/*}}
[ -d "$MODDIR" ] || MODDIR=/data/adb/modules/tgproxy
DATA=${TGPROXY_DATA:-/data/adb/tgproxy}
[ -s "$DATA/cn-domains.txt" ] || cp "$MODDIR/cn-domains.txt" "$DATA/cn-domains.txt" 2>/dev/null
[ -s "$DATA/cn-domains.json" ] || cp "$MODDIR/cn-domains.json" "$DATA/cn-domains.json" 2>/dev/null
BIN="$MODDIR/bin/sing-box"
CFG="$DATA/config.json"
LOG="$DATA/core.log"
wc -l < "$LOG" > "$DATA/sub_error_mark" 2>/dev/null || true
PIDFILE="$DATA/sing-box.pid"
STATUS=/sdcard/Download/DSH-Go/tgproxy-status.txt

BB=""
for b in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox /system/bin/busybox; do
    if [ -x "$b" ]; then
        BB="$b"
        break
    fi
done

mkdir -p "$DATA" 2>/dev/null
chmod 700 "$DATA" 2>/dev/null

# 单实例锁：避免同时启动多个 service 循环。
# 先比较 boot_id：重启后旧锁一定作废，避免上次开机的 PID 复用时误判而卡住自启。
CURRENT_BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
LOCK="$DATA/service.lock"
if [ -d "$LOCK" ]; then
    oldboot=$(cat "$LOCK/boot_id" 2>/dev/null)
    if [ -n "$CURRENT_BOOT" ]; then
        if [ -z "$oldboot" ] || [ "$oldboot" != "$CURRENT_BOOT" ]; then
            rm -rf "$LOCK"
        fi
    fi
fi
if [ -d "$LOCK" ]; then
    oldpid=$(cat "$LOCK/pid" 2>/dev/null)
    oldalive=0
    if [ -n "$oldpid" ] && [ "$oldpid" != "$$" ] && [ -d "/proc/$oldpid" ]; then
        oldcmd=$(timeout 1 dd if="/proc/$oldpid/cmdline" bs=512 count=1 2>/dev/null | tr '\0' ' ')
        oldcwd=$(readlink "/proc/$oldpid/cwd" 2>/dev/null)
        case "$oldcmd" in
            *"$MODDIR/service.sh"*) oldalive=1 ;;
            *service.sh*)
                case "$oldcwd" in
                    "$MODDIR"|"$MODDIR/"*) oldalive=1 ;;
                esac
                ;;
        esac
    fi
    [ "$oldalive" = 1 ] && exit 0
    rm -rf "$LOCK"
fi
mkdir "$LOCK" 2>/dev/null || exit 0
echo "$$" > "$LOCK/pid"
echo "$CURRENT_BOOT" > "$LOCK/boot_id"

# 启动时清理同一模块遗留的 service 循环和旧 sing-box 实例，避免抢 7890/9095/TUN
[ -f "$MODDIR/service-ctl.sh" ] && TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/service-ctl.sh" cleanup >/dev/null 2>&1
chmod 755 "$BIN" 2>/dev/null
# 清理另一版本/旧包残留的模块文件（热安装绕过 customize 时也能生效）
rm -f "$MODDIR/bin/mihomo" "$MODDIR/config.template.yaml" "$MODDIR/index.html" 2>/dev/null
mkdir -p /sdcard/Download/DSH-Go 2>/dev/null

# v2.9: 清理旧版本内置的那条订阅链接（只删内置的那条，自己添加的保留）
[ -f "$MODDIR/legacy-clean.sh" ] && TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/legacy-clean.sh" >/dev/null 2>&1


# 网络是否可用（开机后可能还要等几秒才有网）
net_ready() {
    if [ -n "$BB" ]; then
        "$BB" ping -c 1 -W 2 223.5.5.5 >/dev/null 2>&1 && return 0
        "$BB" ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1 && return 0
    fi
    ping -c 1 -W 2 223.5.5.5 >/dev/null 2>&1 && return 0
    ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1 && return 0
    return 1
}

# 通过当前代理分组实际连一次网，判断代理是否真的可用
health_ok() {
    [ -n "$BB" ] || return 1
    # 只走本地代理做一次轻量 HTTP 请求；不再对整组节点测速，避免周期性卡顿
    for target_url in 'http://www.gstatic.com/generate_204' 'http://www.google.com/generate_204'; do
        if http_proxy=http://127.0.0.1:7890 "$BB" wget -q -T 6 -O /dev/null "$target_url" >/dev/null 2>&1; then
            return 0
        fi
    done
    return 1
}

# 本地 Clash API 是否存活：内核卡死/API 未监听时直接失败，不依赖外网与 ping
api_ok() {
    [ -n "$BB" ] || return 1
    "$BB" wget -q -T 4 -O /dev/null "http://127.0.0.1:9095/version" >/dev/null 2>&1
}

provider_has_nodes() {
    [ -n "$BB" ] || return 1
    body=$("$BB" wget -q -T 4 -O - "http://127.0.0.1:9095/providers/proxies/sub" 2>/dev/null)
    [ -n "$body" ] || return 1
    printf '%s' "$body" | grep -q '"proxies": *\[' || return 1
    printf '%s' "$body" | grep -q '"proxies": *\[\]' && return 1
    return 0
}

# 读取当前默认网络（Wi-Fi/移动数据）；用于切换网络后自动重启代理
net_sig() {
    sig=$(ip route get 8.8.8.8 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p' | head -n 1)
    [ -n "$sig" ] || sig="none"
    printf '%s' "$sig"
}

# 开关打开时监视默认网络变化；变化后杀掉当前内核，由主循环重启
net_watch() {
    target="$1"
    last=""
    first=1
    pending_sig=""
    cooldown_until=0
    while [ -d "/proc/$target" ]; do
        sleep 8
        [ -d "/proc/$target" ] || return 0
        flag=$(cat "$DATA/net_auto_restart" 2>/dev/null)
        if [ "$flag" = "0" ]; then
            last=""
            first=1
            continue
        fi
        sig=$(net_sig)
        if [ "$first" = "1" ]; then
            last="$sig"
            first=0
            continue
        fi
        if [ "$sig" != "$last" ]; then
            if [ "$sig" = "none" ]; then
                last="$sig"
                continue
            fi
            # patch 9: 防抖——网卡切换后等下一轮确认仍是同一接口再重启，避免 wlan/移动数据抖动反复重启
            if [ "$pending_sig" = "$sig" ]; then
                now=$(date +%s 2>/dev/null | tr -dc '0-9')
                [ -n "$now" ] || now=0
                if [ "$now" -ge "$cooldown_until" ]; then
                    echo "[$(date)] network changed: [$last] -> [$sig], restart core" >> "$LOG"
                    printf 'restarting\n' > "$DATA/net_restart_status"
                    : > "$DATA/net_restart_wait"
                    cooldown_until=$((now + 60))
                    kill "$target" 2>/dev/null
                    return 0
                fi
                last="$sig"
                pending_sig=""
            else
                pending_sig="$sig"
            fi
        else
            pending_sig=""
        fi
    done
}

# 内核起来后：
# 1) 检查订阅 provider 是否真的拉到节点；为空就重启内核重拉。
# 2) 启动后连续检测两次实际连通性；两次都失败就自动重启内核（等价于后台点「重启代理」）。
# 3) 之后每 2 分钟检测一次，连续两次失败也自动重启；成功一次就清零。
watch_core() {
    target="$1"
    sleep 12

    # 等 provider 加载
    i=0
    provider_ok=0
    while [ "$i" -lt 4 ]; do
        [ -d "/proc/$target" ] || return 0
        if provider_has_nodes; then
            provider_ok=1
            break
        fi
        sleep 8
        i=$((i + 1))
    done
    if [ "$provider_ok" != "1" ] && net_ready; then
        echo "[$(date)] provider empty, wait 90s before restart" >> "$LOG"
        sleep 90
        [ -d "/proc/$target" ] || return 0
        if provider_has_nodes; then
            provider_ok=1
        else
            echo "[$(date)] provider still empty, restart core" >> "$LOG"
            kill "$target" 2>/dev/null
            return 0
        fi
    fi

    # 开机后连续检测两次实际连接
    fails=0
    j=0
    while [ "$j" -lt 2 ]; do
        [ -d "/proc/$target" ] || return 0
        if net_ready; then
            if health_ok; then
                fails=0
            else
                fails=$((fails + 1))
            fi
        else
            fails=0
        fi
        j=$((j + 1))
        [ "$j" -lt 2 ] && sleep 8
    done
    if [ "$fails" -ge 2 ]; then
        if [ -d "/proc/$target" ]; then
            echo "[$(date)] health check failed twice after boot, restart core" >> "$LOG"
            kill "$target" 2>/dev/null
        fi
        return 0
    fi

    # 后台持续巡检，连续两次失败才重启，避免偶发波动
    while [ -d "/proc/$target" ]; do
        sleep 120
        [ -d "/proc/$target" ] || return 0
        if net_ready; then
            if health_ok; then
                fails=0
            else
                fails=$((fails + 1))
            fi
        else
            fails=0
        fi
        if [ "$fails" -ge 2 ]; then
            echo "[$(date)] health check failed twice, restart core" >> "$LOG"
            kill "$target" 2>/dev/null
            return 0
        fi
    done
    return 0
}

# 等系统启动完成
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 120 ]; do
    sleep 1
    i=$((i + 1))
done
sleep 2

# 等网络可用，避免开机太早订阅拉不到
net_i=0
while [ "$net_i" -lt 6 ]; do
    if net_ready; then
        break
    fi
    sleep 2
    net_i=$((net_i + 1))
done

if [ -f "$MODDIR/apply-watch.sh" ]; then
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/apply-watch.sh" </dev/null >/dev/null 2>&1 &
    else
        sh "$MODDIR/apply-watch.sh" </dev/null >/dev/null 2>&1 &
    fi
fi

while [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; do
    if [ ! -x "$BIN" ]; then
        echo "missing sing-box binary" >> "$LOG"
        sleep 5
        continue
    fi

    # 还没有订阅链接就等待，不启动内核；WebUI 里添加后会自然启动
    if [ ! -s "$DATA/sub_url.txt" ]; then
        sleep 5
        continue
    fi

    if ! TGPROXY_MODDIR="$MODDIR" TGPROXY_DATA="$DATA" sh "$MODDIR/build-config.sh" >/dev/null 2>&1; then
        echo "[$(date)] build config failed" >> "$LOG"
        sleep 5
        continue
    fi

    if [ -f "$LOG" ]; then
        size=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')
        case "$size" in
            ''|*[!0-9]*) ;;
            *) if [ "$size" -gt 2097152 ]; then : > "$LOG"; fi ;;
        esac
    fi

    "$BIN" run -c "$CFG" >> "$LOG" 2>&1 &
    mpid=$!
    echo "$mpid" > "$PIDFILE"
    echo -1000 > "/proc/$mpid/oom_score_adj" 2>/dev/null
    if [ -f "$DATA/net_restart_wait" ]; then
        printf 'success\n' > "$DATA/net_restart_status"
        rm -f "$DATA/net_restart_wait"
    fi
    wpid=""
    watch_core "$mpid" &
    wpid=$!
    net_watch "$mpid" &
    npid=$!
    sleep 2
    {
        echo "time=$(date)"
        echo "boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
        echo "pid=$mpid"
        echo "port=127.0.0.1:7890"
        echo "api=127.0.0.1:9095"
        echo "--- core.log tail ---"
        tail -n 40 "$LOG" 2>/dev/null
    } > "$STATUS" 2>/dev/null
    wait "$mpid"
    if [ -n "$wpid" ]; then
        kill "$wpid" 2>/dev/null
    fi
    if [ -n "$npid" ]; then
        kill "$npid" 2>/dev/null
    fi
    rm -f "$PIDFILE"
    sleep 3
done
