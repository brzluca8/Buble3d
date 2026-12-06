# Raport de test: Crypto Arbitrage Lab V4.0 – V4.2

Data: 6 decembrie 2026

V4 pregătește testul virtual de 30 de zile pe baza căruia se decide un test real. Testele offline: 84, toate trec (52 din V3.3 și 32 în `test_v4.py`). Eu am putut testa doar offline, pentru că mediul de lucru blochează Binance. Corecțiile V4.1 și V4.2 pentru perechile liniștite sunt descrise în README.

## Perechi liniștite: fluxul real `feed.Feed`, alimentat local timp de 12 s

Perechile cu BNB trimit o carte la 3 s, restul la 0,1 s. Comision cu reducere BNB.

| Scenariu | V4.1 | V4.2 |
|---|---|---|
| Piață echilibrată | 0 scanări, 3 erori „stale or unsynchronized depth”, rezervă BNB necumpărată | 111 scanări, rezervă BNB cumpărată, 0 erori |
| Dezechilibru de 60 bps pe ETHBTC, care trimite o carte la 2 s | 0 scanări, 0 cicluri | 6 cicluri, câte unul la fiecare actualizare ETHBTC, fiecare +0,87 EUR; 0 ieșiri de urgență |

## Scenarii pe piața simulată (cicluri de 300 EUR)

| Scenariu | V3.2 | V4.0 |
|---|---|---|
| Dezechilibru de 60 bps pe ETHBTC, piață stabilă, fără BNB | Niciun semnal la 25–100 EUR | +0,61 EUR (+20 bps) pe ciclu; estimare = rezultat |
| Același, cu reducere BNB | — | Rezervă BNB cumpărată automat; +0,87 EUR (+29 bps) pe ciclu |
| Oportunitatea dispare în timpul latenței | Ciclu terminat: −44 bps | Ieșire în EUR după primul schimb: −0,78 EUR (−26 bps) |
| Mișcare de 9 bps contra | Ieșire: −32 bps | Ieșire: −26 bps |
| Scădere de 1% a BTC după primul schimb | −1,3% | −1,26% (riscul de piață rămâne) |
| Rest de BTC de ≈ 5,03 EUR | Bot blocat | Scanează normal |

Rezultatele includ resturile create de ciclu, evaluate la 90% din valoarea de vânzare. Astfel estimarea și rezultatul se măsoară la fel.

## Ce poate și ce nu poate arăta testul de 30 de zile

Poate arăta: câte oportunități apar după comisioanele tale reale, cât durează, câte rezistă verificării pe cartea de ordine cu latența telefonului, cât de des se termină un ciclu cu ieșire de urgență și dacă rezultatul acoperă costurile.

Nu poate arăta: poziția în coada de ordine, impactul propriilor ordine și reacția celorlalți participanți. De aceea criteriile cer ca rezultatul să atingă cel puțin jumătate din estimare, iar primul test real se face cu o sumă mică.

---

# Raport de test: Crypto Arbitrage Lab V3.2 → V3.3

Data: 6 decembrie 2026

## Ce s-a testat

| Test | Rezultat |
|---|---|
| Testele offline existente (43) | Toate trec, și în V3.2, și în V3.3. |
| Teste noi pentru erorile găsite (9, în `test_v33.py`) | Toate trec în V3.3. Pe codul V3.2, 7 dintre ele pică, ceea ce confirmă erorile. |
| Test live pe Binance | **Neefectuat.** Mediul de lucru blochează `data-api.binance.vision` și `data-stream.binance.vision`. Acest raport nu conține niciun rezultat de piață reală. |
| Scenarii complete offline | Motorul real (`bot.run()`) rulat cu un flux de piață simulat: 34 de perechi, 48 de rute EUR → A → B → EUR, comision taker 0,10%. Pașii de lot sunt apropiați de cei Binance (de exemplu 0,00001 BTC și 0,0001 ETH), dar trebuie confirmați din `exchangeInfo`. |
| Performanță | O scanare completă (48 de rute) durează aproximativ 1 ms pe serverul de test, deci procesorul nu limitează botul. |

## Rezultatele scenariilor (piață simulată, nu reală)

