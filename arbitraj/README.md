# Crypto Arbitrage Lab V3.3

Simulator de arbitraj triunghiular pe Binance Spot. Un test nou pornește cu 1.000 EUR virtuali și zero BNB. Toate tranzacțiile și toate debitările de comisioane au loc în portofelul virtual. Cheia contului servește la citirea permisiunilor și a tarifelor.

## Noutăți în V3.3

Configurația și baza de date rămân compatibile cu V3.2. Poți actualiza peste un test în curs.

- Un rest de monedă care depășește minimul de valoare doar înainte de rotunjirea la pasul lotului nu mai blochează botul. În V3.2 motorul se oprea la „residual liquidation blocked” și nu mai scana.
- O lichidare de rest care nu se execută se reîncearcă la următoarea scanare, fără pauza de eroare de până la 60 s.
- La perechile inverse, de exemplu USDC → EUR pe EURUSDC, minimul de valoare se verifică în moneda corectă.
- Verificarea comisioanelor are loc cu 60 s înainte de expirare și nu întrerupe un ciclu deschis cât timp tarifele sunt valabile. Lista de piețe nu se reîncarcă în mijlocul unui ciclu.
- O carte de ordine întârziată la o rută candidată elimină doar ruta respectivă din scanarea curentă.
- Baza de date scrie cu `synchronous=NORMAL`, iar contoarele de scanare se salvează cel mult o dată pe secundă. Semnalele și execuțiile se salvează imediat.
- Lista de piețe se descarcă comprimat (gzip).
- Panoul afișează profitul față de `initial_eur` din configurație.

Arhiva V3.3 conține fișierele direct, fără director. Arhiva V3.2 încărcată conținea directorul `arbitraj_v32/`, iar comanda de mai jos o extrage atunci într-un subdirector și pornește în continuare versiunea veche. După actualizare, panoul trebuie să afișeze „SIMULARE V3.3”.

## Actualizarea în Termux

Salvează arhiva în Descărcări. În sesiunea botului apasă CTRL + C, apoi rulează comenzile.

```sh
cd ~/crypto_arbitrage_v3 && \
python -m zipfile -e ~/storage/downloads/arbitraj_v33.zip . && \
python bot.py run
```

Pachetul folosește portofelul, istoricul și data de început din baza existentă `paper_v3.sqlite3`. Un `config.json` existent are prioritate asupra configurației livrate în `config.default.json`. Motorul verifică dacă setările corespund testului înregistrat.

La o instalare nouă ai nevoie de Python 3.10 sau mai recent. În Termux, acordă acces la Descărcări prin `termux-setup-storage`. Creează directorul și instalează dependențele în el.

```sh
mkdir -p ~/crypto_arbitrage_v3 && cd ~/crypto_arbitrage_v3 && \
python -m zipfile -e ~/storage/downloads/arbitraj_v33.zip . && \
python -m pip install --target . -r requirements.txt && \
python bot.py run
```

Introdu în terminal cheia Binance HMAC cu permisiunea Enable Reading și secretul ei. Folosește o cheie exclusiv de citire. Programul ascunde caracterele la tastare și păstrează valorile în memorie. Pentru o instalare automatizată acceptă și `BINANCE_READ_KEY` și `BINANCE_READ_SECRET`.

În Chrome, pe același telefon, deschide `http://127.0.0.1:8765`. Verifică dacă vezi „Comisioane verificate: DA” și dacă numărul de scanări crește. O scanare examinează cotațiile. Un ciclu finalizat cuprinde trei schimburi simulate. Pot trece perioade întregi fără un ciclu profitabil. Cele 30 de zile calendaristice încep la prima verificare reușită a tarifelor. Perioadele offline de după acel moment intră în durata testului.

## Cum se plătește comisionul virtual

Botul interoghează `GET /sapi/v1/account/apiRestrictions` și `GET /api/v3/account/commission`. Verifică tarifele fiecărei perechi la pornire și la fiecare 15 minute. Dacă verificarea eșuează, așteaptă tarife valide. Cheia confirmată la începutul unui test rămâne asociată cu acel test. Poți corecta o cheie introdusă greșit înainte de prima validare. Botul trimite doar cereri de citire către Binance și respinge redirecționările cererilor semnate.

