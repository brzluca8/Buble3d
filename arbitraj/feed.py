"""Public partial depth snapshots; no authenticated endpoints."""
import json,time,threading,logging
from websockets.sync.client import connect
class Feed:
    def __init__(self,symbols,max_age=.6,max_skew=.3):
        self.symbols=sorted(set(symbols));self.max_age=max_age;self.max_skew=max_skew
        self.books={};self.lock=threading.Lock();self.connected=False;self.stop=False;self.received=0;self.messages=0
        self.thread=threading.Thread(target=self.loop,daemon=True);self.thread.start()
    def update(self,symbol,book,now):
        with self.lock:
            old=self.books.get(symbol)
            if old and book['lastUpdateId']<old[1]['lastUpdateId']:return
            self.books[symbol]=(now,book)
    def loop(self):
        url='wss://data-stream.binance.vision/stream?streams='+'/'.join(s.lower()+'@depth20@100ms' for s in self.symbols)
        while not self.stop:
            try:
                with connect(url,open_timeout=10,close_timeout=2,max_size=2**20) as ws:
                    with self.lock:self.books.clear();self.connected=True
                    while not self.stop:
                        self.handle(ws.recv(timeout=10))
            except Exception as e:
                logging.warning('WebSocket disconnected: %s',e)
            finally:
                with self.lock:self.books.clear();self.connected=False
            time.sleep(2)
    def handle(self,raw):
        # Counts decoded text; with WebSocket compression the network transfer can be smaller.
        self.received+=len(raw);self.messages+=1
        msg=json.loads(raw);data=msg.get('data',{})
        if 'lastUpdateId' in data:self.update(msg['stream'].split('@')[0].upper(),data,time.monotonic())
    def stats(self):
        return self.received,self.messages
    def sample(self,symbols,after=None):
        now=time.monotonic()
        with self.lock:
            if not self.connected:raise RuntimeError('stream disconnected')
            rows=[self.books.get(s) for s in symbols]
            if any(r is None for r in rows):raise RuntimeError('depth missing')
            times=[r[0] for r in rows]
            if now-min(times)>self.max_age or max(times)-min(times)>self.max_skew:raise RuntimeError('stale or unsynchronized depth')
            if after is not None and min(times)<after:raise RuntimeError('no post-latency depth')
            return {s:r[1] for s,r in zip(symbols,rows)}
    def tickers(self,max_age=None):
        # Binance sends a partial book only when it changes, so quiet pairs age between messages.
        now=time.monotonic();limit=self.max_age if max_age is None else max_age
        with self.lock:
            return {s:{'bidPrice':b['bids'][0][0],'askPrice':b['asks'][0][0]} for s,(t,b) in self.books.items() if self.connected and now-t<=limit and b['bids'] and b['asks']}
