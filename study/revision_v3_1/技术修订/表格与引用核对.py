from pathlib import Path
import docx,re,os
P=Path
base=P(__file__).resolve().parent
os.chdir(base.parent)
roots=[base/'改写定稿',base/'正式提交稿']
docs=[docx.Document(f/'现代信号处理课程设计报告.docx') for f in roots]
import csv,numpy as np
from scipy.io import loadmat
p=P('../data'); M=P('正式提交/MATLAB_仿真程序/results')
def read(name,base=M):return list(csv.reader((base/(name+'.csv')).open(encoding='utf-8-sig')))[1:]
def arr(k):return np.load(p/(k+'.npz'))
r=arr('resolution');c=arr('classification');t=arr('training');a=read('ch3_course_compare_v3');b=read('ch3_n128_compare_v3');z=read('esprit_diagnostics_v3');w=read('ch4_course_compare_v3')
print('cross',loadmat(M/'verify_short_window_v3.mat')['max_diff_overall_hz'])
for doc in docs:
 count=0;bad=[]
 for k,tab in enumerate(doc.tables[4:],3):
  for j,row in enumerate(tab.rows[1:]):
   l=[s.text.replace('−','-').replace('\xa0','') for s in row.cells]; vals=re.findall(r'[-+]?\d+\.?\d*',' '.join(l[1:]).replace('/1000','').replace('/500',''))
   if k==3: e=t['sinr'][:,j,1:].mean(0)
   if k==4:
    q=w[[0,3,2,1,4,6,7,5][j]];e=[q[x] for x in [1,3,6,7,8]]
   if k==5:e=[r['freq'][5,0,0,5,j],r['errors'][5,0,0,5,j],[1,.75,.65,.55][j],r['amp'][5,0,0,5,j]]
   if k==6:
    q=a[[2,1,0,3,4,5,6,7,9,10,11,8,12][j]];e=q[1:6]+q[8:(10 if j in (4,5,6,7) else 9)]
   if k==7:
    q=b[j];e=[q[x] for x in ([2,6,9,17,18] if j in (1,2,3,4) else [2,6,9,18])]
   if k==8:
    q=z[12+[0,2,4,5,6,7,8,11][j]];e=[q[x] for x in (5,7,8,12)]
   if k==9:
    name=['rect','OMP','TLS','TLS_fit','dual_fit','OMP_fit'][j]
    q,h=[x for x in read('ablation',p) if x[0] in ('6','15') and x[1:3]==['64',name]]
    e=[q[4]]+h[4:9]
    if j<5:
     u=next(x for x in read('omp_paired',p) if x[:3]==['15','64',name]);e+=[u[6],u[4],-int(u[5])]
   if k==10:
    ii=2-j//2; nn=j%2;B=c['scores'][ii,:,:,nn,:]>c['cut'][nn];co=(B==np.arange(2)[:,None,None]).mean((0,1))*100;e=[[64,128][nn],sum(~B[1,:,3]),sum(B[0,:,3]),co[1],co[3]]
   if k==11:
    y=(arr('confirm')['errors'][j,:,:,1:3].max(-1)<5.5).sum(0);e=[y[0]/10,y[0],y[1]/10,y[1],(y[1]-y[0])/10]
   if len(vals)!=len(e):bad.append((k,j,vals,list(e)));continue
   for v,u in zip(vals,e):
    count+=1
    if abs(float(v)-float(u))>0.500001*10**(-len(v.split('.')[1]) if '.' in v else 0):bad.append((k,j,v,u))
 print(count,'issues',bad[:8]);assert count==327 and not bad
import pymupdf as pdf
for d,doc in zip(roots,docs):
 src=(d/'源稿.txt').read_text(encoding='utf8')
 main,rs=src.split('#1 参考文献\n')
 refs=rs.strip().splitlines()
 assert len(refs)==19
 def norm(s):return re.sub(r'\s+','',s.replace('‑','-').replace('–','-').replace('−','-'))
 actual=[p.text for p in doc.paragraphs if p.style.name=='References']
 assert [norm(x) for x in refs]==[norm(x) for x in actual]
 used=[]
 for raw in re.findall(r'\[([\d,\-]+)\]',main):
  for part in raw.split(','):
   y=list(map(int,part.split('-')))
   for k in range(y[0],y[-1]+1):
    if k not in used:used.append(k)
 print(d.name,used)
 assert used==list(range(1,20))
 assert 'XIAO W.' in refs[9] and 'forward-backward' in refs[12] and 'KAUFMAN' in refs[18]
 assert '0.08/(M\\widehat P_u)' in main and '0.25/(M\\widehat P_u)' in main and '0.02/(M\\widehat P_u)' in main
 assert '10^{-10}' in main and '0.999 / 0.998' in main
 with pdf.open(d/'现代信号处理课程设计报告.pdf') as f:
  txt=norm(''.join(p.get_text() for p in f))
  for token in ['Kaufman','3.64','0.999/0.998','本文自行设定','简化雅可比','XIAO W.', '目标失真','[19]']:
   assert norm(token) in txt,token
  print(len(f),'pages OK')
