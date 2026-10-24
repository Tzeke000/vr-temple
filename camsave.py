import socket,json,sys
s=socket.create_connection(("127.0.0.1",7795),timeout=240); f=s.makefile()
s.sendall((json.dumps({"cmd":"camsave","path":sys.argv[1]})+"\n").encode()); print(f.readline())
