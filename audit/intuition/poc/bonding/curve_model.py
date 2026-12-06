import math, random

UNIT = 10**18
MAXU = 2**256 - 1
uMAX_UD = MAXU  # type(uint256).max

def mul(x, y):            # UD60x18 mul -> floor(x*y/UNIT)
    return (x * y) // UNIT
def div(x, y):            # UD60x18 div -> floor(x*UNIT/y)
    return (x * UNIT) // y
def mulUp(x, y):          # ceil(x*y/UNIT)
    return (x * y + UNIT - 1) // UNIT
def divUp(x, y):          # ceil(x*UNIT/y)
    return (x * UNIT + y - 1) // y
def square(x):   return mul(x, x)
def squareUp(x): return mulUp(x, x)
def ud_sqrt(x):
    assert x <= uMAX_UD // UNIT, "sqrt overflow"
    return math.isqrt(x * UNIT)

# ---------- ProgressiveCurve (OFFSET=0) and OffsetProgressiveCurve ----------
def convertToShares(assets, totalShares, HS, OFF=0):
    s = totalShares + OFF
    inner = square(s) + div(assets, HS)
    return ud_sqrt(inner) - s

def convertToAssets(shares, totalShares, HS, OFF=0):
    s = totalShares + OFF
    sNext = s - shares
    area = square(s) - square(sNext)
    return mul(area, HS)

def previewMint(shares, totalShares, HS, OFF=0):
    s = totalShares + OFF
    sNext = s + shares
    area = squareUp(sNext) - square(s)
    return mulUp(area, HS)

def previewWithdraw(assets, totalShares, HS, OFF=0):
    s = totalShares + OFF
    deduct = divUp(assets, HS)
    inner = square(s) - deduct
    return s - ud_sqrt(inner)

# =========================================================================
MIN_DEPOSIT = 10**16
MIN_SHARE   = 10**6

def fuzz_roundtrip(trials=400000, OFF=0, label=""):
    worst = 0; worst_ctx=None
    profits = 0
    rng = random.Random(1234)
    for _ in range(trials):
        slope18 = rng.choice([2, 10**18, 2*10**15, 10**15*2, 4, 10**14, 10**16])
        HS = slope18 // 2
        if HS == 0: continue
        totalShares = rng.choice([0, MIN_SHARE, 10**18, 10**21, 10**24, rng.randint(0,10**24)])
        assets = rng.choice([MIN_DEPOSIT, 10**16, 10**17, 10**18, 10**20, rng.randint(MIN_DEPOSIT,10**22)])
        try:
            shares = convertToShares(assets, totalShares, HS, OFF)
            if shares <= 0: continue
            back = convertToAssets(shares, totalShares+shares, HS, OFF)
        except Exception:
            continue
        diff = back - assets
        if diff > worst:
            worst = diff; worst_ctx=(slope18, totalShares, assets, shares, back)
        if diff > 0:
            profits += 1
    print(f"[{label}] roundtrip deposit->redeem: profitable trials={profits}, worst gain (wei) ={worst}, ctx={worst_ctx}")

def fuzz_monotonic(trials=200000, OFF=0, label=""):
    rng = random.Random(99)
    bad=0; badctx=None
    for _ in range(trials):
        slope18 = rng.choice([2, 10**18, 4, 10**16])
        HS=slope18//2
        if HS==0: continue
        totalShares = rng.randint(0,10**24)
        a1 = rng.randint(MIN_DEPOSIT, 10**21)
        a2 = a1 + rng.randint(1,10**20)
        try:
            s1=convertToShares(a1,totalShares,HS,OFF)
            s2=convertToShares(a2,totalShares,HS,OFF)
        except: continue
        if s2 < s1:
            bad+=1; badctx=(slope18,totalShares,a1,a2,s1,s2)
    print(f"[{label}] convertToShares monotonic in assets: violations={bad} ctx={badctx}")

def fuzz_preview_consistency(trials=200000, OFF=0, label=""):
    # previewDeposit(assets)->shares ; previewMint(shares) should require >= assets (user can't mint same shares for cheaper)
    rng=random.Random(7)
    bad=0; badctx=None; worst=0
    for _ in range(trials):
        slope18=rng.choice([2,10**18,4,10**16]); HS=slope18//2
        if HS==0: continue
        totalShares=rng.randint(0,10**24)
        assets=rng.randint(MIN_DEPOSIT,10**21)
        try:
            shares=convertToShares(assets,totalShares,HS,OFF)
            if shares<=0: continue
            costToMint=previewMint(shares,totalShares,HS,OFF)
        except: continue
        # costToMint should be <= assets (same shares shouldn't cost more than deposited) AND
        # the concerning direction: costToMint < assets means minting 'shares' costs less than depositing 'assets' gave 'shares'
        if costToMint < assets:
            d=assets-costToMint
            if d>worst: worst=d; badctx=(slope18,totalShares,assets,shares,costToMint)
            bad+=1
    print(f"[{label}] previewMint(previewDeposit(a)) < a : count={bad} worst_underpay={worst} ctx={badctx}")

for OFF,label in [(0,"Progressive"),(10**18,"Offset(1e18)"),(5*10**17,"Offset(0.5e18)")]:
    fuzz_roundtrip(OFF=OFF,label=label)
fuzz_monotonic(OFF=0,label="Progressive")
fuzz_preview_consistency(OFF=0,label="Progressive")
print("done")
