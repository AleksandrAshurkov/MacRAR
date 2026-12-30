#!/bin/zsh
# Deleting, extracting, passwords and damaged archives with the real 7zz
set -euo pipefail
cd "$(dirname "$0")/.."
B=build/engine-tests
rm -rf $B; mkdir -p $B/fixtures
cp tools/7zz $B/7zz
python3 -I - $B <<'PY'
import sys,os,io,gzip,tarfile,zipfile,subprocess,unicodedata as u
b=os.path.abspath(sys.argv[1]); p=b+'/fixtures/'; z7=(b+'/7zz').encode()
C=lambda s:u.normalize('NFC',s); D=lambda s:u.normalize('NFD',s)
def zf(n,names):
    with zipfile.ZipFile(p+n,'w') as z:
        for x in names: z.writestr(x,x)
zf('names.zip',['a*.txt','ab.txt','ac.txt','sub/ab.txt','d/x.txt','dd/z.txt',C('мойфайл.txt'),D('другой.txt')])
zf('same-length.zip',[C('отчёт.txt'),C('смета.txt'),C('план.txt')])
open(p+'plain.txt','w').write('plain'); os.makedirs(p+'source'); open(p+'source/doc.txt','w').write('important')
for n,f in (('foreign.7z',C),('old.7z',D)):
    subprocess.run([z7,b'a',b'-p'+f('йод-ёлка').encode(),(p+n).encode(),(p+'plain.txt').encode()],check=True,stdout=subprocess.DEVNULL)
t=io.BytesIO()
with tarfile.open(fileobj=t,mode='w') as a:
    for n in ('first.bin','second.bin'):
        d=os.urandom(3000000); i=tarfile.TarInfo(n); i.size=len(d); a.addfile(i,io.BytesIO(d))
g=bytearray(gzip.compress(t.getvalue(),1)); open(p+'good.tar.gz','wb').write(g); g[-8]^=0xff; open(p+'bad.tar.gz','wb').write(g)
PY
sources=(Sources/*.swift); sources=( ${sources:#Sources/main.swift} )
swiftc -swift-version 5 -framework AppKit -framework Quartz -framework UniformTypeIdentifiers "${sources[@]}" tests/engine/main.swift -o $B/run
$B/run "$PWD/$B/fixtures"
