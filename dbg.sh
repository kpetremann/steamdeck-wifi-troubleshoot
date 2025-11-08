#!/bin/bash

# dbg.sh - Debug script for Steam Deck WiFi monitoring

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TIMESTAMP=$(date '+%Y%m%d-%H%M%S')
OUTPUT_DIR="traces/${TIMESTAMP}"
TRACE_FILE="${OUTPUT_DIR}/trace.dat"
PCAP_FILE="${OUTPUT_DIR}/traffic.pcap"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

show_help() {
    echo "Usage: $0 <command> [target] [options]"
    echo ""
    echo "Available commands:"
    echo "  start [target]    - Start automated packet loss detection (runs in dedicated tmux window)"
    echo "                      Default target: 192.168.1.254"
    echo "                      Options: --pre-start <seconds> (default: 30)"
    echo "  stop              - Stop automated packet loss detection session"
    echo "  abandon           - Stop session and delete current trace directory"
    echo "  restart [target]  - Restart automated packet loss detection session"
    echo "                      Options: --pre-start <seconds> (default: 30)"
    echo "  trace             - Start monitoring processes only (trace-cmd, tcpdump, ping)"
    echo "  stop-trace        - Stop monitoring processes"
    echo "  disk-usage        - Show disk usage of trace directories"
    echo "  clean             - Remove all trace directories"
    echo "  help              - Show this help message"
    echo ""
    echo "Examples:"
    echo "  $0 start                          # Use default target 192.168.1.254"
    echo "  $0 start 192.168.1.1              # Use custom target"
    echo "  $0 start --pre-start 60           # Wait 60s before starting"
    echo "  $0 start 8.8.8.8 --pre-start 10   # Custom target and wait time"
    echo "  $0 restart 8.8.8.8                # Restart with custom target"
    echo "  $0 abandon                        # Stop and delete current traces"
}

cmd_start() {
    local target="${1:-192.168.1.254}"
    local pre_start=30

    shift
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --pre-start)
                pre_start="$2"
                shift 2
                ;;
            *)
                shift
                ;;
        esac
    done

    echo "Starting automated packet loss detection in tmux..."
    echo "Target: $target"
    echo "Pre-start wait: ${pre_start}s"
    if tmux has-session -t watch-packetloss 2>/dev/null; then
        echo -e "${RED}Session watch-packetloss already exists. Please stop it first.${NC}"
        exit 1
    fi
    mkdir -p "${OUTPUT_DIR}"

    tmux new-session -d -s watch-packetloss -n monitor "cd '${OUTPUT_DIR}' && trace-cmd record -e ath11k_wmi_diag"

    tmux split-window -t watch-packetloss:monitor -v "cd '$SCRIPT_DIR' && OUTPUT_DIR='$OUTPUT_DIR' PING_TARGET='$target' PRE_START_WAIT='$pre_start' SKIP_START_TRACE=1 ./watch-packetloss.sh 2>&1 | tee '${OUTPUT_DIR}/terminal.log'"

    tmux select-pane -t watch-packetloss:monitor.0
    tmux split-window -t watch-packetloss:monitor.0 -h "tcpdump -i wlan0 -vv -n -s 96 -w '${OUTPUT_DIR}/traffic.pcap'"

    tmux select-pane -t watch-packetloss:monitor.0
    tmux resize-pane -t watch-packetloss:monitor.0 -y 30%

    tmux select-pane -t watch-packetloss:monitor.2

    echo -e "${GREEN}Watch session started${NC}"
    echo "Output directory: ${OUTPUT_DIR}"
    echo "Layout: trace-cmd (top-left) | tcpdump (top-right) | packet loss monitor (bottom)"
    echo ""

    tmux attach -t watch-packetloss
}

