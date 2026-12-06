"""Offline tests for V4: realistic strategy, opportunity journal and readiness checks."""

import collections
import json
import sqlite3
import threading
import time
import unittest
from decimal import Decimal as D
from unittest.mock import Mock, patch

import bot
import feed
from test_bnb import sample
from test_diagnostic import EndSingleIteration

PRICES = {'BTCEUR': '90000', 'ETHEUR': '3000', 'ETHBTC': '0.03333', 'BNBEUR': '600', 'BNBBTC': '0.0066667'}
FILTERS = {  # step, minQty, minNotional
    'BTCEUR': ('0.00001', '0.00001', '5'), 'ETHEUR': ('0.0001', '0.0001', '5'),
    'ETHBTC': ('0.0001', '0.0001', '0.0001'), 'BNBEUR': ('0.001', '0.001', '5'), 'BNBBTC': ('0.001', '0.001', '0.0001'),
}


def market():
    m = {}
    for sym, (step, minimum, notional) in FILTERS.items():
        base, quote = sym[:3], sym[3:]
        for src, dst in ((base, quote), (quote, base)):
            m[src, dst] = (sym, src == quote, D(step), D(minimum), D('9000000'), D(notional),
                           D(0), D('0.00000001'), D('0.00000001'))
    return m


class Books:
    """A fresh one-level book around each price, 1 bp each side, on every sample."""
    def __init__(self, prices=None):
        self.prices, self.uid, self.stale = dict(prices or PRICES), 0, set()

    def book(self, sym):
        px = D(self.prices[sym])
        return {'lastUpdateId': self.uid, 'bids': [[str(px * D('0.9999')), '1000']], 'asks': [[str(px * D('1.0001')), '1000']]}

    def sample(self, symbols, after=None):
        self.uid += 1
        return {s: self.book(s) for s in symbols}

    def tickers(self, max_age=None):
        # Books in self.stale are older than the trading limit but recent enough for valuation.
        return {s: {'bidPrice': self.book(s)['bids'][0][0], 'askPrice': self.book(s)['asks'][0][0]}
                for s in self.prices if max_age is not None or s not in self.stale}


