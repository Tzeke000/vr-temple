import sys
from PIL import Image, ImageFilter
d=sys.argv[1]; S=2048; scale=S/160
def glow(im):
    # feGaussianBlur stdDeviation 2.2 (user units) -> feMerge(blur, source)
    b=im.filter(ImageFilter.GaussianBlur(2.2*scale))
    o=Image.new('RGBA',im.size,(0,0,0,0)); o.alpha_composite(b); o.alpha_composite(im); return o
l1,l2,l3=[Image.open(f'{d}/{n}.png').convert('RGBA') for n in ('l1','l2','l3')]
full=Image.new('RGBA',(S,S),(0,0,0,0))
full.alpha_composite(glow(l1)); full.alpha_composite(l2); full.alpha_composite(glow(l3))
full.save(f'{d}/master_2048.png')
sizes=[16,24,32,48,64,128,256,512,1024]
for s in sizes: full.resize((s,s),Image.LANCZOS).save(f'{d}/icon_{s}.png')
full.resize((256,256),Image.LANCZOS).save(f'{d}/icon.ico',sizes=[(s,s) for s in (16,24,32,48,64,128,256)])
