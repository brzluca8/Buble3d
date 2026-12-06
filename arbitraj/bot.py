"""Read-only Binance spot triangular arbitrage paper trader."""
import argparse, collections, concurrent.futures, csv, gzip, http.client, json, logging, sqlite3, time, urllib.request
from decimal import Decimal as D
from pathlib import Path
from urllib.parse import urlencode
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading

ROOT=Path(__file__).resolve().parent
CONFIG_PATH = ROOT / 'config.json'
C = json.loads((CONFIG_PATH if CONFIG_PATH.exists() else ROOT / 'config.default.json').read_text())
DB=ROOT/'paper_v4.sqlite3'
from fees import Reader, rates, bnb_multiplier, FeeError
from settlement import FeePolicy, MissingQuote, balance, bnb_per_unit, book_fill, charge, floor, net_eur
FEE_TABLE={}
FEE_POLICIES={}
FEE_EXPIRES=0
FEED=None
PROBE=None
JOURNAL=None
TOPUP_AFTER=0
CENT=D('0.01')
REFERENCE_AGE=60  # seconds; quotes for valuation and fee conversion, never for a trade price
EIGHT=D('0.00000001')
LOG=logging.getLogger('paper')
ZERO=D(0)
def d(x): return D(str(x))
def reference_prices():
    """Recent quotes, up to REFERENCE_AGE old: enough to value the wallet or convert a fee."""
    return FEED.tickers(max_age=REFERENCE_AGE) if FEED is not None else {}
def get(path, **params):
    url='https://data-api.binance.vision/api/v3/'+path+'?'+urlencode(params)
    req=urllib.request.Request(url,headers={'User-Agent':'PaperArbitrage/1.0','Accept-Encoding':'gzip'})
    with urllib.request.urlopen(req,timeout=6) as r:
        raw=r.read()
        if r.headers.get('Content-Encoding','').lower()=='gzip': raw=gzip.decompress(raw)
        return json.loads(raw)
SCHEMA="""CREATE TABLE IF NOT EXISTS state(k TEXT PRIMARY KEY,v TEXT);
CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY,ts REAL,kind TEXT,detail TEXT);
CREATE TABLE IF NOT EXISTS equity(ts REAL,value REAL);
CREATE TABLE IF NOT EXISTS opportunities(id INTEGER PRIMARY KEY,route TEXT,start REAL,end REAL,scans INTEGER,
    max_top_bps REAL,max_book_bps REAL,book_amount_eur REAL,signaled INTEGER);
CREATE TABLE IF NOT EXISTS scan_stats(hour INTEGER PRIMARY KEY,scans INTEGER,buckets TEXT,minutes TEXT);
"""
def connect():
    con=sqlite3.connect(DB,timeout=15)
    con.execute('PRAGMA journal_mode=WAL')
    con.execute('PRAGMA synchronous=NORMAL')
    con.executescript(SCHEMA)
    return con
def load(con):
    return {k:json.loads(v) for k,v in con.execute('SELECT k,v FROM state')}
def save(con,s,kind=None,detail=None):
    with con:
        for k,v in s.items(): con.execute('INSERT OR REPLACE INTO state VALUES (?,?)',(k,json.dumps(v)))
        if kind: con.execute('INSERT INTO events(ts,kind,detail) VALUES (?,?,?)',(time.time(),kind,json.dumps(detail)))
def init(con):
    s=load(con)
    if s and s.get('config')!=C:raise RuntimeError('Configuration changed; use a new test directory')
    if not s:
        s={'config':C,'start':time.time(),'wallet':{'EUR':str(C['initial_eur'])},'pending':None,'trades':0,'status':'starting','scans':0,'best_bps':None}
        save(con,s)
    return s
def markets():
    result={}
    for m in get('exchangeInfo')['symbols']:
        if m['status']!='TRADING' or not m.get('isSpotTradingAllowed',False): continue
        a,b=m['baseAsset'],m['quoteAsset']
        if a not in C['assets'] or b not in C['assets']: continue
        f={v['filterType']:v for v in m['filters']}
        lot=f['LOT_SIZE']; ml=f.get('MARKET_LOT_SIZE',{})
        step=max(d(lot['stepSize']),d(ml.get('stepSize',0)))
        minimum=max(d(lot['minQty']),d(ml.get('minQty',0)))
        maximum=min(d(lot['maxQty']),d(ml.get('maxQty',lot['maxQty'])) if d(ml.get('maxQty',0))>0 else d(lot['maxQty']))
        mn=f.get('NOTIONAL',f.get('MIN_NOTIONAL',{}))
        result[a,b]=(m['symbol'],False,step,minimum,maximum,d(mn.get('minNotional',0)),d(mn.get('maxNotional',0)),D(10)**-m['quoteAssetPrecision'], D(10)**-m.get('quoteCommissionPrecision', m['quoteAssetPrecision']))
        result[b,a]=(m['symbol'],True,step,minimum,maximum,d(mn.get('minNotional',0)),d(mn.get('maxNotional',0)),D(10)**-m['baseAssetPrecision'], D(10)**-m.get('baseCommissionPrecision', m['baseAssetPrecision']))
    return result
def fee_policy(symbol,buy):
    if time.monotonic()>=FEE_EXPIRES or symbol not in FEE_TABLE:
        raise FeeError('verified commission missing or expired; trading paused')
    data = FEE_TABLE[symbol]
    cached = FEE_POLICIES.get((symbol, buy))
    if cached is None or cached[0] is not data:
        factor = bnb_multiplier(data['discount'])
        policy = FeePolicy(rates(data, buy), rates(data, buy, factor) if factor is not None else None)
        cached = FEE_POLICIES[symbol, buy] = (data, policy)
    return cached[1]

