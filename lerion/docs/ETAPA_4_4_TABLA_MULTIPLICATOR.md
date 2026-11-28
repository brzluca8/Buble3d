# Etapa 4.4 — Tabla definitivă, multiplicatori, recompense și scuturi

Prima etapă a reorganizării gameplay-ului Lerion V3. Ce am schimbat: tipurile căsuțelor, recompensele, costul aruncării și câmpurile salvării.

Ce rămâne neschimbat: traseul 3D, coordonatele, decorul, clădirile, deplasarea, distribuția zarurilor, ruleta, cuferele și cărțile.

Checkpoint înainte de etapă: tag-ul Git `checkpoint-before-etapa-4-4`.

## Sursa unică de adevăr
`assets/board/economy.tres` (script `scripts/board/board_economy.gd`):
- `tile_types` — cele 36 de tipuri, în ordinea traseului;
- `tile_rules` — pentru fiecare tip: resursă sau acțiune, valoare de bază, clădirea care o scalează, modul de scalare, dacă se aplică multiplicatorul;
- `level_tables` — valoarea pe niveluri pentru Piață (procent), Atelier și Laborator. **Etapa 4.5 modifică doar aceste tabele** (de exemplu nivelurile 0–5);
- `shield_capacity = 3`, `shields_initial = 0`, `start_coins = 100`.

Multiplicatorii și costul sunt în `assets/board/rules.tres`: `multipliers = [1,2,3,5,10]`, cost = `energy_cost × multiplicator`.

Niciun alt script nu repetă distribuția: traseul, HUD-ul, panoul DEBUG și testele o citesc de aici.

## Distribuția și pozițiile
| Tip | Număr | Căsuțe |
|---|---|---|
| START | 1 | 0 |
| Monede mici | 7 | 1, 6, 9, 14, 19, 24, 33 |
| Monede medii | 4 | 4, 17, 27, 30 |
| Monede mari | 2 | 11, 22 |
| Construcție | 6 | 2, 10, 16, 23, 29, 34 |
| Atac | 5 | 3, 12, 21, 31, 35 |
| Jaf | 3 | 8, 18, 26 |
| Magie | 3 | 5, 15, 28 |
| Energie | 3 | 13 (+1), 25 (+2), 32 (+3) |
| Scut | 2 | 7, 20 |
| **Total** | **36** | |

Maparea se potrivește cu traseul existent; nu a fost nevoie de modificări de geometrie. Nicio căsuță nu are aceeași categorie ca vecina ei, inclusiv la trecerea 35→0.

## Recompense (x1)
| Tip | Calcul | Nivelul clădirii 0 / 1 / 2 / 3 |
|---|---|---|
| Monede mici | 100 × procentul Pieței | 100 / 110 / 125 / 150 |
| Monede medii | 200 × procentul Pieței | 200 / 220 / 250 / 300 |
| Monede mari | 400 × procentul Pieței | 400 / 440 / 500 / 600 |
| Construcție | tabelul Atelierului | 2 / 3 / 4 / 5 |
| Magie | tabelul Laboratorului | 10 / 12 / 14 / 16 |
| Energie +1 / +2 / +3 | fix | 1 / 2 / 3 |
| Scut | scuturi la capacitate | 0..3 → 3 |
| Atac / Jaf | acțiune înregistrată | fără plată |

- **Piața:** procentele `[100, 110, 125, 150]` sunt exact bonusul de până acum (110/125/150 monede pe căsuța de 100) și se aplică tuturor celor 13 căsuțe de monede.
- **Laboratorul:** tabelul `[10, 12, 14, 16]` este începutul tabelului planificat pentru 4.5 (`[10, 12, 14, 16, 18, 20]`), pentru nivelurile 0–3 existente.

## Calculul multiplicatorului
```
valoare_pe_căsuță = (bază × procent_Piață + 50) / 100      (monede; împărțire întreagă = rotunjire în sus de la jumătate)
valoare_pe_căsuță = tabel_clădire[nivel]                  (construcție, magie)
valoare_pe_căsuță = bază                                   (energie)
premiu = valoare_pe_căsuță × multiplicator                 (o singură înmulțire)
```
Exemple la nivelul 0 al Pieței: la x5, căsuțele mici, medii și mari dau 500 / 1.000 / 2.000; la x10 dau 1.000 / 2.000 / 4.000.

**Se multiplică:** monedele, construcția, energia și MAGIA de pe căsuțe.

**Nu se multiplică:** zarurile și distanța, START (+100), scuturile, cuferele, nivelurile clădirilor, punctele de eveniment, încărcarea Super Cristalului (+1 pe aruncare) și recompensele revendicate.

**Energie insuficientă:** aruncarea este refuzată înainte de orice consum, cu mesajul „Energie insuficientă: x10 necesită 10 energie, ai 7.” Butonul arată „x10 cere 10 energie · ai 7”. Multiplicatorul nu este redus automat.

