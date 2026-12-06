"""Read-only Binance Spot fees for the paper simulator."""

import getpass
import hashlib
import hmac
import json
import os
import re
import time
import urllib.error
import urllib.request
import warnings
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal, InvalidOperation
from http.client import HTTPException
from urllib.parse import urlencode


class FeeError(RuntimeError):
    """A message safe to display in the local dashboard."""


CLOCK = '/api/v3/time'
PERMISSIONS = '/sapi/v1/account/apiRestrictions'
COMMISSION = '/api/v3/account/commission'
STAGES = {CLOCK: 'ceas', PERMISSIONS: 'permisiuni API', COMMISSION: 'comisioane Spot'}

ERROR_HINTS = {
    -1002: 'Acces refuzat pentru această cerere de citire.',
    -1003: 'Limita de cereri a fost atinsă.',
    -1021: 'Binance a respins ora cererii. Verifică ora automată și conexiunea telefonului.',
    -1022: 'Semnătură respinsă. Verifică în Termux perechea API Key și API Secret pentru cheia HMAC.',
    -1100: 'Un parametru conține caractere neacceptate.',
    -1102: 'Binance raportează un parametru lipsă sau nevalid.',
    -1121: 'Perechea nu este recunoscută pentru această cerere.',
    -2014: 'Format API Key nevalid. Verifică ce ai lipit la primul câmp din Termux.',
    -2015: 'Binance a refuzat cheia, IP-ul sau permisiunea. Verifică Enable Reading și IP-urile autorizate.',
}
HTTP_HINTS = {
    403: 'Binance a refuzat accesul la acest endpoint.',
    418: 'Accesul este temporar blocat după depășirea limitei de cereri.',
    429: 'Limita de cereri a fost atinsă.',
    451: 'Binance indică o restricție de disponibilitate.',
}


class BinanceReadError(FeeError):
    def __init__(self, stage, status, code, retry_after=0):
        self.code = code
        self.retry_after = retry_after
        parts = ['Binance', stage, f'HTTP {status}']
        parts.append(f'cod {code}' if code is not None else 'fără cod Binance')
        hint = ERROR_HINTS.get(code) or HTTP_HINTS.get(status)
        if hint:
            parts.append(hint)
        super().__init__(' · '.join(parts))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise FeeError('Binance a redirecționat cererea. Verificarea a fost oprită.')


OPENER = urllib.request.build_opener(NoRedirect())


def http_error(error, stage):
    # The upstream message can include an IP address, parameters or request URLs.
    # Only the numeric exchange code and the numeric cooldown may leave this function.
    code = None
    retry_after = 0
    with error:
        if error.code in (418, 429):
            delay = (error.headers or {}).get('Retry-After', '')
            if re.fullmatch(r'[0-9]{1,9}', delay):
                retry_after = int(delay)
        try:
            body = json.loads(error.read(8192))
        except (OSError, HTTPException, ValueError, RecursionError):
            body = None
        if isinstance(body, dict):
            raw = body.get('code')
            if type(raw) in (str, int) and re.fullmatch(r'-[0-9]{1,6}', str(raw)):
                code = int(raw)
    return BinanceReadError(stage, error.code, code, retry_after)


def credential(variable, label):
    value = os.environ.get(variable)
    if not value:
        try:
            # Refuse the echoing fallback if no secure input is available.
            with warnings.catch_warnings():
                warnings.simplefilter('error', getpass.GetPassWarning)
                value = getpass.getpass(label + ' (text ascuns) > ')
        except (getpass.GetPassWarning, EOFError):
            raise FeeError('Introdu cheia și secretul în terminalul interactiv Termux.') from None
    value = value.strip()
    if not value or not value.isascii() or not value.isprintable() or ' ' in value:
        raise FeeError(f'{label} conține spații, caractere nevalide sau este gol.')
    if len(value) == 6 and value.isdigit():
        raise FeeError(f'{label} cere valoarea cheii HMAC. Ai introdus un cod de șase cifre.')
    return value


def bnb_multiplier(discount):
    account = discount['enabledForAccount']
    symbol = discount['enabledForSymbol']
    if type(account) is not bool or type(symbol) is not bool:
        raise FeeError('Binance · Opțiunea de plată în BNB nu a putut fi verificată.')
    if not (account and symbol):
        return None
    if discount.get('discountAsset') != 'BNB':
        raise FeeError('Binance · Moneda pentru plata comisioanelor diferă de BNB.')
    try:
        factor = Decimal(discount['discount'])
    except (InvalidOperation, TypeError, ValueError, KeyError):
        raise FeeError('Binance · Multiplicatorul comisionului BNB este nevalid.') from None
    if not factor.is_finite() or not 0 <= factor <= 1:
        raise FeeError('Binance · Multiplicatorul comisionului BNB este nevalid.')
    return factor


