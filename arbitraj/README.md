# Crypto Arbitrage Lab V4

Simulator de arbitraj triunghiular pe Binance Spot. Testul durează 30 de zile cu 1.000 EUR virtuali și folosește cărțile de ordine reale, comisioanele reale ale contului tău și latența măsurată de pe dispozitivul pe care rulează. Nu se trimite niciun ordin. Scopul: să afli, înainte să depui bani, dacă strategia găsește oportunități care rezistă după comisioane, latență și adâncimea pieței.

## V4.1

Prima rulare live a arătat că o pereche liniștită, de exemplu BNBEUR, poate rămâne fără mesaje mai mult de 0,75 s. Binance trimite cartea de ordine doar când se schimbă. Cu rezerva BNB în portofel, evaluarea capitalului eșua („valuation incomplete”), iar botul intra în pauza de eroare în loc să scaneze. În V4.1, prețurile de cel mult 0,75 s se folosesc doar pentru rutele tranzacționate. Evaluarea portofelului și conversia comisionului în BNB folosesc cotații de cel mult 60 s. Configurația nu s-a schimbat, deci un test V4 pornit continuă după actualizare.

## Ce este nou în V4

- **Jurnal de oportunități.** Fiecare rută cu câștig net de cel puțin 0 bps după comisioane este urmărită de la apariție până la dispariție. Pentru fiecare se notează durata, câștigul maxim, câștigul după verificarea pe cartea de ordine și dacă a devenit semnal. Separat se ține histograma celui mai bun semnal la fiecare scanare.
- **Criterii pentru bani reali.** Panoul și raportul arată, la final, dacă testul trece cele șapte criterii (secțiunea „După 30 de zile”).
- **Latență măsurată.** Botul măsoară la 30 s durata unei cereri către `api.binance.com` și folosește percentila 75, dar nu mai puțin de 250 ms pe ordin.
- **Rezervă BNB.** Când contul are activată plata comisioanelor în BNB, botul cumpără virtual 30 EUR în BNB, ca un cont real care plătește comisionul redus.
- **Resturile nu mai valorează 0.** Cantitățile rămase din rotunjirea la pasul lotului sunt evaluate la 90% din valoarea de vânzare după comision. Altfel, la cicluri mici, rotunjirea bloca orice semnal.
- **Mărimea ciclului.** Botul încearcă 300, 150, 75 și 37,50 EUR pe cartea de ordine și alege mărimea cu cel mai mare câștig care trece pragul.
- **Limite de preț ancorate la semnal.** Primul ordin pornește de la prețul văzut la semnal. Fiecare schimb poate ceda cel mult o treime din câștigul estimat (minimum 3, maximum 10 bps).
- **Ieșire mai ieftină.** Înainte de al doilea schimb, botul compară „termin ciclul” cu „vând acum în EUR” și alege varianta mai bună.
- **USDT** a fost adăugat la monede. Panoul arată traficul fluxului de date.

V4 pornește un test nou. Configurația diferă de V3, iar baza de date se numește `paper_v4.sqlite3`. Testul V3 rămâne neatins în directorul lui.

## Înainte de pornire

1. **Cheie Binance doar pentru citire.** Creează o cheie API HMAC cu „Enable Reading” și nimic altceva. Botul refuză cheile cu drept de tranzacționare, transfer sau retragere.
2. **Comision în BNB.** În Binance, activează „Folosește BNB pentru a plăti comisioanele” dacă vrei să testezi cu reducere, așa cum vei tranzacționa real. Botul citește această setare din cont.
3. **Telefonul.** Lasă-l la încărcat, pe Wi-Fi: fluxul de date poate depăși câteva sute de MB pe oră. Rulează `termux-wake-lock`. Dezactivează optimizarea bateriei pentru Termux. Orele în care botul nu rulează intră în cele 30 de zile și scad acoperirea.
4. **Locul.** Rulează testul pe dispozitivul de pe care vei tranzacționa real, pentru că latența măsurată acolo intră în rezultat.

## Instalare

Ai nevoie de Python 3.10 sau mai recent. În Termux, acordă acces la Descărcări prin `termux-setup-storage`, salvează `arbitraj_v41.zip` în Descărcări și rulează:

```sh
mkdir -p ~/crypto_arbitrage_v4 && cd ~/crypto_arbitrage_v4 && \
python -m zipfile -e ~/storage/downloads/arbitraj_v41.zip . && \
python -m pip install --target . -r requirements.txt && \
termux-wake-lock && \
python bot.py run
```

Introdu cheia API și secretul. Caracterele sunt ascunse și rămân doar în memorie. Pentru pornire automată se pot folosi și `BINANCE_READ_KEY` și `BINANCE_READ_SECRET`.

Arhiva conține fișierele direct, fără director. Dacă după extragere nu vezi `bot.py` în `~/crypto_arbitrage_v4`, arhiva a fost refăcută cu un director în interior.

## Ce urmărești în panou

În Chrome, pe același telefon, deschide `http://127.0.0.1:8765`. În primele minute verifică:

- „Comisioane verificate: DA”, iar numărul de scanări crește.
- „Latența folosită pe ordin” are o valoare măsurată după câteva minute.
- Apare un eveniment `bnb_topup`, dacă ai activat plata în BNB.

Pot trece zile întregi fără niciun ciclu. Asta este un rezultat, nu o eroare: histograma și tabelul de oportunități arată cât de aproape a fost piața de prag.

## După 30 de zile

Botul se oprește singur. Rulează `python bot.py report`: afișează rezumatul și scrie `events.csv`, `equity.csv` și `opportunities.csv`. Criteriile pentru un test real:

