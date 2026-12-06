"""Offline regression tests for the V3 fee-check failure and Android update."""

import hashlib
import hmac
import io
import json
import os
import tempfile
import time
import unittest
import urllib.error
from decimal import Decimal
from pathlib import Path
from unittest.mock import Mock, patch
from urllib.parse import parse_qs, urlsplit

import bot
import fees
from test_fees import payload


def reader():
    with patch.dict(os.environ, {'BINANCE_READ_KEY': ' example-key ', 'BINANCE_READ_SECRET': ' example-secret '}):
        return fees.Reader()


def rejection(body, status=400, headers=None):
    return urllib.error.HTTPError(
        'https://api.binance.com/private?signature=do-not-log', status,
        'private response text', headers or {}, io.BytesIO(body),
    )


def quote(symbol):
    data = payload()
    data['symbol'] = symbol
    return data


class Diagnostics(unittest.TestCase):
    def test_errors_show_stage_symbol_and_code_only(self):
        client = reader()
        client.offset = 0
        error = rejection(b'{"code":-1022,"msg":"debug private-ip and do-not-log"}')
        with patch.object(fees.OPENER, 'open', side_effect=error):
            with self.assertRaises(fees.BinanceReadError) as caught:
                client.request(fees.COMMISSION, {'symbol': 'BTCEUR'}, signed=True)
        message = str(caught.exception)
        for expected in ('HTTP 400', 'comisioane Spot BTCEUR', 'cod -1022'):
            self.assertIn(expected, message)
        for private in ('private-ip', 'do-not-log', 'private response', 'example-key', 'example-secret', 'signature='):
            self.assertNotIn(private, message)

    def test_unknown_codes_and_non_json_responses(self):
        for body, expected in ((b'{"code":"-9876","msg":"secret"}', 'cod -9876'),
                               (b'{"code":"not-a-code"}', 'fără cod Binance'),
                               (b'<html>secret</html>', 'fără cod Binance')):
            with self.subTest(body=body):
                err = fees.http_error(rejection(body), 'permisiuni API')
                self.assertIn(expected, str(err))
                self.assertNotIn('secret', str(err))

    def test_read_only_transfer_and_payout_flags_are_rejected(self):
        fees.require_read_only({'enableReading': True, 'enableFixReadOnly': True, 'ipRestrict': True})
        for flag in ('permitsUniversalTransfer', 'agentPayout', 'enableWithdrawals'):
            with self.subTest(flag=flag), self.assertRaises(fees.FeeError):
                fees.require_read_only({'enableReading': True, flag: True})

    def test_cooldown(self):
        error = rejection(b'{}', status=429, headers={'Retry-After': '148'})
        self.assertEqual(fees.http_error(error, 'ceas').retry_after, 148)

    def test_paste_and_signed_request(self):
        client = reader()
        now = 1710000000000
        with patch.object(fees.OPENER, 'open', side_effect=[
            io.BytesIO(json.dumps({'serverTime': now}).encode()), io.BytesIO(b'{}')
        ]) as opener, patch.object(fees.time, 'monotonic', side_effect=[1000, 1000.2, 1000.5]):
            client.sync_clock()
            client.request(fees.PERMISSIONS, signed=True)
        public, signed = [call.args[0] for call in opener.call_args_list]
        self.assertIsNone(public.get_header('X-mbx-apikey'))
        self.assertEqual(signed.get_header('X-mbx-apikey'), 'example-key')
        self.assertEqual(signed.get_method(), 'GET')
        self.assertEqual(urlsplit(signed.full_url).netloc, 'api.binance.com')
        query, signature = urlsplit(signed.full_url).query.split('&signature=')
        expected = hmac.new(b'example-secret', query.encode(), hashlib.sha256).hexdigest()
        self.assertEqual(signature, expected)
        self.assertEqual(int(parse_qs(query)['timestamp'][0]), now + 400)

    def test_authenticator_code_is_not_an_api_credential(self):
        with patch.dict(os.environ, {'BINANCE_READ_KEY': '123456'}), self.assertRaises(fees.FeeError) as caught:
            fees.Reader()
        self.assertNotIn('123456', str(caught.exception))

    def test_clock_rejection_syncs_and_retries_once(self):
        client = reader()
        failure = fees.BinanceReadError('permisiuni API', 400, -1021)
        at_time = {'serverTime': 1710000000000}
        with patch.object(client, 'request', side_effect=[
            at_time, failure, at_time, {'enableReading': True}, quote('BTCEUR')
        ]) as req:
            self.assertIn('BTCEUR', client.refresh({'BTCEUR'}))
        self.assertEqual(sum(call.args[0] == fees.CLOCK for call in req.call_args_list), 2)
        with patch.object(client, 'request', side_effect=[at_time, failure, at_time, failure]) as req:
            with self.assertRaises(fees.BinanceReadError):
                client.refresh({'BTCEUR'})
        self.assertEqual(req.call_count, 4)

    def test_key_rejection_is_not_retried_as_clock_drift(self):
        client = reader()
        with patch.object(client, 'request', side_effect=[
            {'serverTime': 1710000000000}, fees.BinanceReadError('permisiuni API', 400, -2014)
        ]) as req, self.assertRaises(fees.BinanceReadError):
            client.refresh({'BTCEUR'})
        self.assertEqual(req.call_count, 2)


