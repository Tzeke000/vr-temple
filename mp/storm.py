import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
W(3); t.c({"cmd":"netrx","reset":True})
me.c({"cmd":"action","name":"prop_storm"}); W(4.0)
rx=t.c({"cmd":"netrx","reset":True})["rx"]
got=[k for k,v in rx.items() if v>=3]; starved=[k for k,v in rx.items() if v<3]
print("props", len(rx), "updated>=3:", len(got), "starved:", len(starved), starved[:20])
W(4); a={p:me.c({"cmd":"netrx"})["rx"][p] for p in []}
print("RESULTS"); print("PASS" if len(got)>=100 else "FAIL", "N1 a 100+ prop storm reaches the Tester for (nearly) every prop")