def fee_rate(symbol,buy):
    return fee_policy(symbol, buy).full

def fill(amount,edge,book,partial=False,limit_price=None,*,gross=False):
    symbol,buy,step,minimum,maximum,notional,maxnot,precision=edge[:8]
    levels=book['asks' if buy else 'bids']
    slip=d(C['extra_slippage_bps'])/10000
    # Depth haircut reduces the amount assumed available to our virtual order.
    rows=[(d(p)*(1+slip if buy else 1-slip),d(q)*d(C['depth_fraction'])) for p,q in levels]
    if limit_price is not None: rows=[(p,q) for p,q in rows if (p<=limit_price if buy else p>=limit_price)]
    budget=amount
    qty=ZERO
    if buy:
        for p,q in rows:
            take=min(q,budget/p); qty+=take; budget-=take*p
            if budget<=0: break
        if budget> D('0.00000001') and not partial: return None
        qty=floor(qty,step)
    else: qty=floor(min(amount,sum((q for p,q in rows),ZERO)) if partial else amount,step)
    if qty<minimum or qty>maximum or qty<=0: return None
    remaining=qty; value=ZERO
    for p,q in rows:
        take=min(remaining,q); value+=take*p; remaining-=take
        if remaining<=0: break
    if remaining>0 or value<notional or (maxnot>0 and value>maxnot): return None
    if buy and value>amount: return None
    used=value if buy else qty
    received = qty if buy else value
    if not gross:
        received = floor(received*(1-fee_rate(symbol,buy)),precision)
    return used,received
def snapshot(edges,after=None):
    symbols=sorted(set(e[0] for e in edges))
    if FEED is None: raise RuntimeError('no live feed')
    deadline=time.monotonic()+C['max_snapshot_seconds']
    while True:
        try:return FEED.sample(symbols,after)
        except RuntimeError:
            if time.monotonic()>=deadline:raise
            time.sleep(.025)
def paths(m):
    return [('EUR',a,b,'EUR') for a in C['assets'] if a!='EUR' for b in C['assets'] if b not in ('EUR',a) and all(x in m for x in [('EUR',a),(a,b),(b,'EUR')])]
def dust_eur(before, after, markets, tickers):
    """Value of coin left over by lot-size rounding: sold later or converted, so not worth 0."""
    fraction = d(C.get('dust_value_fraction', 0))
    total = ZERO
    if fraction <= 0:
        return total
    for asset in set(before) | set(after):
        extra = balance(after, asset) - balance(before, asset)
        edge = markets.get((asset, 'EUR'))
        ticker = tickers.get(edge[0]) if edge else None
        if asset in ('EUR', 'BNB') or extra <= 0 or not ticker:
            continue
        try:
            rate = fee_policy(*edge[:2]).full
        except FeeError:
            continue
        price = d(ticker['askPrice' if edge[1] else 'bidPrice'])
        if price > 0:
            total += (extra / price if edge[1] else extra * price) * (1 - rate) * fraction
    return total


def route_gain(path, markets, tickers, wallet, amount, books=None, reference=None):
    """EUR change from settling path on a private copy: after spent BNB, with dust valued.
    Trade prices come from books or the fresh tickers; fee conversion and dust use reference."""
    reference = tickers if reference is None else reference
    shadow = wallet.copy()
    value = amount
    try:
        for src, dst in zip(path, path[1:]):
            edge = markets[src, dst]
            symbol, buy = edge[:2]
            if books is None:
                ticker = tickers.get(symbol)
                if not ticker:
                    return None
                price = d(ticker['askPrice' if buy else 'bidPrice'])
                if price <= 0:
                    return None
                used, gross = value, (value / price if buy else value * price)
            else:
                matched = fill(value, edge, books[symbol], gross=True)
                if not matched:
                    return None
                used, gross = matched
            fee = charge(shadow, src, dst, used, gross, edge, fee_policy(symbol, buy), markets, reference)
            book_fill(shadow, src, dst, used, fee)
            value = fee.received
        return net_eur(wallet, shadow, markets, reference) + dust_eur(wallet, shadow, markets, reference)
    except MissingQuote:
        return None


def projected_end(path, markets, tickers, wallet, amount, books=None, reference=None):
    """EUR at the end of an EUR cycle that starts with amount."""
    gain = route_gain(path, markets, tickers, wallet, amount, books, reference)
    return None if gain is None else amount + gain


def ladder(amount):
    """Cycle sizes to try against the depth: the full amount, then halves down to the minimum."""
    sizes = []
    while amount >= d(C['min_cycle_eur']) and len(sizes) < 4:
        sizes.append(floor(amount, CENT))
        amount /= 2
    return sizes


def rough(path, m, tickers, wallet=None, amount=D(1), reference=None):
    if amount <= 0:
        return ZERO
    wallet = {'EUR': str(amount)} if wallet is None else wallet
    final = projected_end(path, m, tickers, wallet, amount, reference=reference)
    return final / amount if final is not None else ZERO


def settle_trade(wallet, src, dst, matched, edge, markets):
    used, gross = matched
    fee = charge(wallet, src, dst, used, gross, edge, fee_policy(*edge[:2]), markets, reference_prices())
    book_fill(wallet, src, dst, used, fee)
    return fee


