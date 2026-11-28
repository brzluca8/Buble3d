# Etapa 4.5 — Clădirile, economia și Mina de Cristale

Primul sat (Satul Trăsniților) cu niveluri progresive, bonusuri globale, Mina de Cristale funcțională și avarii și reparații pregătite. Tabla de 36 de căsuțe, zarurile și multiplicatorii din Etapa 4.4 sunt neschimbate.

Checkpoint înainte de etapă: tag-ul Git `checkpoint-before-etapa-4-5`.

## Sursa unică: `assets/board/economy.tres`
- **`building_rules`**: nivelul maxim și procentul de reparare pe clădire.
- **`upgrade_costs`**: prețurile pe trepte, comune tuturor clădirilor.
- **`level_tables`**: bonusurile pe niveluri.
- **`max_damage`** = 2.
- **`mine_cycle_seconds`** = 86400.
- **`village_index`** = 0, **`village_growth`** = 1,6.

Scripturile citesc aceste valori; interfața nu repetă cifre.

`CONFIG_PROTOTIP.json` rămâne neschimbat pentru modul V2 (3 niveluri, folosit doar la migrare). În modul V3, `board_save.gd` înlocuiește tabelul de costuri cu cel din `economy.tres`. Toate verificările folosesc maximul fiecărei clădiri, `max_level(slot)`. Valoarea `cfg.buildings.max_level` este doar cel mai mare nivel dintre clădiri și nu controlează nimic.

## Niveluri și costuri
| Clădire | ID | Nivel maxim | Reparare |
|---|---|---|---|
| Mina de Cristale | left_top | **3** | 100% din monedele nivelului |
| Moara Trăsnită | right_top | 5 | 25% |
| Atelierul lui Pongo | left_mid | 5 | 25% |
| Laboratorul lui Pufi | right_mid | 5 | 25% |
| Piața Poznașă | left_bottom | 5 | 25% |
| Hanul Aventurierilor | right_bottom | 5 | 25% |

| Treaptă | Monede | Puncte de construcție |
|---|---|---|
| 0 → 1 | 1.000 | 10 |
| 1 → 2 | 3.000 | 25 |
| 2 → 3 | 8.000 | 45 |
| 3 → 4 | 16.000 | 70 |
| 4 → 5 | 30.000 | 100 |

Totaluri (verificate în teste):
- o clădire cu 5 niveluri: 58.000 monede și 250 de puncte;
- Mina: 12.000 monede și 80 de puncte;
- **satul întreg: 302.000 monede, 1.330 de puncte, 28 de upgrade-uri**.

**Tranzacția de upgrade** (`board_save.gd::upgrade`) verifică, în ordine:
1. nivelul curent;
2. nivelul maxim al clădirii;
3. dacă există avarii (nu se poate face upgrade);
4. resursele exacte.

Apoi face **o singură** salvare, iar animația pornește doar după ea. Dacă salvarea eșuează, nu se cumpără nimic. Motivul refuzului ajunge în `last_refusal` și în panou.

## Bonusuri (nivel funcțional)
| Clădire | Tabel 0–5 | Efect |
|---|---|---|
| Piața | 100, 130, 170, 240, 330, 450 % | toate cele 13 căsuțe de monede: mici 100→450, medii 200→900, mari 400→1.800 |
| Atelier | 3, 4, 6, 9, 13, 18 | punctele de pe cele 6 căsuțe de construcție |
| Laborator | 10, 12, 14, 16, 18, 20 | punctele MAGIE de pe cele 3 căsuțe de magie |
| Han | 0, 10, 20, 30, 40, 50 % | monedele atacatorului din atac și jaf (**activ din 4.7**) |
| Moară | 0, 5, 10, 15, 20, 25 % | energia din premii |
| Mină | 0, 1, 2, 3 | cristale rare pe ciclu de 24 h |

### Formule
```
nivel_funcțional = max(0, nivel_construit − avarii)                 (avarii ≤ 2 și ≤ nivelul construit)
monede_căsuță   = (bază × procent_Piață + 50) / 100 × multiplicator
construcție     = tabel_Atelier[nivel_funcțional] × multiplicator
magie           = tabel_Laborator[nivel_funcțional] × multiplicator
energie_premiu  = (bază × (100 + procent_Moară) + 50) / 100          (energy_service.with_bonus)
monede_Han      = (bază × (100 + procent_Han) + 50) / 100            (economy.inn_reward; victima pierde doar baza)
```
Toate calculele folosesc numere întregi și rotunjire în sus de la jumătate. Exemple pentru Moară:
- 1 la +25% → 1;
- 3 la +25% → 4;
- 30 la +25% → 38;
- 100 la +25% → 125.

