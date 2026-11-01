#!/bin/bash
# boot_ab.sh [N=3] — the LOADING COVER A/B (client-1031): N desktop boots on the OLD path (IRIS_SYNC_BUILD=1 = main's boot
# exactly) and N on the new one, each with the boot probe (client/bootprobe.sh, no tour) → what the player SEES in the first
# 10 s once the world is on screen: worst frame, frames > 50 / > 100 ms, pipeline compiles; + engine start → world visible.
# Prints a table + medians; exits 1 if the new path's median worst frame isn't below the old one's. env VR_PROJECT.
N=${1:-3}; D=/tmp/boot_ab_$$; mkdir -p $D; H=$(dirname $(readlink -f $0))
for i in $(seq 1 $N); do
  for mode in old new; do
    e="IRIS_SYNC_BUILD=0"; [ $mode = old ] && e="IRIS_SYNC_BUILD=1"
    TOUR=0 EXTRA_ENV="$e" $H/bootprobe.sh $D/${mode}_$i.json >/dev/null 2>&1
  done
done
python3 - $D $N <<'PY'
import json,sys,statistics as st
d,n=sys.argv[1],int(sys.argv[2]); rows={"old":[],"new":[]}
for mode in rows:
    for i in range(1,n+1):
        try: v=json.load(open("%s/%s_%d.json"%(d,mode,i)))["visible"]
        except Exception as e: print(mode,i,"NO RESULT",e); continue
        rows[mode].append(v); print("%s #%d  visible at %5.1f s  worst %6.0f ms  >50ms %3d  >100ms %3d  compiles %3d" % (mode,i,v["t_world_visible_s"],v["max_ms"],v["over_50"],v["over_100"],v["compiles"]))
med=lambda m,k: st.median([r[k] for r in rows[m]]) if rows[m] else float("nan")
for m in rows: print("MEDIAN %s: visible %.1f s, worst %.0f ms, >50ms %d, >100ms %d, compiles %d" % (m,med(m,"t_world_visible_s"),med(m,"max_ms"),med(m,"over_50"),med(m,"over_100"),med(m,"compiles")))
whys=[]
for i in range(1,n+1):
    try: whys.append(json.load(open("%s/new_%d.json"%(d,i))).get("cover",{}).get("why",""))
    except Exception: whys.append("")
R={}
R["B1 the world is never shown mid-compile: median worst frame in its first 10 s < 150 ms and below main's"] = bool(rows["new"]) and med("new","max_ms") < 150 and med("new","max_ms") < med("old","max_ms")
R["B2 no pipeline compiles while the world is on screen (median)"] = bool(rows["new"]) and med("new","compiles") == 0
R["B3 every cover lifted because the world was warm (not the 20 s cap)"] = len(rows["new"]) == n and all(w.startswith("warm") or w == "join wait over" for w in whys)
R["B4 the world is on screen at most 8 s later than main's"] = bool(rows["new"]) and med("new","t_world_visible_s") <= med("old","t_world_visible_s") + 8.0
for k,v in R.items(): print(("PASS " if v else "FAIL ") + "" + k)
sys.exit(0 if all(R.values()) else 1)
PY