def can_exit(qty, edge, price):
    """True if a full exit of qty at about price passes the lot-size and notional filters."""
    _, buy, step, minimum, maximum, notional = edge[:6]
    slip = d(C['extra_slippage_bps']) / 10000
    if price <= 0:
        return False
    if buy:
        price *= 1 + slip
        base = floor(qty / price, step)
    else:
        price *= 1 - slip
        base = floor(qty, step)
    return base > 0 and minimum <= base <= maximum and base * price >= notional


def clip_bnb_residual(state):
    residuals = state.get('residuals', {})
    if 'BNB' in residuals:
        available = balance(state['wallet'], 'BNB')
        pending = state.get('pending')
        if pending and pending['path'][pending['i']] == 'BNB':
            available -= d(pending['amount'])
        residuals['BNB'] = str(max(ZERO, min(available, d(residuals['BNB']))))


def add_dust(pending, asset, qty):
    """Remember the leftover this cycle created, so its result is measured like its estimate."""
    dust = pending.setdefault('dust', {})
    dust[asset] = str(d(dust.get(asset, 0)) + qty)


def cycle_delta(pending, wallet, markets):
    before = {'EUR': pending['eur_before'], 'BNB': pending.get('bnb_before', '0')}
    result = {'cycle_eur_delta': str(balance(wallet, 'EUR') - balance(before, 'EUR'))}
    if 'bnb_before' in pending:
        try:
            prices = reference_prices()
            net = net_eur(before, wallet, markets, prices)
            result['cycle_net_eur_after_bnb'] = str(net)
            if pending.get('dust'):
                dust = dust_eur({}, pending['dust'], markets, prices)
                result['cycle_dust_eur'] = str(dust.quantize(EIGHT))
                result['cycle_net_eur_with_dust'] = str((net + dust).quantize(EIGHT))
        except MissingQuote:
            result['cycle_net_eur_after_bnb'] = None
    return result

class LatencyProbe:
    """Round trip to the Binance order API from this device, on a kept-alive connection."""
    def __init__(self, host='api.binance.com', every=30, keep=20):
        self.host, self.every = host, every
        self.samples = collections.deque(maxlen=keep)
        self.lock = threading.Lock()
        threading.Thread(target=self.loop, daemon=True).start()

    def once(self, conn):
        start = time.monotonic()
        conn.request('GET', '/api/v3/ping', headers={'User-Agent': 'PaperArbitrage/1.0'})
        response = conn.getresponse()
        response.read()
        if response.status != 200:
            raise OSError(f'HTTP {response.status}')
        return time.monotonic() - start

    def loop(self):
        conn = None
        while True:
            try:
                if conn is None:
                    conn = http.client.HTTPSConnection(self.host, timeout=10)
                    self.once(conn)  # the TLS handshake is not part of an order's latency
                rtt = self.once(conn)
                with self.lock:
                    self.samples.append(rtt)
            except Exception as error:
                LOG.info('latency probe: %s', error)
                if conn is not None:
                    conn.close()
                conn = None
            time.sleep(self.every)

    def value(self):
        with self.lock:
            ordered = sorted(self.samples)
        return ordered[int(len(ordered) * .75)] if len(ordered) >= 3 else None


def latency():
    """Seconds per order: the configured minimum or the measured 75th percentile, whichever is larger."""
    minimum = C['latency_ms'] / 1000
    measured = PROBE.value() if PROBE is not None else None
    return max(minimum, measured) if measured else minimum


def simulate_ioc(amount,edge,partial=True,band_bps=None,anchor=None):
    pre=snapshot([edge])[edge[0]]
    side='asks' if edge[1] else 'bids'
    if not pre[side]:raise RuntimeError('empty depth')
    # The first leg is priced from the book the signal saw, later legs from the current book.
    best=d(anchor if anchor is not None else pre[side][0][0])
    band=d(C['ioc_limit_bps'] if band_bps is None else band_bps)/10000
    cap=best*(1+band if edge[1] else 1-band)
    lag=latency()
    arrival=time.monotonic()+lag
    time.sleep(lag)
    book=snapshot([edge],after=arrival)[edge[0]]
    result=fill(amount,edge,book,partial=partial,limit_price=cap,gross=True)
    return result,cap,book
def try_unwind(con, s, m, reason):
    """Sell the coin held in the middle of a cycle for EUR. False if the exit cannot fill now."""
    p, w = s['pending'], s['wallet']
    a = p['path'][p['i']]
    exit_edge = m.get((a, 'EUR'))
    if not exit_edge:
        return False
    unwind, _, exit_book = simulate_ioc(d(p['amount']), exit_edge, partial=False)
    if not unwind or exit_book['lastUpdateId'] <= s.get('used_books', {}).get(exit_edge[0], -1):
        return False
    used, gross = unwind
    fee = settle_trade(w, a, 'EUR', unwind, exit_edge, m)
    s.setdefault('used_books', {})[exit_edge[0]] = exit_book['lastUpdateId']
    leftover = d(p['amount']) - used
    if leftover > 0:
        residuals = s.setdefault('residuals', {})
        residuals[a] = str(d(residuals.get(a, 0)) + leftover)
        add_dust(p, a, leftover)
    s['pending'] = None
    s['status'] = 'emergency exit'
    clip_bnb_residual(s)
    save(con, s, 'unwind', {'cycle': p['cycle'], 'asset': a, 'reason': reason, 'used': str(used),
                            'received': str(fee.received), **fee.audit(gross), **cycle_delta(p, w, m)})
    return True