class Base(unittest.TestCase):
    bnb = False

    def setUp(self):
        self.m = market()
        self.books = Books()
        self.con = sqlite3.connect(':memory:')
        self.addCleanup(self.con.close)
        self.con.executescript(bot.SCHEMA)
        for name, value in [('FEED', self.books), ('FEE_TABLE', {s: sample(s, enabled=self.bnb) for s in PRICES}),
                            ('FEE_POLICIES', {}), ('FEE_EXPIRES', time.monotonic() + 300), ('PROBE', None),
                            ('TOPUP_AFTER', 0)]:
            p = patch.object(bot, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = patch.object(bot.time, 'sleep')
        p.start()
        self.addCleanup(p.stop)

    def events(self, kind):
        return [json.loads(d) for (d,) in self.con.execute('SELECT detail FROM events WHERE kind=? ORDER BY id', (kind,))]


class Strategy(Base):
    def test_ladder_halves_down_to_the_minimum(self):
        self.assertEqual(bot.ladder(D('300')), [D('300.00'), D('150.00'), D('75.00'), D('37.50')])
        self.assertEqual(bot.ladder(D('40.555')), [D('40.55')])
        self.assertEqual(bot.ladder(D('20')), [])

    def test_lot_size_dust_is_valued_not_lost(self):
        path, wallet = ('EUR', 'BTC', 'ETH', 'EUR'), {'EUR': '1000'}
        books = self.books.sample(['BTCEUR', 'ETHBTC', 'ETHEUR'])
        with_dust = bot.projected_end(path, self.m, self.books.tickers(), wallet, D('100'), books)
        with patch.dict(bot.C, dust_value_fraction=0):
            without = bot.projected_end(path, self.m, self.books.tickers(), wallet, D('100'), books)
        self.assertGreater(with_dust - without, D('0.1'))  # about one ETH step and some BTC
        self.assertLess(with_dust - without, D('0.6'))

    def test_valuation_counts_amounts_below_the_exchange_minimum(self):
        value = bot.mark({'wallet': {'EUR': '1000', 'BTC': '0.00002'}}, self.m, self.books.tickers())
        self.assertAlmostEqual(float(value), 1000 + 0.00002 * 89991 * 0.999 * 0.9, places=4)

    def test_exit_beats_finishing_when_the_gap_has_closed(self):
        s = {'wallet': {'EUR': '700', 'BTC': '0.0033'},
             'pending': {'path': ['EUR', 'BTC', 'ETH', 'EUR'], 'i': 1, 'amount': '0.0033'}}
        self.assertTrue(bot.exit_is_better(s, self.m))
        self.books.prices['ETHBTC'] = str(D('0.03333') * D('0.994'))  # ETH 60 bps cheaper in BTC
        self.assertFalse(bot.exit_is_better(s, self.m))

    def test_open_cycle_exits_before_a_losing_second_leg(self):
        s = {'wallet': {'EUR': '700', 'BTC': '0.0033'}, 'status': 'running', 'trades': 0,
             'pending': {'path': ['EUR', 'BTC', 'ETH', 'EUR'], 'i': 1, 'amount': '0.0033', 'cycle': 5,
                         'eur_before': '1000', 'bnb_before': '0', 'tolerance_bps': '6'}}
        bot.execute(self.con, s, self.m)
        self.assertIsNone(s['pending'])
        [unwind] = self.events('unwind')
        self.assertEqual((unwind['reason'], unwind['cycle']), ('exit cheaper than finishing', 5))
        self.assertEqual(self.events('fill'), [])

    def test_first_leg_limit_is_anchored_to_the_signal_price(self):
        edge = self.m['EUR', 'BTC']
        filled, cap, _ = bot.simulate_ioc(D('100'), edge, band_bps='5', anchor='90000')
        self.assertEqual(cap, D('90045.0000'))
        self.assertIsNotNone(filled)
        missed, cap, _ = bot.simulate_ioc(D('100'), edge, band_bps='5', anchor='89950')
        self.assertIsNone(missed)  # the market moved more than the tolerance since the signal

    def test_cycle_result_includes_its_own_dust(self):
        s = {'wallet': {'EUR': '700', 'ETH': '0.10019'}, 'status': 'running', 'trades': 0,
             'pending': {'path': ['EUR', 'BTC', 'ETH', 'EUR'], 'i': 2, 'amount': '0.10019', 'cycle': 9,
                         'eur_before': '1000', 'bnb_before': '0'}}
        with patch.object(bot, 'simulate_ioc', return_value=((D('0.1001'), D('300')), D(0), {'lastUpdateId': 7})):
            bot.execute(self.con, s, self.m)
        [fill] = self.events('fill')
        dust = bot.dust_eur({}, {'ETH': '0.00009'}, self.m, self.books.tickers())
        self.assertEqual(D(fill['cycle_dust_eur']), dust.quantize(bot.EIGHT))
        self.assertEqual(D(fill['cycle_net_eur_with_dust']), (D(fill['cycle_net_eur_after_bnb']) + dust).quantize(bot.EIGHT))

    def test_latency_uses_the_slower_of_minimum_and_measurement(self):
        self.assertEqual(bot.latency(), .25)
        with patch.object(bot, 'PROBE', Mock(value=Mock(return_value=.4))):
            self.assertEqual(bot.latency(), .4)
        with patch.object(bot, 'PROBE', Mock(value=Mock(return_value=.1))):
            self.assertEqual(bot.latency(), .25)

    def test_probe_reports_75th_percentile(self):
        probe = bot.LatencyProbe.__new__(bot.LatencyProbe)
        probe.samples, probe.lock = collections.deque([.3, .1], maxlen=20), threading.Lock()
        self.assertIsNone(probe.value())
        probe.samples.extend([.4, .2])
        self.assertEqual(probe.value(), .4)


class Reserve(Base):
    bnb = True

    def test_buys_reserve_once_when_bnb_rate_is_enabled(self):
        s = {'wallet': {'EUR': '1000'}, 'bnb_fee_pairs': 5}
        self.assertTrue(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))
        self.assertGreater(D(s['wallet']['BNB']), D('0.048'))
        self.assertLess(D(s['wallet']['EUR']), D('971'))
        self.assertEqual(len(self.events('bnb_topup')), 1)
        self.assertFalse(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))

    def test_no_reserve_without_bnb_rate(self):
        s = {'wallet': {'EUR': '1000'}, 'bnb_fee_pairs': 0}
        self.assertFalse(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))
        self.assertEqual(s['wallet'], {'EUR': '1000'})

    def test_failed_top_up_waits_a_minute(self):
        s = {'wallet': {'EUR': '1000'}, 'bnb_fee_pairs': 5}
        with patch.object(bot, 'simulate_ioc', return_value=(None, D(0), {'lastUpdateId': 1})) as ioc:
            self.assertFalse(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))
            self.assertFalse(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))
        self.assertEqual(ioc.call_count, 1)


