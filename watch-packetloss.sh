#!/bin/bash

# Configuration
PING_TARGET="${PING_TARGET:-192.168.1.254}"
PING_INTERVAL=1
REQUIRED_LOSSES=3  # consecutive losses to trigger
PRE_START_WAIT="${PRE_START_WAIT:-30}"  # Wait for processes to start
WAIT_AFTER_LOSS=60
WAIT_AFTER_TOGGLE=120
OUTPUT_DIR="${OUTPUT_DIR:-.}"
DMESG_FILE="${OUTPUT_DIR}/dmesg.log"
JOURNAL_FILE="${OUTPUT_DIR}/journal.log"
EVENT_LOG="${OUTPUT_DIR}/events.log"
SCRIPT_DIR="$(dirname "$0")"

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

log_msg() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${BLUE}[$timestamp]${NC} $1"
}

log_event() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] $1" >> "$EVENT_LOG"
}

play_notification() {
    sudo -u deck DISPLAY=:0 PULSE_SERVER=unix:/run/user/1000/pulse/native canberra-gtk-play --id="complete" 2>/dev/null &
    sleep 0.5
    sudo -u deck DISPLAY=:0 PULSE_SERVER=unix:/run/user/1000/pulse/native canberra-gtk-play --id="complete" 2>/dev/null &
}

wait_with_countdown() {
    local wait_time=$1
    local message=$2

    log_msg "$message"

    for ((i=$wait_time; i>0; i--)); do
        printf "\r${YELLOW}Time remaining: %02d:%02d${NC}" $((i/60)) $((i%60))
        sleep 1
    done
    echo ""
}

echo "=========================================="
echo "  Packet Loss Detection & Recovery Test  "
echo "=========================================="
echo ""

log_msg "Output directory: ${OUTPUT_DIR}"
echo ""

# start trace collection (unless already started)
if [ -z "$SKIP_START_TRACE" ]; then
    log_msg "Starting monitoring processes..."
    OUTPUT_DIR="${OUTPUT_DIR}" "$SCRIPT_DIR/start-trace.sh"
    if [ $? -ne 0 ]; then
        log_msg "${RED}Failed to start monitoring. Exiting.${NC}"
        exit 1
    fi
    echo ""
else
    log_msg "Monitoring processes already started (SKIP_START_TRACE is set)"
    echo ""
fi

# wait a bit for processes to start
log_msg "Waiting ${PRE_START_WAIT}s for processes to start..."
sleep $PRE_START_WAIT

log_msg "Starting packet loss monitoring for $PING_TARGET"
log_msg "Ping interval: ${PING_INTERVAL}s"
echo ""