### Moara: o singură regulă
Vechiul bonus al Morii, numai pentru evenimente (+10/20/30%, cheia `mill_event_energy_bonus_percent` din `CONFIG/events.json`), a fost **eliminat**.

Bonusul se calculează acum într-un singur loc, `energy_service.gd::with_bonus` / `grant_reward`, și se aplică exact o dată pe:
- căsuțele de energie (după multiplicator);
- Ruleta Magică (`Crystal.spin(..., bonus)`);
- premiile evenimentelor (`Events.claim(..., bonus)`).

Bonusul **nu** se aplică la regenerare, la costul aruncării, la scuturi, la MAGIE sau la valorile setate în DEBUG. Cuferele nu dau energie.

## Mina de Cristale
- Produce **cristale rare** în câmpul existent `wallet.fragments` (cel afișat „Cristale”). Nu s-a creat o monedă nouă.
- **Ciclu manual de 24 h:** `start_mine` salvează `cycle_id`, `start`, `end` și `level_at_start`.
- **Un singur ciclu odată:** un ciclu încheiat așteaptă colectarea, fără acumulare. După 5 zile de absență primești tot un singur ciclu.
- **Colectare:** `cristale = tabel[min(level_at_start, nivel_funcțional_actual)]`. Un upgrade în timpul ciclului contează abia de la ciclul următor; o avarie scade imediat producția ciclului curent.
- **Reparația** nu schimbă timpul și nu acordă nimic instantaneu.
- **Nivel funcțional 0:** colectarea este refuzată până la o reparație.
- **Chitanța** se păstrează în `mine.last_collect`. Ciclul se închide în aceeași salvare, deci apăsările repetate, repornirea sau o salvare eșuată nu dublează nimic.
- **Timp:** se folosește timpul Unix UTC și `clock_mark` (cel mai recent moment văzut), deci un ceas dat înapoi nu face progresul să regreseze. **Un ceas dat înainte nu poate fi detectat offline**; în multiplayer, serverul va valida timpul și acordarea. Fusul orar nu contează.
- **Stări:** NECONSTRUITĂ, GATA DE PORNIRE, ÎN PRODUCȚIE, GATA DE COLECTARE, AVARIATĂ.
- **Fereastra** (`scripts/board/mine_screen.gd`) se deschide din butonul „MINA · PRODUCȚIE” al panoului. Arată:
  - nivelul construit, nivelul funcțional și avariile;
  - producția normală și cea actuală;
  - bara de progres și timpul rămas;
  - butoanele PORNEȘTE, COLECTEAZĂ, REPARĂ și REPARĂ COMPLET.

  Are o animație subtilă și un efect de cristale la colectare.

## Avarii, reparații, Ultima linie de apărare
- **Avarii:** `state.damage[6]`, maximum 2 pe clădire și niciodată peste nivelul construit. Nivelul construit nu scade niciodată din cauza avariilor.
- **Reparare** (`repair(slot, full)`): costă monede pentru fiecare nivel recuperat, 25% din prețul nivelului (100% la Mină), **fără puncte de construcție**. Se poate repara câte un nivel sau tot odată; reparația e instantanee și atomică.
- **Exemple:**
  - Piața 5 cu 2 avarii: 4.000 + 7.500 = 11.500;
  - Mina 3 cu 2 avarii: 3.000 + 8.000 = 11.000.
- **Ultima linie de apărare** (`mine_attackable`): Mina poate fi avariată doar dacă fiecare dintre Piață, Atelier, Laborator, Han și Moară are cel puțin o avarie. Dacă una dintre ele e reparată, Mina redevine protejată. Avariile existente ale Minei rămân.
- **Atacul complet** (`resolve_attack`, pregătit pentru 4.7): un scut absoarbe atacul (−1 scut, nicio avarie); fără scut se aplică o avarie. Nu se mută monede. Setarea directă a avariilor din DEBUG nu consumă scuturi.

## Interfață
**Panoul clădirii** arată:
- numele și nivelul (de exemplu „Nivel 3 → 4 · maxim 5”), cu un marcaj pentru fiecare nivel posibil: auriu = funcțional, roșu = avariat, gri = neconstruit;
- bonusul funcțional și pe cel următor;
- rândurile disponibil / necesar și mesajul exact de lipsă;
- la avarie: „AVARIATĂ · avarii N/2 · nivel funcțional X din Y” și costul reparației;
- butoanele ÎMBUNĂTĂȚEȘTE, REPARĂ și REPARĂ COMPLET, fiecare doar când acțiunea e posibilă;
- MAXIM la nivelul maxim;
- la Han, faptul că bonusul devine activ în 4.7;
- la Mină, butonul MINA · PRODUCȚIE.