| Scenariu | Ce a făcut botul |
|---|---|
| Piață echilibrată | Cel mai bun semnal este ≈ −31 bps (trei comisioane de 0,10% plus spread). 0 cicluri, comportament corect. |
| Dezechilibru de 60 bps pe ETHBTC, configurația livrată (25–100 EUR) | Pre-filtrul vede +28 bps, dar **niciun semnal**: rotunjirea la pasul lotului pierde 36 bps la 100 EUR. |
| Același dezechilibru, cicluri de 500 EUR | Semnal, 3 execuții, +0,80 EUR (+16 bps) pe ciclu. Estimarea coincide cu rezultatul. |
| Același, cu reducere BNB și rezervă de 0,03 BNB | +1,37 EUR net după BNB consumat (+27 bps). |
| Oportunitatea dispare în cele 250 ms de latență | Botul **finalizează ciclul în pierdere**: −2,20 EUR (−44 bps). |
| Mișcare de 9 bps contra pe al doilea schimb | Ieșire de urgență în EUR: −1,60 EUR (−32 bps). |
| Scădere de 1% a BTC după primul schimb | Ieșire de urgență: −6,58 EUR (−1,3%). |
| Rest de 0,0000559 BTC (≈ 5,03 EUR) | V3.2: **blocat**, 0 scanări, eroare repetată cu pauză de până la 60 s. V3.3: scanează normal. |

### Efectul rotunjirii la pasul lotului (ruta EUR → BTC → ETH → EUR, dezechilibru de 60 bps)

| Sumă/ciclu | Estimare fără BNB | Pierdere din resturi | Estimare cu BNB | Pierdere din resturi |
|---|---|---|---|---|
| 25 EUR | −133,5 bps | 155 bps | −25,8 bps | 54 bps |
| 50 EUR | −73,8 bps | 96 bps | −26,2 bps | 55 bps |
| 100 EUR | −14,0 bps | 36 bps | +3,5 bps | 26 bps |
| 500 EUR | +16,0 bps | 6 bps | +27,5 bps | 2 bps |

Când comisionul se scade din moneda primită, cantitatea ajunge mereu puțin sub un multiplu de pas. La fiecare schimb se pierde astfel aproape un pas întreg, iar căutarea unei sume mai bune între 25 și 100 EUR nu a dat niciun semnal. Restul nu dispare: rămâne în portofel și se vinde când depășește minimul de valoare. Estimarea îl evaluează însă la 0, deci blochează semnalul.

## Erori corectate în V3.3

1. **Blocaj la lichidarea resturilor (grav).** Un rest care depășea `minNotional` doar înainte de rotunjirea la pas ridica „residual liquidation blocked” la fiecare iterație, înainte de scanare. Botul nu mai căuta oportunități până când prețul urca suficient (≈ 11% în exemplu). Acum funcția `can_exit()` verifică filtrele pe cantitatea rotunjită, iar o lichidare ratată se reîncearcă fără să oprească scanarea.
2. **Unitate greșită la perechile inverse.** Pentru USDC → EUR (EURUSDC), suma în EUR era comparată cu minimul exprimat în USDC.
3. **Verificarea comisioanelor în mijlocul unui ciclu.** La fiecare 15 minute, tarifele erau anulate și reverificate înainte de schimbul următor, chiar cu expunere deschisă. Asta însemna câteva secunde de așteptare, iar la eșec 60 s cu monedă nevândută. Acum verificarea are loc cu 60 s mai devreme și doar fără ciclu deschis, cât timp tarifele sunt valabile. Același lucru pentru reîncărcarea orară a pieței.
4. **Pauză globală pentru o singură rută.** O carte de ordine întârziată la o rută candidată ducea la pauza de eroare exponențială (1 → 60 s). Acum se sare doar ruta respectivă.
5. **Scrieri pe disc.** Starea completă se scria de aproximativ 10 ori pe secundă cu `synchronous=FULL`. Acum se folosește `synchronous=NORMAL` (sigur în modul WAL), iar contoarele se salvează cel mult o dată pe secundă. Rezultatul: mai puțină uzură a memoriei telefonului și mai puțină baterie consumată.
6. **Descărcarea pieței (`exchangeInfo`) se face comprimat (gzip).** Fără gzip erau câțiva MB pe oră, pe date mobile.
7. **Panoul.** Profitul și scala graficului erau fixate la 1000 EUR, indiferent de `initial_eur`.

