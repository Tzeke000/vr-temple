# split gose-core-mark.svg into 3 paint layers (filter removed) so the glow can be composited exactly
import re,sys
src=open(sys.argv[1]).read(); out=sys.argv[2]
head=src[:src.index('</defs>')+len('</defs>')]
head=re.sub(r'<filter id="mGlow".*?</filter>','',head,flags=re.S)
body=src[src.index('</defs>')+len('</defs>'):src.rindex('</svg>')]
g1=re.search(r'<g filter="url\(#mGlow\)">(.*?)</g>',body,re.S).group(1)
circ=re.search(r'<circle[^>]*/>',body).group(0)
g3m=re.search(r'<g stroke="#ffffff"([^>]*) filter="url\(#mGlow\)">(.*?)</g>',body,re.S)
g3='<g stroke="#ffffff"%s>%s</g>'%(g3m.group(1),g3m.group(2))
for n,c in (('l1',g1),('l2',circ),('l3',g3)):
    open(f'{out}/{n}.svg','w').write(head+c+'</svg>\n')
