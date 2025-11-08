#!/bin/bash

TMUX_SESSION="debug-trace"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "Stopping monitoring processes..."

if ! tmux has-session -t ${TMUX_SESSION} 2>/dev/null; then
    echo -e "${YELLOW}Session ${TMUX_SESSION} does not exist.${NC}"
    exit 0
fi

TRACE_PID=$(tmux list-panes -t ${TMUX_SESSION}:monitor -F "#{pane_pid}" -f "#{==:#{pane_index},0}")
if [ -n "$TRACE_PID" ]; then
    # get trace-cmd sub process id
    TRACE_CMD_PID=$(pgrep -P $TRACE_PID trace-cmd)
    if [ -n "$TRACE_CMD_PID" ]; then
        echo "trace-cmd PID: $TRACE_CMD_PID"
    fi
fi

# ctrl+C to each pane to stop processes gracefully
echo "Sending Ctrl+C to trace-cmd..."
tmux send-keys -t ${TMUX_SESSION}:monitor.0 C-c
sleep 1

echo "Sending Ctrl+C to tcpdump..."
tmux send-keys -t ${TMUX_SESSION}:monitor.1 C-c
sleep 1

echo "Sending Ctrl+C to ping..."
tmux send-keys -t ${TMUX_SESSION}:monitor.2 C-c

sleep 30

# Wait for trace-cmd to actually finish
if [ -n "$TRACE_CMD_PID" ]; then
    echo "Waiting for trace-cmd (PID $TRACE_CMD_PID) to finish writing trace data..."
    ELAPSED=0
    while kill -0 $TRACE_CMD_PID 2>/dev/null; do
        sleep 1
        ELAPSED=$((ELAPSED + 1))
        if [ $((ELAPSED % 5)) -eq 0 ]; then
            echo "Still waiting... (${ELAPSED}s elapsed)"
        fi
    done
    echo -e "${GREEN}trace-cmd finished successfully after ${ELAPSED}s${NC}"
else
    echo -e "${YELLOW}Could not find trace-cmd PID, waiting 30s...${NC}"
    sleep 30
fi

# kill the tmux session after graceful shutdown finished
tmux kill-session -t ${TMUX_SESSION}
echo -e "${GREEN}Session ${TMUX_SESSION} terminated.${NC}"
echo "Monitoring stopped."

exit 0