def exit_is_better(s, m):
    """On fresh books, would selling the coin held now return more EUR than finishing the cycle?"""
    p = s['pending']
    route, amount = tuple(p['path'][p['i']:]), d(p['amount'])
    exit_edge = m.get((route[0], 'EUR'))
    if len(route) < 3 or not exit_edge:
        return False
    edges = [m[x, y] for x, y in zip(route, route[1:])]
    books = snapshot(edges + [exit_edge])
    prices = reference_prices()
    finish = route_gain(route, m, prices, s['wallet'], amount, books)
    leave = route_gain((route[0], 'EUR'), m, prices, s['wallet'], amount, books)
    if leave is None:
        return False
    return finish is None or leave > finish


def execute(con, s, m):
    p = s['pending']
    path, i, w = p['path'], p['i'], s['wallet']
    a, b = path[i:i+2]
    edge = m.get((a, b))
    if not edge:
        raise RuntimeError('market unavailable; exposure retained')
    if i == 1:
        try:
            leave = exit_is_better(s, m)
        except FeeError:
            raise
        except RuntimeError as error:
            LOG.info('exit check skipped: %s', error)
            leave = False
        if leave and try_unwind(con, s, m, 'exit cheaper than finishing'):
            return
    matched, cap, book = simulate_ioc(d(p['amount']), edge, band_bps=p.get('tolerance_bps'),
                                      anchor=p.get('anchor') if i == 0 else None)
    if book['lastUpdateId'] <= s.get('used_books', {}).get(edge[0], -1):
        matched = None
    if not matched and i == 0:
        s['pending'] = None
        s['status'] = 'signal expired'
        save(con, s, 'cancel', {'path': path, 'cycle': p.get('cycle'), 'reason': 'first leg unavailable'})
        return
    if not matched and try_unwind(con, s, m, 'next leg unavailable'):
        return
    if not matched:
        blocked = 'exposure retained: unable to fill next leg'
        if s['status'] != blocked:  # one event per episode, not one per retry
            s['status'] = blocked
            save(con, s, 'blocked', {'path': path, 'leg': i})
        return
    used, gross = matched
    fee = settle_trade(w, a, b, matched, edge, m)
    residual = d(p['amount']) - used
    s.setdefault('used_books', {})[edge[0]] = book['lastUpdateId']
    p['i'] += 1
    p['amount'] = str(fee.received)
    s['status'] = 'running'
    detail = {'from': a, 'to': b, 'used': str(used), 'received': str(fee.received),
              'cycle': p['cycle'], 'leg': i, 'unfilled_input': str(residual), 'limit_price': str(cap),
              'book_update_id': book['lastUpdateId'], **fee.audit(gross)}
    if a != 'EUR' and residual > d(p.get('dust_threshold', '0')):
        residuals = s.setdefault('residuals', {})
        residuals[a] = str(d(residuals.get(a, 0)) + residual)
        add_dust(p, a, residual)
    if p['i'] == 3:
        detail.update(cycle_delta(p, w, m))
        s['pending'] = None
        s['trades'] += 1
    clip_bnb_residual(s)
    save(con, s, 'fill', detail)


def mark(s, m, tickers):
    shadow = s['wallet'].copy()
    dust = ZERO
    fraction = d(C.get('dust_value_fraction', 0))
    assets = [a for a in shadow if a not in ('EUR', 'BNB')] + ['BNB']
    for asset in assets:
        amount = balance(shadow, asset)
        if not amount:
            continue
        edge = m.get((asset, 'EUR'))
        if not edge or edge[0] not in tickers:
            return None
        sym, buy = edge[:2]
        price = d(tickers[sym]['askPrice' if buy else 'bidPrice'])
        if price <= 0:
            return None
        gross = amount / price if buy else amount * price
        if (gross if buy else amount) < edge[3] or (amount if buy else gross) < edge[5]:
            # Below the exchange minimum: valued like dust in the cycle estimate.
            dust += gross * (1 - fee_policy(sym, buy).full) * fraction
            continue
        try:
            fee = charge(shadow, asset, 'EUR', amount, gross, edge, fee_policy(sym, buy), m, tickers)
        except MissingQuote:
            return None
        book_fill(shadow, asset, 'EUR', amount, fee)
    return balance(shadow, 'EUR') + dust


def bnb_value_eur(wallet, m, tickers):
    qty = balance(wallet, 'BNB')
    return qty / bnb_per_unit('EUR', m, tickers) if qty > 0 else ZERO


def top_up_bnb(con, s, m, tickers):
    """Keep a small BNB balance so commissions use the BNB rate, as a real account would."""
    global TOPUP_AFTER
    target, edge = d(C.get('bnb_reserve_eur', 0)), m.get(('EUR', 'BNB'))
    if target <= 0 or not edge or not s.get('bnb_fee_pairs') or time.monotonic() < TOPUP_AFTER:
        return False
    try:
        have = bnb_value_eur(s['wallet'], m, tickers)
    except MissingQuote:
        return False
    if have >= d(C.get('bnb_topup_below_eur', 0)):
        return False
    amount = floor(min(target - have, balance(s['wallet'], 'EUR')), CENT)
    try:
        result, _, book = simulate_ioc(amount, edge, partial=False) if amount > 0 else (None, None, None)
    except FeeError:
        raise
    except RuntimeError as error:
        # No usable book this moment: retry soon; the scan goes on meanwhile.
        LOG.info('BNB top-up deferred: %s', error)
        TOPUP_AFTER = time.monotonic() + 5
        return False
    if not result or book['lastUpdateId'] <= s.get('used_books', {}).get(edge[0], -1):
        TOPUP_AFTER = time.monotonic() + 60
        return False
    used, gross = result
    fee = settle_trade(s['wallet'], 'EUR', 'BNB', result, edge, m)
    s.setdefault('used_books', {})[edge[0]] = book['lastUpdateId']
    save(con, s, 'bnb_topup', {'used': str(used), 'received': str(fee.received), **fee.audit(gross)})
    return True