class Signals(Base):
    def test_signal_records_size_tolerance_anchor_and_cycle(self):
        state = {'config': bot.C, 'start': time.time(), 'wallet': {'EUR': '1000'}, 'pending': None, 'trades': 0,
                 'status': 'starting', 'scans': 0, 'best_bps': None, 'verified_start': True, 'fee_identity': 'offline'}
        bot.save(self.con, state)
        reader = Mock(identity='offline')
        reader.refresh.side_effect = lambda symbols: {s: sample(s, enabled=False) for s in symbols}
        self.books.symbols = set(PRICES)
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=reader), \
             patch.object(bot, 'markets', return_value=self.m), patch.object(bot, 'FEE_EXPIRES', 0), \
             patch.object(bot, 'rough', return_value=D('1.01')), \
             patch.object(bot, 'projected_end', side_effect=lambda p, m, t, w, size, books=None: size * D('1.002')), \
             patch.object(bot.time, 'sleep', side_effect=EndSingleIteration), self.assertRaises(EndSingleIteration):
            bot.run()
        state = bot.load(self.con)
        [signal] = self.events('signal')
        pending = state['pending']
        self.assertEqual((D(pending['amount']), D(signal['amount']), signal['cycle']), (300, 300, pending['cycle']))
        self.assertAlmostEqual(float(pending['tolerance_bps']), 20 / 3, places=6)
        first = pending['path'][:2]
        sym = self.m[tuple(first)][0]
        self.assertEqual(pending['anchor'], self.books.book(sym)['asks' if self.m[tuple(first)][1] else 'bids'][0][0])


class Reuse(Base):
    def test_no_signal_on_a_book_already_traded(self):
        # A quiet pair keeps the book we just filled against; signalling on it again ends in an exit.
        state = {'config': bot.C, 'start': time.time(), 'wallet': {'EUR': '1000'}, 'pending': None, 'trades': 0,
                 'status': 'running', 'scans': 0, 'best_bps': None, 'verified_start': True, 'fee_identity': 'offline',
                 'used_books': {sym: 10**9 for sym in PRICES}}
        bot.save(self.con, state)
        reader = Mock(identity='offline')
        reader.refresh.side_effect = lambda symbols: {s: sample(s, enabled=False) for s in symbols}
        self.books.symbols = set(PRICES)
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=reader), \
             patch.object(bot, 'markets', return_value=self.m), patch.object(bot, 'FEE_EXPIRES', 0), \
             patch.object(bot, 'rough', return_value=D('1.01')), \
             patch.object(bot, 'projected_end', side_effect=lambda p, m, t, w, size, books=None: size * D('1.002')), \
             patch.object(bot.time, 'sleep', side_effect=EndSingleIteration), self.assertRaises(EndSingleIteration):
            bot.run()
        self.assertEqual(self.events('signal'), [])
        self.assertIsNone(bot.load(self.con)['pending'])