**Nivelurile 4 și 5** nu au modele noi. La nivelul 4 apare un fanion pe un stâlp, la nivelul 5 un blazon auriu care se rotește încet. Sunt elemente ușoare, cu materiale proprii; modelele GLB nu s-au schimbat. Animația de upgrade folosește `village.part_for_level`, deci nu mai accesează piese inexistente.

**Panoul de jos** se reajustează când i se schimbă dimensiunea minimă. Bug-ul găsit în capturi (panoul înalt cât ecranul după trecerea de la o clădire avariată la una cu upgrade) e reparat și acoperit de un test.

## Salvare v9 și migrare
- **Câmpuri noi:**
  - `damage`: `[0,0,0,0,0,0]`;
  - `mine`: `{state, cycle_id, start, end, level_at_start, last_collect}`.
- **Nivelurile construite** rămân în `levels`, validate pe clădire: Mina ≤ 3, restul ≤ 5.
- **Salvările v3–v8** se încarcă fără pierderi:
  - avariile pornesc de la 0;
  - Mina e neactivată și nu primește cristale retroactiv;
  - fișierul nu se rescrie până la următoarea tranzacție.
- **Lanțul v7 → v8 → v9** e testat.
- **Câmpuri invalide** (de exemplu avarie 3, Mina nivel 4, Piața nivel 6): copia e respinsă și se folosește copia alternativă validă.
- **Chitanțele noi** de energie și ruletă conțin `base_amount` / `bonus_percent`.

## Developer Panel (numai DEBUG)
Pagina „Clădiri” oferă:
- nivel construit 0–5 (Mina 0–3) și avarii 0–2 (fără scuturi), cu afișarea nivelului funcțional și a bonusului;
- Repară 1 și Repară complet;
- atac complet (un scut, apoi o avarie, cu regula Minei);
- Mina: pornește, +12 h (ceasul DEBUG, nu cel al sistemului), termină ciclul, colectează, testul de atacabilitate și fereastra Minei;
- calculatoarele pentru Han și Moară.

Scuturile și resursele se setează din paginile existente. Profilul normal nu e atins.

## Economia satelor următoare
`village_factor(i) = 1,6^i` (1,0 / 1,6 / 2,56), aplicat o singură dată pe:
- monedele căsuțelor;
- punctele de construcție;
- costurile upgrade-urilor;
- reparații, prin costuri.

Factorul nu se aplică la energie, MAGIE, cristale rare, scuturi, cărți și cufere. Primul sat are factorul 1,0. Nu s-au construit alte sate.

## Simularea economiei (`tools/sim_economy_v45.gd`)
Simularea folosește tranzacțiile reale, pe un profil DEBUG în memorie, cu 3 seed-uri.
- **Jucător activ:** 144 de energie pe zi din regenerare.
- **Jucător ocazional:** o sesiune pe zi, energia limitată la 100.

Simularea include:
- căsuțele de pe tablă și START;
- căsuțele de energie;
- Ruleta Magică (premiile de energie și cufere);
- bonusul Morii;
- Mina (colectată și repornită zilnic, cu cristale care nu intră în bugetul de monede).

Varianta **B** adaugă **valori presupuse**, nu date ale jocului: atac 400 și jaf 800 de monede la x1 (cu bonusul Hanului) și 85 de energie pe zi din evenimente.

| Scenariu | A (implementat): zile | A: aruncări | A: monede căsuțe / START | B (estimare): zile |
|---|---|---|---|---|
| Activ x1, cel mai ieftin întâi | 8,3 | 1687 | 268.623 / 32.933 | 3,3 |
| Activ x2 | 10,0 | 908 | 284.333 / 17.566 | 4,0 |
| Activ x5 | 10,3 | 368 | 295.716 / 7.100 | 4,3 |
| Activ x10 | 10,0 | 184 | 300.566 / 3.566 | 4,7 |
| Ocazional x1 | 12,0 | 1687 | 268.623 / 32.933 | 4,0 |
| Activ x1, Piața prioritar | 7,7 | 1449 | 272.800 / 28.300 | 3,7 |
| Activ x1, Atelierul prioritar | 8,3 | 1671 | 268.580 / 32.633 | 3,0 |
| Activ x1, ordine inversă | 8,7 | 1770 | 267.073 / 34.533 | 3,7 |

