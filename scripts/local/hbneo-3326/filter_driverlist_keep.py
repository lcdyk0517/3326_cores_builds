import re,sys
dl,keeplist=sys.argv[1],sys.argv[2]
keep=set(open(keeplist).read().split())
out=[]; kept=removed=0
for line in open(dl):
    m=re.match(r'^(\s*)&(BurnDrv\w+),',line)
    if m:
        if m.group(2) in keep: out.append(line); kept+=1
        else: removed+=1
    else:
        out.append(line)
if kept != len(keep):
    raise SystemExit(f'kept {kept} != expected {len(keep)}')
open(dl,'w').write(''.join(out))
print(f'kept {kept}, removed {removed}')
