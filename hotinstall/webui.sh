#!/system/bin/sh
# 供 KernelSU WebUI 调用的小工具：状态、待生效列表、开关、日志等
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"

_validate_id() {
    case "$1" in
        ''|*[!A-Za-z0-9._-]*|.*) return 1 ;;
    esac
    return 0
}

cmd=${1:-}

case "$cmd" in
    status)
        refresh_status
        cat "$STATUS_FILE" 2>/dev/null
        ;;
    pending)
        # 输出：模块ID|是否已排除
        for _d in "$UPDATE_DIR"/*; do
            [ -d "$_d" ] || continue
            _id=${_d##*/}
            [ "$_id" = "$MODULE_ID" ] && continue
            [ -f "$SKIP_DIR/$_id" ] && _skip=1 || _skip=0
            echo "$_id|$_skip"
        done
        ;;
    skip-list)
        for _f in "$SKIP_DIR"/*; do
            [ -f "$_f" ] && echo "${_f##*/}"
        done
        ;;
    add-skip)
        _id=${2:-}
        _validate_id "$_id" || { echo "invalid id"; exit 1; }
        : > "$SKIP_DIR/$_id"
        echo "ok"
        ;;
    del-skip)
        _id=${2:-}
        _validate_id "$_id" || { echo "invalid id"; exit 1; }
        rm -f "$SKIP_DIR/$_id"
        echo "ok"
        ;;
    apply)
        "$BB" sh "$MODULE_DIR/bin/hot_apply.sh" >/dev/null 2>&1
        echo "rc=$?"
        ;;
    start)
        "$BB" sh "$MODULE_DIR/bin/start_daemon.sh" >/dev/null 2>&1
        echo "ok"
        ;;
    stop)
        if [ -f "$PID_FILE" ]; then
            _p=$(cat "$PID_FILE" 2>/dev/null)
            [ -n "$_p" ] && kill "$_p" 2>/dev/null
        fi
        rm -f "$PID_FILE" 2>/dev/null
        rm -rf "$LOCK_DIR" 2>/dev/null
        echo "ok"
        ;;
    set-auto)
        case "${2:-}" in
            1) rm -f "$NO_AUTO_FILE" ;;
            0) : > "$NO_AUTO_FILE" ;;
            *) echo "bad value"; exit 1 ;;
        esac
        refresh_status
        echo "ok"
        ;;
    set-zygote)
        case "${2:-}" in
            1) : > "$AUTO_ZYGOTE_FILE" ;;
            0) rm -f "$AUTO_ZYGOTE_FILE" ;;
            *) echo "bad value"; exit 1 ;;
        esac
        refresh_status
        echo "ok"
        ;;
    log)
        tail -n 120 "$LOG_FILE" 2>/dev/null
        ;;
    clear-log)
        : > "$LOG_FILE"
        echo "ok"
        ;;
    selfcheck)
        selfcheck
        ;;
    version)
        echo "$MODULE_VERSION"
        ;;
    *)
        echo "unknown command"
        exit 1
        ;;
esac