**Constatări:**
- Cu economia **implementată**, satul se termină în **7,7–10,3 zile** de joc activ și în aproximativ **12 zile** de joc ocazional, peste ținta de 5–7 zile.
- Multiplicatorii mari nu accelerează: valoarea pe energie este aceeași, iar START (+100, nemultiplicat) aduce mai puțin pe unitatea de energie.
- Prioritizarea Pieței e cea mai rapidă strategie (7,7 zile).
- Cu atacurile, jafurile și evenimentele **estimate** (B), timpul scade la 3–5 zile, dar asta depinde complet de valori nedecise încă.

**Propuneri separate (neaplicate):**
- după ce se decid premiile atacului și jafului în 4.7, să se recalibreze ori acele premii, ori tabelul Pieței, ca valoarea finală să ajungă la 5–7 zile;
- de discutat dacă bonusul START trebuie să urmeze multiplicatorul, pentru ca x5/x10 să nu fie dezavantajate.

Valorile aprobate nu au fost modificate.

## Teste
`tools/check_buildings_v45.gd` (281 de verificări):
- **A. Niveluri:** maxime pe clădire, Mina oprită la 3, Piața la 5, niveluri invalide respinse.
- **B. Costuri:** fiecare preț, totalurile 302.000 / 1.330 / 28, cumpărarea întregului sat la sold exact, resurse insuficiente, salvare eșuată, fără dublă cumpărare.
- **C–E. Piață, Atelier, Laborator:**
  - Piața pe toate cele trei mărimi de monede, niveluri 0–5 și multiplicatori;
  - avariile scad bonusul, reparația îl restaurează;
  - Atelierul (inclusiv exemplele 45 și 180) și Laboratorul (100 MAGIE, separat de cristale).
- **F. Han:** tabelul, exemplele 1.300 / 1.500, fără premii fictive.
- **G. Moară:**
  - tabelul și rotunjirea;
  - căsuța de energie la x1 și x10;
  - ruleta și evenimentul o singură dată;
  - Moara avariată;
  - regenerarea neschimbată.
- **H. Mină:**
  - fără pornire automată;
  - exact 24 h și refuz înainte;
  - un singur ciclu și un singur premiu;
  - fără acumulare;
  - ciclul păstrat după repornire;
  - upgrade și avarii în timpul ciclului;
  - reparație înainte de colectare;
  - nivel funcțional 0;
  - maximum 3;
  - ceas dat înapoi;
  - salvare eșuată.
- **I–K. Avarii, protecția Minei, reparații:**
  - maximum două avarii, scuturi, fără upgrade cât e avariată;
  - Mina protejată la 4/5, atacabilă la 5/5, din nou protejată după o reparație;
  - 25% și 100%, individual și complet, fără puncte, sold insuficient, salvare eșuată.
- **L. Compatibilitate:** v7 → v9, v8 → v9, copie alternativă, tabla și multiplicatorii neschimbați, factorul de sat.
- **Scenă:**
  - nivel 5, decorațiuni, upgrade 3 → 4 → 5 în scenă;
  - panou AVARIATĂ, reparație din panou;
  - fereastra Minei (pornire, gata, colectare unică, Mina avariată „normal 3 / actual 1 / avarii 2/2”);
  - profilul normal neatins;
  - regresia panoului de jos.

**Mutații verificate** (fiecare face testele să pice): nivelul construit folosit în loc de cel funcțional, ignorarea avariilor la colectarea Minei, eliminarea regulii Ultima linie de apărare.

**Suitele mai vechi**, actualizate la valorile aprobate în această etapă:
- `check_board_rewards`: tabelele pe 6 niveluri, Piața nivel 1 = 130;
- `check_board_v44`: niveluri 0–5, salvarea curentă v9, textul Minei;
- `check_construction`: Atelierul 3/4/6/9/13/18, maximul pe clădire;
- `check_energy_events`: tabelul nou al Morii, totaluri 170 / 179 / 187 / 196 / 204 / 213.

## Limitări
- Atacurile și jafurile reale, premiile Hanului, consumul scuturilor la atacurile altor jucători, roțile MAGIE (4.6), cufărul legendar, multiplayerul și backendul **nu** sunt implementate.
- Avariile nu au încă un efect vizual 3D pe clădiri; se văd în panou și în marcajele de nivel.
- Nivelurile 4 și 5 folosesc decorațiuni modulare, nu modele noi.
- Timpul Minei e local (UTC Unix): ceasul dat înainte nu poate fi detectat fără server.
- Ținta de 5–7 zile nu e atinsă cu economia implementată (vezi simularea).
