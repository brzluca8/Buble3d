import unittest,time
from decimal import Decimal
from unittest.mock import patch
from fees import rates,Reader,FeeError
import bot
def payload():
    return {'symbol':'TEST','standardCommission':{'taker':'0.001','buyer':'0.0001','seller':'0.0002'},'specialCommission':{'taker':'0.0003','buyer':'0','seller':'0'},'taxCommission':{'taker':'0.0004','buyer':'0','seller':'0'},'discount':{'enabledForAccount':False,'enabledForSymbol':True}}
class Fees(unittest.TestCase):
    def test_sides(self):
        self.assertEqual(rates(payload(),True),Decimal('.0018'))
        self.assertEqual(rates(payload(),False),Decimal('.0019'))
    def test_missing_no_fallback(self):
        with patch.object(bot,'FEE_TABLE',{}),patch.object(bot,'FEE_EXPIRES',time.monotonic()+60):
            with self.assertRaises(FeeError):bot.fee_rate('TEST',True)
    def test_expired(self):
        with patch.object(bot,'FEE_TABLE',{'TEST':payload()}),patch.object(bot,'FEE_EXPIRES',0):
            with self.assertRaises(FeeError):bot.fee_rate('TEST',True)
    def test_authenticated_rate(self):
        with patch.object(bot,'FEE_TABLE',{'TEST':payload()}),patch.object(bot,'FEE_EXPIRES',time.monotonic()+60):
            self.assertEqual(bot.fee_rate('TEST',False),Decimal('.0019'))
    def test_permission(self):
        r=Reader.__new__(Reader)
        with patch.object(r,'request',side_effect=[{'serverTime':int(time.time()*1000)},{'enableReading':True,'enableSpotAndMarginTrading':True}]):
            with self.assertRaises(FeeError):r.refresh(['TEST'])
    def test_read_only_api(self):
        r=Reader.__new__(Reader)
        with self.assertRaises(FeeError):r.request('/api/v3/order',signed=True)
    def test_incomplete_enabled_discount_rejected(self):
        r=Reader.__new__(Reader);p=payload();p['discount']['enabledForAccount']=True
        with patch.object(r,'request',side_effect=[{'serverTime':int(time.time()*1000)},{'enableReading':True},p]):
            with self.assertRaises(FeeError):r.refresh(['TEST'])