Configurația nu s-a schimbat, deci V3.3 continuă un test V3.2 în curs.

## Îmbunătățiri propuse (neimplementate)

### A. Strategie: aici se decide dacă botul poate câștiga

1. **Așteptări realiste.** Trei comisioane taker înseamnă 30 bps (22,5 bps cu BNB). Cu pragul de 15 bps, botul are nevoie de un dezechilibru de cel puțin 45 bps care să reziste aproximativ o secundă (trei schimburi succesive de câte 250 ms). Pe perechile lichide, astfel de diferențe sunt închise în milisecunde de firme cu servere lângă bursă și comisioane VIP sau maker. E probabil ca testul de 30 de zile să arate foarte puține cicluri, iar unele dintre ele în pierdere (vezi scenariul „oportunitatea dispare”).
2. **Rezervă de BNB la pornire** (de exemplu 2–3% din capital), cu reîncărcare automată. Aduce reducerea de 25% și cantități exacte, pentru că din moneda primită nu se mai scade comisionul. În simulare, profitul a urcat de la +16 la +27 bps.
3. **Mărimea ciclului și resturile.** La 25–100 EUR, pasul lotului face semnalele aproape imposibile. Variante: cicluri mai mari (300–500 EUR, cu limita de lichiditate), evaluarea resturilor la prețul de vânzare (cu o marjă) în locul valorii 0, sau calculul cantităților invers, de la ultimul schimb, pe multipli de pas.
4. **Prețuri limită ancorate la semnal.** Acum fiecare schimb folosește „cel mai bun preț curent ± 10 bps”, deci în total se acceptă până la ~30 bps de alunecare, mai mult decât pragul de 15 bps. Propunere: limite derivate din prețurile semnalului, astfel încât ciclul să nu poată coborî sub 0. Înainte de schimburile 2 și 3, botul compară „finalizez ciclul” cu „ies acum în EUR” și alege varianta mai ieftină. Cu această regulă, scenariul de −44 bps s-ar fi oprit după primul schimb, cu costul ieșirii (≈ −32 bps).
5. **Execuție simultană din inventar.** Ții solduri mici în BTC, ETH etc. și trimiți cele trei ordine deodată: o singură latență în loc de trei. Apare un risc de inventar, dar este metoda folosită în practică.
6. **Mai multe rute.** USDT lipsește din listă, deși este moneda de cotare cea mai lichidă pe Binance (perechea EURUSDT există). Botul citește comisionul fiecărei perechi, deci ar folosi automat perechile cu comision redus, dacă există.
7. **Un schimb ca ordin maker.** Comisionul este mai mic, dar ordinul poate rămâne neexecutat.

### B. Funcționare pe telefon

8. **Trafic de date.** Fluxul `depth20@100ms` pentru ~34 de perechi poate ajunge, în cel mai rău caz, la ~1,4 GB/oră. Estimarea pornește de la ~1,2 KB/mesaj × 10 mesaje/s × 34 și nu a fost măsurată live. Propuneri: `@bookTicker` pentru scanare și adâncime doar pentru rutele candidate, plus un contor de trafic în panou. Până atunci, rulează pe Wi-Fi.
9. **Termux.** Rulează `termux-wake-lock` și dezactivează optimizarea bateriei pentru Termux, altfel Android poate opri procesul. Orele în care botul e oprit intră în cele 30 de zile.
10. **Evenimente „blocked”.** Într-o scădere rapidă, ieșirea de urgență se reîncearcă la fiecare ~0,6 s și scrie un eveniment la fiecare încercare. E nevoie de o limită de rată.
11. **Graficul** arată doar ultimele 1440 de puncte (~4 ore). Pentru 30 de zile e nevoie de eșantionare.

### C. Testare

12. **Înregistrare și reluare.** Salvarea fluxului comprimat și reluarea lui offline cu alte praguri și sume. Așa pragul, suma și BNB se pot compara în câteva minute, nu în 30 de zile.
13. **Testul live** rămâne de făcut pe telefon. Așa se confirmă valorile reale ale `stepSize` și `minNotional`, frecvența mesajelor și traficul.

## Fișiere

- `bot.py`, `dashboard.html`, `README.md`: modificările V3.3.
- `test_v33.py`: testele noi.
- Rulare teste: `python -m unittest -q` (52 de teste).
