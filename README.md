# Steam Deck WiFi Debug Tool

This tools help to monitor WiFi issues and collect traces automatically on the SteamDeck.

This tool has been created to troubleshoot packet losses or high latency causing TCP bandwidth and connectivity issues (such as downloading or playing in remote).
The issue appears randomly after waking up from suspend.
Toggling the wifi work around the issue.

- **Shell Scripts**: Contains the main logic
  - `start-trace.sh`: Starts trace-cmd, tcpdump, and ping in tmux panes
  - `stop-trace.sh`: Stops all monitoring processes
  - `watch-packetloss.sh`: Automated packet loss detection with recovery testing
- **dbg.sh**: Main entry point script to execute the shell scripts

## Output Directory Structure

All traces are saved in timestamped directories:
```
traces/
  └── YYYYMMDD-HHMMSS/
      ├── trace.dat           # Kernel trace events from ath11k driver
      ├── traffic.pcap        # Network packet capture (headers only)
      ├── dmesg.log          # Kernel messages (when packet loss detected)
      └── journal.log        # System journal (when packet loss detected)
```

## Usage

To start the full automated testing workflow in a dedicated tmux window:

```sh
./dbg.sh start
```

```sh
./dbg.sh start <pingable_address> --pre-start 60
```

`--pre-start` options give time to put the steamDeck in sleep, and to wake it up again.

This will:
1. Create a timestamped directory in `traces/YYYYMMDD-HHMMSS/`
2. **Automatically start** all monitoring processes (trace-cmd, tcpdump, ping)
3. Continuously monitor ping for packet loss (requires 3 consecutive losses to trigger)
4. **Play audio notification** when packet loss is detected (system sound played twice)
5. **Save logs** when packet loss is detected:
   - `dmesg.log` - Complete kernel ring buffer
   - `journal.log` - Last 5 minutes of system journal
6. Wait 1 minute to observe the issue
7. Prompt you to toggle WiFi off and on
8. Wait 5 minutes to monitor recovery
9. **Automatically stop** all monitoring processes

All steps are timestamped and logged. Notifications are broadcast to all terminal sessions.

The script detects various packet loss indicators including: timeouts, unreachable hosts, network unreachable, no route to host, and connection failures.

Attach to the session:
```sh
tmux attach -t watch-packetloss
```

To stop the automated testing:
```sh
./dbg.sh stop
```

If the issue was not encounter, this command stop and remove the traces for the session:
```sh
./dbg.sh abandon
```

**Note:** Requires sudo privileges for trace-cmd, tcpdump, and full journalctl access.

### Manual Monitoring (Standalone)

#### Start Monitoring

To manually start only the monitoring processes:

```sh
./dbg.sh trace
```

This creates:
- A timestamped directory in `traces/YYYYMMDD-HHMMSS/`
- A tmux session named `debug-trace`

### Command Summary

- `./dbg.sh start` - Start automated packet loss detection in tmux
- `./dbg.sh stop` - Stop automated packet loss detection
- `./dbg.sh abandon` - Stop and remove trace of current session (useful if nothing happened)
- `./dbg.sh trace` - Start monitoring only (trace-cmd, tcpdump, ping)
- `./dbg.sh stop-trace` - Stop monitoring
- `./dbg.sh disk-usage` - Show disk usage of traces
- `./dbg.sh help` - Show help

## Requirements

- tmux
- trace-cmd
- tcpdump
- ping
- journalctl
- Root/sudo privileges (for trace-cmd, tcpdump, and full system logs)