class QuietBooks(Base):
    bnb = True

    def test_quiet_bnb_books_do_not_stop_valuation_or_scanning(self):
        # Seen live: with the BNB reserve, every poll needed a BNBEUR quote younger than 0.75 s.
        self.books.stale = {'BNBEUR', 'BNBBTC'}
        state = {'config': bot.C, 'start': time.time(), 'wallet': {'EUR': '970', 'BNB': '0.07'}, 'pending': None,
                 'trades': 0, 'status': 'running', 'scans': 0, 'best_bps': None, 'verified_start': True,
                 'fee_identity': 'offline'}
        bot.save(self.con, state)
        reader = Mock(identity='offline')
        reader.refresh.side_effect = lambda symbols: {s: sample(s) for s in symbols}
        self.books.symbols = set(PRICES)
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=reader), \
             patch.object(bot, 'markets', return_value=self.m), patch.object(bot, 'FEE_EXPIRES', 0), \
             patch.object(bot.time, 'sleep', side_effect=EndSingleIteration), self.assertRaises(EndSingleIteration):
            bot.run()
        state = bot.load(self.con)
        self.assertEqual(self.events('error'), [])
        self.assertEqual(state['scans'], 1)
        self.assertIsNotNone(state['best_bps'])  # BTC/ETH routes priced, fee converted to BNB
        self.assertEqual(self.con.execute('SELECT count(*) FROM equity').fetchone()[0], 1)

    def test_routes_through_a_stale_book_are_not_priced(self):
        self.books.stale = {'BNBEUR'}
        fresh, reference = self.books.tickers(), self.books.tickers(max_age=60)
        wallet = {'EUR': '970', 'BNB': '0.07'}
        self.assertEqual(bot.rough(('EUR', 'BTC', 'BNB', 'EUR'), self.m, fresh, wallet, D('100'), reference), 0)
        self.assertGreater(bot.rough(('EUR', 'BTC', 'ETH', 'EUR'), self.m, fresh, wallet, D('100'), reference), 0)


class QuietPairs(unittest.TestCase):
    """Binance pushes a book only when it changes: silence of one pair is not staleness."""

    def feed(self, books, last, connected=True):
        f = feed.Feed.__new__(feed.Feed)
        f.lock, f.max_age, f.max_quiet = threading.Lock(), 0.75, 30
        f.connected, f.last = connected, last
        f.books = {sym: (t, {'lastUpdateId': i, 'bids': [['1', '1']], 'asks': [['2', '1']]})
                   for i, (sym, t) in enumerate(books.items())}
        return f

    def at(self, now):
        return patch.object(feed.time, 'monotonic', return_value=now)

    def test_quiet_pair_is_current_while_the_stream_is_live(self):
        f = self.feed({'BNBEUR': 100.0, 'BTCEUR': 109.9}, last=109.95)
        with self.at(110.0):
            self.assertEqual(set(f.sample(['BNBEUR', 'BTCEUR'])), {'BNBEUR', 'BTCEUR'})
            self.assertEqual(set(f.tickers()), {'BNBEUR', 'BTCEUR'})

    def test_silent_stream_gives_no_trade_prices(self):
        f = self.feed({'BNBEUR': 100.0, 'BTCEUR': 109.0}, last=109.0)
        with self.at(110.0):
            with self.assertRaisesRegex(RuntimeError, 'stream silent'):
                f.sample(['BTCEUR'])
            self.assertEqual(f.tickers(), {})
            self.assertEqual(set(f.tickers(max_age=60)), {'BNBEUR', 'BTCEUR'})

    def test_pair_silent_beyond_the_limit_is_refused(self):
        f = self.feed({'BNBEUR': 100.0, 'BTCEUR': 140.0}, last=140.0)
        with self.at(140.1):
            with self.assertRaisesRegex(RuntimeError, 'silent too long'):
                f.sample(['BNBEUR', 'BTCEUR'])
            self.assertEqual(set(f.tickers()), {'BTCEUR'})

    def test_post_latency_book_needs_a_push_period_of_stream_after_arrival(self):
        f = self.feed({'BNBEUR': 100.0, 'BTCEUR': 110.02}, last=110.05)
        with self.at(110.06):
            self.assertIn('BTCEUR', f.sample(['BTCEUR'], after=110.0))  # changed after the arrival
            with self.assertRaisesRegex(RuntimeError, 'post-latency'):
                f.sample(['BNBEUR'], after=110.0)  # a change before 110.0 might still be in flight
        f.last = 110.12
        with self.at(110.13):
            self.assertIn('BNBEUR', f.sample(['BNBEUR'], after=110.0))  # unchanged: the same book

    def test_disconnected_stream_gives_nothing(self):
        f = self.feed({'BTCEUR': 110.0}, last=110.0, connected=False)
        with self.at(110.1):
            with self.assertRaisesRegex(RuntimeError, 'disconnected'):
                f.sample(['BTCEUR'])
            self.assertEqual((f.tickers(), f.tickers(max_age=60)), ({}, {}))


