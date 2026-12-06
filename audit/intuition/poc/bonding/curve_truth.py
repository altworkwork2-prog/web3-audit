import math, random
from fractions import Fraction as F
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

def c2s(assets,tS,HS,OFF=0):
    s=tS+OFF; inner=square(s)+div(assets,HS); return ud_sqrt(inner)-s
def c2a(shares,tS,HS,OFF=0):
    s=tS+OFF; sN=s-shares; area=square(s)-square(sN); return mul(area,HS)
def pMint(shares,tS,HS,OFF=0):
    s=tS+OFF; sN=s+shares; area=squareUp(sN)-square(s); return mulUp(area,HS)
def pWithdraw(assets,tS,HS,OFF=0):
    s=tS+OFF; deduct=divUp(assets,HS); inner=square(s)-deduct; return s-ud_sqrt(inner)

# true raw-unit values (exact rationals)
def true_assets_for_shares(s_raw, sN_raw, HS):  # redeem/mint band [sN,s] -> raw assets
    return F(HS*(s_raw*s_raw - sN_raw*sN_raw), UNIT*UNIT)
def true_shares_for_assets(assets,tS,HS,OFF=0): # exact shares (real)
    s=F(tS+OFF)
    inner = s*s + F(assets*UNIT, HS)     # (s)^2 + assets/HS in raw^2 units? careful
    # inner should equal (s_raw)^2 + assets_raw/HS_real ; HS_real=HS/UNIT so assets/HS_real = assets*UNIT/HS
    inner = F(s)*F(s) + F(assets*UNIT, HS)
    return inner.sqrt() if False else None

MIN_DEPOSIT=10**16
rng=random.Random(5)

# Test 1: convertToAssets never exceeds true (rounding must be <= true -> against user)
bad_c2a=0; worstup=F(0)
for _ in range(300000):
    slope18=rng.choice([2,10**18,4,10**16,10**14]); HS=slope18//2
    if HS==0: continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(0,10**24)
    shares=rng.randint(1,tS+1)
    s=tS+OFF; sN=s-shares
    got=c2a(shares,tS,HS,OFF)
    true=true_assets_for_shares(s,sN,HS)
    if got> true:  # favor user (leak)
        d=F(got)-true
        if d>worstup: worstup=d
        bad_c2a+=1
print("convertToAssets > true (user favor) count=",bad_c2a,"worst=",float(worstup))

# Test 2: convertToShares never exceeds true shares (favor user)
bad_c2s=0; worst2=F(0)
for _ in range(300000):
    slope18=rng.choice([2,10**18,4,10**16]); HS=slope18//2
    if HS==0: continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(0,10**22)
    assets=rng.randint(MIN_DEPOSIT,10**21)
    try: got=c2s(assets,tS,HS,OFF)
    except: continue
    s=F(tS+OFF)
    inner=s*s+F(assets*UNIT,HS)
    true_sh=inner.sqrt()-s if hasattr(inner,'sqrt') else None
    # Fraction has no sqrt; compute float-safe upper bound via isqrt on scaled
    # true shares real = sqrt((tS+OFF)^2 + assets*UNIT/HS) - (tS+OFF)
    val = (tS+OFF)**2 + F(assets*UNIT,HS)
    # floor of real sqrt:
    num=val.numerator; den=val.denominator
    isq=math.isqrt(num//den) if den==1 else math.isqrt(num//den)
    # approximate true floor shares:
    true_floor = math.isqrt((val* (1)).__floor__()) - (tS+OFF)
    if got> true_floor+1:  # allow 1 slack for the approximation
        bad_c2s+=1
print("convertToShares > true_floor+1 count=",bad_c2s)

# Test 3: mint -> redeem round trip (pay up, get down) must lose
badmint=0; worstm=0
for _ in range(300000):
    slope18=rng.choice([2,10**18,4,10**16]); HS=slope18//2
    if HS==0: continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(0,10**22)
    shares=rng.randint(10**6,10**18)
    cost=pMint(shares,tS,HS,OFF)         # assets paid
    back=c2a(shares,tS+shares,HS,OFF)    # redeem same shares from new state
    if back>cost:
        g=back-cost
        if g>worstm: worstm=g
        badmint+=1
print("mint->redeem profitable count=",badmint,"worst=",worstm)

# Test 4: deposit -> withdraw round trip: deposit assets->shares(down), withdraw same assets-> shares burned(up). burned>=minted expected
baddw=0; worstdw=0
for _ in range(300000):
    slope18=rng.choice([2,10**18,4,10**16]); HS=slope18//2
    if HS==0: continue
    OFF=rng.choice([0,10**18,5*10**17])
    tS=rng.randint(0,10**22)
    assets=rng.randint(MIN_DEPOSIT,10**20)
    sh=c2s(assets,tS,HS,OFF)
    if sh<=0: continue
    # now withdraw 'assets' from state (tS+sh): shares burned
    try: burned=pWithdraw(assets,tS+sh,HS,OFF)
    except: continue
    if burned< sh:   # user burns fewer shares than they minted for same assets -> profit (keep extra shares)
        d=sh-burned
        if d>worstdw: worstdw=d
        baddw+=1
print("deposit->withdraw: burned<minted count=",baddw,"worst(sharesKept)=",worstdw)
print("done")
