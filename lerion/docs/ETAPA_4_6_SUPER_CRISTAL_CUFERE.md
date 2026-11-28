# Etapa 4.6 — Super Cristalul cu MAGIE, trei roți, cinci cufere, fundația albumelor

Checkpoint înainte de etapă: tag-ul `checkpoint-before-etapa-4-6`. Tabla, zarurile, multiplicatorii, scuturile, clădirile, Mina, Hanul și Moara nu s-au schimbat, cu excepția integrărilor descrise mai jos.

## Arhitectură
| Rol | Fișier |
|---|---|
| Configurație unică pentru roți, praguri, plafon și cufere | `CONFIG/super_crystal.json` (v2) |
| Rarități, mărimea cuferelor de cărți, regulile cufărului legendar, structura albumelor | `CONFIG/cards.json` (v2) |
| Reguli pure: praguri, extragere în două trepte, rotire, substituție, cufere de bani, validare | `scripts/crystal/super_crystal_service.gd` |
| Cufere de cărți, cufărul legendar (minim rară, 25% pe cufăr), date pentru albume | `scripts/economy/card_service.gd` |
| Tranzacții: `spin_wheel(now, wheel_id)`, `open_chest(kind)`, `open_money_chest()`, plafonul MAGIE, salvare v10 | `scripts/board/board_save.gd` |
| Popup-ul unic Super Cristal: progres, selector, șanse, rotire, rezultat | `scripts/crystal/wheel_screen.gd` |
| Roata configurabilă: felii proporționale cu ponderile | `scripts/crystal/magic_wheel.gd` |
| Prezentarea celor cinci cufere | `chest_stage.gd`, `chest_screen.gd`, `chest_art.gd`, `prize_fx.gd` |
| Modelele noi `chest_legendary.glb` și `chest_money.glb` | `tools/build_characters.py`, aceeași geometrie și animație ca lemn / argint / aur |

## MAGIE și Super Cristal
- Super Cristalul se încarcă **numai** din punctele MAGIE (`wallet.magic_points`), câștigate pe cele 3 căsuțe MAGIE.
  - Laboratorul dă +10/12/14/16/18/20 la nivelul funcțional 0–5, înmulțit cu multiplicatorul aruncării.
  - Încărcarea după numărul aruncărilor a fost **eliminată**: o aruncare fără MAGIE nu încarcă nimic.
- **Plafon 200:** se adaugă `min(200, sold + câștig) − sold`. Chitanța arată suma efectiv acordată (`amount`) și cea cerută (`requested`). Nu există sold ascuns.
- **Praguri de culoare:**

  | MAGIE | Culoare |
  |---|---|
  | 0–49 | discret (neîncărcat) |
  | 50–99 | albastru |
  | 100–199 | verde |
  | 200 | mov · MAX |

  Culoarea se vede pe cristalul 3D, pe bara din popup și pe butonul din HUD.
- **Alegere manuală:** popup-ul se deschide prin atingerea cristalului sau a butonului din HUD, chiar și sub 50 MAGIE (atunci arată progresul, cu roțile blocate). Nimic nu se deschide automat.
  - La 125 MAGIE sunt disponibile Albastra și Verdea; Movul e blocat.
  - La 200 MAGIE toate trei sunt disponibile; Movul nu este impus.
- **Cost:** se scade doar costul roții alese, iar restul rămâne. Exemple: 100 − 50 = 50, 150 − 100 = 50, 200 − 200 = 0.

## Roțile (ponderi inițiale, configurabile)
| Roata | Cost | Categorii (pondere) |
|---|---|---|
| Albastră | 50 | Energie 30% (10/20/30 · 50/35/15) · Construcție 25% (5/10/15 · 40/40/20) · Cufăr de bani 20% (500/1000/1500 · 50/35/15) · Lemn 15% · Argint 10% |
| Verde | 100 | Bani 20% (1500/2500/3500 · 50/35/15) · Lemn 10% · Argint 25% · Aur 10% · Energie mare 20% (30/45/60 · 50/35/15) · Scuturi 15% |
| Mov | 200 | Argint 35% · Aur 35% · Legendar 10% · Energie 80 12% · Energie 160 8% |

