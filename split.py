# split the map file in two halves for the site, and write iraq.json so the app knows a new map is out
import sys,json,os
src,dst,date=sys.argv[1],sys.argv[2],sys.argv[3]
u=open(src,'rb').read()
assert u[:7]==b'URMAP1\n',"bad header"
assert 15_000_000<len(u)<190_000_000,"size looks wrong: %d"%len(u)
h=len(u)//2
open(os.path.join(dst,'iraq-1.bin'),'wb').write(u[:h])
open(os.path.join(dst,'iraq-2.bin'),'wb').write(b'URMAP2\n'+u[h:])
json.dump({'v':date,'l1':h,'size':len(u)},open(os.path.join(dst,'iraq.json'),'w'))
print('ok',len(u),h)
