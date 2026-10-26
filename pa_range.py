import socket,json
# PA RANGE = PHYSICS (Zeke 10-26: "speaker size/power -> max SPL -> audible distance; a small table speaker << the EDM stage stacks")
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def probe(stage_m, mask_at): return c({"cmd":"call","path":"PASystem","method":"acoustic_probe","args":[[1,2,4,8,30,60,150,400],stage_m,mask_at]})["ret"]
p=probe(30,10); print(json.dumps(p)); R={}
at={a["d"]:a for a in p["at"]}
R["A1 point source: -6.0 dB per doubling (4->8 m)"]= abs((at[4]["spl"]-at[8]["spl"])-6.02-0.0099*4) < 0.05
R["A2 the table speaker no longer dies at 60 m (old linear tail): still audible at 150 m in a quiet temple"]= at[60]["game_db"] > -80 and at[150]["game_db"] > -80
R["A3 ...but it does fade out by 400 m (under the 40 dBA ambient)"]= at[400]["game_db"] == -80
rg=p["ranges"]; print("audible ranges m:", rg)
R["A4 range follows the speaker: voice < table < bookshelf < PA column < stage stack, stack >= 5x the table"]= rg["voice"]<rg["bt_table"]<rg["bookshelf"]<rg["pa_column"]<rg["stage_stack"] and rg["stage_stack"]>=5*rg["bt_table"]
R["A5 up close loud never clips: game level capped at +6 dB"]= max(a["game_db"] for a in p["at"]) <= 6.0
R["A6 a PA voice 10 m away DROWNS with the EDM stage 30 m off playing"]= p["mask"]["duck_db"] == -80
q=probe(1500,10); print("stage far:", q["mask"])
R["A7 ...and is clear when the stage is 1.5 km away"]= q["mask"]["duck_db"] == 0
print("RESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]
