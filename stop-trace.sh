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

# ctrl+C to each pane to stop processes gracefully
tmux send-keys -t ${TMUX_SESSION}:monitor.0 C-c
sleep 1
tmux send-keys -t ${TMUX_SESSION}:monitor.1 C-c
sleep 1
tmux send-keys -t ${TMUX_SESSION}:monitor.2 C-c

echo "Monitoring should be stopped now."

echo "Waiting for tmux session to close..."
WAIT_COUNT=0

while tmux has-session -t ${TMUX_SESSION} 2>/dev/null; do
    sleep 1
    WAIT_COUNT=$((WAIT_COUNT + 1))

    if [ $((WAIT_COUNT % 5)) -eq 0 ]; then
        echo "Still waiting for session to close... (${WAIT_COUNT}s elapsed)"
    fi
done

echo -e "${GREEN}Tmux session ${TMUX_SESSION} has been closed successfully.${NC}"

exit 0