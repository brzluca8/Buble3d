"""Offline regression tests for the V3.3 fixes."""

import gzip
import io
import json
import sqlite3
import time
import unittest
from decimal import Decimal as D
from unittest.mock import Mock, patch

import bot
from test_bnb import sample
from test_diagnostic import EndSingleIteration


def market():
    """BTC/ETH/EUR with Binance-like lot steps."""
    m, t = {}, {}
    for sym, base, quote, px, step, minimum, notional in [
        ('BTCEUR', 'BTC', 'EUR', '90000', '0.00001', '0.00001', '5'),
        ('ETHEUR', 'ETH', 'EUR', '3000', '0.0001', '0.0001', '5'),
        ('ETHBTC', 'ETH', 'BTC', '0.03333', '0.0001', '0.0001', '0.0001'),
        ('EURUSDC', 'EUR', 'USDC', '1.05', '0.1', '0.1', '5'),
    ]:
        for src, dst in ((base, quote), (quote, base)):
            m[src, dst] = (sym, src == quote, D(step), D(minimum), D('9000000'), D(notional),
                           D(0), D('0.00000001'), D('0.00000001'))
        t[sym] = {'bidPrice': px, 'askPrice': px}
    return m, t


class Engine(unittest.TestCase):
    def setUp(self):
        self.m, self.t = market()
        self.con = sqlite3.connect(':memory:')
        self.addCleanup(self.con.close)
        self.con.executescript('CREATE TABLE state(k TEXT PRIMARY KEY,v TEXT);'
                               'CREATE TABLE events(id INTEGER PRIMARY KEY,ts REAL,kind TEXT,detail TEXT);'
                               'CREATE TABLE equity(ts REAL,value REAL);')
        self.state = {'config': bot.C, 'start': time.time(), 'wallet': {'EUR': '1000'}, 'pending': None,
                      'trades': 0, 'status': 'starting', 'scans': 0, 'best_bps': None,
                      'verified_start': True, 'fee_identity': 'offline'}
        self.reader = Mock(identity='offline')
        self.reader.refresh.side_effect = lambda symbols: {s: sample(s, enabled=False) for s in symbols}
        self.feed = Mock(symbols={e[0] for e in self.m.values()})
        self.feed.tickers.return_value = self.t

    def run_once(self, **extra):
        bot.save(self.con, self.state)
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=self.reader), \
             patch.object(bot, 'markets', return_value=self.m), patch.object(bot, 'FEED', self.feed), \
             patch.object(bot, 'FEE_TABLE', extra.pop('table', {})), patch.object(bot, 'FEE_POLICIES', {}), \
             patch.object(bot, 'FEE_EXPIRES', extra.pop('expires', 0)), \
             patch.object(bot.time, 'sleep', side_effect=EndSingleIteration), self.assertRaises(EndSingleIteration):
            bot.run()
        return bot.load(self.con)

    def errors(self):
        return [json.loads(d)['message'] for (d,) in self.con.execute("SELECT detail FROM events WHERE kind='error'")]

    def test_dust_above_min_notional_before_rounding_does_not_block_scanning(self):
        # 0.0000559 BTC is 5.03 EUR, but the step-floored 0.00005 BTC is only 4.50 EUR.
        self.state.update(wallet={'EUR': '995', 'BTC': '0.0000559'}, residuals={'BTC': '0.0000559'})
        with patch.object(bot, 'simulate_ioc') as ioc:
            state = self.run_once()
        ioc.assert_not_called()
        self.assertEqual(self.errors(), [])
        self.assertEqual(state['scans'], 1)
        self.assertEqual(state['residuals'], {'BTC': '0.0000559'})

    def test_missed_residual_exit_is_retried_without_error_backoff(self):
        self.state.update(wallet={'EUR': '910', 'BTC': '0.001'}, residuals={'BTC': '0.001'})
        with patch.object(bot, 'simulate_ioc', return_value=(None, D('90000'), {'lastUpdateId': 9})):
            state = self.run_once()
        self.assertEqual(self.errors(), [])
        self.assertEqual(state['scans'], 1)
        self.assertEqual(state['wallet']['BTC'], '0.001')

    def test_fee_refresh_waits_while_cycle_is_open_and_fees_are_valid(self):
        self.state['pending'] = {'path': ['EUR', 'BTC', 'ETH', 'EUR'], 'i': 1, 'amount': '0.001', 'cycle': 1,
                                 'eur_before': '1000', 'bnb_before': '0', 'signal_time': time.time()}
        table = {sym: sample(sym, enabled=False) for sym in self.t}
        with patch.object(bot, 'execute') as execute:
            self.run_once(table=table, expires=time.monotonic() + 30)
        self.reader.refresh.assert_not_called()
        execute.assert_called_once()

    def test_expired_fees_are_refreshed_even_with_open_cycle(self):
        self.state['pending'] = {'path': ['EUR', 'BTC', 'ETH', 'EUR'], 'i': 1, 'amount': '0.001', 'cycle': 1,
                                 'eur_before': '1000', 'bnb_before': '0', 'signal_time': time.time()}
        with patch.object(bot, 'execute'):
            self.run_once()
        self.reader.refresh.assert_called_once()

    def test_stale_candidate_book_skips_route_without_global_backoff(self):
        with patch.object(bot, 'rough', return_value=D('1.01')), \
             patch.object(bot, 'snapshot', side_effect=RuntimeError('stale or unsynchronized depth')):
            state = self.run_once()
        self.assertEqual(self.errors(), [])
        self.assertEqual((state['scans'], state['pending']), (1, None))


class Filters(unittest.TestCase):
    def setUp(self):
        self.m, _ = market()

    def test_sell_checks_floored_quantity(self):
        edge = self.m['BTC', 'EUR']
        self.assertFalse(bot.can_exit(D('0.0000559'), edge, D('90000')))
        self.assertTrue(bot.can_exit(D('0.0000612'), edge, D('90000')))

    def test_buy_checks_quote_spent_against_min_notional(self):
        # USDC -> EUR buys EUR on EURUSDC; the notional is measured in USDC.
        edge = self.m['USDC', 'EUR']
        self.assertTrue(edge[1])
        # 5.2 USDC buys 4.9 EUR for ~5.146 USDC >= 5. V3.2 compared 4.95 EUR with 5 and skipped it.
        self.assertTrue(bot.can_exit(D('5.2'), edge, D('1.05')))
        # 5.0 USDC buys only 4.7 EUR for ~4.94 USDC < 5.
        self.assertFalse(bot.can_exit(D('5.0'), edge, D('1.05')))


class Rest(unittest.TestCase):
    def test_exchange_info_accepts_gzip(self):
        body = gzip.compress(json.dumps({'symbols': []}).encode())
        response = Mock(headers={'Content-Encoding': 'gzip'}, read=Mock(return_value=body))
        response.__enter__ = Mock(return_value=response)
        response.__exit__ = Mock(return_value=False)
        with patch.object(bot.urllib.request, 'urlopen', return_value=response) as opener:
            self.assertEqual(bot.get('exchangeInfo'), {'symbols': []})
        self.assertEqual(opener.call_args.args[0].get_header('Accept-encoding'), 'gzip')

    def test_plain_json_still_works(self):
        response = Mock(headers={}, read=Mock(return_value=b'{"serverTime": 1}'))
        response.__enter__ = Mock(return_value=response)
        response.__exit__ = Mock(return_value=False)
        with patch.object(bot.urllib.request, 'urlopen', return_value=response):
            self.assertEqual(bot.get('time'), {'serverTime': 1})


if __name__ == '__main__':
    unittest.main()