def tick_stats(s, equity):
    """Drawdown, traffic and latency figures for the dashboard, every equity sample."""
    value = float(equity)
    peak = max(float(s.get('equity_peak', C['initial_eur'])), value)
    s.update(equity_last=value, equity_peak=peak,
             max_drawdown_pct=max(float(s.get('max_drawdown_pct', 0)), (peak - value) / peak * 100))
    now = time.time()
    try:
        total, _ = FEED.stats()
        total = int(total)
    except (AttributeError, TypeError, ValueError):
        total = None
    if total is not None:
        prev = s.get('feed_sample')
        if prev and total >= prev[1] and now > prev[0]:
            s['feed_kbps'] = round((total - prev[1]) / 1024 / (now - prev[0]), 1)
            s['feed_mb_total'] = round(s.get('feed_mb_total', 0) + (total - prev[1]) / 2**20, 2)
        s['feed_sample'] = [now, total]
    measured = PROBE.value() if PROBE is not None else None
    s['rtt_ms'] = round(measured * 1000) if measured else None
    s['latency_ms'] = round(latency() * 1000)


BUCKETS = (-30, -20, -10, 0, 5, 10, 15, 25, 50)
BUCKET_LABELS = [f'<{b}' for b in BUCKETS] + [f'>={BUCKETS[-1]}']


def bucket(bps):
    return next((f'<{b}' for b in BUCKETS if bps < b), BUCKET_LABELS[-1])


