#!/system/bin/sh
# 公共变量与函数。所有路径都可由测试环境通过环境变量覆盖（正常使用时保持默认）。

ADB_DIR=${KSU_ADB_DIR:-/data/adb}
KSU_WORK_DIR=${KSU_WORK_DIR:-$ADB_DIR/ksu}
BB=${KSU_BB:-$KSU_WORK_DIR/bin/busybox}
KSUD=${KSU_KSUD:-$ADB_DIR/ksud}
MODULES_DIR=$ADB_DIR/modules
UPDATE_DIR=$ADB_DIR/modules_update

MODULE_ID=hot_install_helper
MODULE_DIR=$MODULES_DIR/$MODULE_ID
HELPER_DIR=${KSU_HELPER_DIR:-$ADB_DIR/hot_install_helper}
STATE_DIR=$HELPER_DIR/state
TRASH_DIR=$HELPER_DIR/trash
SKIP_DIR=$HELPER_DIR/skip
LOCK_DIR=$HELPER_DIR/lock
PID_FILE=$HELPER_DIR/daemon.pid
LOG_FILE=$HELPER_DIR/hot_apply.log
LOG_MAX=131072
APPLY=$MODULE_DIR/bin/hot_apply.sh

mkdir -p "$HELPER_DIR" "$STATE_DIR" "$TRASH_DIR" "$SKIP_DIR" 2>/dev/null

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
