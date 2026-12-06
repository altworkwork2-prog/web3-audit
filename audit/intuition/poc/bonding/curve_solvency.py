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
def c2s(a,tS,HS,OFF=0):           # previewDeposit/convertToShares (down)
    s=tS+OFF; return ud_sqrt(square(s)+div(a,HS))-s
def c2a(sh,tS,HS,OFF=0):          # previewRedeem/convertToAssets (down)
    s=tS+OFF; sN=s-sh; return mul(square(s)-square(sN),HS)
def pMint(sh,tS,HS,OFF=0):        # previewMint (up)
    s=tS+OFF; sN=s+sh; return mulUp(squareUp(sN)-square(s),HS)
def pWithdraw(a,tS,HS,OFF=0):     # previewWithdraw (up)
    s=tS+OFF; return s-ud_sqrt(square(s)-divUp(a,HS))

MINSHARE=10**6
rng=random.Random(77)

# EXPLOIT TEST: user owns `sh` shares in pool (tS,tA).
# Baseline: redeem all sh -> A0 assets.
# Attack: withdraw A0 assets (burns B1<=sh), then redeem leftover (sh-B1) -> A2. total=A0+A2.
# If total > A0 -> extracted more than the shares were worth in one go (dilutes pool).
worst_extra=0; worstctx=None; cnt=0
for _ in range(600000):
    slope18=rng.choice([2,10**18,4,10**16,2*10**14,10**12*2]); HS=slope18//2
    if HS==0:continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(MINSHARE, 10**24)
    sh=rng.randint(MINSHARE, tS)
    try:
        A0=c2a(sh,tS,HS,OFF)
        if A0<=0: continue
        B1=pWithdraw(A0,tS,HS,OFF)
        if B1>sh or B1<0: continue
        leftover=sh-B1
        A2=c2a(leftover, tS-B1, HS, OFF) if leftover>0 else 0
    except Exception as e:
        continue
    total=A0+A2
    extra=total-A0
    if extra>worst_extra:
        worst_extra=extra; worstctx=(slope18,OFF,tS,sh,A0,B1,leftover,A2)
    if extra>0: cnt+=1
print("split withdraw+redeem extra assets vs single redeem: trials_with_extra=",cnt)
print("worst extra (wei assets)=",worst_extra)
print("ctx (slope18,OFF,tS,sh,A0,B1,leftover,A2)=",worstctx)

# Also: repeated withdraw of 1 asset vs share burn - can you drain shares slower than assets?
# And check: does pWithdraw(c2a(sh)) ever return 0 while sh>0 and A0>0 (withdraw assets for 0 shares)?
zero_burn=0
for _ in range(300000):
    slope18=rng.choice([10**18,2,10**16]); HS=slope18//2
    OFF=rng.choice([0,10**18])
    tS=rng.randint(MINSHARE,10**24); sh=rng.randint(MINSHARE,tS)
    A0=c2a(sh,tS,HS,OFF)
    if A0<=0: continue
    B1=pWithdraw(A0,tS,HS,OFF)
    if B1==0:
        zero_burn+=1
print("pWithdraw(c2a(sh)) == 0 while A0>0 count=",zero_burn)
print("done")