- **Ponderi interne neprecizate în specificație:** pentru valorile cufărului de bani și pentru energia Roții Verzi am ales 50/35/15. Sunt marcate ca valori de balans în configurație.
- **Felii proporționale:** fiecare felie are unghiul proporțional cu ponderea categoriei, deci nicio roată nu sugerează șanse egale.
- **„Premii și șanse”** listează procentul exact al fiecărei categorii și al fiecărei valori din ea, calculat din ponderi.
- **Substituția la scuturi pline:** dacă scuturile sunt 3/3, felia „Scuturi” a Roții Verzi dă **30 de energie**, cu bonusul Morii. Popup-ul anunță asta **înainte** de rotire, pe felie și sub roată. Tranzacția o fixează în chitanță (`substituted: true`); nu se re-extrage alt premiu.
- **Energie:** bonusul Morii se aplică o singură dată, prin `energy_service.with_bonus`, cu rotunjire în sus de la jumătate. Multiplicatorul zarurilor nu se aplică roților. Regenerarea și plafonul ei nu s-au schimbat.
- **Cristale rare:** roțile nu dau cristale rare (`fragments`).

## Cele cinci cufere
| Cufăr | Conținut |
|---|---|
| Bani | numai monede, cu valoarea și satul fixate la câștig (`money_chests: [{id, coins, village, source}]`); se deschide din Sac, cel mai vechi primul |
| Lemn | 1 carte (comună 85% · rară 13% · epică 2%) |
| Argint | 2 cărți (55 / 35 / 10) |
| Aur | 3 cărți (30 / 45 / 25) |
| Legendar | 5 cărți (30 / 45 / 25), **minimum o carte rară**, și **o singură extragere de 25% pe cufăr** pentru o carte foarte rară; nu 5 extrageri independente |

- **Mărimile s-au schimbat:** lemnul, argintul și aurul dădeau 3/4/5 cărți și acum dau 1/2/3, conform specificației.
- **Fără cărți foarte rare deocamdată:** catalogul actual are 36 de cărți comune, rare și epice, dar **nicio carte foarte rară**.
  - Raritatea există în schemă (`legendary`, „Foarte rară”, auriu), însă nu există cărți inventate. Extragerea de 25% este înregistrată în chitanță (`very_rare_roll`, `very_rare_available: false`), dar nu se pretinde un premiu care nu există.
  - Regula a fost testată statistic cu un catalog de test (`Cards.use_catalog`): 25% pe cufăr, cel mult o carte foarte rară, nu 76%.
- **Duplicatele** se păstrează, pentru schimburi viitoare. Nu se transformă în cristale rare.
- **Cuferele câștigate** intră în Sac și **nu se deschid automat**. Rezultatul roții oferă un buton opțional „Deschide acum”.
- **Modelele 3D:** lemnul, argintul și aurul folosesc GLB-urile existente. Legendarul (mov cu auriu, patru nestemate, coroană) și cel de bani (lemn închis, bandă verde, teanc de monede) sunt variante noi ale aceluiași model.
- **Coregrafia:** legendarul folosește ceremonia aurului, cu culorile lui, rezultat „LEGENDAR!” și efecte duble scurte. Cel de bani folosește animația lemnului, cu ploaie de monede.

## Fundația albumelor
- **Rarități, cu ID-uri interne păstrate:**

  | ID intern | Nume afișat | Culoare |
  |---|---|---|
  | `common` | Comună | argintiu |
  | `uncommon` | Rară | albastru |
  | `rare` | Epică | mov |
  | `legendary` (nou) | Foarte rară | auriu |

  Progresul salvat nu se pierde, pentru că salvarea păstrează ID-urile cărților.
- **`Cards.album(state)`** dă, pentru fiecare set: cărțile deținute (descoperite), totalul, duplicatele, dacă e complet, dacă a fost revendicat, lista cărților cu raritatea, tipul vizual și numărul de exemplare, plus structura viitoare `album`: grilă 3×3, 9 locuri și recompensa `rare_crystals` cu status `planned`.
- **`state.album = {claimed: []}`** e pregătit pentru revendicarea seturilor.
- Seturile actuale au 6 cărți; ținta de 9 este doar structura viitoare. Interfața albumelor **nu** este implementată.

