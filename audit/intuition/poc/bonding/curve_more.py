import math, random
UNIT=10**18; MAXU=2**256-1
def mul(x,y): return (x*y)//UNIT
def div(x,y): return (x*UNIT)//y
def mulUp(x,y): return (x*y+UNIT-1)//UNIT
def divUp(x,y): return (x*UNIT+y-1)//y
def square(x): return mul(x,x)
def squareUp(x): return mulUp(x,x)
def ud_sqrt(x):
    assert x<=MAXU//UNIT
    return math.isqrt(x*UNIT)
def c2s(a,tS,HS,OFF=0):
    s=tS+OFF; return ud_sqrt(square(s)+div(a,HS))-s
def c2a(sh,tS,HS,OFF=0):
    s=tS+OFF; sN=s-sh; return mul(square(s)-square(sN),HS)
def pMint(sh,tS,HS,OFF=0):
    s=tS+OFF; sN=s+sh; return mulUp(squareUp(sN)-square(s),HS)
def pWithdraw(a,tS,HS,OFF=0):
    s=tS+OFF; return s-ud_sqrt(square(s)-divUp(a,HS))
MINDEP=10**16
rng=random.Random(2024)

# mint -> withdraw: mint sh (pay C), then withdraw C assets, burn B shares. profit if B<sh (keep free shares)
bad=0;worst=0;ctx=None
for _ in range(400000):
    slope18=rng.choice([2,10**18,4,10**16,2*10**14]); HS=slope18//2
    if HS==0:continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(0,10**22)
    sh=rng.randint(10**6,10**18)
    C=pMint(sh,tS,HS,OFF)
    if C<=0:continue
    try:
        B=pWithdraw(C,tS+sh,HS,OFF)
    except: continue
    if B<sh:
        d=sh-B
        if d>worst:worst=d;ctx=(slope18,OFF,tS,sh,C,B)
        bad+=1
print("mint->withdraw keeps free shares count=",bad,"worst=",worst,"ctx=",ctx)

# redeem/withdraw inverse: redeem sh -> get A assets. withdraw A assets -> burn B shares. B should be >= sh (no free shares)
bad2=0;worst2=0
for _ in range(400000):
    slope18=rng.choice([2,10**18,4,10**16]); HS=slope18//2
    if HS==0:continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(10**6,10**22)
    sh=rng.randint(10**6,min(tS,10**18))
    A=c2a(sh,tS,HS,OFF)
    if A<=0:continue
    try: B=pWithdraw(A,tS,HS,OFF)
    except: continue
    if B<sh:
        d=sh-B
        if d>worst2:worst2=d
        bad2+=1
print("redeem(sh)->A ; withdraw(A)->B<sh count=",bad2,"worst=",worst2)

# deposit a -> sh ; redeem sh -> a' ; already known 0. Now deposit then mint-equivalent extraction across many micro ops (rounding pump)
# simulate 1000 sequential deposit+redeem of min deposit, track pool asset delta
for OFF in [0,10**18]:
    slope18=10**18; HS=slope18//2
    tS=10**21; tA= c2a(tS,tS, HS,OFF) if False else 0
    # set tA as integral from 0..tS
    tA = mul(square(tS+OFF)-square(OFF),HS)
    pool_gain=0
    for i in range(2000):
        a=MINDEP
        sh=c2s(a,tS,HS,OFF)
        tS2=tS+sh; tA2=tA+a
        back=c2a(sh,tS2,HS,OFF)
        # pool keeps a-back
        tS=tS2-sh; tA=tA2-back
        pool_gain += (a-back)
    print(f"OFF={OFF} 2000x min deposit->redeem: cumulative user loss to pool (wei)={pool_gain} (>=0 means safe)")
print("done")