- Tariful taker însumează componenta taker și componenta buyer sau seller, pentru comisionul standard, taxă și comisionul special.
- Dacă reducerea este activă atât pentru cont, cât și pentru pereche, botul folosește multiplicatorul raportat de API doar pentru comisionul standard. Multiplicatorul 0,75 înseamnă că se plătește 75% din acea componentă. Taxa și componenta specială se includ integral.
- Dacă există suficient BNB virtual disponibil la execuție, taxa se achită din portofel în BNB. Dacă soldul este insuficient, întregul comision la tarif normal se deduce din moneda primită. Botul pornește exclusiv cu EUR, iar tranzacțiile simulate pot aduce ulterior BNB. Soldul real al contului nu este importat.
- Modelul rezervă mai întâi cantitatea vândută. Ca ipoteză conservatoare, BNB cumpărat devine disponibil pentru reducere începând de la execuția următoare. La prima cumpărare de BNB, cu sold anterior zero, taxa normală se deduce din BNB primit.
- Conversia comisionului folosește media bid/ask din registrele publice recente, prin BTC când cotațiile sunt disponibile sau prin perechea directă. Botul rotunjește taxa în sus la precizia de comision disponibilă. La lipsa unui curs necesar, oportunitatea respectivă așteaptă. Conversia internă și rotunjirea Binance la fiecare execuție reală pot diferi.
- Jurnalul consemnează moneda și valoarea comisionului la fiecare execuție, inclusiv lichidările. Calculul oportunității scade și valoarea în EUR a BNB consumat din soldul anterior ciclului. În evenimente, `cycle_eur_delta` măsoară variația numerarului EUR. `cycle_net_eur_after_bnb` include BNB consumat și ignoră conservator un eventual surplus de resturi. Curba capitalului evaluează separat portofelul.

[Tarifele contului în API-ul Binance Spot](https://developers.binance.com/en/docs/catalog/core-trading-spot-trading/api/rest-api/account) · [Calculul comisionului pe Spot](https://github.com/binance/binance-spot-api-docs/blob/master/faqs/commission_faq.md) · [Plata comisioanelor în BNB](https://www.binance.com/en/support/faq/detail/115000583311)

## Execuția și raportul

Motorul caută rute EUR → A → B → EUR și folosește primele 20 niveluri de preț din fluxul public Binance la 100 ms. Setările livrate permit cotații vechi de cel mult 750 ms, cu diferență de până la 400 ms între registrele consultate pentru semnal. Un ciclu folosește între 25 și 100 EUR și un prag de câștig net estimat de 15 puncte de bază. Modelul folosește 50% din volumul afișat, 2 puncte de bază de alunecare suplimentară și 250 ms latență pe ordin. Estimarea folosește un registru nou după latență, o limită de preț de 10 puncte de bază și o expirare de 1,5 s pentru semnalul inițial. Execuțiile pot fi parțiale. Motorul urmărește cantitățile rămase și încearcă lichidarea celor tranzacționabile.

Capitalul estimat se înregistrează la aproximativ 10 secunde. La o evaluare sub 950 EUR, botul se oprește după închiderea expunerii în curs. Lichiditatea poate duce la pierderi mai mari. Cotațiile publice, ordinea de așteptare, modificările de preț între mesaje și gruparea execuțiilor pe niveluri limitează cât de fidel se poate reproduce o tranzacție reală. Modelul estimează taxa pe execuția simulată a fiecărei etape. Binance poate fragmenta același ordin în mai multe tranzacții și rotunji separat. Filtrele dinamice suplimentare, fiscalitatea externă, ajustările VIP pentru volumul virtual și eventualele restituiri ulterioare de comision nu sunt modelate.

După oprirea cu CTRL + C, rulează `python bot.py report` pentru `events.csv`, `equity.csv`, randament și scăderea maximă estimată. `python bot.py dashboard` afișează istoricul local. `python -m unittest -q` rulează testele offline.