## Tranzacții
**Rotirea:**
1. Se verifică roata aleasă, soldul MAGIE și că nu există o chitanță în așteptare (a doua cerere este refuzată).
2. Se extrage categoria, apoi valoarea.
3. Se rezolvă substituția, bonusul Morii și valoarea cufărului de bani.
4. Se scade MAGIE și se creditează premiul.
5. Se face **o singură** salvare, cu chitanța `{id, version 2, wheel, category, option, kind, amount, chest, coins, village, substituted, base_amount, bonus_percent, credited, cost, magic_before, magic_after, presented}`.
6. Abia apoi pornește animația. Indicatorul se oprește în felia categoriei salvate.

„Grăbește”, repornirea sau închiderea forțată doar reafișează chitanța. Dacă salvarea eșuează, nu se consumă și nu se acordă nimic.

**Cuferele:** aceeași schemă. Se verifică posesia, se fixează cărțile sau monedele, se consumă un exemplar și se face o salvare cu ID unic. Repornirea reafișează rezultatul fără o nouă extragere.

## Salvare v10 și migrare
- **Câmpuri noi:** `chests.legendary`, `money_chests`, `money_chest_seq` și `album`. Salvările v3–v9 se încarcă fără pierderi și nu sunt rescrise la simpla încărcare.
- **`crystal_charge`** (progresul vechi pe aruncări) rămâne în salvare, dar **nu este convertit** în MAGIE, pentru că nu există o regulă aprobată.
- **MAGIE peste 200** (posibilă în 4.4 și 4.5) e redusă la 200 la migrare, iar diferența se păstrează în `magic_trimmed_at_migration`.
- **Chitanțele v1** ale vechii rulete rămân valide. Una aflată în așteptare se afișează (de exemplu „Cufăr de aur”) și trebuie confirmată înaintea unei rotiri noi. Nu se acordă din nou.
- **Validare v10:** MAGIE peste 200, un cufăr de bani invalid sau un cufăr legendar lipsă fac copia să fie respinsă. Se folosește copia alternativă validă.

## Developer Panel (numai DEBUG)
- **Super Cristal:**
  - MAGIE 0/49/50/99/100/199/200 sau o valoare liberă;
  - roata și categoria forțate pentru rotirea următoare;
  - „Încarcă și deschide”;
  - scuturi 0/3 și 3/3, plus forțarea Scuturilor pe Roata Verde (testul substituției);
  - Moara pe nivelurile 0–5, plus forțarea energiei;
  - simulări de rotiri pe fiecare roată, în memorie;
  - testul de recuperare după repornire;
  - istoricul rotirilor.
- **Cufere:**
  - adaugă lemn, argint, aur sau legendar; cufere de bani de 500, 1500 sau 3500;
  - deschide oricare dintre cele 5 tipuri;
  - raritate forțată, inclusiv „foarte rară”, care cade pe cea mai apropiată raritate existentă;
  - simulări pentru lemn, argint, aur și legendar, cu rarități și duplicate;
  - testele de restart.
- **Ruleta de test** din pagina „Efecte vizuale” folosește oricare roată și categorie.

## Diferențe față de randările de referință
- Am urmat **captura reală**: panouri bleumarin rotunjite, ornamente aurii discrete, text lizibil, roți desenate procedural ca `Control` real, cu felii, simboluri, indicator fix, rotație, „Grăbește” și rezultat.
- **Elemente din randări care nu au fost preluate:**
  - nu există personaje noi (piticul, ratonul);
  - nu am folosit texturile, fonturile, logoul „LERION” sau bara de navigație de jos;
  - nu am adăugat decor ilustrat.
- **Un singur popup** cu selectorul celor trei roți, nu trei ecrane separate. Culorile roților urmează randările: albastru cu argintiu, verde smarald, mov cu auriu.
- Pictogramele de pe felii sunt cele existente din joc (energie, ciocan, scut, cufăr colorat pe tip). Cufărul din rezultat este modelul 3D real.