# monitor for packet loss
consecutive_losses=0
while read line; do
    current_time=$(date '+%Y-%m-%d %H:%M:%S')

    if echo "$line" | grep -q "bytes from"; then
        consecutive_losses=0
        echo "[$current_time] ✓ $line"
    elif echo "$line" | grep -qiE "(timeout|unreachable|packet loss|no answer|no route|network is unreachable|destination host unreachable)"; then
        consecutive_losses=$((consecutive_losses + 1))
        echo -e "[$current_time] ${RED}✗ PACKET LOSS DETECTED (${consecutive_losses}/${REQUIRED_LOSSES})${NC} - $line"

        if [ $consecutive_losses -ge $REQUIRED_LOSSES ]; then
            echo ""
            echo "=========================================="
            log_msg "${RED}PACKET LOSS CONFIRMED!${NC}"
            log_msg "Detected $consecutive_losses consecutive packet losses"
            log_event "PACKET LOSS DETECTED - $consecutive_losses consecutive losses"
            echo "=========================================="
            echo ""

            # LOSS_DETECTED marker file
            touch "${OUTPUT_DIR}/LOSS_DETECTED"
            log_msg "Created LOSS_DETECTED marker file"
            echo ""

            play_notification

            log_msg "STEP 1: Waiting to observe the issue..."
            wait_with_countdown $WAIT_AFTER_LOSS "Observation period started"
            log_msg "Observation period completed at $(date '+%Y-%m-%d %H:%M:%S')"
            log_event "OBSERVATION PERIOD COMPLETED - waited ${WAIT_AFTER_LOSS}s"
            echo ""

            play_notification

            echo "=========================================="
            log_msg "${YELLOW}STEP 2: PLEASE TOGGLE THE WIFI NOW!${NC}"
            echo "=========================================="
            echo ""
            log_msg "Toggle WiFi OFF, wait a few seconds, then toggle it back ON"
            echo ""
            echo -n "Press ENTER after you have toggled the WiFi..."
            read </dev/tty
            log_msg "WiFi toggled at $(date '+%Y-%m-%d %H:%M:%S')"
            log_event "WIFI TOGGLED - user confirmed toggle"
            echo ""

            log_msg "STEP 3: Waiting to monitor recovery..."
            wait_with_countdown $WAIT_AFTER_TOGGLE "Recovery monitoring period started"
            log_msg "Recovery monitoring completed at $(date '+%Y-%m-%d %H:%M:%S')"
            echo ""

            log_msg "Saving dmesg to $DMESG_FILE"
            dmesg > "$DMESG_FILE"
            if [ $? -eq 0 ]; then
                log_msg "${GREEN}dmesg saved successfully${NC}"
            else
                log_msg "${RED}Failed to save dmesg${NC}"
            fi

            log_msg "Saving journalctl entries to $JOURNAL_FILE"
            journalctl --since "10 minutes ago" > "$JOURNAL_FILE" 2>&1
            if [ $? -eq 0 ]; then
                log_msg "${GREEN}journalctl saved successfully${NC}"
            else
                log_msg "${RED}Failed to save journalctl (may need sudo)${NC}"
            fi
            echo ""

            echo "=========================================="
            log_msg "${GREEN}TEST COMPLETED${NC}"
            log_msg "Stopping all monitoring processes..."
            echo "=========================================="
            echo ""
            log_msg "Test ended at $(date '+%Y-%m-%d %H:%M:%S')"
            log_event "TEST COMPLETED"
            echo ""

            log_msg "Stopping tmux session and all monitoring processes..."
            if [ -z "$SKIP_START_TRACE" ]; then
                "$SCRIPT_DIR/stop-trace.sh"
            else
                log_msg "Sending Ctrl+C to trace-cmd..."
                tmux send-keys -t watch-packetloss:monitor.0 C-c
                sleep 1

                # Find trace-cmd PID to wait for it
                TRACE_PANE_PID=$(tmux list-panes -t watch-packetloss:monitor -F "#{pane_pid}" -f "#{==:#{pane_index},0}" 2>/dev/null)
                if [ -n "$TRACE_PANE_PID" ]; then
                    TRACE_CMD_PID=$(pgrep -P $TRACE_PANE_PID trace-cmd 2>/dev/null)
                    if [ -n "$TRACE_CMD_PID" ]; then
                        log_msg "Waiting for trace-cmd (PID $TRACE_CMD_PID) to finish writing trace data..."
                        ELAPSED=0
                        while kill -0 $TRACE_CMD_PID 2>/dev/null; do
                            sleep 1
                            ELAPSED=$((ELAPSED + 1))
                            if [ $((ELAPSED % 5)) -eq 0 ]; then
                                echo "Still waiting... (${ELAPSED}s elapsed)"
                            fi
                        done
                        log_msg "${GREEN}trace-cmd finished successfully after ${ELAPSED}s${NC}"
                    fi
                fi

                # Now gracefully stop other processes
                log_msg "Sending Ctrl+C to tcpdump..."
                tmux send-keys -t watch-packetloss:monitor.1 C-c
                sleep 2

                # Finally kill the session (processes should already be stopped)
                tmux kill-session -t watch-packetloss
            fi

            exit 0
        fi
    elif [ -n "$line" ]; then
        echo "[$current_time] $line"
    fi
done < <(ping -i $PING_INTERVAL -W 1 -O $PING_TARGET 2>&1)

log_msg "Monitoring stopped."
if [ -z "$SKIP_START_TRACE" ]; then
    "$SCRIPT_DIR/stop-trace.sh"
else
    log_msg "Sending Ctrl+C to trace-cmd..."
    tmux send-keys -t watch-packetloss:monitor.0 C-c
    sleep 1

    # Find trace-cmd PID to wait for it
    TRACE_PANE_PID=$(tmux list-panes -t watch-packetloss:monitor -F "#{pane_pid}" -f "#{==:#{pane_index},0}" 2>/dev/null)
    if [ -n "$TRACE_PANE_PID" ]; then
        TRACE_CMD_PID=$(pgrep -P $TRACE_PANE_PID trace-cmd 2>/dev/null)
        if [ -n "$TRACE_CMD_PID" ]; then
            log_msg "Waiting for trace-cmd (PID $TRACE_CMD_PID) to finish writing trace data..."
            ELAPSED=0
            while kill -0 $TRACE_CMD_PID 2>/dev/null; do
                sleep 1
                ELAPSED=$((ELAPSED + 1))
                if [ $((ELAPSED % 5)) -eq 0 ]; then
                    echo "Still waiting... (${ELAPSED}s elapsed)"
                fi
            done
            log_msg "${GREEN}trace-cmd finished successfully after ${ELAPSED}s${NC}"
        fi
    fi

    # Now gracefully stop other processes
    log_msg "Sending Ctrl+C to tcpdump..."
    tmux send-keys -t watch-packetloss:monitor.1 C-c
    sleep 2

    # Finally kill the session (processes should already be stopped)
    tmux kill-session -t watch-packetloss
fi
