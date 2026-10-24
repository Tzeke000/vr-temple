import socket,json,time,sys
exec(open("/tmp/iris_phys/hold.py").read().split("pid=sys.argv")[0].replace('def run(pid, mk, throw=(0,0,0), wait=None):','def run(pid, mk, throw=(0,0,0), wait=None, two=False):').replace('"path":path,"throw":list(throw)}','"path":path,"throw":list(throw),"two":two}'))
run("pp_crate_5", lambda a:[[a[0],a[1]+0.4,a[2],0.6]], throw=(0,3,14))
run("pp_ball_stone", lambda a:[[a[0],a[1]+0.44,a[2],0.6]], two=True)
run("pp_crate_4", lambda a:[[a[0],a[1]+0.4,a[2],0.6],[a[0]+0.3,a[1]+0.4,a[2],0.4]], two=True)
