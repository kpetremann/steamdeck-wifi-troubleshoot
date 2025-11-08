# Steam Deck WiFi Debug Tool

This tool helps to monitor WiFi issues and collect traces automatically on the SteamDeck.

This tool has been created to troubleshoot packet losses or high latency causing TCP bandwidth and connectivity issues (such as downloading or playing in remote).
The issue appears randomly after waking up from suspend.
Toggling the wifi works around the issue.

## Two Modes of Operation

1. **Automated Mode**: Run `watch-packetloss.sh` which automatically starts and stops trace collection
2. **Manual Mode**: Manually control trace-cmd, tcpdump, and ping with `start-trace.sh` and `stop-trace.sh`

- **Shell Scripts**: Contains the main logic
  - `start-trace.sh`: Starts trace-cmd, tcpdump, and ping in tmux panes
  - `stop-trace.sh`: Gracefully stops all monitoring processes (waits for trace-cmd to finish)
  - `watch-packetloss.sh`: Automated packet loss detection with recovery testing (manages traces internally)
- **dbg.sh**: Main entry point script to execute the shell scripts

## Output Directory Structure

All traces are saved in timestamped directories:
```
traces/
  └── YYYYMMDD-HHMMSS/
      ├── events.log          # Main events (only with automated method)
      ├── trace.dat           # Kernel trace events from ath11k driver
      ├── traffic.pcap        # Network packet capture (headers only)
      ├── dmesg.log           # Kernel messages (when packet loss detected)
      └── journal.log         # System journal (when packet loss detected)
```

## Requirements

On SteamDeck:
```sh
sudo pacman-key --init
sudo pacman-key --populate archlinux
sudo pacman-key --populate holo
sudo pacman-key --refresh-keys
sudo pacman -S tcpdump
```

The tool must be run using root/sudo privileges.

## Usage

**Automated Mode:**
- `./dbg.sh start [target] [--pre-start <seconds>]` - Start automated packet loss detection
  - Manages trace session internally
  - Cannot run if manual traces are active

**Manual Mode:**
- `./dbg.sh trace` - Manually start monitoring processes
- `./dbg.sh stop-trace` - Manually stop monitoring processes (graceful shutdown)

**General:**
- `./dbg.sh abandon` - Stop traces and delete current trace directory
- `./dbg.sh disk-usage` - Show disk usage of trace directories
- `./dbg.sh clean` - Remove all trace directories (with confirmation)
- `./dbg.sh help` - Show help

### Automated Mode (Recommended)

To start the full automated testing workflow:

```sh
./dbg.sh start
```

Or with a custom target and pre-start wait time:

```sh
./dbg.sh start <pingable_address> --pre-start 60
```

The `--pre-start` option gives you time to put the Steam Deck to sleep and wake it up again before monitoring begins.

This will:
1. Create a timestamped directory in `traces/YYYYMMDD-HHMMSS/`
2. **Automatically start** all monitoring processes (trace-cmd, tcpdump, ping) in a tmux session
3. Continuously monitor ping for packet loss (requires 3 consecutive losses to trigger)
4. **Play audio notification** when packet loss is detected (system sound played twice)
5. Wait 1 minute to observe the issue
6. Prompt you to toggle WiFi off and on
7. Wait 2 minutes to monitor recovery
8. **Save logs** when test completes:
   - `dmesg.log` - Complete kernel ring buffer
   - `journal.log` - Last 10 minutes of system journal
   - `events.log` - Timeline of test events
9. **Automatically stop** all monitoring processes with graceful shutdown (waits for trace-cmd to finish writing)

All steps are timestamped and logged in `events.log`. The script detects various packet loss indicators including: timeouts, unreachable hosts, network unreachable, no route to host, and connection failures.

**Note:** Requires sudo privileges for trace-cmd, tcpdump, and full journalctl access.

### Abandon Current Traces

If the issue was not encounter, this command stop and remove the traces for the session:

```sh
./dbg.sh abandon
```
