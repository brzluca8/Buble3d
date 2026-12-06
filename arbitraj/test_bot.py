import unittest, tempfile, time
from pathlib import Path
from unittest.mock import patch
import bot
from decimal import Decimal as D
class Tests(unittest.TestCase):
    def setUp(self):
        self.fee_patch=patch.object(bot,'fee_rate',return_value=D('.001'))
        self.fee_patch.start();self.addCleanup(self.fee_patch.stop)
        self.edge=('TEST',False,D('.01'),D('.01'),D('1000'),D('1'),D(0),D('.000001'))
        self.book={'bids':[['100','10'],['99','10']],'asks':[['101','10']]}
    def test_sell(self):
        used,out=bot.fill(D('1.009'),self.edge,self.book)
        self.assertEqual(used,D('1'))
        self.assertEqual(out,D('99.88002'))
    def test_buy(self):
        e=list(self.edge);e[1]=True
        used,out=bot.fill(D(110),e,self.book)
        self.assertLessEqual(used,D(110))
        self.assertGreater(out,D(0))
    def test_partial(self):
        f=bot.fill(D(15),self.edge,self.book,partial=True)
        self.assertEqual(f[0],D(10))
        self.assertLess(f[1],D(1000))
    def test_limit_reject(self):
        self.assertIsNone(bot.fill(D(1),self.edge,self.book,partial=True,limit_price=D(101)))
    def test_depth(self):
        self.assertIsNone(bot.fill(D(15),self.edge,self.book))
    def test_minimum(self):
        self.assertIsNone(bot.fill(D('.001'),self.edge,self.book))
    def test_paths(self):
        edges={(a,b):self.edge for a,b in [('EUR','BTC'),('BTC','ETH'),('ETH','EUR')]}
        self.assertEqual(bot.paths(edges),[('EUR','BTC','ETH','EUR')])
    def test_persist(self):
        with tempfile.TemporaryDirectory() as t,patch.object(bot,'DB',Path(t)/'test.db'):
            con=bot.connect();s=bot.init(con)
            self.assertEqual(s['wallet']['EUR'],'1000')
            s['pending']={'leg':1};bot.save(con,s);con.close()
            con=bot.connect();self.assertEqual(bot.init(con)['pending'],{'leg':1});con.close()
    def test_failed_leg_retains_balance(self):
        with tempfile.TemporaryDirectory() as t,patch.object(bot,'DB',Path(t)/'test.db'),patch.object(bot,'simulate_ioc',return_value=(None,D('100'),{'lastUpdateId':1})),patch.object(bot.time,'sleep'):
            con=bot.connect();s=bot.init(con)
            s['pending']={'path':['EUR','BTC','ETH','EUR'],'i':0,'amount':'100'}
            bot.execute(con,s,{('EUR','BTC'):self.edge})
            self.assertEqual(s['wallet']['EUR'],'1000')
            self.assertIsNone(s['pending']);con.close()
if __name__=='__main__':unittest.main()