**Alegerea multiplicatorului** se păstrează între sesiuni (`user://lerion_presentation.cfg`). Multiplicatorul folosit efectiv este salvat în chitanța aruncării (`last_roll.multiplier`, `last_roll.energy_cost`). În timpul unei aruncări selectorul este blocat.

## Energie
- Costul (N energie) se scade înaintea premiului.
- Premiul trece prin `Energy.grant()`, același serviciu folosit de ruletă și evenimente. Poate depăși 100, până la plafonul tehnic `energy_hard_cap` (9999).
- Chitanța conține cantitatea creditată efectiv (`amount`) și cea cerută (`requested`). La plafon, eticheta spune „Plafon tehnic de energie atins”.
- Regenerarea nu s-a schimbat: +1 la 10 minute, până la 100.

## Scuturi
- `state.shields` ia valori între 0 și 3. Căsuța SCUT le umple la 3 indiferent de multiplicator. Chitanța arată câte scuturi au fost adăugate.
- HUD-ul afișează „N/3”.
- Valoarea inițială pentru profilurile noi și cele migrate este 0 (`shields_initial`): fără un sistem de atac, un sat neprotejat nu pierde nimic, iar căsuța SCUT are efect vizibil imediat.
- Folosirea scuturilor vine în 4.7, premiul pe Roata Verde în 4.6.

## Puncte MAGIE
- `wallet.magic_points` este distinct de fragmente (cristalele vechi) și de jetoane.
- Căsuța MAGIE nu mai dă monede sau fragmente.
- **Stare intermediară până la 4.6:** punctele se acumulează, se salvează și se afișează lângă Super Cristal („✦ N magie”), dar nu deschid încă nimic. Super Cristalul funcționează ca până acum (+1 pe aruncare, ruleta la prag), deci nu există două recompense pentru aceeași activare.
- În 4.6, încărcarea pe aruncări se va înlocui cu pragurile 50 / 100 / 200 magie (roțile Albastră / Verde / Mov).

## Atac și Jaf
- Tipuri distincte: ATAC (bombă magică violet, asociată lui Pufi) și JAF (seif, asociat lui Pongo).
- La aterizare, chitanța conține `{"action": "attack" | "heist", "amount": 0}`. Pentru ATAC, Pufi apare în cameo, iar mesajul spune că minijocul vine în Etapa 4.7. JAF afișează un mesaj similar.
- Nu există ținte, monede furate, clădiri avariate sau premii fictive.
- Etapa 4.7 poate trata acțiunea în `board_save.gd::_apply_landing` și în `board_game.gd::_action_tile`, fără să modifice tabla.

## Evenimente și resurse rare
- Festivalul lui Pufi rămâne compatibil: puncte la aterizare pe construcție (+3) și magie (+5), nemultiplicate.
- Punctele pentru vechea categorie „crystal” nu se mai pot câștiga, pentru că acele căsuțe nu mai există. Configurația rămâne validă.
- Jetoanele de eveniment peste căsuțele de monede vin în 4.8. Căsuțele de monede sunt tipuri separate, deci li se poate suprapune un simbol fără să se schimbe tabla.
- Nu se acordă cristale premium pe tablă.

## Salvare și migrare (v7 → v8)
- **Câmpuri noi:** `shields` (int 0..3) și `wallet.magic_points` (int). Nimic nu se resetează.
- **Salvările v3–v7** se încarcă: câmpurile noi primesc valori neutre în memorie. Fișierul se rescrie abia la următoarea tranzacție reală, deci încărcarea nu modifică salvarea.
- **Migrarea V2 și v3** (cu backup) adaugă câmpurile la scriere.
- **Chitanțele vechi** (`fragments`, `quest_tokens`, `energy`) rămân valide. Chitanțele noi au în plus `tile`, `base`, `multiplier` și, după caz, `requested`, `shields` sau `action`.
- **Validare:** o copie cu scuturi peste capacitate sau cu un multiplicator necunoscut este respinsă. Se folosește copia validă anterioară, cu mesajul de recuperare existent.
- Cele două copii alternative și profilul DEBUG separat sunt neschimbate.

### Tranzacția aruncării (`board_save.gd::roll(now, multiplier)`)
1. Verifică multiplicatorul și energia (refuz fără efecte).
2. Generează cele două zaruri.
3. Calculează destinația.
4. Scade energia.
5. Adaugă START (nemultiplicat).
6. Calculează premiul căsuței.
7. Creditează: wallet, energie prin serviciu sau scuturi.
8. Adaugă punctele de eveniment.
9. Încarcă Super Cristalul.
10. Face **o singură** salvare, cu chitanța.
11. Abia apoi începe animația.

Dacă salvarea eșuează, nu se acordă nimic și Lerik nu se mișcă. Dublu tap, Grăbește și repornirea nu repetă premiul.

