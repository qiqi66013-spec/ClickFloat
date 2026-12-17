#!/system/bin/sh
# 公共变量与函数。所有路径都可由测试环境通过环境变量覆盖（正常使用时保持默认）。

ADB_DIR=${KSU_ADB_DIR:-/data/adb}
KSU_WORK_DIR=${KSU_WORK_DIR:-$ADB_DIR/ksu}
BB=${KSU_BB:-$KSU_WORK_DIR/bin/busybox}
KSUD=${KSU_KSUD:-$ADB_DIR/ksud}
MODULES_DIR=$ADB_DIR/modules
UPDATE_DIR=$ADB_DIR/modules_update
METAMODULE_DIR=$ADB_DIR/metamodule

MODULE_ID=hot_install_helper
MODULE_DIR=$MODULES_DIR/$MODULE_ID
MODULE_VERSION=1.1
HELPER_DIR=${KSU_HELPER_DIR:-$ADB_DIR/hot_install_helper}
STATE_DIR=$HELPER_DIR/state
TRASH_DIR=$HELPER_DIR/trash
SKIP_DIR=$HELPER_DIR/skip
LOCK_DIR=$HELPER_DIR/lock
PROPS_DIR=$HELPER_DIR/props
PID_FILE=$HELPER_DIR/daemon.pid
LOG_FILE=$HELPER_DIR/hot_apply.log
STATUS_FILE=$HELPER_DIR/status
LOG_MAX=131072
APPLY=$MODULE_DIR/bin/hot_apply.sh

NO_AUTO_FILE=$MODULE_DIR/no_auto
AUTO_ZYGOTE_FILE=$MODULE_DIR/auto_zygote
NO_MOUNT_FILE=$MODULE_DIR/no_mount_system

mkdir -p "$HELPER_DIR" "$STATE_DIR" "$TRASH_DIR" "$SKIP_DIR" "$PROPS_DIR" 2>/dev/null

# 单行日志：写入日志文件并回显到标准输出（action.sh 会把它显示在管理器里）
say() {
    _line="[$(date '+%m-%d %H:%M:%S')] $*"
    echo "$_line"
    echo "$_line" >> "$LOG_FILE" 2>/dev/null
}

rotate_log() {
    if [ -f "$LOG_FILE" ]; then
        _size=$(wc -c < "$LOG_FILE" 2>/dev/null)
        case "$_size" in
            ''|*[!0-9]*) _size=0 ;;
        esac
        if [ "$_size" -gt "$LOG_MAX" ]; then
            mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null
        fi
    fi
}

# 是否正在执行 `ksud module install`（避免安装还没结束就抢走模块目录）
install_running() {
    for _p in $("$BB" pidof ksud 2>/dev/null); do
        _cmd=$(tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null)
        case "$_cmd" in
            *"module install"*) return 0 ;;
        esac
    done
    return 1
}

# 是否是元模块（元模块只能重启生效）
is_metamodule_dir() {
    [ -f "$1/module.prop" ] || return 1
    grep -Eq '^metamodule[[:space:]]*=[[:space:]]*(1|true|TRUE|yes|on)[[:space:]]*$' "$1/module.prop" 2>/dev/null
}

# 是否是需要注入 Zygote 的模块（Zygisk / LSPosed 一类）
is_zygote_module() {
    _zd=$1
    for _zsub in zygisk zygisk64 lib/zygisk lib64/zygisk system/lib64/zygisk; do
        [ -d "$_zd/$_zsub" ] && return 0
    done
    for _zf in "$_zd"/*zygisk* "$_zd/lib"/*zygisk*; do
        [ -e "$_zf" ] && return 0
    done
    [ -f "$_zd/module.prop" ] || return 1
    grep -Eqi '^name=.*(zygisk|lsposed|zygote)|^description=.*(zygisk|lsposed|zygote)|^zygisk[[:space:]]*=[[:space:]]*(1|true|yes|on)' "$_zd/module.prop" 2>/dev/null
}

daemon_running() {
    [ -f "$PID_FILE" ] || return 1
    _dp=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$_dp" ] && kill -0 "$_dp" 2>/dev/null
}

# 统计待生效模块数并写入状态文件（WebUI / action.sh 读取）
refresh_status() {
    _pending=0
    for _sd in "$UPDATE_DIR"/*; do
        [ -d "$_sd" ] || continue
        [ "${_sd##*/}" = "$MODULE_ID" ] && continue
        _pending=$((_pending + 1))
    done
    _dr=0
    daemon_running && _dr=1
    _auto=1
    [ -f "$NO_AUTO_FILE" ] && _auto=0
    _zyg=0
    [ -f "$AUTO_ZYGOTE_FILE" ] && _zyg=1
    {
        echo "version=$MODULE_VERSION"
        echo "daemon=$_dr"
        echo "pending=$_pending"
        echo "auto=$_auto"
        echo "zygote=$_zyg"
        echo "updated=$(date +%s)"
    } > "$STATUS_FILE" 2>/dev/null
}

# 发一条系统通知（失败静默，不影响热安装）
notify() {
    [ "${HOTINSTALL_NOTIFY:-1}" = "1" ] || return 0
    [ -x /system/bin/cmd ] || return 0
    /system/bin/cmd notification post -S bigtext -t "SSQ热安装" hot_install_helper "$*" >/dev/null 2>&1
    return 0
}

# 清理 7 天前挪走的旧模块目录
cleanup_trash() {
    _nowc=$(date +%s)
    for _td in "$TRASH_DIR"/*; do
        [ -d "$_td" ] || continue
        _tm=$("$BB" stat -c %Y "$_td" 2>/dev/null)
        case "$_tm" in ''|*[!0-9]*) continue ;; esac
        if [ $((_nowc - _tm)) -gt 604800 ]; then
            rm -rf "$_td" 2>/dev/null
        fi
    done
}

# 启动自检：把关键环境信息写进日志，便于排查
selfcheck() {
    say "=== 自检 ==="
    if [ -x "$BB" ]; then
        say "busybox: $BB"
    else
        say "! 找不到 busybox: $BB"
    fi
    if [ -x "$KSUD" ]; then
        say "ksud: $KSUD"
    else
        say "! 找不到 ksud: $KSUD"
    fi
    if [ -x /system/bin/nsenter ]; then
        if /system/bin/nsenter -t 1 -m -- true 2>/dev/null; then
            say "init 挂载命名空间: 可用"
        else
            say "! 无法进入 init 挂载命名空间，分区挂载可能不生效"
        fi
    else
        say "! 没有 /system/bin/nsenter，热应用无法切换 init 挂载命名空间"
    fi
    if [ -f "$METAMODULE_DIR/metamount.sh" ]; then
        say "元模块: 已检测到 ${METAMODULE_DIR}/metamount.sh"
    else
        say "元模块: 未检测到（system/ 分区文件需重启生效）"
    fi
    [ -f "$NO_AUTO_FILE" ] && say "自动模式: 已关闭（$NO_AUTO_FILE）"
    [ -f "$AUTO_ZYGOTE_FILE" ] && say "自动重启 Zygote: 已开启"
    [ -f "$NO_MOUNT_FILE" ] && say "自动重挂载分区: 已关闭（$NO_MOUNT_FILE）"
    return 0
}