class Deferrals(Base):
    bnb = True

    def state(self, **extra):
        s = {'config': bot.C, 'start': time.time(), 'wallet': {'EUR': '1000'}, 'pending': None, 'trades': 0,
             'status': 'running', 'scans': 0, 'best_bps': None, 'verified_start': True, 'fee_identity': 'offline'}
        s.update(extra)
        return s

    def run_bot(self, state, sleep=EndSingleIteration):
        bot.save(self.con, state)
        reader = Mock(identity='offline')
        reader.refresh.side_effect = lambda symbols: {s: sample(s, enabled=self.bnb) for s in symbols}
        self.books.symbols = set(PRICES)
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=reader), \
             patch.object(bot, 'markets', return_value=self.m), patch.object(bot, 'FEE_EXPIRES', 0), \
             patch.object(bot.time, 'sleep', side_effect=sleep), self.assertRaises(EndSingleIteration):
            bot.run()
        return bot.load(self.con)

    def test_top_up_without_a_usable_book_retries_soon_without_an_error(self):
        s = {'wallet': {'EUR': '1000'}, 'bnb_fee_pairs': 5}
        with patch.object(bot, 'simulate_ioc', side_effect=RuntimeError('no post-latency depth')) as ioc:
            self.assertFalse(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))
            self.assertFalse(bot.top_up_bnb(self.con, s, self.m, self.books.tickers()))
        self.assertEqual(ioc.call_count, 1)
        self.assertLessEqual(bot.TOPUP_AFTER - time.monotonic(), 5)

    def test_residual_exit_without_a_usable_book_does_not_stop_scanning(self):
        state = self.state(wallet={'EUR': '910', 'BTC': '0.001', 'BNB': '0.05'}, residuals={'BTC': '0.001'})
        with patch.object(bot, 'simulate_ioc', side_effect=RuntimeError('no post-latency depth')):
            state = self.run_bot(state)
        self.assertEqual(self.events('error'), [])
        self.assertEqual((state['scans'], state['wallet']['BTC']), (1, '0.001'))

    def test_open_cycle_retries_every_second_after_data_errors(self):
        pending = {'path': ['EUR', 'BTC', 'ETH', 'EUR'], 'i': 1, 'amount': '0.003', 'cycle': 1,
                   'eur_before': '1000', 'bnb_before': '0', 'signal_time': time.time()}
        sleeps = []

        def sleep(seconds):
            sleeps.append(seconds)
            if len(sleeps) == 4:
                raise EndSingleIteration

        with patch.object(bot, 'execute', side_effect=RuntimeError('stream silent')):
            self.run_bot(self.state(wallet={'EUR': '730', 'BTC': '0.003'}, pending=pending), sleep)
        self.assertEqual(sleeps, [1, 1, 1, 1])  # not 1, 2, 4, 8 while holding coin


