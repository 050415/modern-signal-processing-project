from pathlib import Path
import zipfile,re
base=Path(__file__).resolve().parent
pkg=base.parent/'正式提交'/'MATLAB_仿真程序'
for name in ('改写定稿','正式提交稿'):
    d=base/name
    title=(d/'源稿.txt').read_text(encoding='utf8').splitlines()[0][2:]
    files={p.relative_to(pkg.parent).as_posix():p for p in pkg.rglob('*') if p.is_file() and 'rerun' not in p.parts and '__pycache__' not in p.parts}
    files.update({p.name:p for p in d.iterdir() if p.suffix in ('.pdf','.docx')})
    def payload(p):
        raw=p.read_bytes()
        if p.name=='README.md':
            return raw.decode().replace('强杂波下低空目标微多普勒增强与高分辨特征提取',title).replace('FB-APES [12]','FB-APES [13]').replace('简化雅可比 [17]','简化雅可比 [19]').encode()
        if p.suffix=='.m':
            text=raw.decode()
            fixed=text.replace('[12] Li & Stoica (1996)','[13] Li, Li & Stoica (1998)').replace('Li & Stoica (1996) 秩-2','[13] Li, Li & Stoica (1998) 秩-2')
            fixed=fixed.replace('[12] Li & Stoica 1996','[13] Li, Li & Stoica 1998')
            code=lambda s:[x for x in s.splitlines() if not x.lstrip().startswith('%')]
            assert code(text)==code(fixed)
            assert '[12] Li & Stoica' not in fixed
            return fixed.encode()
        return raw
    z=d/'现代信号处理课程设计_提交包.zip'
    with zipfile.ZipFile(z,'x',zipfile.ZIP_DEFLATED) as out:
        for k,p in files.items():out.writestr('正式提交/'+k,payload(p))
    with zipfile.ZipFile(z) as a:
        assert a.testzip() is None and all(a.read('正式提交/'+k)==payload(p) for k,p in files.items())
        print(name,len(files),z.stat().st_size)
        for n in a.namelist():
            if n.endswith('.m'):
                for line in a.read(n).decode().splitlines():
                    if '[13]' in line:print(line[:102])
