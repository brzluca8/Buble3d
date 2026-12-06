"""Public partial depth snapshots; no authenticated endpoints."""
import json,time,threading,logging
from websockets.sync.client import connect
PUSH_SECONDS=.1  # an @100ms stream pushes a changed book at most this often
class Feed:
    """Binance pushes a pair's book only when it changes. While the stream is live, a pair
    with no recent message therefore still has its last book: it is quiet, not stale."""
    def __init__(self,symbols,max_age=.75,max_quiet=30):
        # max_age: longest silence of the whole stream; max_quiet: of a single pair.
        self.symbols=sorted(set(symbols));self.max_age=max_age;self.max_quiet=max_quiet
        self.books={};self.lock=threading.Lock();self.connected=False;self.stop=False;self.received=0;self.messages=0
        self.last=None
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
                    with self.lock:self.books.clear();self.last=None;self.connected=True
                    while not self.stop:
                        self.handle(ws.recv(timeout=10))
            except Exception as e:
                logging.warning('WebSocket disconnected: %s',e)
            finally:
                with self.lock:self.books.clear();self.last=None;self.connected=False
            time.sleep(2)
    def handle(self,raw):
        # Counts decoded text; with WebSocket compression the network transfer can be smaller.
        self.received+=len(raw);self.messages+=1
        msg=json.loads(raw);data=msg.get('data',{});now=time.monotonic()
        with self.lock:self.last=now
        if 'lastUpdateId' in data:self.update(msg['stream'].split('@')[0].upper(),data,now)
    def stats(self):
        return self.received,self.messages
    def live(self,now):
        """The stream delivered a message recently, so unchanged pairs are known to be unchanged."""
        return self.connected and self.last is not None and now-self.last<=self.max_age
    def sample(self,symbols,after=None):
        now=time.monotonic()
        with self.lock:
            if not self.connected:raise RuntimeError('stream disconnected')
            rows=[self.books.get(s) for s in symbols]
            if any(r is None for r in rows):raise RuntimeError('depth missing')
            if not self.live(now):raise RuntimeError('stream silent')
            if any(now-r[0]>self.max_quiet for r in rows):raise RuntimeError('pair silent too long')
            # After an order arrives, a book counts once it changed since then, or once the
            # stream ran a full push period past the arrival without a change for that pair.
            if after is not None and self.last<after+PUSH_SECONDS and any(r[0]<after for r in rows):
                raise RuntimeError('no post-latency depth')
            return {s:r[1] for s,r in zip(symbols,rows)}
    def tickers(self,max_age=None):
        """Best bid and ask. Default: trade prices, only while the stream is live.
        With max_age: books received within max_age seconds, to value the wallet or convert a fee."""
        now=time.monotonic()
        with self.lock:
            if max_age is None:
                if not self.live(now):return {}
                limit=self.max_quiet
            else:
                if not self.connected:return {}
                limit=max_age
            return {s:{'bidPrice':b['bids'][0][0],'askPrice':b['asks'][0][0]} for s,(t,b) in self.books.items() if now-t<=limit and b['bids'] and b['asks']}