class JournalTests(unittest.TestCase):
    def setUp(self):
        self.con = sqlite3.connect(':memory:')
        self.addCleanup(self.con.close)
        self.journal = bot.Journal(self.con)
        self.route = ('EUR', 'BTC', 'ETH', 'EUR')

    def rows(self):
        return self.con.execute('SELECT route,start,end,scans,max_top_bps,max_book_bps,book_amount_eur,signaled FROM opportunities').fetchall()

    def test_buckets(self):
        self.assertEqual((bot.bucket(-35), bot.bucket(20), bot.bucket(60)), ('<-30', '<25', '>=50'))

    def test_episode_opens_and_closes_after_grace(self):
        ranked = [(D('1.002'), self.route), (D('0.999'), ('EUR', 'ETH', 'BTC', 'EUR'))]
        self.journal.observe(ranked, 1000.0)
        self.journal.book(self.route, D('16.5'), D('150'))
        self.journal.signaled(self.route)
        self.journal.observe([(D('1.003'), self.route)], 1000.4)
        self.journal.observe([], 1000.9)
        self.assertEqual(self.rows(), [])  # still inside the grace period
        self.journal.observe([], 1001.5)
        [row] = self.rows()
        self.assertEqual(row[0], 'EUR>BTC>ETH>EUR')
        self.assertEqual(row[1:4], (1000.0, 1000.4, 2))
        self.assertAlmostEqual(row[4], 30.0)
        self.assertEqual(row[5:], (16.5, 150.0, 1))

    def test_histogram_merges_across_flushes_and_restarts(self):
        self.journal.observe([(D('1.002'), self.route)], 3600.0)
        self.journal.observe([], 3630.0)
        self.journal.flush()
        again = bot.Journal(self.con)
        again.observe([(D('0.996'), self.route)], 3700.0)
        again.flush()
        scans, buckets, minutes = self.con.execute('SELECT scans,buckets,minutes FROM scan_stats WHERE hour=1').fetchone()
        self.assertEqual(scans, 3)
        self.assertEqual(json.loads(buckets), {'<25': 1, '<-30': 1})
        self.assertEqual(json.loads(minutes), [60, 61])


class Ending(Base):
    def test_finished_test_writes_open_episodes_and_histogram(self):
        state = {'config': bot.C, 'start': time.time() - 31 * 86400, 'wallet': {'EUR': '1000'}, 'pending': None, 'trades': 0,
                 'status': 'running', 'scans': 0, 'best_bps': None, 'verified_start': True, 'fee_identity': 'offline'}
        bot.save(self.con, state)
        reader = Mock(identity='offline')
        reader.refresh.side_effect = lambda symbols: {s: sample(s, enabled=False) for s in symbols}
        self.books.symbols = set(PRICES)
        observed = []
        original = bot.Journal.observe

        def observe(journal, ranked, now):
            observed.append(now)
            original(journal, [(D('1.002'), ('EUR', 'BTC', 'ETH', 'EUR'))], now)
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=reader), \
             patch.object(bot, 'markets', return_value=self.m), patch.object(bot, 'FEE_EXPIRES', 0), \
             patch.object(bot.Journal, 'observe', observe):
            bot.run()
        self.assertEqual(bot.load(self.con)['status'], 'finished')
        self.assertEqual(observed, [])  # the period was over before the first scan
        self.assertEqual(self.con.execute('SELECT count(*) FROM opportunities').fetchone()[0], 0)


