#!/bin/bash

TMUX_SESSION="debug-trace"
OUTPUT_DIR="${OUTPUT_DIR:-.}"
PCAP_FILE="${OUTPUT_DIR}/traffic.pcap"
PING_TARGET="192.168.1.254"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo "Starting monitoring in tmux session: ${TMUX_SESSION}"
echo "Output directory: ${OUTPUT_DIR}"

# check if session already exists
if tmux has-session -t ${TMUX_SESSION} 2>/dev/null; then
    echo -e "${RED}Session ${TMUX_SESSION} already exists. Please stop it first.${NC}"
    exit 1
fi

tmux new-session -d -s ${TMUX_SESSION} -n monitor
tmux send-keys -t ${TMUX_SESSION}:monitor "cd ${OUTPUT_DIR} && trace-cmd record -e ath11k_wmi_diag" C-m

# split horizontally for tcpdump
tmux split-window -t ${TMUX_SESSION}:monitor -h
tmux send-keys -t ${TMUX_SESSION}:monitor.1 "tcpdump -i wlan0 -vv -n -s 96 -w ${PCAP_FILE}" C-m

# split the right pane vertically for ping
tmux split-window -t ${TMUX_SESSION}:monitor -v
tmux send-keys -t ${TMUX_SESSION}:monitor.2 "ping ${PING_TARGET}" C-m

# select the first pane (left, with trace-cmd)
tmux select-pane -t ${TMUX_SESSION}:monitor.0

# split horizontally at bottom for watch
tmux split-window -t ${TMUX_SESSION}:monitor -v -p 20
tmux send-keys -t ${TMUX_SESSION}:monitor.3 "watch -n 1 'du -sh ${OUTPUT_DIR} 2>/dev/null || echo \"Waiting for traces...\"; echo; ls -lh ${OUTPUT_DIR}/ 2>/dev/null | tail -n +2 || echo \"No files yet\"'" C-m

# focus back on the top-left pane
tmux select-pane -t ${TMUX_SESSION}:monitor.0

echo -e "${GREEN}Monitoring started successfully${NC}"
echo "Layout: [trace-cmd (top-left) | tcpdump (top-right) | ping (middle-right)] + watch (bottom)"
echo "Attach to session with: tmux attach -t ${TMUX_SESSION}"
echo "Switch between panes: Ctrl+b then arrow keys"

exit 0