class EndSingleIteration(BaseException):
    """Stop the engine after its first simulated poll, even in the retry loop."""


class ExistingRun(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        with patch.object(bot, 'DB', Path(temp.name) / 'paper_v3.sqlite3'):
            self.con = bot.connect()
        self.addCleanup(self.con.close)
        self.state = bot.init(self.con)
        self.state['fee_identity'] = 'old-entry'
        bot.save(self.con, self.state, 'error', {'message': 'Binance read API HTTP 400'})
        self.api = Mock(identity='corrected-key')
        self.api.refresh.side_effect = lambda symbols: {symbol: quote(symbol) for symbol in symbols}
        model = {}
        for a, b in [('BTC', 'EUR'), ('ETH', 'EUR'), ('ETH', 'BTC')]:
            for base, dest in [(a, b), (b, a)]:
                model[base, dest] = (a+b, base == b, Decimal('.01'), Decimal('.01'),
                                     Decimal('1000000'), Decimal(1), Decimal(0), Decimal('.00001'))
        self.model = model

    def simulate(self, ending=EndSingleIteration):
        symbols = {edge[0] for edge in self.model.values()}
        feed = Mock(symbols=symbols)
        feed.tickers.return_value = {sym: {'bidPrice': '1', 'askPrice': '1.01'} for sym in symbols}
        with patch.object(bot, 'connect', return_value=self.con), patch.object(bot, 'Reader', return_value=self.api), \
             patch.object(bot, 'markets', return_value=self.model), patch.object(bot, 'FEED', feed), \
             patch.object(bot, 'FEE_TABLE', {}), patch.object(bot, 'FEE_EXPIRES', 0), \
             patch.object(bot.time, 'sleep', side_effect=EndSingleIteration), self.assertRaises(ending):
            bot.run()
        return bot.load(self.con)

    def test_v3_unverified_key_can_be_corrected_in_existing_database(self):
        state = self.simulate()
        self.assertEqual(state['fee_identity'], 'corrected-key')
        self.assertTrue(state['verified_start'] and state['fees_current'])
        self.assertEqual(state['wallet'], {'EUR': '1000'})
        self.assertEqual(state['scans'], 1)
        self.assertIsNotNone(self.con.execute("SELECT id FROM events WHERE kind='fee_snapshot'").fetchone())
        self.assertIsNotNone(self.con.execute("SELECT id FROM events WHERE kind='error'").fetchone())

    def test_api_failure_keeps_original_state_and_logs_the_code(self):
        self.api.refresh.side_effect = fees.BinanceReadError('permisiuni API', 400, -1022)
        with self.assertLogs(bot.LOG, level='WARNING'):
            state = self.simulate()
        self.assertFalse(state.get('verified_start'))
        self.assertFalse(state['fees_current'])
        self.assertEqual((state['scans'], state['trades'], state['wallet']), (0, 0, {'EUR': '1000'}))
        message = self.con.execute('SELECT detail FROM events ORDER BY id DESC LIMIT 1').fetchone()[0]
        self.assertIn('-1022', state['status'])
        self.assertIn('permisiuni API', json.loads(message)['message'])
        self.assertEqual(self.con.execute('SELECT count(*) FROM equity').fetchone()[0], 0)

    def test_verified_run_still_rejects_different_identity(self):
        self.state.update(verified_start=True, fees_verified_at=time.time(), scans=42)
        bot.save(self.con, self.state)
        state = self.simulate(SystemExit)
        self.assertEqual(state['fee_identity'], 'old-entry')
        self.assertEqual(state['scans'], 42)
        self.api.refresh.assert_not_called()

    def test_restart_keeps_existing_start_and_wallet(self):
        start = time.time() - 3600
        self.api.identity = 'old-entry'
        self.state.update(start=start, verified_start=True, fees_verified_at=start, scans=7, wallet={'EUR': '990'})
        bot.save(self.con, self.state)
        state = self.simulate()
        self.assertEqual((state['start'], state['scans'], state['wallet']), (start, 8, {'EUR': '990'}))