class Readiness(unittest.TestCase):
    def setUp(self):
        self.con = sqlite3.connect(':memory:')
        self.addCleanup(self.con.close)
        self.con.executescript(bot.SCHEMA)
        self.now = 10_000_000.0

    def event(self, kind, **detail):
        with self.con:
            self.con.execute('INSERT INTO events(ts,kind,detail) VALUES (?,?,?)', (self.now, kind, json.dumps(detail)))

    def minutes(self, count):
        with self.con:
            self.con.execute('INSERT INTO scan_stats VALUES (?,?,?,?)', (1, count, '{}', json.dumps(list(range(count)))))

    def checks(self, result):
        return {c['name']: c['ok'] for c in result['checks']}

    def test_short_weak_test_is_not_ready(self):
        self.minutes(2600)
        self.event('signal', cycle=1, estimated_net_eur='1.0')
        self.event('fill', cycle=1, leg=2, cycle_net_eur_after_bnb='0.7', cycle_net_eur_with_dust='0.8')
        self.event('signal', cycle=2, estimated_net_eur='0.5')
        self.event('unwind', cycle=2, cycle_net_eur_after_bnb='-0.3')
        self.event('cancel', reason='first leg unavailable')
        s = {'verified_start': True, 'start': self.now - 2 * 86400, 'equity_last': 1000.5, 'max_drawdown_pct': .4}
        result = bot.summary(self.con, s, self.now)
        self.assertEqual((result['cycles'], result['emergency_exits'], result['cancelled_signals']), (2, 1, 1))
        self.assertAlmostEqual(result['realized_eur'], .5)
        self.assertAlmostEqual(result['estimated_eur'], 1.5)
        self.assertAlmostEqual(result['coverage'], 2600 / 2880)
        checks = self.checks(result)
        self.assertFalse(checks['Testul a durat toată perioada'])
        self.assertTrue(checks['Botul a scanat cel puțin 90% din timp'])
        self.assertFalse(checks['Ciclurile au adus cel puțin jumătate din estimare'])
        self.assertFalse(checks['Ieșiri de urgență în cel mult 20% din cicluri'])
        self.assertTrue(checks['Scăderea maximă de cel mult 2%'])
        self.assertFalse(result['ready'])

    def test_full_profitable_test_is_ready(self):
        self.minutes(int(30 * 1440 * .95))
        for cycle in range(30):
            self.event('signal', cycle=cycle, estimated_net_eur='1.0')
            self.event('fill', cycle=cycle, leg=2, cycle_net_eur_after_bnb='0.8')
        s = {'verified_start': True, 'start': self.now - 31 * 86400, 'equity_last': 1010.0, 'max_drawdown_pct': 1.0}
        result = bot.summary(self.con, s, self.now)
        self.assertEqual(result['elapsed_days'], 30)
        self.assertTrue(result['ready'], result['checks'])


class Traffic(unittest.TestCase):
    def test_feed_counts_received_text(self):
        f = feed.Feed.__new__(feed.Feed)
        f.books, f.lock, f.received, f.messages = {}, threading.Lock(), 0, 0
        raw = json.dumps({'stream': 'btceur@depth20@100ms', 'data': {'lastUpdateId': 5, 'bids': [['1', '1']], 'asks': [['2', '1']]}})
        f.handle(raw)
        self.assertEqual(f.stats(), (len(raw), 1))
        self.assertEqual(f.books['BTCEUR'][1]['lastUpdateId'], 5)

    def test_tick_stats_tracks_drawdown_and_rate(self):
        s = {}
        source = Mock(stats=Mock(return_value=(0, 0)))
        with patch.object(bot, 'FEED', source), patch.object(bot, 'PROBE', None), \
             patch.object(bot.time, 'time', side_effect=[100.0, 110.0]):
            bot.tick_stats(s, D('1010'))
            source.stats.return_value = (10 * 1024 * 50, 500)
            bot.tick_stats(s, D('999.9'))
        self.assertEqual(s['feed_kbps'], 50.0)
        self.assertAlmostEqual(s['max_drawdown_pct'], (1010 - 999.9) / 1010 * 100)
        self.assertEqual((s['equity_peak'], s['latency_ms']), (1010.0, 250))


if __name__ == '__main__':
    unittest.main()
