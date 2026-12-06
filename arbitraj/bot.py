"""Read-only Binance spot triangular arbitrage paper trader."""
import argparse, concurrent.futures, csv, gzip, json, logging, sqlite3, time, urllib.request
from decimal import Decimal as D
from pathlib import Path
from urllib.parse import urlencode
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading

ROOT=Path(__file__).resolve().parent
CONFIG_PATH = ROOT / 'config.json'
C = json.loads((CONFIG_PATH if CONFIG_PATH.exists() else ROOT / 'config.default.json').read_text())
DB=ROOT/'paper_v3.sqlite3'
from fees import Reader, rates, bnb_multiplier, FeeError
from settlement import FeePolicy, MissingQuote, balance, book_fill, charge, floor, net_eur
FEE_TABLE={}
FEE_POLICIES={}
FEE_EXPIRES=0
FEED=None
LOG=logging.getLogger('paper')
ZERO=D(0)
def d(x): return D(str(x))
def get(path, **params):
    url='https://data-api.binance.vision/api/v3/'+path+'?'+urlencode(params)
    req=urllib.request.Request(url,headers={'User-Agent':'PaperArbitrage/1.0','Accept-Encoding':'gzip'})
    with urllib.request.urlopen(req,timeout=6) as r:
        raw=r.read()
        if r.headers.get('Content-Encoding','').lower()=='gzip': raw=gzip.decompress(raw)
        return json.loads(raw)
def connect():
    con=sqlite3.connect(DB,timeout=15)
    con.execute('PRAGMA journal_mode=WAL')
    con.execute('PRAGMA synchronous=NORMAL')
    con.executescript("""CREATE TABLE IF NOT EXISTS state(k TEXT PRIMARY KEY,v TEXT);
    CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY,ts REAL,kind TEXT,detail TEXT);
    CREATE TABLE IF NOT EXISTS equity(ts REAL,value REAL);
    """)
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
def projected_end(path, markets, tickers, wallet, amount, books=None):
    """Project three settlements on a private copy and include the value of BNB spent."""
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
            fee = charge(shadow, src, dst, used, gross, edge, fee_policy(symbol, buy), markets, tickers)
            book_fill(shadow, src, dst, used, fee)
            value = fee.received
        return amount + net_eur(wallet, shadow, markets, tickers)
    except MissingQuote:
        return None


def rough(path, m, tickers, wallet=None, amount=D(1)):
    if amount <= 0:
        return ZERO
    wallet = {'EUR': str(amount)} if wallet is None else wallet
    final = projected_end(path, m, tickers, wallet, amount)
    return final / amount if final is not None else ZERO


def settle_trade(wallet, src, dst, matched, edge, markets):
    used, gross = matched
    tickers = FEED.tickers() if FEED is not None else {}
    fee = charge(wallet, src, dst, used, gross, edge, fee_policy(*edge[:2]), markets, tickers)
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


def cycle_delta(pending, wallet, markets):
    before = {'EUR': pending['eur_before'], 'BNB': pending.get('bnb_before', '0')}
    result = {'cycle_eur_delta': str(balance(wallet, 'EUR') - balance(before, 'EUR'))}
    if 'bnb_before' in pending:
        try:
            prices = FEED.tickers() if FEED is not None else {}
            result['cycle_net_eur_after_bnb'] = str(net_eur(before, wallet, markets, prices))
        except MissingQuote:
            result['cycle_net_eur_after_bnb'] = None
    return result

def simulate_ioc(amount,edge,partial=True):
    pre=snapshot([edge])[edge[0]]
    side='asks' if edge[1] else 'bids'
    if not pre[side]:raise RuntimeError('empty depth')
    best=d(pre[side][0][0])
    band=d(C['ioc_limit_bps'])/10000
    cap=best*(1+band if edge[1] else 1-band)
    arrival=time.monotonic()+C['latency_ms']/1000
    time.sleep(C['latency_ms']/1000)
    book=snapshot([edge],after=arrival)[edge[0]]
    result=fill(amount,edge,book,partial=partial,limit_price=cap,gross=True)
    return result,cap,book