def rates(payload, buy, standard_factor=Decimal(1)):
    side = 'buyer' if buy else 'seller'
    result = Decimal(0)
    for name in ('standardCommission', 'specialCommission', 'taxCommission'):
        group = payload[name]
        for field in ('taker', side):
            try:
                value = Decimal(group[field])
            except (InvalidOperation, TypeError, ValueError):
                raise FeeError('Cotă de comision Binance nevalidă.') from None
            if not value.is_finite() or not 0 <= value < 1:
                raise FeeError('Cotă de comision Binance nevalidă.')
            result += value * standard_factor if name == 'standardCommission' else value
    if result >= 1:
        raise FeeError('Totalul comisioanelor Binance este nevalid.')
    return result


def require_read_only(permissions):
    if permissions.get('enableReading') is not True:
        raise FeeError('Binance · permisiuni API · Enable Reading nu este confirmat.')
    for field, value in permissions.items():
        if field in ('enableReading', 'enableFixReadOnly', 'ipRestrict'):
            continue
        if value is True or (field.startswith(('enable', 'permit', 'allow')) and value is not False):
            raise FeeError('Binance · permisiuni API · Folosește o cheie HMAC doar cu Enable Reading, fără plăți, transferuri sau tranzacționare.')


class Reader:
    def __init__(self):
        self.key = credential('BINANCE_READ_KEY', 'API Key Binance HMAC')
        self.secret = credential('BINANCE_READ_SECRET', 'API Secret Binance HMAC')
        self.api = 'https://api.binance.com'
        self.offset = None
        self.identity = hashlib.sha256(self.key.encode()).hexdigest()[:24]

    def request(self, path, params=None, signed=False):
        if path not in STAGES or signed != (path != CLOCK):
            raise FeeError('Cerere în afara endpointurilor de citire permise.')
        stage = STAGES[path]
        params = dict(params or {})
        if path == COMMISSION:
            symbol = params.get('symbol', '')
            if not isinstance(symbol, str) or not re.fullmatch(r'[A-Z0-9]{1,24}', symbol):
                raise FeeError('Binance · comisioane Spot · Simbolul perechii este nevalid.')
            stage += ' ' + symbol
        if signed:
            if self.offset is None:
                raise FeeError('Ceasul Binance trebuie sincronizat.')
            params.update(timestamp=int(time.monotonic() * 1000 + self.offset), recvWindow=5000)
        query = urlencode(params)
        headers = {'Accept': 'application/json', 'Cache-Control': 'no-cache'}
        if signed:
            signature = hmac.new(self.secret.encode(), query.encode(), hashlib.sha256).hexdigest()
            query += '&signature=' + signature
            headers['X-MBX-APIKEY'] = self.key
        url = self.api + path + ('?' + query if query else '')
        req = urllib.request.Request(url, headers=headers, method='GET')
        try:
            with OPENER.open(req, timeout=12) as response:
                payload = json.load(response)
        except urllib.error.HTTPError as error:
            raise http_error(error, stage) from None
        except (OSError, HTTPException):
            raise FeeError(f'Binance · {stage} · Conexiune indisponibilă sau timp de răspuns depășit.') from None
        except (ValueError, RecursionError):
            raise FeeError(f'Binance · {stage} · Răspuns JSON nevalid.') from None
        if not isinstance(payload, dict):
            raise FeeError(f'Binance · {stage} · Format de răspuns neașteptat.')
        return payload

    def sync_clock(self):
        before = time.monotonic() * 1000
        server = self.request(CLOCK).get('serverTime')
        after = time.monotonic() * 1000
        if type(server) is not int or server <= 0:
            raise FeeError('Binance · ceas · Ora serverului lipsește sau este nevalidă.')
        self.offset = server - (before + after) / 2

    def symbol_rates(self, symbol):
        data = self.request(COMMISSION, {'symbol': symbol}, signed=True)
        if data.get('symbol') != symbol:
            raise FeeError(f'Binance · comisioane Spot {symbol} · Perechea din răspuns diferă.')
        try:
            rates(data, True)
            rates(data, False)
            bnb_multiplier(data['discount'])
        except (KeyError, TypeError):
            raise FeeError(f'Binance · comisioane Spot {symbol} · Răspuns incomplet.') from None
        return symbol, data

    def refresh(self, symbols):
        symbols = sorted(set(symbols))
        if not symbols:
            raise FeeError('Nu există perechi pentru verificarea comisioanelor.')
        for attempt in range(2):
            self.sync_clock()
            try:
                require_read_only(self.request(PERMISSIONS, signed=True))
                table = {}
                # At most three further requests can be in flight when an error arrives.
                with ThreadPoolExecutor(max_workers=3) as pool:
                    for start in range(0, len(symbols), 3):
                        table.update(pool.map(self.symbol_rates, symbols[start:start + 3]))
                return table
            except BinanceReadError as error:
                if error.code != -1021 or attempt:
                    raise
