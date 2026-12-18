#!/bin/zsh
# Runs one real task in the installed app (it uses the model and moves the mouse) and prints its log.
#   scripts/try-task.sh 90 "Open Calculator and work out 12 times 9"
# Quits the running Daedalus first. Start it again afterwards: open -n ~/Applications/Daedalus.app
LOG=~/Library/Logs/Altitude.log
quit() { osascript -e 'tell application id "dev.altitude.Altitude" to quit' 2>/dev/null; }
quit; sleep 1.5
START=$(wc -l < "$LOG"); T0=$(date +%s)
open -n ~/Applications/Daedalus.app --args --run "$2"
while sleep 2; do
  tail -n +$((START + 1)) "$LOG" | grep -qE '^[0-9.]+ (done\(|confirm\(|error\(|status\("Stopped)' && { sleep 2; break; }
  [ $(($(date +%s) - T0)) -ge "$1" ] && { echo "TIMEOUT after $1 s"; break; }
done
quit
tail -n +$((START + 1)) "$LOG"
echo "took $(($(date +%s) - T0)) s, $(tail -n +$((START + 1)) "$LOG" | grep -c 'usage(') model steps"