def execute(con, s, m):
    p = s['pending']
    path, i, w = p['path'], p['i'], s['wallet']
    a, b = path[i:i+2]
    edge = m.get((a, b))
    if not edge:
        raise RuntimeError('market unavailable; exposure retained')
    matched, cap, book = simulate_ioc(d(p['amount']), edge)
    if book['lastUpdateId'] <= s.get('used_books', {}).get(edge[0], -1):
        matched = None
    if not matched and i == 0:
        s['pending'] = None
        s['status'] = 'signal expired'
        save(con, s, 'cancel', {'path': path, 'reason': 'first leg unavailable'})
        return
    if not matched and (a, 'EUR') in m:
        exit_edge = m[a, 'EUR']
        unwind, _, exit_book = simulate_ioc(d(p['amount']), exit_edge, partial=False)
        if unwind and exit_book['lastUpdateId'] > s.get('used_books', {}).get(exit_edge[0], -1):
            used, gross = unwind
            fee = settle_trade(w, a, 'EUR', unwind, exit_edge, m)
            s.setdefault('used_books', {})[exit_edge[0]] = exit_book['lastUpdateId']
            leftover = d(p['amount']) - used
            if leftover > 0:
                residuals = s.setdefault('residuals', {})
                residuals[a] = str(d(residuals.get(a, 0)) + leftover)
            s['pending'] = None
            s['status'] = 'emergency exit'
            clip_bnb_residual(s)
            save(con, s, 'unwind', {'cycle': p['cycle'], 'asset': a, 'used': str(used),
                                    'received': str(fee.received), **fee.audit(gross), **cycle_delta(p, w, m)})
            return
    if not matched:
        s['status'] = 'exposure retained: unable to fill next leg'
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
    if p['i'] == 3:
        detail.update(cycle_delta(p, w, m))
        s['pending'] = None
        s['trades'] += 1
    clip_bnb_residual(s)
    save(con, s, 'fill', detail)


def mark(s, m, tickers):
    shadow = s['wallet'].copy()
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
            continue
        try:
            fee = charge(shadow, asset, 'EUR', amount, gross, edge, fee_policy(sym, buy), m, tickers)
        except MissingQuote:
            return None
        book_fill(shadow, asset, 'EUR', amount, fee)
    return balance(shadow, 'EUR')


