"""Commission settlement in a virtual Spot wallet. No network or account access."""

from dataclasses import dataclass
from decimal import Decimal as D, ROUND_DOWN, ROUND_UP

ZERO = D(0)
ONE = D(1)


class MissingQuote(RuntimeError):
    """The BNB amount cannot be valued from a fresh public book."""


def floor(value, step):
    return (value / step).to_integral_value(rounding=ROUND_DOWN) * step


def round_fee(value, step):
    return (value / step).to_integral_value(rounding=ROUND_UP) * step


def balance(wallet, asset):
    return D(wallet.get(asset, '0'))


def credit(wallet, asset, amount):
    wallet[asset] = str(balance(wallet, asset) + amount)


def mid_rate(src, dst, markets, tickers):
    if src == dst:
        return ONE
    edge = markets.get((src, dst))
    ticker = tickers.get(edge[0]) if edge else None
    if not ticker:
        return None
    bid, ask = D(ticker['bidPrice']), D(ticker['askPrice'])
    if bid <= 0 or ask < bid:
        return None
    price = (bid + ask) / 2
    return ONE / price if edge[1] else price


def bnb_per_unit(asset, markets, tickers):
    if asset == 'BNB':
        return ONE
    # Binance describes a BTC cross. A fresh direct pair is the alternative.
    if asset != 'BTC':
        to_btc = mid_rate(asset, 'BTC', markets, tickers)
        btc_bnb = mid_rate('BTC', 'BNB', markets, tickers)
        if to_btc and btc_bnb:
            return to_btc * btc_bnb
    price = mid_rate(asset, 'BNB', markets, tickers)
    if price is None:
        raise MissingQuote(f'Lipsește un curs public recent pentru comisionul {asset}/BNB.')
    return price


def fee_step(edge):
    # An eight-field edge is also accepted for compatibility with the V3 model.
    return edge[8] if len(edge) > 8 else edge[7]


def bnb_step(markets):
    for src in ('EUR', 'BTC'):
        edge = markets.get((src, 'BNB'))
        if edge:
            return fee_step(edge)
    for (src, dst), edge in markets.items():
        if dst == 'BNB':
            return fee_step(edge)
    raise MissingQuote('Precizia comisionului BNB lipsește din lista de piețe.')


@dataclass(frozen=True)
class FeePolicy:
    full: D
    in_bnb: D | None


@dataclass(frozen=True)
class Charge:
    received: D
    amount: D
    asset: str
    rate: D
    used_discount: bool
    conversion: D | None = None

    def audit(self, gross):
        return {'gross_received': str(gross), 'commission_asset': self.asset,
                'commission_amount': str(self.amount), 'commission_rate': str(self.rate),
                'bnb_discount_used': self.used_discount,
                'bnb_per_received_asset': str(self.conversion) if self.conversion is not None else None}


def charge(wallet, src, dst, used, gross, edge, policy, markets, tickers):
    if used < 0 or gross < 0 or balance(wallet, src) < used:
        raise RuntimeError('Sold virtual insuficient pentru execuție.')
    free_bnb = balance(wallet, 'BNB') - (used if src == 'BNB' else ZERO)
    # Use BNB already available after reserving the input. A new BNB receipt
    # can fund fees from the next simulated fill on. This is conservative.
    if policy.in_bnb is not None and free_bnb > 0 and policy.full > 0:
        if policy.in_bnb == 0:
            return Charge(floor(gross, edge[7]), ZERO, 'BNB', ZERO, True)
        conversion = bnb_per_unit(dst, markets, tickers)
        precision = fee_step(edge) if dst == 'BNB' else bnb_step(markets)
        fee = round_fee(gross * policy.in_bnb * conversion, precision)
        if dst == 'BNB':
            fee = min(gross, fee)
        if conversion >= D('0.00000001') and free_bnb >= fee:
            # When the proceeds are BNB, only the net receipt is available
            # to the next leg. No separate BNB debit is needed in this case.
            net = gross - fee if dst == 'BNB' else gross
            return Charge(floor(net, edge[7]), fee, 'BNB', policy.in_bnb, True, conversion)
    fee = min(gross, round_fee(gross * policy.full, fee_step(edge)))
    return Charge(floor(gross - fee, edge[7]), fee, dst, policy.full, False)


def book_fill(wallet, src, dst, used, fee):
    external = fee.amount if fee.asset == 'BNB' and dst != 'BNB' else ZERO
    remaining_input = balance(wallet, src) - used
    available_bnb = remaining_input if src == 'BNB' else balance(wallet, 'BNB')
    if remaining_input < 0 or external > available_bnb:
        raise RuntimeError('Sold virtual insuficient la decontarea comisionului.')
    credit(wallet, src, -used)
    credit(wallet, dst, fee.received)
    if external:
        credit(wallet, 'BNB', -external)


def net_eur(wallet_before, wallet_after, markets, tickers):
    """EUR gained after charging spent BNB, conservatively ignoring positive dust."""
    gain = balance(wallet_after, 'EUR') - balance(wallet_before, 'EUR')
    spent = balance(wallet_before, 'BNB') - balance(wallet_after, 'BNB')
    if spent > 0:
        gain -= spent / bnb_per_unit('EUR', markets, tickers)
    return gain
