#!/usr/bin/env bash
# Status-bar CPU, RAM, and GPU.
# WSL: host-meters-wsl.ps1 publishes about once a second.
# Linux: this script samples /proc about every 5 seconds.
# GPU on Linux uses nvidia-smi or gpu_busy_percent when one of those exists.

set -u

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/.files"
cache="$cache_dir/host-meters.txt"
cpu_prev="$cache_dir/cpu.prev"
lock="$cache_dir/loop.lock"

is_wsl() {
    grep -qi microsoft /proc/version 2>/dev/null
}

fmt_ram() {
    awk -v used="$1" -v total="$2" 'BEGIN {
        if (used !~ /^[0-9]+$/ || total !~ /^[0-9]+$/ || total + 0 == 0) {
            printf "--"
            exit
        }
        if (total >= 1048576) printf "%.1f/%.1fG", used / 1048576, total / 1048576
        else printf "%d/%dM", used / 1024, total / 1024
    }'
}

fmt_pct() {
    local value="$1"
    if [[ "$value" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        printf '%s%%' "$value"
    else
        printf '%s' "--"
    fi
}

collect_linux_cpu() {
    local user nice system idle iowait irq softirq steal
    local total idle_all prev_total prev_idle cpu
    read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
    total=$((user + nice + system + idle + iowait + irq + softirq + steal))
    idle_all=$((idle + iowait))
    cpu="--"
    if [[ -f "$cpu_prev" ]]; then
        read -r prev_total prev_idle < "$cpu_prev"
        cpu=$(awk -v t="$total" -v i="$idle_all" -v pt="$prev_total" -v pi="$prev_idle" 'BEGIN {
            dt = t - pt
            di = i - pi
            if (dt <= 0) { printf "--"; exit }
            printf "%d", (100 * (dt - di)) / dt
        }')
    fi
    mkdir -p "$cache_dir"
    printf '%s %s\n' "$total" "$idle_all" > "$cpu_prev"
    printf '%s' "$cpu"
}

collect_linux_gpu() {
    local busy gpu
    if command -v nvidia-smi >/dev/null 2>&1; then
        gpu=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null \
            | awk 'BEGIN { m = -1 } { gsub(/ /, ""); if ($1 ~ /^[0-9]+$/ && $1 + 0 > m) m = $1 + 0 } END { if (m >= 0) print m; else print "--" }')
        printf '%s' "$gpu"
        return 0
    fi
    busy=$(find /sys/class/drm -path '*/device/gpu_busy_percent' 2>/dev/null | head -n 1)
    if [[ -n "$busy" && -r "$busy" ]]; then
        tr -d '[:space:]' < "$busy"
        return 0
    fi
    printf '%s' "--"
}

collect_linux() {
    local cpu mem_total mem_avail used gpu
    cpu=$(collect_linux_cpu)
    mem_total=$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo)
    mem_avail=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)
    used=$((mem_total - mem_avail))
    if (( used < 0 )); then
        used=0
    fi
    gpu=$(collect_linux_gpu)
    printf '%s %s %s %s\n' "$cpu" "$used" "$mem_total" "$gpu"
}

publish_meters() {
    local cpu="$1" used="$2" total="$3" gpu="$4"
    local cpu_s ram_s gpu_s
    if [[ ! "$cpu" =~ ^([0-9]+([.][0-9]+)?|--)$ ]]; then
        return 1
    fi
    if [[ ! "$gpu" =~ ^([0-9]+|--)$ ]]; then
        return 1
    fi
    cpu_s=$(fmt_pct "$cpu")
    ram_s=$(fmt_ram "$used" "$total")
    gpu_s=$(fmt_pct "$gpu")
    mkdir -p "$cache_dir"
    printf '%s %s %s\n' "$cpu_s" "$ram_s" "$gpu_s" > "$cache.tmp"
    mv "$cache.tmp" "$cache"
    tmux set -g @meter-cpu "$cpu_s" \; set -g @meter-ram "$ram_s" \; set -g @meter-gpu "$gpu_s" >/dev/null 2>&1 || true
}

update_once() {
    local cpu used total gpu
    if is_wsl; then
        echo "On WSL, samples come from host-meters-wsl.ps1 via: $0 loop" >&2
        return 0
    fi
    read -r cpu used total gpu < <(collect_linux)
    publish_meters "$cpu" "$used" "$total" "$gpu"
}

# WSL keeps one PowerShell process and publishes about once a second.
run_wsl_stream() {
    local dir ps1 cpu used total gpu
    dir=$(cd "$(dirname "$0")" && pwd)
    ps1="$dir/host-meters-wsl.ps1"
    # Restart the sampler if PowerShell exits. A nested runspace used to stall
    # the pipe, which left the pills at "--".
    while true; do
        powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$ps1" \
            | while read -r cpu used total gpu; do
                [[ "$cpu" == "--" ]] && continue
                publish_meters "$cpu" "$used" "$total" "$gpu" || true
            done
        sleep 1
    done
}

loop_alive() {
    local old
    [[ -f "$lock/pid" ]] || return 1
    old=$(cat "$lock/pid" 2>/dev/null || true)
    [[ -n "$old" ]] && kill -0 "$old" 2>/dev/null
}

run_loop() {
    mkdir -p "$cache_dir"
    if ! mkdir "$lock" 2>/dev/null; then
        if loop_alive; then
            exit 0
        fi
        rm -rf "$lock"
        mkdir "$lock" 2>/dev/null || exit 0
    fi
    printf '%s\n' "$$" > "$lock/pid"
    trap 'rm -rf "$lock"' EXIT
    if is_wsl; then
        run_wsl_stream
        return 0
    fi
    while true; do
        update_once || true
        sleep 5
    done
}

case "${1:-}" in
    loop) run_loop ;;
    once) update_once ;;
    *)
        echo "usage: host-meters.sh loop|once" >&2
        exit 1
        ;;
esac