def run():
    global FEED,FEE_TABLE,FEE_EXPIRES
    from feed import Feed
    con=connect();s=init(con);m={};refresh=0; last_equity=0; delay=1; last_save=0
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
                    FEED=Feed(symbols,C['max_book_age_seconds'],C['max_book_skew_seconds'])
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
            if not tickers:raise RuntimeError('waiting for fresh WebSocket books')
            equity=mark(s,m,tickers)
            if equity is not None and time.time()-last_equity>=10:
                with con:con.execute('INSERT INTO equity VALUES (?,?)',(time.time(),float(equity)))
                last_equity=time.time()
            if s['pending'] and s['pending']['i']==0 and (time.time()-s['start']>=C['days']*86400 or time.time()-s['pending'].get('signal_time',0)>C['signal_ttl_seconds']):
                s['pending']=None;save(con,s,'cancel',{'reason':'test ended or signal stale'})
            elif s['pending']:
                execute(con,s,m)
            elif equity is not None and equity<d(C['initial_eur'])*(1-d(C['max_loss_fraction'])):
                with con:con.execute('INSERT INTO equity VALUES (?,?)',(time.time(),float(equity)))
                s['status']='risk stop';save(con,s);break
            else:
                clip_bnb_residual(s)
                residuals=s.get('residuals',{})
                for asset in list(residuals):
                    edge=m.get((asset,'EUR'));qty=d(residuals[asset])
                    if qty <= 0:continue
                    if not edge:raise RuntimeError('residual cannot be valued')
                    sym,buy,*_=edge
                    if sym not in tickers:continue
                    px=d(tickers[sym]['askPrice' if buy else 'bidPrice'])
                    # Dust below the exchange filters stays in the wallet until it grows.
                    if not can_exit(qty,edge,px):continue
                    result,_,exit_book=simulate_ioc(qty,edge,partial=False)
                    # A missed exit is retried on the next poll; scanning continues meanwhile.
                    if not result or exit_book['lastUpdateId'] <= s.get('used_books',{}).get(sym,-1):
                        LOG.info('residual exit for %s deferred',asset);continue
                    used,gross=result
                    fee=settle_trade(s['wallet'],asset,'EUR',result,edge,m)
                    s.setdefault('used_books',{})[sym]=exit_book['lastUpdateId']
                    residuals[asset]=str(qty-used)
                    clip_bnb_residual(s)
                    save(con,s,'residual_exit',{'asset':asset,'used':str(used),'eur':str(fee.received), **fee.audit(gross)})
                if time.time()-s['start']>=C['days']*86400:
                    final=mark(s,m,FEED.tickers())
                    if final is None:raise RuntimeError('final valuation unavailable')
                    with con:con.execute('INSERT INTO equity VALUES (?,?)',(time.time(),float(final)))
                    s['status']='finished';save(con,s);break
                if equity is None:raise RuntimeError('valuation incomplete')
                amount=min(d(C['max_cycle_eur']),d(s['wallet']['EUR']))
                candidates = ((rough(p, m, tickers, s['wallet'], amount), p) for p in paths(m))
                ranked = sorted((item for item in candidates if item[0] > 0), reverse=True)
                s['last_scan']=time.time();s['scans']+=1;s['best_bps']=float((ranked[0][0]-1)*10000) if ranked else None;s['status']='running'
                threshold=1+d(C['min_net_bps'])/10000
                for rate,p in ranked[:3]:
                    if rate<threshold or amount<d(C['min_cycle_eur']):break
                    edges=[m[a,b] for a,b in zip(p,p[1:])]
                    try:
                        books=snapshot(edges)
                        value=projected_end(p, m, FEED.tickers(), s['wallet'], amount, books)
                    except FeeError:raise
                    except RuntimeError as e:
                        LOG.info('candidate %s skipped: %s','>'.join(p),e);continue
                    if value is not None and value>=amount*threshold:
                        s['pending']={'path':p,'i':0,'amount':str(amount),'eur_before':s['wallet']['EUR'],
                                      'bnb_before':str(balance(s['wallet'], 'BNB')),'cycle':time.time_ns(),'signal_time':time.time()}
                        save(con,s,'signal',{'path':p,'estimated_net_eur':str(value-amount)})
                        last_save=time.time()
                        break
                if time.time()-last_save>=1:
                    save(con,s);last_save=time.time()
            delay=1;time.sleep(0 if s['pending'] and s['status']=='running' else C['poll_seconds'])
        except Exception as e:
            LOG.warning('%s',e);s['status']='data/error: '+str(e)[:200];save(con,s,'error',{'message':str(e)[:200]})
            retry_delay = max(60, getattr(e, 'retry_after', 0)) if isinstance(e, FeeError) else delay
            time.sleep(retry_delay)
            delay = min(60, delay * 2)
def report():
    con=connect(); s=load(con)
    print(json.dumps(s,indent=2))
    values=[v for (v,) in con.execute('SELECT value FROM equity ORDER BY ts')]
    if values:
        peak=float(C['initial_eur']);dd=0
        for v in values:
            peak=max(peak,v);dd=max(dd,(peak-v)/peak)
        print(json.dumps({'estimated_equity_eur':values[-1],'return_pct':(values[-1]/C['initial_eur']-1)*100,'max_drawdown_pct':dd*100,'samples':len(values)},indent=2))
    for name,query in [('events','SELECT * FROM events ORDER BY id'),('equity','SELECT * FROM equity ORDER BY ts')]:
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
                con=connect(); s=load(con);s['equity']=con.execute('SELECT ts,value FROM equity ORDER BY ts DESC LIMIT 1440').fetchall()[::-1];s['recent']=con.execute('SELECT ts,kind,detail FROM events ORDER BY id DESC LIMIT 20').fetchall();con.close()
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
        threading.Thread(target=dashboard,daemon=True).start();run()
    elif a.mode=='report':report()
    else:dashboard()
