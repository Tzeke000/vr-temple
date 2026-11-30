# Normalise one downloaded weapon: drop junk, join, orient, scale to real size, pivot at the grip, decimate, export GLB.
# usage: blender -b --factory-startup --python normalize.py -- SRC.glb OUT.glb META.json KIND LENGTH_M [key=val ...]
#   KIND: gun | blade | head (axe/mace) | shield.  keys: drop=regex  tip=+x|-x|+y|-y|+z|-z  up=...  maxtris=15000
import bpy, sys, json, re, numpy as np, mathutils
a=sys.argv[sys.argv.index("--")+1:]; src,out,metaf,kind,L=a[0],a[1],a[2],a[3],float(a[4])
kv=dict(x.split("=",1) for x in a[5:])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
drop=re.compile(kv.get("drop","^(Cube|Icosphere)(\\.\\d+)?$"))
for o in list(bpy.context.scene.objects):
    if o.type!='MESH' or (drop and drop.search(o.name)): bpy.data.objects.remove(o, do_unlink=True) if o.type=='MESH' else None
meshes=[o for o in bpy.context.scene.objects if o.type=='MESH']
dg=bpy.context.evaluated_depsgraph_get()
new=[]
for o in meshes:   # evaluated (armature/modifiers applied) mesh in WORLD space, as a fresh object
    m=bpy.data.meshes.new_from_object(o.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    m.transform(o.matrix_world); n=bpy.data.objects.new(o.name+"_b", m); bpy.context.scene.collection.objects.link(n); new.append(n)
for o in list(bpy.context.scene.objects):
    if o not in new: bpy.data.objects.remove(o, do_unlink=True)
meshes=new
bpy.ops.object.select_all(action='DESELECT')
for o in meshes: o.select_set(True)
bpy.context.view_layer.objects.active=meshes[0]
if len(meshes)>1: bpy.ops.object.join()
ob=bpy.context.view_layer.objects.active; me=ob.data
co=np.empty(len(me.vertices)*3); me.vertices.foreach_get("co",co); P=co.reshape(-1,3)
ax={"x":0,"y":1,"z":2}
def vec(s): v=np.zeros(3); v[ax[s[1]]]=1.0 if s[0]=="+" else -1.0; return v
dims=P.max(0)-P.min(0); order=np.argsort(dims)[::-1]   # longest, mid, thin
def ends(axis_i):
    t=P[:,axis_i]; lo,hi=t.min(),t.max(); span=hi-lo; others=[i for i in range(3) if i!=axis_i]
    def cs(m): q=P[m][:,others]; return (q.max(0)-q.min(0)).max() if len(q) else 0
    return cs(t<lo+0.06*span), cs(t>hi-0.06*span)
if kind=="shield":
    C=P-P.mean(0); w,V=np.linalg.eigh(np.cov(C.T)); n=V[:,0]
    r=np.linalg.norm(C-np.outer(C@n,n),axis=1); R=r.max()
    if (C[r<0.25*R]@n).mean() < (C[r>0.8*R]@n).mean(): n=-n   # the boss bulges to the FRONT
    upw=np.array([0,0,1.0]); upw=upw-n*(upw@n); upw/=np.linalg.norm(upw)
    tgt_fwd=n; src_up=upw
    Rm=np.array([np.cross(src_up,tgt_fwd), src_up, tgt_fwd])   # rows: new X, Y, Z in source coords
else:
    li=order[0]
    if "tip" in kv: tip=vec(kv["tip"])
    else:
        e0,e1=ends(li)
        thin_hi = e1<e0
        tip=np.zeros(3); tip[li]= (1 if thin_hi else -1) * (1 if kind in ("gun","blade") else -1)
    if "up" in kv: up=vec(kv["up"])
    else:
        hi_=order[1]; t=P[:,li]; nb=40; bins=np.linspace(t.min(),t.max(),nb+1); h=P[:,hi_]; H0,H1=h.min(),h.max()
        cnt={1:0,-1:0}
        for i in range(nb):
            m=(t>=bins[i])&(t<bins[i+1])
            if not m.any(): continue
            if h[m].max()>H1-0.15*(H1-H0): cnt[1]+=1
            if h[m].min()<H0+0.15*(H1-H0): cnt[-1]+=1
        up=np.zeros(3); up[hi_]= 1 if cnt[1]>=cnt[-1] else -1
        if kind=="head":   # axe: the "up" (+X target) = the side the bit sticks out at the head end
            m=(tip[li]*(P[:,li]-(P[:,li].max()+P[:,li].min())/2))>0.3*dims[li]; c=np.median(P[:,hi_])
            up[hi_]= 1 if (P[m][:,hi_].max()-c) > (c-P[m][:,hi_].min()) else -1
    if kind=="gun": Rm=np.array([np.cross(up,-tip), up, -tip])          # muzzle -> -Z, up -> +Y
    else: Rm=np.array([up, tip, np.cross(up,tip)])                        # tip -> +Y, edge/bit -> +X
Q=P@Rm.T
s=L/(Q.max(0)-Q.min(0))[2 if kind=="gun" else (0 if kind=="shield" else 1)]
Q=Q*s
mn,mx=Q.min(0),Q.max(0); grips=[]
if kind=="gun":
    z=Q[:,2]; y=Q[:,1]; zl,zh=mn[2],mx[2]; Ln=zh-zl; top=mx[1]; hgt=mx[1]-mn[1]
    nb=60; b=np.linspace(zl,zh,nb+1); low=np.full(nb,np.inf)
    for i in range(nb):
        m=(z>=b[i])&(z<b[i+1]); low[i]=y[m].min() if m.any() else np.inf
    deep=low<top-0.62*hgt
    runs=[]; i=0
    while i<nb:
        if deep[i]:
            j=i
            while j+1<nb and deep[j+1]: j+=1
            runs.append((i,j)); i=j+1
        else: i+=1
    if "gripz" in kv: gz=zl+float(kv["gripz"])*Ln; run=None
    else:
        cand=[r for r in runs if r[1]<nb-2] or runs
        run=max(cand,key=lambda r:r[1]) if Ln>0.45 else min(runs,key=lambda r:low[r[0]:r[1]+1].min())
        gz=(b[run[0]]+b[run[1]+1])/2
    m=np.abs(z-gz)<0.02; ylo=y[m].min()
    gy=ylo+0.45*(top-ylo) if Ln<=0.45 else ylo+0.5*(min(top,ylo+0.16)-ylo)
    gy=float(kv.get("gripy",gy)) if "gripy" in kv else gy
    g=np.array([0,gy,gz]); grips.append(g)
    if Ln>0.45:
        fz=zl+float(kv.get("fore",0.3))*Ln; m=np.abs(z-fz)<0.02
        grips.append(np.array([0,(y[m].min()+y[m].max())/2 if m.any() else gy, fz]))
elif kind=="blade":
    yy=Q[:,1]; yl,yh=mn[1],mx[1]; Ln=yh-yl; nb=80; b=np.linspace(yl,yh,nb+1); wid=np.zeros(nb)
    for i in range(nb):
        m=(yy>=b[i])&(yy<b[i+1]); wid[i]=(Q[m][:,0].max()-Q[m][:,0].min()) if m.any() else 0
    gi=int(np.argmax(wid[:int(nb*0.45)])); guard=(b[gi]+b[gi+1])/2
    gy_=yl+float(kv["gripfrac"])*Ln if "gripfrac" in kv else (yl+guard)/2
    g=np.array([0,gy_,0]); grips.append(g); kv.setdefault("_guard",str(guard-g[1]))
elif kind=="head":
    yl=mn[1]; Ln=mx[1]-yl; grips=[np.array([0,yl+0.10*Ln,0]), np.array([0,yl+float(kv.get("fore",0.42))*Ln,0])]
elif kind=="shield":
    grips=[np.array([0,0,mn[2]-0.0])]   # back face centre (the handle lives behind it)
def centre_xz(g, axes):
    d=np.abs(Q[:,1 if kind!="gun" else 2]-g[1 if kind!="gun" else 2])<0.015
    if d.sum()<3: d=np.ones(len(Q),bool)
    for k in axes: g[k]=(Q[d][:,k].max()+Q[d][:,k].min())/2
    return g
if kind=="gun": grips=[centre_xz(g,[0]) for g in grips]
elif kind in ("blade","head"): grips=[centre_xz(g,[0,2]) for g in grips]
piv=grips[0].copy()
if kind=="shield":
    piv=np.array([(mn[0]+mx[0])/2,(mn[1]+mx[1])/2,mn[2]]); grips=[np.array([piv[0],piv[1],mn[2]])]
Q=Q-piv; grips=[(gg-piv) for gg in grips]
me.vertices.foreach_set("co",Q.astype(np.float64).ravel()); me.update()
# normals were flipped if det<0
if np.linalg.det(Rm)<0: me.flip_normals()
tris=sum(len(p.vertices)-2 for p in me.polygons); mt=int(kv.get("maxtris",15000))
if tris>mt:
    md=ob.modifiers.new("dec","DECIMATE"); md.ratio=mt/tris*0.97
    bpy.ops.object.modifier_apply(modifier="dec")
    tris=sum(len(p.vertices)-2 for p in me.polygons)
for im in bpy.data.images:
    if im.size[0]>1024 or im.size[1]>1024: im.scale(min(1024,im.size[0]),min(1024,im.size[1]))
ob.name=kv.get("name","weapon")
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', use_selection=False, export_yup=False, export_apply=True,
    export_image_format=kv.get('img','JPEG'), export_jpeg_quality=88)
mn,mx=Q.min(0),Q.max(0)
# NOTE: export_yup=False ⇒ our Blender-space coords ARE the glTF/Godot coords (X right, Y up, Z toward the viewer)
json.dump({"tris":tris,"size_m":[round(float(v),3) for v in (mx-mn)],"aabb_min":[round(float(v),3) for v in mn],"aabb_max":[round(float(v),3) for v in mx],
  "grips":[[round(float(v),3) for v in gg] for gg in grips],"scale":float(s),"guard":kv.get("_guard")},open(metaf,"w"))
np.save(metaf.replace(".json",".npy"),Q[np.random.default_rng(0).choice(len(Q),min(len(Q),15000),replace=False)])
print("DONE",tris)