| Criteriu | De ce |
|---|---|
| Testul a durat toată perioada | 30 de zile includ zile liniștite și zile volatile. |
| Botul a scanat cel puțin 90% din timp | Altfel rezultatul nu acoperă piața. |
| Cel puțin 30 de cicluri | Sub 30, câștigul poate fi noroc. |
| Capitalul final peste cel inițial | După toate comisioanele, resturile și ieșirile de urgență. |
| Ciclurile au adus cel puțin jumătate din estimare | Arată că modelul nu este prea optimist. |
| Ieșiri de urgență în cel mult 20% din cicluri | Prea multe ieșiri înseamnă că oportunitățile dispar înainte de execuție. |
| Scăderea maximă de cel mult 2% | Riscul rămâne mic față de câștig. |

Dacă un criteriu nu este îndeplinit, nu depune bani pentru această strategie. Dacă toate sunt îndeplinite, pasul următor este un modul de execuție reală: o cheie separată cu drept de tranzacționare, fără retrageri și restricționată pe IP, o sumă mică (100–200 EUR), o limită zilnică de pierdere și oprire imediată la orice diferență între simulare și execuție. Acel modul nu face parte din acest pachet.

## Ce nu poate reproduce simularea

Simularea nu ocupă loc în coada de ordine și nu mișcă prețul. Nu vede ordinele ascunse și nu știe cum reacționează ceilalți participanți la ordinul tău. Binance poate executa un ordin în mai multe tranzacții, cu rotunjiri separate. Fluxul public trimite cartea de ordine la 100 ms, deci schimbările dintre mesaje nu se văd. Pentru a compensa, modelul folosește doar 50% din volumul afișat, adaugă 2 bps de alunecare la fiecare schimb și cere o carte de ordine nouă după latență. Un rezultat bun în simulare este o condiție necesară pentru un test real, nu o garanție.

## Cum se plătește comisionul virtual

Botul interoghează `GET /sapi/v1/account/apiRestrictions` și `GET /api/v3/account/commission`. Verifică tarifele fiecărei perechi la pornire și la fiecare 15 minute. Dacă verificarea eșuează, așteaptă tarife valide. Cheia confirmată la începutul unui test rămâne asociată cu acel test. Poți corecta o cheie introdusă greșit înainte de prima validare. Botul trimite doar cereri de citire către Binance și respinge redirecționările cererilor semnate.

- Tariful taker însumează componenta taker și componenta buyer sau seller, pentru comisionul standard, taxă și comisionul special.
- Dacă reducerea este activă atât pentru cont, cât și pentru pereche, botul folosește multiplicatorul raportat de API doar pentru comisionul standard. Multiplicatorul 0,75 înseamnă că se plătește 75% din acea componentă. Taxa și componenta specială se includ integral.
- Dacă există suficient BNB virtual disponibil la execuție, taxa se achită din portofel în BNB. Dacă soldul este insuficient, întregul comision la tarif normal se deduce din moneda primită. Testul pornește cu 1.000 EUR virtuali. Când reducerea BNB este activă pentru cont, botul cumpără virtual o rezervă de 30 EUR în BNB și o reface când scade sub 10 EUR. Soldul real al contului nu este importat.
- Modelul rezervă mai întâi cantitatea vândută. Ca ipoteză conservatoare, BNB cumpărat devine disponibil pentru reducere începând de la execuția următoare. La prima cumpărare de BNB, cu sold anterior zero, taxa normală se deduce din BNB primit.
- Conversia comisionului folosește media bid/ask din registrele publice recente, prin BTC când cotațiile sunt disponibile sau prin perechea directă. Botul rotunjește taxa în sus la precizia de comision disponibilă. La lipsa unui curs necesar, oportunitatea respectivă așteaptă. Conversia internă și rotunjirea Binance la fiecare execuție reală pot diferi.
- Jurnalul consemnează moneda și valoarea comisionului la fiecare execuție, inclusiv lichidările. Calculul oportunității scade și valoarea în EUR a BNB consumat din soldul anterior ciclului. În evenimente, `cycle_eur_delta` măsoară variația numerarului EUR. `cycle_net_eur_after_bnb` include BNB consumat. `cycle_net_eur_with_dust` adaugă resturile create de ciclu, evaluate la fel ca în estimare, și este rezultatul comparat cu estimarea. Curba capitalului evaluează separat portofelul.

[Tarifele contului în API-ul Binance Spot](https://developers.binance.com/en/docs/catalog/core-trading-spot-trading/api/rest-api/account) · [Calculul comisionului pe Spot](https://github.com/binance/binance-spot-api-docs/blob/master/faqs/commission_faq.md) · [Plata comisioanelor în BNB](https://www.binance.com/en/support/faq/detail/115000583311)

## Execuția

Motorul caută rute EUR → A → B → EUR și folosește primele 20 de niveluri de preț din fluxul public Binance, la 100 ms. Cotațiile pot avea cel mult 750 ms, cu o diferență de cel mult 400 ms între cărțile de ordine ale unei rute. Un ciclu folosește între 25 și 300 EUR și cere un câștig net estimat de cel puțin 15 bps. Execuțiile pot fi parțiale. Motorul urmărește cantitățile rămase și le vinde când depășesc minimul bursei. Semnalul inițial expiră după 1,5 s.

Capitalul estimat se înregistrează la aproximativ 10 secunde. La o evaluare sub 950 EUR, botul se oprește după închiderea expunerii în curs.

`python bot.py dashboard` afișează panoul fără să pornească motorul. `python -m unittest -q` rulează testele offline.
