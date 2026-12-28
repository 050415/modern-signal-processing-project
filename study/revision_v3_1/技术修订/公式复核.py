from pathlib import Path
import sys
from scipy.io import loadmat
import numpy as np
base=Path(__file__).resolve().parent
study=base.parent.parent
sys.path.insert(0,str(study))
from experiments import rng
from radar import receive,design,FU,AU,CH,AR,cn
from scipy.signal import lfilter
from numpy.linalg import norm
# Match the first training record's random stream, including the random phases.
g=rng(1,0)
g.random(len(FU))
L=1024+64
c=lfilter([1.],AR,cn(g,L+504))[500:]
d=lfilter(CH,[1.],c)[4:]
P_s=AU@AU
alpha=np.sqrt(L*P_s)*10**(25/20)/norm(d)
csr=10*np.log10(np.mean(abs(alpha*d)**2)/P_s)
assert np.isclose(csr,25)
print('Eq. 2 CSR before DDC (dB):',csr)
u,_,_=receive(rng(1,0),1024,FU,AU)
U=design(u,8)
trace=np.trace(U.conj().T@U).real/len(U)
mp=8*np.mean(abs(u)**2)
print('LMS M*Pu, sample trace, relative difference:',mp,trace,(mp-trace)/trace)
# Independent finite differences of -dr/df for a real-valued frequency vector.
a=np.load(study/'data'/'resolution.npz')
x=a['signals'][5,0,1,:64];f=a['freq'][5,0,0,5];t=(np.arange(64)-31.5)/1000
def state(f):
    A=np.exp(2j*np.pi*np.outer(t,f))
    Ai=np.linalg.pinv(A)
    c=Ai@x
    r=x-A@c
    deriv=2j*np.pi*t[:,None]*A
    D=deriv*c
    B=D-A@(Ai@D)
    J=B+Ai.conj().T*np.sum(deriv.conj()*r[:,None],0)
    return r,B,J
r,B,J=state(f)
eps=1e-5
G=np.array([(state(f-eps*h)[0]-state(f+eps*h)[0])/(2*eps) for h in np.eye(4)]).T
print('Eq. 10 relative errors (simplified, full), gradient difference:',norm(B-G)/norm(G),norm(J-G)/norm(G),norm((J-B).conj().T@r))
assert norm(J-G)/norm(G)<1e-7 and norm((J-B).conj().T@r)<1e-12
for p in [base.parent/'正式提交'/'MATLAB_仿真程序'/'results',base/'独立复核']:
    d=loadmat(p/'verify_short_window_v3.mat')
    e=abs(d['all_deviations']).max()
    assert e<1e-10 and e==d['max_diff_overall_hz'].item()
    print('Max disagreement (Hz):',e)