## Interfață
- Selector cu cinci butoane (x1 … x10, minimum 56 px) deasupra butonului ARUNCĂ; butonul activ e auriu.
- ARUNCĂ afișează costul („ARUNCĂ — 5 ENERGIE”); sub zaruri apare „MULTIPLICATOR x5” și numărul de aruncări posibile.
- Bara de sus: monede, cristale, energie, puncte de construcție, scuturi „N/3” și Sacul.
- Magia apare lângă Super Cristal.
- Etichetele de premiu arată multiplicatorul („+500 monede · x5”).
- Pictograme noi pe traseu (`assets/board/tiles/`): grămezi de monede de trei mărimi, bombă magică (atac), seif (jaf), scut albastru, fulger cu +1/+2/+3. Construcția (ciocan) și magia (stea) își păstrează simbolurile.
- Panoul clădirilor arată bonusul pe tipuri („+110 / +220 / +440 monede”) și spune explicit când o clădire nu are căsuțe pe tabla actuală.

## Developer Panel (numai DEBUG)
- **Resurse:** monede, construcție, puncte MAGIE, fragmente, jetoane (Setează / Adaugă / Zero) și scuturi (0–3).
- **Energie:** pagina „Energie”.
- **Zaruri și traseu:**
  - alegerea multiplicatorului (același ca în HUD);
  - aterizare forțată, prin tranzacție reală, pe fiecare dintre cele 11 tipuri;
  - testul „x10 cu 7 energie” (refuzul este verificat și confirmat).
- Testele vizuale rămân separate, în „Efecte vizuale”.

## Compatibilitate cu etapele următoare
| Etapă | Ce aduce | Unde se leagă |
|---|---|---|
| 4.5 | 6 niveluri și costuri | se extind `level_tables` și costurile; tabla și zarurile rămân |
| 4.6 | roțile Super Cristalului | consumă `wallet.magic_points`; Roata Verde poate da scuturi prin `state.shields` |
| 4.7 | atac și jaf | se tratează `landing.action`; scuturile se consumă |
| 4.8 | evenimente noi | simbolurile se suprapun peste căsuțele de monede |

## Teste
`tools/check_board_v44.gd` (379 de verificări):
- **A — tabla:** 36 de căsuțe, distribuția și pozițiile exacte, START la 0, circuit închis.
- **B — zarurile:** uniforme și independente, pași 2–12; multiplicatorul nu schimbă zarurile; START o singură dată.
- **C — multiplicatorul:** costul pentru fiecare valoare, refuzul fără scriere, multiplicatorul invalid.
- **D — monedele:** 100/200/400 la x1, x2, x3, x5 și x10; Piața pe toate căsuțele.
- **E–H:** construcție, energie (consum înainte, peste 100, plafon), scuturi 0..3→3, magie fără fragmente.
- **Atac și jaf:** fără plată și fără premii fictive.
- **Tranzacții:** eveniment și cristal nemultiplicate; salvare eșuată fără efect; chitanța cu multiplicator; a doua cerere refuzată.
- **I — compatibilitate:** v7→v8 fără pierderi, chitanța veche validă, încărcarea nu rescrie fișierul, copie invalidă respinsă.
- **Scenă:** selector, text de cost, refuz fără zaruri, x5 ascuns până la aterizare, Grăbește, scuturi 3/3 și magie în HUD, repornire în mers, profil normal neatins, aterizări forțate din panou.

Suitele vechi care fixau tabla anterioară au fost actualizate la regulile 4.4, cu aceeași intenție:
- `check_board_rewards`
- `check_energy_events` (tabla și evenimentele)
- `check_board_polish` (căsuța de monede și dalele Pieței)
- `check_construction` (căsuța 2, bara cu 6 elemente)
- `check_visual` (culorile tipurilor noi)
- versiunea salvării în `check_board`, `check_super_crystal` și `check_cards`

Am verificat prin mutații: un START multiplicat sau un multiplicator aplicat de două ori fac testele să pice.

## Verificare manuală pe Android
1. Bara de sus are 6 elemente, nimic tăiat; selectorul x1–x10 se apasă ușor și cel activ se vede clar.
2. La x10 cu sub 10 energie, butonul arată necesarul și nu se aruncă nimic; după alegerea x1, aruncarea merge.
3. Pe fiecare tip de căsuță (din panoul DEBUG), verifică premiul, eticheta „· xN”, HUD-ul și Sacul.
4. SCUT: contorul trece la 3/3. MAGIE: „✦ N magie” lângă Super Cristal. ATAC/JAF: doar mesajul.
5. Închide aplicația în timpul mersului: la repornire, soldul este același și premiul nu se repetă.
6. Profilul normal nu e afectat de profilul DEBUG; o salvare veche se încarcă fără pierderi.
7. Verifică lizibilitatea pictogramelor noi pe telefon (pe ecran mic, energia +1/+2/+3 și monedele mici/medii/mari).