class Journal:
    """Each route whose net edge at the top of the book reaches journal_min_bps is one episode
    (start, end, peak, edge after the depth check, signal). One histogram row per hour records
    the best route of every scan and the minutes in which the bot was scanning."""
    GRACE = 1.0

    def __init__(self, con):
        self.con, self.open, self.pending, self.flushed = con, {}, {}, time.time()
        con.executescript(SCHEMA)

    def observe(self, ranked, now):
        h = self.pending.setdefault(int(now // 3600), {'scans': 0, 'buckets': {}, 'minutes': set()})
        h['scans'] += 1
        h['minutes'].add(int(now // 60))
        if ranked:
            key = bucket(float((ranked[0][0] - 1) * 10000))
            h['buckets'][key] = h['buckets'].get(key, 0) + 1
        seen = set()
        for rate, path in ranked:
            bps = float((rate - 1) * 10000)
            if bps < float(C.get('journal_min_bps', 0)):
                break
            key = '>'.join(path)
            seen.add(key)
            e = self.open.setdefault(key, {'start': now, 'scans': 0, 'top': bps, 'book': None, 'amount': None, 'signaled': 0})
            e.update(last=now, scans=e['scans'] + 1, top=max(e['top'], bps))
        for key in [k for k, e in self.open.items() if k not in seen and now - e['last'] >= self.GRACE]:
            self.close(key)
        if now - self.flushed >= 60:
            self.flush(now)

    def book(self, path, bps, amount):
        e = self.open.get('>'.join(path))
        if e is not None and (e['book'] is None or bps > e['book']):
            e['book'], e['amount'] = float(bps), float(amount)

    def signaled(self, path):
        e = self.open.get('>'.join(path))
        if e is not None:
            e['signaled'] = 1

    def close(self, key):
        e = self.open.pop(key)
        with self.con:
            self.con.execute('INSERT INTO opportunities(route,start,end,scans,max_top_bps,max_book_bps,book_amount_eur,signaled) '
                             'VALUES (?,?,?,?,?,?,?,?)', (key, e['start'], e['last'], e['scans'], e['top'], e['book'], e['amount'], e['signaled']))

    def flush(self, now=None):
        with self.con:
            for hour, h in self.pending.items():
                row = self.con.execute('SELECT scans,buckets,minutes FROM scan_stats WHERE hour=?', (hour,)).fetchone()
                scans, buckets, minutes = (row[0], json.loads(row[1]), set(json.loads(row[2]))) if row else (0, {}, set())
                for k, v in h['buckets'].items():
                    buckets[k] = buckets.get(k, 0) + v
                self.con.execute('INSERT OR REPLACE INTO scan_stats VALUES (?,?,?,?)',
                                 (hour, scans + h['scans'], json.dumps(buckets), json.dumps(sorted(minutes | h['minutes']))))
        self.pending, self.flushed = {}, time.time() if now is None else now


def summary(con, s, now=None):
    """Opportunities, cycles and the checks to pass before trading real money."""
    now = time.time() if now is None else now
    days_total, threshold = C['days'], float(C['min_net_bps'])
    start = s.get('start', now)
    elapsed_days = max(0.0, (min(now, start + days_total * 86400) - start) / 86400) if s.get('verified_start') else 0.0
    histogram, minutes = dict.fromkeys(BUCKET_LABELS, 0), 0
    for buckets, mins in con.execute('SELECT buckets,minutes FROM scan_stats'):
        for k, v in json.loads(buckets).items():
            histogram[k] = histogram.get(k, 0) + v
        minutes += len(json.loads(mins or '[]'))
    coverage = min(1.0, minutes / (elapsed_days * 1440)) if elapsed_days > 0 else 0.0
    days = [dict(zip(('day', 'episodes', 'top_ge_threshold', 'book_ge_threshold', 'signals', 'avg_seconds', 'max_top_bps'), row))
            for row in con.execute("SELECT date(start,'unixepoch','localtime'),count(*),sum(max_top_bps>=?),"
                                   "sum(coalesce(max_book_bps,-1e9)>=?),sum(signaled),avg(end-start),max(max_top_bps) "
                                   "FROM opportunities GROUP BY 1 ORDER BY 1 DESC LIMIT 31", (threshold, threshold))]
    estimates, cycles, cancels, topups = {}, [], 0, 0
    for kind, detail in con.execute("SELECT kind,detail FROM events WHERE kind IN ('signal','fill','unwind','cancel','bnb_topup') ORDER BY id"):
        e = json.loads(detail)
        if kind == 'signal' and 'cycle' in e:
            estimates[e['cycle']] = float(e['estimated_net_eur'])
        elif kind == 'cancel':
            cancels += 1
        elif kind == 'bnb_topup':
            topups += 1
        elif kind == 'unwind' or e.get('leg') == 2:
            net = e.get('cycle_net_eur_with_dust') or e.get('cycle_net_eur_after_bnb') or e.get('cycle_eur_delta')
            if net is not None:
                cycles.append({'net': float(net), 'estimated': estimates.get(e.get('cycle')), 'exit': kind == 'unwind'})
    n = len(cycles)
    exits = sum(c['exit'] for c in cycles)
    paired = [c for c in cycles if c['estimated'] is not None]
    estimated, realized = sum(c['estimated'] for c in paired), sum(c['net'] for c in paired)
    equity = s.get('equity_last')
    ret = (equity / C['initial_eur'] - 1) * 100 if equity else None
    drawdown = float(s.get('max_drawdown_pct', 0))
    ro = lambda value, digits=2: f'{value:.{digits}f}'.replace('.', ',')
    checks = [
        ('Testul a durat toată perioada', elapsed_days >= days_total, f'{ro(elapsed_days, 1)} din {days_total} zile'),
        ('Botul a scanat cel puțin 90% din timp', coverage >= .9, f'{coverage * 100:.0f}%'),
        ('Cel puțin 30 de cicluri', n >= 30, f'{n} cicluri'),
        ('Capitalul final peste cel inițial', ret is not None and ret > 0, '—' if ret is None else f'{ret:+.2f}%'.replace('.', ',')),
        ('Ciclurile au adus cel puțin jumătate din estimare', estimated > 0 and realized >= estimated / 2,
         f'{realized:+.2f} € din {estimated:+.2f} € estimați'.replace('.', ',')),
        ('Ieșiri de urgență în cel mult 20% din cicluri', n > 0 and exits / n <= .2, f'{exits} din {n}'),
        ('Scăderea maximă de cel mult 2%', drawdown <= 2, f'{ro(drawdown)}%'),
    ]
    return {'elapsed_days': elapsed_days, 'coverage': coverage, 'histogram': histogram, 'days': days,
            'cycles': n, 'emergency_exits': exits, 'cancelled_signals': cancels, 'bnb_topups': topups,
            'cycle_net_eur': sum(c['net'] for c in cycles), 'estimated_eur': estimated, 'realized_eur': realized,
            'return_pct': ret, 'max_drawdown_pct': drawdown,
            'checks': [{'name': a, 'ok': bool(b), 'value': v} for a, b, v in checks],
            'ready': all(b for _, b, _ in checks)}


def run():
    global FEED,FEE_TABLE,FEE_EXPIRES,JOURNAL
    from feed import Feed
    con=connect();s=init(con);m={};refresh=0; last_equity=0; delay=1; last_save=0
    journal=JOURNAL=Journal(con)
    if s['status'] in ('finished','risk stop'):return
    s['fees_current'] = False
    s['status'] = 'Aștept cheia HMAC pentru verificarea comisioanelor'
    save(con,s)
    try:
        reader = Reader()
        already_verified = s.get('verified_start') or s.get('fees_verified_at')
        if already_verified and s.get('fee_identity') and s['fee_identity'] != reader.identity:
            raise FeeError('Acest test a început cu o altă cheie API. Folosește cheia cu care au fost verificate prima dată comisioanele.')
    except FeeError as error:
        s['status'] = str(error)
        save(con, s, 'error', {'message': str(error)})
        raise SystemExit(str(error)) from None
    next_fee_refresh=0
    while True:
        try:
            if time.time()>refresh and not (m and s['pending']):
                new=markets()
                symbols={e[0] for e in new.values()}
                if not symbols:raise RuntimeError('no eligible markets')
                if FEED is None or set(FEED.symbols)!=symbols:
                    if FEED:FEED.stop=True
                    FEED=Feed(symbols,C['max_book_age_seconds'],C.get('max_quiet_book_seconds',30))
                if not set(symbols).issubset(FEE_TABLE):next_fee_refresh=0
                m=new;refresh=time.time()+3600
            now=time.monotonic()
            # Refresh a little before expiry and never in the middle of a cycle while
            # the verified fees are still valid, so a slow API cannot stall an open leg.
            if now>=next_fee_refresh and (now>=FEE_EXPIRES or not s['pending']):
                if now>=FEE_EXPIRES:s['fees_current'] = False
                s['status']='verifying account commissions';save(con,s)
                FEE_TABLE=reader.refresh({e[0] for e in m.values()})
                FEE_POLICIES.clear()
                FEE_EXPIRES=time.monotonic()+C['fee_refresh_seconds']
                next_fee_refresh=FEE_EXPIRES-min(60,C['fee_refresh_seconds']/4)
                s['fee_identity'] = reader.identity
                s['fees_current'] = True
                s['fees_verified_at']=time.time()
                s['fee_pairs']=len(FEE_TABLE)
                s['bnb_fee_pairs'] = sum(bnb_multiplier(row['discount']) is not None for row in FEE_TABLE.values())
                if not s.get('verified_start'):
                    s['start']=time.time();s['verified_start']=True
                save(con,s,'fee_snapshot',{'rates':FEE_TABLE,'source':'Binance account/commission',
                                           'bnb_discount': bool(s['bnb_fee_pairs']), 'bnb_eligible_pairs': s['bnb_fee_pairs']})
            tickers=FEED.tickers()
            if not tickers:raise RuntimeError('WebSocket silent or reconnecting')
            reference=reference_prices()
            equity=mark(s,m,reference)
            if equity is not None and time.time()-last_equity>=10:
                with con:con.execute('INSERT INTO equity VALUES (?,?)',(time.time(),float(equity)))
                last_equity=time.time()
                tick_stats(s,equity)
            if s['pending'] and s['pending']['i']==0 and (time.time()-s['start']>=C['days']*86400 or time.time()-s['pending'].get('signal_time',0)>C['signal_ttl_seconds']):
                s['pending']=None;save(con,s,'cancel',{'reason':'test ended or signal stale'})
            elif s['pending']:
                execute(con,s,m)
            elif equity is not None and equity<d(C['initial_eur'])*(1-d(C['max_loss_fraction'])):
                with con:con.execute('INSERT INTO equity VALUES (?,?)',(time.time(),float(equity)))
                s['status']='risk stop';save(con,s);break
            else:
                clip_bnb_residual(s)
                residuals=s.get('residuals',{});acted=False
                for asset in list(residuals):
                    edge=m.get((asset,'EUR'));qty=d(residuals[asset])
                    if qty <= 0:continue
                    if not edge:raise RuntimeError('residual cannot be valued')
                    sym,buy,*_=edge
                    if sym not in tickers:continue
                    px=d(tickers[sym]['askPrice' if buy else 'bidPrice'])
                    # Dust below the exchange filters stays in the wallet until it grows.
                    if not can_exit(qty,edge,px):continue
                    try:
                        result,_,exit_book=simulate_ioc(qty,edge,partial=False)
                    except FeeError:raise
                    except RuntimeError as error:
                        LOG.info('residual exit for %s deferred: %s',asset,error);continue
                    # A missed exit is retried on the next poll; scanning continues meanwhile.
                    if not result or exit_book['lastUpdateId'] <= s.get('used_books',{}).get(sym,-1):
                        LOG.info('residual exit for %s deferred',asset);continue
                    used,gross=result
                    fee=settle_trade(s['wallet'],asset,'EUR',result,edge,m)
                    s.setdefault('used_books',{})[sym]=exit_book['lastUpdateId']
                    residuals[asset]=str(qty-used)
                    clip_bnb_residual(s)
                    save(con,s,'residual_exit',{'asset':asset,'used':str(used),'eur':str(fee.received), **fee.audit(gross)})
                    acted=True
                if time.time()-s['start']>=C['days']*86400:
                    final=mark(s,m,reference_prices())
                    if final is None:raise RuntimeError('final valuation unavailable')
                    with con:con.execute('INSERT INTO equity VALUES (?,?)',(time.time(),float(final)))
                    s['status']='finished';save(con,s);break
                if equity is None:raise RuntimeError('valuation incomplete')
                # One simulated order per poll: a residual exit or a BNB top-up, then the scan.
                if not acted:top_up_bnb(con,s,m,reference)
                amount=min(d(C['max_cycle_eur']),d(s['wallet']['EUR']))
                candidates = ((rough(p, m, tickers, s['wallet'], amount, reference), p) for p in paths(m))
                ranked = sorted((item for item in candidates if item[0] > 0), reverse=True)
                journal.observe(ranked,time.time())
                s['last_scan']=time.time();s['scans']+=1;s['best_bps']=float((ranked[0][0]-1)*10000) if ranked else None;s['status']='running'
                threshold=1+d(C['min_net_bps'])/10000
                for rate,p in ranked[:3]:
                    if rate<threshold or amount<d(C['min_cycle_eur']):break
                    edges=[m[a,b] for a,b in zip(p,p[1:])]
                    try:
                        books=snapshot(edges);prices=reference_prices();options=[]
                        # A simulated fill leaves the real book as it was: one we traded on waits for its next update.
                        if any(books[e[0]]['lastUpdateId']<=s.get('used_books',{}).get(e[0],-1) for e in edges):
                            raise RuntimeError('book already traded')
                        for size in ladder(amount):
                            value=projected_end(p, m, prices, s['wallet'], size, books)
                            if value is not None:options.append((value-size,size,value))
                    except FeeError:raise
                    except RuntimeError as e:
                        LOG.info('candidate %s skipped: %s','>'.join(p),e);continue
                    if options:
                        top=max(options,key=lambda o:o[2]/o[1])
                        journal.book(p,(top[2]/top[1]-1)*10000,top[1])
                    viable=[o for o in options if o[2]>=o[1]*threshold]
                    if viable:
                        net,size,value=max(viable)
                        net_bps=(value/size-1)*10000
                        # Each leg may give up a third of the edge, so a filled cycle stays near break-even at worst.
                        tolerance=min(d(C['ioc_limit_bps']),max(d(C['extra_slippage_bps'])+1,net_bps/3))
                        anchor=books[edges[0][0]]['asks' if edges[0][1] else 'bids'][0][0]
                        cycle=time.time_ns()
                        s['pending']={'path':p,'i':0,'amount':str(size),'eur_before':s['wallet']['EUR'],
                                      'bnb_before':str(balance(s['wallet'], 'BNB')),'cycle':cycle,'signal_time':time.time(),
                                      'tolerance_bps':str(tolerance),'anchor':anchor}
                        save(con,s,'signal',{'path':p,'cycle':cycle,'amount':str(size),'estimated_net_eur':str(net.quantize(EIGHT)),
                                             'estimated_bps':float(net_bps),'tolerance_bps':float(tolerance)})
                        journal.signaled(p)
                        last_save=time.time()
                        break
                if time.time()-last_save>=1:
                    save(con,s);last_save=time.time()
            delay=1;time.sleep(0 if s['pending'] and s['status']=='running' else C['poll_seconds'])
        except Exception as e:
            LOG.warning('%s',e);s['status']='data/error: '+str(e)[:200];save(con,s,'error',{'message':str(e)[:200]})
            retry_delay = max(60, getattr(e, 'retry_after', 0)) if isinstance(e, FeeError) else delay
            if s.get('pending') and not isinstance(e, FeeError):
                retry_delay = min(retry_delay, 1)  # coin held mid-cycle: keep trying to finish or exit
            time.sleep(retry_delay)
            delay = min(60, delay * 2)
    for key in list(journal.open):  # the test is over: record the episodes still open
        journal.close(key)
    journal.flush()
def report():
    con=connect(); s=load(con)
    print(json.dumps(s,indent=2))
    values=[v for (v,) in con.execute('SELECT value FROM equity ORDER BY ts')]
    if values:
        peak=float(C['initial_eur']);dd=0
        for v in values:
            peak=max(peak,v);dd=max(dd,(peak-v)/peak)
        print(json.dumps({'estimated_equity_eur':values[-1],'return_pct':(values[-1]/C['initial_eur']-1)*100,'max_drawdown_pct':dd*100,'samples':len(values)},indent=2))
    print(json.dumps(summary(con,s),indent=2,ensure_ascii=False))
    for name,query in [('events','SELECT * FROM events ORDER BY id'),('equity','SELECT * FROM equity ORDER BY ts'),
                       ('opportunities','SELECT * FROM opportunities ORDER BY id')]:
        cur=con.execute(query)
        with (ROOT/(name+'.csv')).open('w',newline='') as f:
            writer=csv.writer(f);writer.writerow([c[0] for c in cur.description]);writer.writerows(cur)
def dashboard():
    class Handler(BaseHTTPRequestHandler):
        def log_request(self, code='-', size='-'):
            if code == 200 and self.path in ('/', '/api'):
                return
            super().log_request(code, size)

        def do_GET(self):
            if self.path=='/api':
                con=connect(); s=load(con)
                first,last=con.execute('SELECT min(ts),max(ts) FROM equity').fetchone()
                step=max(10,((last or 0)-(first or 0))/600)  # at most ~600 points for the whole test
                s['equity']=con.execute('SELECT min(ts),avg(value) FROM equity GROUP BY CAST((ts-?)/? AS INTEGER) ORDER BY 1',(first or 0,step)).fetchall()
                s['recent']=con.execute('SELECT ts,kind,detail FROM events ORDER BY id DESC LIMIT 20').fetchall()
                s['summary']=summary(con,s);s['buckets']=BUCKET_LABELS;con.close()
                s.pop('fee_identity',None);body=json.dumps(s).encode();typ='application/json'
            elif self.path=='/':
                body=(ROOT/'dashboard.html').read_bytes();typ='text/html; charset=utf-8'
            else:self.send_error(404);return
            self.send_response(200);self.send_header('Content-Type',typ);self.end_headers();self.wfile.write(body)
    ThreadingHTTPServer(('127.0.0.1',8765),Handler).serve_forever()
if __name__=='__main__':
    logging.basicConfig(level=logging.INFO,format='%(asctime)s %(levelname)s %(message)s')
    parser=argparse.ArgumentParser();parser.add_argument('mode',choices=['run','report','dashboard']);a=parser.parse_args()
    if a.mode=='run':
        # OS lock prevents two paper engines from modifying the same ledger.
        import os
        lock=open(ROOT/'engine.lock','a+b')
        if os.name=='nt':
            import msvcrt
            lock.write(b'0');lock.flush();lock.seek(0);msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
        else:
            import fcntl
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        PROBE=LatencyProbe()
        threading.Thread(target=dashboard,daemon=True).start()
        try:run()
        except KeyboardInterrupt:
            if JOURNAL is not None:JOURNAL.flush()
            print('Oprit. Rulează python bot.py report pentru rezultate.')
    elif a.mode=='report':report()
    else:dashboard()