## Teste
`tools/check_super_crystal.gd`, rescris pentru 4.6 (1197 de verificări):
- **Configurație și șanse:**
  - costuri, plafon, ponderi de 100% și subpremii;
  - eșantion reproductibil de 120.000 de extrageri pe roată, cu toleranță ±0,6 puncte procentuale, pe categorii și subpremii;
  - geometria feliilor și indicatorul pe categoria salvată.
- **MAGIE:**
  - pragurile 0/49/50/99/100/199/200 și roțile permise;
  - nicio încărcare din aruncări;
  - Laboratorul fără cristale rare;
  - plafonul 195 + 50 → 200, cu chitanța +5 din 50.
- **Rotiri:**
  - consum și rest;
  - Movul blocat la 125, alegere liberă la 200;
  - Moara pe nivelurile 0–5, fără multiplicatorul zarurilor;
  - construcție, bani (fixați), cufere, scuturi 0–2 → 3, substituția transparentă;
  - salvare eșuată, chitanță în așteptare, salvare înaintea animației, confirmare unică, repornire.
- **Cufere:**
  - 1/2/3/5 cărți;
  - banii dau numai monede, la valoarea fixată;
  - duplicatele se păstrează;
  - legendarul are minimum o carte rară în 2000 de cufere;
  - 25% pe cufăr: 8000 de cufere cu catalog de test, ±1,5 puncte procentuale;
  - fără cristale rare;
  - datele pentru albume.
- **Compatibilitate:** v9 → v10, plafonul la migrare, chitanța v1, validarea.
- **Scenă:**
  - popup-ul se deschide sub 50 (blocat) și la 125 (Verde);
  - Movul e blocat;
  - substituția e anunțată, „Premii și șanse” se vede;
  - fără suprapuneri la 720×1280, 720×1600 și 768×1024;
  - un dublu tap produce o singură rotire, indicatorul se oprește pe categoria salvată;
  - „Grăbește” pe legendar, repornire în timpul rotirii;
  - uneltele DEBUG și profilul normal neatins.

**Mutații verificate** (fiecare face testul să pice):
- 25% aplicat pe carte, nu pe cufăr;
- MAGIE nescăzută la rotire;
- încărcare a cristalului din aruncări.

**Suite actualizate legitim** pentru noile reguli:
- `check_cards`: mărimile 1/2/3/5, Roata Albastră, câmpul `legendary`, toleranța pentru eșantionul mai mic;
- `check_visual`, `check_animation`: roata și categoria în loc de ruleta v1, MAGIE în loc de încărcarea pe aruncări;
- `check_energy_events`, `check_board_v44`, `check_buildings_v45`, `check_board_rewards`: încărcarea doar din MAGIE, plafonul 200, versiunea salvării;
- `tools/sim_economy_v45.gd` deschide roata permisă.

## Limitări și riscuri
- **Cărți foarte rare:** nu există încă în catalog, deci premiul nu poate apărea. Regula e implementată și testată, dar așteaptă cărțile.
- **Ilustrațiile cărților** sunt încă provizorii. Cufărul legendar și cel de bani sunt modele low-poly generate, nu artă finală.
- **Ponderile** sunt valori inițiale de balans; recomand să le verificați în joc.
- **Timpul și RNG-ul sunt locale.** RNG-ul nu e semnat; în multiplayer, extragerea trebuie mutată pe server, iar serviciul este deja separat în funcții pure.
- **Interfața albumelor** nu e implementată.

## Verificare manuală pe telefon
1. HUD-ul arată „Super Cristal · ✦ N/200 MAGIE”; culoarea se schimbă la 50, 100 și 200.
2. Atinge cristalul sub 50: popup-ul arată progresul și „Ai N / 50 MAGIE”.
3. La 125 alege Albastra sau Verdea, apoi încearcă Movul; verifică „Premii și șanse” și nota despre scuturile pline.
4. Rotește, apasă „Grăbește” și închide aplicația în timpul rotirii; la repornire, premiul apare o singură dată.
5. Câștigă și deschide din Sac cufărul de bani, apoi cel legendar.
6. Verifică lizibilitatea feliilor (mai ales cele mici, de 8–10%) pe un ecran mic.
