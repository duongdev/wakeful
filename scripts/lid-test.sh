#!/bin/bash
# Logs a line every 5 s for N seconds (default 180). A gap > 10 s in the log means the Mac slept.
# Changes nothing. Run it, close the lid for about 1 minute, open it, then read the log.
secs=${1:-180}
log="$(dirname "$0")/lid-test.log"
: > "$log"
end=$((SECONDS + secs))
while [ $SECONDS -lt $end ]; do
  rd=$(ioreg -r -n IOPMrootDomain -d 1)
  lid=$(awk -F'= ' '/"AppleClamshellState"/{print $2}' <<< "$rd")
  causes=$(awk -F'= ' '/"AppleClamshellCausesSleep"/{print $2}' <<< "$rd")
  src=$(pmset -g batt | head -1 | sed "s/.*'\(.*\)'.*/\1/")
  dis=$(pmset -g | awk '/SleepDisabled/{print $2}')
  echo "$(date +%T) lid_closed=$lid causes_sleep=$causes source=$src SleepDisabled=$dis" >> "$log"
  sleep 5
done
awk '{split($1,t,":"); s=t[1]*3600+t[2]*60+t[3]; if (p && s-p>10) print "GAP " s-p "s before " $1; p=s}' "$log" > "$log.gaps"
echo "done. gaps: $(wc -l < "$log.gaps")" >> "$log"