cmd_stop() {
    echo "Stopping automated packet loss detection session..."

    if ! tmux has-session -t watch-packetloss 2>/dev/null; then
        echo -e "${YELLOW}Session watch-packetloss does not exist.${NC}"
        exit 0
    fi

    echo "Sending Ctrl+C to trace-cmd..."
    tmux send-keys -t watch-packetloss:monitor.0 C-c
    sleep 1

    # Find trace-cmd PID to wait for it
    TRACE_PANE_PID=$(tmux list-panes -t watch-packetloss:monitor -F "#{pane_pid}" -f "#{==:#{pane_index},0}" 2>/dev/null)
    if [ -n "$TRACE_PANE_PID" ]; then
        TRACE_CMD_PID=$(pgrep -P $TRACE_PANE_PID trace-cmd 2>/dev/null)
        if [ -n "$TRACE_CMD_PID" ]; then
            echo "Waiting for trace-cmd (PID $TRACE_CMD_PID) to finish writing trace data..."
            ELAPSED=0
            while kill -0 $TRACE_CMD_PID 2>/dev/null; do
                sleep 1
                ELAPSED=$((ELAPSED + 1))
                if [ $((ELAPSED % 5)) -eq 0 ]; then
                    echo "Still waiting... (${ELAPSED}s elapsed)"
                fi
                # Safety timeout after 60 seconds
                if [ $ELAPSED -ge 60 ]; then
                    echo -e "${YELLOW}Warning: trace-cmd taking longer than expected, but continuing to wait...${NC}"
                fi
            done
            echo -e "${GREEN}trace-cmd finished successfully after ${ELAPSED}s${NC}"
        fi
    fi

    # Now gracefully stop other processes
    echo "Sending Ctrl+C to tcpdump..."
    tmux send-keys -t watch-packetloss:monitor.1 C-c
    sleep 1

    echo "Sending Ctrl+C to watch script..."
    tmux send-keys -t watch-packetloss:monitor.2 C-c
    sleep 2

    # Finally kill the session (processes should already be stopped)
    tmux kill-session -t watch-packetloss
    echo -e "${GREEN}Watch session stopped.${NC}"
}

cmd_abandon() {
    echo "Abandoning automated packet loss detection session..."

    if ! tmux has-session -t watch-packetloss 2>/dev/null; then
        echo -e "${YELLOW}Session watch-packetloss does not exist.${NC}"
        exit 0
    fi

    tmux kill-session -t watch-packetloss
    echo -e "${GREEN}Watch session stopped.${NC}"

    # Find and delete the mst recent trace directory
    if [ -d "traces" ]; then
        LATEST_TRACE=$(ls -td traces/*/ 2>/dev/null | head -1)
        if [ -n "$LATEST_TRACE" ]; then
            echo "Deleting trace directory: $LATEST_TRACE"
            rm -rf "$LATEST_TRACE"
            echo -e "${GREEN}Trace directory deleted.${NC}"
        else
            echo -e "${YELLOW}No trace directories found.${NC}"
        fi
    else
        echo -e "${YELLOW}No traces directory found.${NC}"
    fi
}

cmd_trace() {
    mkdir -p "${OUTPUT_DIR}"
    OUTPUT_DIR="${OUTPUT_DIR}" "${SCRIPT_DIR}/start-trace.sh"
}

cmd_stop_trace() {
    "${SCRIPT_DIR}/stop-trace.sh"
}

cmd_restart() {
    local target="${1:-192.168.1.254}"
    shift
    echo "Restarting automated packet loss detection..."
    cmd_stop
    sleep 1
    cmd_start "$target" "$@"
}

cmd_disk_usage() {
    echo "Disk usage of trace directories:"
    echo "----------------------------"
    if [ -d "traces" ]; then
        du -sh traces/*/ 2>/dev/null | sort -r || echo "No trace directories found"
    else
        echo "No traces directory found"
    fi
    echo "----------------------------"
    if [ -d "traces" ]; then
        echo -n "Total:        "
        du -sh traces 2>/dev/null | awk '{print $1}' || echo "0"
    else
        echo "Total:        0"
    fi
}

cmd_clean() {
    if [ ! -d "traces" ]; then
        echo -e "${YELLOW}No traces directory found. Nothing to clean.${NC}"
        exit 0
    fi

    echo "This will remove all trace directories:"
    echo "----------------------------"
    du -sh traces/*/ 2>/dev/null | sort -r || echo "No trace directories found"
    echo "----------------------------"
    if [ -d "traces" ]; then
        echo -n "Total:        "
        du -sh traces 2>/dev/null | awk '{print $1}' || echo "0"
    fi
    echo ""

    read -p "Are you sure you want to delete all traces? (yes/no): " confirm
    if [ "$confirm" = "yes" ]; then
        echo "Removing traces directory..."
        rm -rf traces
        echo -e "${GREEN}All traces removed successfully.${NC}"
    else
        echo -e "${YELLOW}Clean cancelled.${NC}"
    fi
}

# Main command dispatcher
case "$1" in
    start)
        shift
        cmd_start "$@"
        ;;
    stop)
        cmd_stop
        ;;
    abandon)
        cmd_abandon
        ;;
    restart)
        shift
        cmd_restart "$@"
        ;;
    trace)
        cmd_trace
        ;;
    stop-trace)
        cmd_stop_trace
        ;;
    disk-usage)
        cmd_disk_usage
        ;;
    clean)
        cmd_clean
        ;;
    help|--help|-h|"")
        show_help
        ;;
    *)
        echo -e "${RED}Error: Unknown command '$1'${NC}"
        echo ""
        show_help
        exit 1
        ;;
esac

exit 0