#!/bin/zsh
# Runs instant commands in the installed app, without a model, and prints what each one answered.
#   scripts/try-quick.sh "volume 20%;wait 1;what time is it"
# Also understands "click X Y" (the agent's own click, in screen points). It moves the real mouse and changes real settings.
OUT=$(mktemp -d)/quick.txt
open -n ~/Applications/Daedalus.app --args --quick "$1" "$OUT"
for i in $(seq 100); do grep -q "^end" "$OUT" 2>/dev/null && break; sleep 0.5; done
cat "$OUT"
