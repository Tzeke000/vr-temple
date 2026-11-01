#!/bin/bash
# xr_boot_ab.sh [N=2] — the LOADING COVER A/B in the SIMULATED HEADSET (Monado null compositor at 72 Hz, `vr.sh xr up`):
# N VR boots on the old path (IRIS_SYNC_BUILD=1 = main's boot) and N on the new, each with the boot probe → what the headset
# shows in the first 10 s once the world is on screen + when the cover first reached the compositor. env VR_PROJECT.
N=${1:-2}; D=/tmp/xr_boot_ab_$$; mkdir -p $D; H=$(dirname $(dirname $(readlink -f $0))); VR=$H/vr.sh
for i in $(seq 1 $N); do
  for mode in old new; do
    e=0; [ $mode = old ] && e=1
    IRIS_SYNC_BUILD=$e IRIS_BOOT_PROBE=$D/${mode}_$i.json IRIS_BOOT_PROBE_QUIT=1 XR_SECS=150 bash $VR xr up >/dev/null 2>&1
    for s in $(seq 1 150); do [ -f $D/${mode}_$i.json ] && break; sleep 1; done
    cp /data/projects/vr_iris/harness/xr/run/game.log $D/${mode}_$i.log 2>/dev/null
    bash $VR xr down >/dev/null 2>&1
  done
done
python3 - $D $N <<'PY'
import json,sys,statistics as st
d,n=sys.argv[1],int(sys.argv[2]); rows={"old":[],"new":[]}
for mode in rows:
    for i in range(1,n+1):
        try: j=json.load(open("%s/%s_%d.json"%(d,mode,i))); v=j["visible"]
        except Exception as e: print(mode,i,"NO RESULT",e); continue
        rows[mode].append(v); print("XR %s #%d  visible at %5.1f s  worst %6.0f ms  >50ms %3d  >100ms %3d  compiles %3d  cover %s" % (mode,i,v["t_world_visible_s"],v["max_ms"],v["over_50"],v["over_100"],v["compiles"], j.get("cover",{}).get("why","-")))
med=lambda m,k: st.median([r[k] for r in rows[m]]) if rows[m] else float("nan")
for m in rows: print("XR MEDIAN %s: visible %.1f s, worst %.0f ms, >50ms %d, >100ms %d, compiles %d" % (m,med(m,"t_world_visible_s"),med(m,"max_ms"),med(m,"over_50"),med(m,"over_100"),med(m,"compiles")))
whys=[]
for i in range(1,n+1):
    try: whys.append(json.load(open("%s/new_%d.json"%(d,i))).get("cover",{}).get("why",""))
    except Exception: whys.append("")
R={}
R["B1 the world is never shown mid-compile: median worst frame in its first 10 s < 150 ms and below main's"] = bool(rows["new"]) and med("new","max_ms") < 150 and med("new","max_ms") < med("old","max_ms")
R["B2 no pipeline compiles while the world is on screen (median)"] = bool(rows["new"]) and med("new","compiles") == 0
R["B3 every cover lifted because the world was warm (not the 20 s cap)"] = len(rows["new"]) == n and all(w.startswith("warm") or w == "join wait over" for w in whys)
R["B4 the world is on screen at most 8 s later than main's"] = bool(rows["new"]) and med("new","t_world_visible_s") <= med("old","t_world_visible_s") + 8.0
for k,v in R.items(): print(("PASS " if v else "FAIL ") + "XR " + k)
sys.exit(0 if all(R.values()) else 1)
PY
