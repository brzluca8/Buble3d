"""Offline Binance fee and paper-wallet integration tests."""

import json
import sqlite3
import time
import unittest
from decimal import Decimal as D
from unittest.mock import Mock, patch

import bot
from fees import FeeError, Reader, bnb_multiplier, rates
from settlement import FeePolicy, MissingQuote, balance, bnb_per_unit, book_fill, charge
from test_diagnostic import EndSingleIteration
from test_fees import payload


def sample(symbol, enabled=True):
    data = payload()
    data['symbol'] = symbol
    data['standardCommission'] = dict(taker='0.001', buyer='0', seller='0')
    data['specialCommission'] = dict(taker='0', buyer='0', seller='0')
    data['taxCommission'] = dict(taker='0', buyer='0', seller='0')
    data['discount'] = dict(enabledForAccount=enabled, enabledForSymbol=True, discountAsset='BNB', discount='0.75')
    return data


class BNB(unittest.TestCase):
    def setUp(self):
        self.m = {}
        self.t = {}
        for a, b, px in [('BTC','EUR','50000'), ('ETH','EUR','2500'), ('ETH','BTC','0.05'),
                         ('BNB','BTC','0.01'), ('BNB','EUR','500')]:
            sym = a+b
            for src, dst in ((a,b),(b,a)):
                self.m[src,dst] = (sym, src == b, D('0.00000001'), D('0.00000001'),
                                   D('10000000'), D('0.00000001'), D(0), D('0.00000001'), D('0.00000001'))
            self.t[sym] = dict(bidPrice=px, askPrice=px)
        self.policy = FeePolicy(D('.001'), D('.00075'))
        table = {symbol: sample(symbol) for symbol in self.t}
        for name, value in [('FEE_TABLE', table), ('FEE_EXPIRES', time.monotonic()+300),
                            ('FEE_POLICIES', {}), ('FEED', Mock()),
                            # V4 compares finishing with exiting before leg 2; test_v4 covers that step.
                            ('exit_is_better', Mock(return_value=False))]:
            p = patch.object(bot, name, value)
            p.start()
            self.addCleanup(p.stop)
        bot.FEED.tickers.return_value = self.t

    def sell(self, reserve, received='100', policy=None, tickers=None):
        wallet = {'BNB': reserve, 'ETH':'1'}
        used = D('.04')
        result = charge(wallet, 'ETH', 'EUR', used, D(received), self.m['ETH','EUR'],
                        policy or self.policy, self.m, self.t if tickers is None else tickers)
        book_fill(wallet, 'ETH', 'EUR', used, result)
        return wallet, result

    def test_api_accepts_authenticated_enabled_settings(self):
        reader = Reader.__new__(Reader)
        data = sample('ETHEUR')
        with patch.object(reader, 'request', side_effect=[
            {'serverTime':1710000000000}, {'enableReading':True}, data
        ]):
            self.assertEqual(reader.refresh(['ETHEUR']), {'ETHEUR':data})

    def test_discount_only_multiplies_standard_and_preserves_side_components(self):
        data = sample('BTCEUR')
        data['discount']['discount'] = '0.8'
        data['standardCommission']['buyer'] = '0.0001'
        data['taxCommission']['buyer'] = '0.0002'
        data['specialCommission']['taker'] = '0.0003'
        factor = bnb_multiplier(data['discount'])
        self.assertEqual(rates(data, True, factor), D('0.00138'))
        self.assertEqual(rates(data, False, factor), D('0.0011'))
        self.assertEqual(rates(data, True), D('0.0016'))

    def test_missing_or_unrecognized_discount_never_guessed(self):
        base = sample('ETHEUR')['discount']
        for field, value in [('discount','NaN'), ('discount','1.1'), ('discount','-0.1'),
                             ('discountAsset','ETH'), ('enabledForAccount','true')]:
            with self.subTest(field=field,value=value), self.assertRaises(FeeError):
                bnb_multiplier({**base, field:value})
        self.assertIsNone(bnb_multiplier({**base, 'enabledForSymbol':False}))

    def test_zero_and_insufficient_bnb_retain_full_fee_in_proceeds(self):
        for reserve in ('0','.00014999'):
            with self.subTest(reserve=reserve):
                wallet, fee = self.sell(reserve)
                self.assertEqual((fee.asset, fee.amount, fee.used_discount), ('EUR', D('.1'), False))
                self.assertEqual(balance(wallet,'EUR'), D('99.9'))
                self.assertEqual(balance(wallet,'BNB'), D(reserve))

    def test_exact_balance_suffices_only_one_debit(self):
        wallet, fee = self.sell('.00015')
        self.assertEqual((fee.asset, fee.amount, fee.used_discount), ('BNB', D('.00015'), True))
        self.assertEqual(balance(wallet,'BNB'), 0)
        self.assertEqual(balance(wallet,'EUR'), 100)

    def test_disabled_pair_never_spends_bnb(self):
        wallet, fee = self.sell('1', policy=FeePolicy(D('.001'),None), tickers={})
        self.assertEqual((fee.asset, balance(wallet,'BNB')), ('EUR', 1))

    def test_missing_bnb_prices_wait_only_when_conversion_is_needed(self):
        with self.assertRaises(MissingQuote):
            self.sell('1', tickers={})
        wallet, _ = self.sell('0', tickers={})
        self.assertEqual(balance(wallet,'EUR'), D('99.9'))
        self.assertEqual(bnb_per_unit('EUR', self.m, {'BNBEUR':self.t['BNBEUR']}), D('.002'))

    def test_preexisting_bnb_and_newly_bought_bnb(self):
        for start, expected in [('0', '.1998'), ('.01','.19985')]:
            wallet = {'EUR':'100','BNB':start}
            fee = charge(wallet, 'EUR','BNB',D('100'),D('.2'),self.m['EUR','BNB'],self.policy,self.m,{})
            book_fill(wallet,'EUR','BNB',D('100'),fee)
            self.assertEqual(fee.received, D(expected))
            self.assertEqual(balance(wallet,'BNB'), D(start)+D(expected))
            self.assertEqual(balance(wallet,'EUR'), 0)

    def test_bnb_spent_in_order_cannot_pay_commission_twice(self):
        wallet = {'BNB':'.2'}
        fee = charge(wallet, 'BNB','EUR', D('.2'), D('100'), self.m['BNB','EUR'],self.policy,self.m,self.t)
        book_fill(wallet,'BNB','EUR',D('.2'),fee)
        self.assertEqual((balance(wallet,'BNB'),balance(wallet,'EUR'),fee.asset),(0,D('99.9'),'EUR'))

    def test_projected_edge_accounts_for_external_bnb_without_touching_wallet(self):
        wallet = {'EUR':'1000','BNB':'0.01'}
        path = ('EUR','BTC','ETH','EUR')
        end = bot.projected_end(path,self.m,self.t,wallet,D('100'))
        self.assertEqual(end, D('99.775'))
        self.assertEqual(wallet, {'EUR':'1000','BNB':'0.01'})
        self.assertLess(bot.rough(path,self.m,self.t,wallet,D('100')),1)
        self.assertIsNone(bot.projected_end(path,self.m,{'BTCEUR':self.t['BTCEUR']},wallet,D('100')))

    def test_three_executions_persist_actual_debits_and_net_result(self):
        con = sqlite3.connect(':memory:')
        self.addCleanup(con.close)
        con.executescript('CREATE TABLE state(k TEXT PRIMARY KEY,v TEXT);CREATE TABLE events(id INTEGER PRIMARY KEY,ts REAL,kind TEXT,detail TEXT);')
        s = {'wallet':{'EUR':'1000','BNB':'.01'}, 'trades':0,
             'pending':{'i':0,'path':['EUR','BTC','ETH','EUR'],'amount':'100','cycle':1,
                        'eur_before':'1000','bnb_before':'.01'}, 'residuals':{'BNB':'.01'}}
        fills = [((D('100'),D('.002')), D('50000'), {'lastUpdateId':1}),
                 ((D('.002'),D('.04')), D('.05'), {'lastUpdateId':2}),
                 ((D('.04'),D('100')), D('2500'), {'lastUpdateId':3})]
        with patch.object(bot, 'simulate_ioc', side_effect=fills):
            for _ in fills:
                bot.execute(con, s, self.m)
        persisted = bot.load(con)
        self.assertEqual(persisted['trades'], 1)
        self.assertIsNone(persisted['pending'])
        self.assertEqual(balance(persisted['wallet'],'EUR'), 1000)
        self.assertEqual(balance(persisted['wallet'],'BNB'), D('.00955'))
        self.assertEqual(D(persisted['residuals']['BNB']), D('.00955'))
        events = [json.loads(row[0]) for row in con.execute('SELECT detail FROM events ORDER BY id')]
        self.assertEqual([e['commission_asset'] for e in events], ['BNB']*3)
        self.assertEqual(sum(D(e['commission_amount']) for e in events), D('.00045'))
        self.assertEqual(D(events[-1]['cycle_net_eur_after_bnb']), D('-.225'))

    def test_portfolio_valuation_does_not_spend_actual_wallet(self):
        state = {'wallet':{'EUR':'1000','BNB':'.2','ETH':'.04'}}
        value = bot.mark(state,self.m,self.t)
        self.assertEqual(value, D('1199.825075'))
        self.assertEqual(state['wallet'], {'EUR':'1000','BNB':'.2','ETH':'.04'})

    def test_partial_unwind_charges_bnb_and_preserves_leftover(self):
        con = sqlite3.connect(':memory:')
        self.addCleanup(con.close)
        con.executescript('CREATE TABLE state(k TEXT PRIMARY KEY,v TEXT);CREATE TABLE events(id INTEGER PRIMARY KEY,ts REAL,kind TEXT,detail TEXT);')
        s = {'wallet':{'EUR':'900','ETH':'.04','BNB':'.003'}, 'trades':0,
             'pending':{'i':1, 'path':['EUR','ETH','BTC','EUR'], 'amount':'.04', 'cycle':2,
                        'eur_before':'1000', 'bnb_before':'.003'}}
        fills = [(None, D('.05'), {'lastUpdateId':1}),
                 ((D('.02'), D('50')), D('2500'), {'lastUpdateId':2})]
        with patch.object(bot, 'simulate_ioc', side_effect=fills):
            bot.execute(con, s, self.m)
        self.assertIsNone(s['pending'])
        self.assertEqual(balance(s['wallet'],'BNB'), D('.002925'))
        self.assertEqual(balance(s['wallet'],'EUR'), D('950'))
        self.assertEqual(D(s['residuals']['ETH']), D('.02'))
        audit = json.loads(con.execute("SELECT detail FROM events WHERE kind='unwind'").fetchone()[0])
        self.assertEqual((audit['commission_asset'], D(audit['commission_amount'])), ('BNB',D('.000075')))

    def test_residual_sale_in_running_engine_charges_bnb_once(self):
        import tempfile
        from pathlib import Path
        with tempfile.TemporaryDirectory() as folder, patch.object(bot, 'DB', Path(folder)/'test.sqlite'):
            con = bot.connect()
            try:
                state = bot.init(con)
                state.update(wallet={'EUR':'950','ETH':'.02','BNB':'.003'}, residuals={'ETH':'.02'})
                bot.save(con, state)
                reader = Mock(identity='offline')
                reader.refresh.return_value = {symbol: sample(symbol) for symbol in self.t}
                bot.FEED.symbols = set(self.t)
                with patch.object(bot, 'Reader', return_value=reader), patch.object(bot, 'markets', return_value=self.m), \
                     patch.object(bot, 'connect', return_value=con), patch.object(bot.time,'sleep',side_effect=EndSingleIteration), \
                     patch.object(bot, 'simulate_ioc', return_value=((D('.02'),D('50')), D('2500'), {'lastUpdateId':4})), \
                     self.assertRaises(EndSingleIteration):
                    bot.run()
                state = bot.load(con)
                self.assertEqual((state['bnb_fee_pairs'], state['scans'], state['trades']), (5,1,0))
                self.assertEqual(balance(state['wallet'],'BNB'), D('.002925'))
                self.assertEqual(balance(state['wallet'],'EUR'), 1000)
                self.assertEqual(balance(state['wallet'],'ETH'), 0)
                row = con.execute("SELECT detail FROM events WHERE kind='residual_exit'").fetchone()
                self.assertEqual(json.loads(row[0])['commission_asset'], 'BNB')
            finally:
                con.close()

    def test_missing_public_fee_quote_preserves_pending_leg_and_wallet(self):
        state = {'wallet':{'EUR':'1000','BNB':'.003'},
                 'pending':{'i':0,'path':['EUR','ETH','BTC','EUR'],'amount':'100',
                            'cycle':1,'eur_before':'1000','bnb_before':'.003'}}
        before = json.dumps(state)
        bot.FEED.tickers.return_value = {}
        with patch.object(bot, 'simulate_ioc', return_value=((D(100),D('.04')), D(2500), {'lastUpdateId':1})), self.assertRaises(MissingQuote):
            bot.execute(None, state, self.m)
        self.assertEqual(json.dumps(state), before)


if __name__ == '__main__':
    unittest.main()
