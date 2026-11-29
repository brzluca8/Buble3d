# Etapa 4.7 — Atacurile lui Pufi, jafurile lui Pongo, satele fictive și apărarea

Checkpoint înainte de etapă: tag-ul `checkpoint-before-etapa-4-7`.

Tabla de 36 de căsuțe, zarurile, multiplicatorii, nivelurile și costurile clădirilor, cele trei roți și cuferele **nu s-au schimbat**.

Atacul și jaful se joacă **local**, numai împotriva unor **sate fictive**. Nu există server, Facebook, jucători online sau tranzacții între conturi reale.

## Arhitectură
| Rol | Fișier |
|---|---|
| Configurație unică: monede atac, rezultate și ponderi jaf, sate fictive, jurnal | `CONFIG/raids.json` |
| Reguli pure: recompense, extragerea jafului, bonusul Hanului, generarea, regenerarea și validarea satelor | `scripts/economy/raid_service.gd` |
| Tranzacții, salvare v11 | `scripts/board/board_save.gd` |
| Forțări numai în DEBUG | `scripts/developer/dev_profile.gd` |
| Scena satului advers: reîmbracă cele 6 modele, cupolă, efecte, Pufi / Pongo | `scripts/board/raid_stage.gd` |
| Interfața: alegere, viteză / sari peste, rezultat | `scripts/board/raid_screen.gd` |
| Clipurile `pufi_attack_hit/blocked` și `pongo_dig_small/big/jackpot`, cu lopată și sac | `scripts/board/cameo.gd` |
| Avariile vizibile ale clădirilor (urme arse, scândură, grindă, fum la 2 avarii) | `scripts/village.gd` (`set_damage`) |
| Cadrul de cameră `frame_raid` | `scripts/board/kingdom_camera.gd` |
| Orchestrare și recuperare | `scripts/board/board_game.gd` |
| Pagina DEBUG „Atac și jaf” | `scripts/developer/developer_panel.gd` |

Mecanismele din Etapa 4.5 sunt **reutilizate**, fără o copie paralelă:
- `_functional`, `can_damage(slot, sat)`, `mine_attackable(sat)`;
- tranzacția atomică `_commit`;
- `resolve_attack` folosește acum același `_apply_attack(țintă, slot)` ca atacul pe un sat fictiv.

Satul fictiv are aceeași formă de date ca satul jucătorului: `levels`, `damage`, `shields`.

## Fluxul atomic
1. **Aruncarea** care se oprește pe ATAC (căsuțele 3, 12, 21, 31, 35) sau JAF (8, 18, 26) salvează în **aceeași tranzacție** acțiunea `pending_action`.
   - Câmpuri: id unic, tip, multiplicatorul aruncării, căsuța, satul fictiv ales, ora.
   - Nu se plătește nimic la aruncare.
2. Cât timp acțiunea așteaptă, **nu se poate arunca**: `roll()` refuză cu un motiv clar. Butonul principal devine „ATACĂ CU PUFI · xN” / „JEFUIEȘTE CU PONGO · xN” și redeschide satul.
3. Se deschide satul advers. Jucătorul **alege clădirea** prin atingere în 3D sau din cele 6 butoane. Nimic nu se alege automat.
4. `resolve_action(slot)`:
   - validează **înainte de orice consum**: clădirea indisponibilă e refuzată, iar scutul nu se consumă;
   - stabilește rezultatul o singură dată;
   - modifică satul fictiv și portofelul jucătorului;
   - scrie chitanța `last_action` și jurnalul;
   - golește `pending_action`, apoi **salvează o singură dată**.
5. Animația prezintă chitanța. Viteza x1/x2 și „Sari peste” nu schimbă nimic.
6. „Înapoi în sat” confirmă afișarea (`acknowledge_action(id)`). Monedele zboară în HUD, iar satul jucătorului revine exact ca în salvare.

### Garanții
- **Dublu tap:** butonul se dezactivează la prima apăsare, iar a doua rezolvare este refuzată fiindcă nu mai există acțiune.
- **Închis înainte de alegere:** acțiunea se redeschide identic la pornire, cu același sat și același multiplicator, fără reruncare.
- **Închis după rezultat:** monedele și ținta rămân salvate. La pornire rezultatul se afișează din chitanță, fără a doua plată.
- **Scriere eșuată:** nu se acordă nimic și nu se consumă nimic. Acțiunea rămâne și se poate relua.

## Atacul (Pufi)
- Monede pentru satul 1, x1: **blocat 100**, **reușit 350**, configurabile.
  - Formula: `bază × factorul satului × multiplicator`.
  - Multiplicatorul nu schimbă numărul de avarii sau de scuturi.
- **Scuturi** (max 3): un scut blochează un atac. Scutul se consumă și clădirea nu se avariază. Scuturile nu protejează de jaf. Căsuța SCUT și roata verde nu s-au schimbat.
- **Avarii:**
  - maximum 2;
  - nivelul funcțional este `max(0, construit − avarii)`;
  - o clădire de nivel 1 primește o singură avarie;
  - clădirea devine indisponibilă când nu mai poate fi avariată.
- **Mina** poate fi atacată doar când Piața, Atelierul, Laboratorul, Hanul și Moara au fiecare cel puțin o avarie (`mine_attackable`). Atacul nu atinge cronometrul Minei și nu dă cristale.
- **Hanul:** bonusul de 0/10/20/30/40/50% (nivelul funcțional al Hanului jucătorului) se aplică **o dată**, pe recompensa atacatorului.
  - Exemplu: reușit x5 cu Han 5 = 1750 + 875 = **2625**.
- **Animația:**
  - Pufi intră în zbor, se apropie, se umflă (încarcă) și suflă un glob magic.
  - **Reușit:** impact, scântei, fum, clădirea se zgâlțâie, apar avariile salvate, iar Pufi se rotește de bucurie.
  - **Blocat:** scutul luminos al clădirii apare la impact, pâlpâie, crapă și se sparge în cioburi. Clădirea rămâne intactă, iar Pufi e aruncat înapoi, amețit, dă din cap și ridică din umeri.
  - Nicio geometrie nu se distruge permanent.
- **Texte:**
  - blocat: „ATAC BLOCAT!”, „Scut distrus”, „+X monede”;
  - reușit: „ATAC REUȘIT!”, „Clădire avariată”, „Nivel funcțional X → Y”;
  - la ambele: monedele, bonusul Hanului separat și TOTAL CÂȘTIGAT.

## Jaful (Pongo)
- Rezultate configurabile, pentru x1:

  | Rezultat | Monede | Șansă |
  |---|---|---|
  | mic | 250 | 40% |
  | mare | 600 | 45% |
  | jackpot | 1200 | 15% |

  Suma se înmulțește cu multiplicatorul.
- Jaful este **limitat la monedele satului**. Satul pierde exact suma furată. Bonusul Hanului se adaugă separat atacatorului și nu e luat de la victimă.
- Jaful nu avariază și nu consumă scuturi. Clădirea aleasă schimbă **doar locul animației**, nu șansele (verificat: aceeași extragere pentru oricare dintre cele 6 clădiri).
- **Animația:** 4,7–6,2 s la x1, sau imediat cu „Sari peste”.
  - Pongo intră pe furiș, se uită stânga-dreapta și sapă de trei ori cu lopata (pământ și groapă).
  - Vede sclipirea, deschide sacul și îl umple, apoi îl ridică și fuge.
  - **Mare:** sac mai mare, se clatină sub greutate.
  - **Jackpot:** coloană de lumină, sac uriaș; aproape cade, apoi pleacă triumfător.
- **Texte:**
  - mic: „Ai furat X monede!”;
  - mare: „Jaf reușit! X monede!”;
  - jackpot: „JACKPOT!” și „Pongo a găsit X monede!”;
  - apoi „Monede furate” / „Bonus Han” / „TOTAL CÂȘTIGAT”, toate din chitanță.

## Satele fictive
- Se creează **6 sate** la prima acțiune (persistente în salvare). Fiecare are:
  - id stabil `fv_N` și nume din lista `CONFIG/raids.json` (sate de joc, fără identități reale);
  - nivelurile apropiate de progresul jucătorului (±1, minimum 1, maximum pe clădire);
  - avarii, scuturi 0–3, monede (4.000 + 1.500 × suma nivelurilor) și o nuanță de culoare.
- **Prezentare:** nu se încarcă un al doilea sat. Cele 6 modele ale tablei primesc nivelurile, avariile salvate și nuanța satului fictiv.
  - Traseul și Lerik se retrag; apar numele satului și o cupolă discretă cât satul are scuturi.
  - La ieșire totul revine exact.
- **Alegerea satului:** sunt eligibile doar satele cu cel puțin o țintă pentru tipul acțiunii; dintre ele se alege unul dintre cele mai puțin vizitate.
  - Dacă niciun sat nu mai are ținte (toate clădirile la avarii maxime sau fără monede), cel mai epuizat sat este **înlocuit** cu un sat nou, cu id nou.
  - Înlocuirea nu acordă nimic.
- **Regenerare controlată**, documentată și fără resetare bruscă, aplicată la alegerea satului: +800 monede pe oră (până la maxim), o avarie reparată la 6 h, un scut la 8 h.
- **Jurnalul satului** (`raid_log`, ultimele 30 de intrări) păstrează: atacatorul, clădirea, rezultatul, avaria, scutul folosit, data și ora, monedele pierdute.
  - Intrările `outgoing / fictional` sunt acțiunile tale.
  - Intrările `incoming / test` sunt atacurile de test din Developer Panel asupra satului tău.
  - Nu există atacuri automate asupra satului jucătorului.

## Pregătit pentru server (nefolosit acum)
- Chitanța conține: `attacker_id`, `victim_id`, `village_id`, `target_kind` (`fictional` / `real`), monedele furate, bonusul Hanului, multiplicatorul, ora și id-ul unic al tranzacției.
- Un sat cu `kind: "real"` este deja acceptat de validare. Pentru ținte reale, transferul va fi decis de server; datele clientului nu sunt o autoritate.
- **Evenimente:** fiecare chitanță are `event = {type: attack_completed | heist_completed, result, multiplier}`.
  - `Events.action_points` returnează 0 până când Etapa 4.8 configurează `action_points` în `CONFIG/events.json`.
  - Aterizarea pe ATAC/JAF nu este numărată de două ori.

## Salvare v11
- **Câmpuri noi:** `pending_action`, `last_action` (cu `presented`), `villages`, `raid_log`, `action_seq`, `village_seq`.
- **Migrare din v10:** în memorie, cu câmpuri neutre, fără rescrierea fișierului la încărcare. Prima tranzacție scrie v11.
- **Validare:**
  - satele (niveluri, avarii ≤ min(2, nivel), scuturi ≤ 3, monede ≤ maxim);
  - acțiunea în așteptare (tip, multiplicator valid);
  - chitanța și limita jurnalului.

  O copie invalidă este respinsă și se folosește copia alternativă.
- Câmpul `landing.action_id` din chitanța aruncării leagă aterizarea de acțiune.

## Economie (simulare `tools/sim_economy_v45.gd`, actualizată)
Atacurile și jafurile reale (rezolvate pe prima clădire eligibilă) au înlocuit estimarea din 4.5. Satul 1 complet (302.000 monede, 28 de upgrade-uri) se termină astfel:

| Scenariu | Zile | Monede din atac + jaf |
|---|---|---|
| Activ x1 | 6,0 | ~97.500 |
| Activ x2 | 5,3 | ~103.900 |
| Activ x5 | 6,3 | ~89.700 |
| Activ x10 | 6,3 | ~100.500 |
| Ocazional (energie max 100/zi) | 8,0 | ~93.000 |

Ținta din 4.5 (5–7 zile activ) este atinsă. Coloana B a simulării adaugă doar energia estimată din evenimente (Etapa 4.8), care nu este implementată.

## Developer Panel — „Atac și jaf” (numai DEBUG)
- Multiplicatorul testelor: x1 / x2 / x5 / x10.
- Aterizare reală pe ATAC / JAF, cu zaruri și animație.
- ATAC / JAF instant, cu alegerea clădirii.
- Sate fictive: creare, alegerea satului pentru acțiunea în așteptare, scuturi, monede, avariile oricărei clădiri.
- Jaf forțat: aleator / mic / mare / jackpot.
- Teste pe tranzacțiile reale: atac blocat, atac reușit, Mina protejată, Mina deblocată, clădire cu 2 avarii, atac x10, jaf mic / mare / jackpot, victimă fără destule monede, bonusul Hanului pe toate nivelurile, repetarea aceleiași acțiuni, repornire în timpul acțiunii, întreruperea animației, anularea acțiunii, distribuția a 10.000 de jafuri.
- Jurnalul satului, cu etichete [TEST] / [SAT FICTIV].
- Resetare selectivă: „Atacuri, jafuri și sate fictive”.

Forțările și anularea există numai în `dev_profile.gd`. Salvarea normală nu le are, iar panoul nu există în Release.

## Teste
- `tools/check_raids_v47.gd` — 320–321 verificări (numărul variază cu o unitate după rezultatul aleator al unui atac din scenă), grupate în:
  - A tabla;
  - B atacul;
  - C Mina;
  - D jaful (inclusiv 30.000 de extrageri);
  - E satele fictive;
  - F salvările (v10 → v11, recuperare, jurnal, copie invalidă);
  - G scena reală (atingere 3D, dublu tap, sari peste, texte, revenire, repornire înainte și după rezultat, așezarea panourilor în portret).
  - în plus, toate testele instant din pagina DEBUG „Atac și jaf” sunt rulate și trebuie să raporteze ✔.
- **Teste de mutație** (regresii introduse intenționat în `board_save.gd`, fișierul restaurat după fiecare); toate au fost prinse:

  | Mutație | Erori găsite |
  |---|---|
  | fără validarea eligibilității | 9 |
  | jaf nelimitat la monedele satului | 3 |
  | aruncare permisă cu acțiune în așteptare | 3 |
  | bonus Han dublat | 11 |
  | acțiunea nu se golește (dublă plată) | 15 |
  | scuturile ignorate | 8 |
- **Toate cele 17 suite** trec cu 0 erori (vezi `docs/PREDARE.md` pentru comenzi).
- **Suite vechi actualizate legitim:** fixturile care construiesc o poziție de test pornesc fără acțiune în așteptare, iar versiunea așteptată devine `Save.VERSION`. Fiecare modificare are comentariul „Etapa 4.7”:
  - `check_board_rewards.prepare`, `check_board_v44.land`, `check_buildings_v45.land`, `check_energy_events._land`;
  - bucla de 3.000 de aruncări din `check_energy_events`, `check_super_crystal`, `check_board`;
  - `check_developer`, unde atacul de pe căsuța 3 este anulat explicit în DEBUG.
  - `check_board_v44` și `check_energy_events`: aterizările DEBUG pe fiecare tip / căsuță anulează acțiunea rămasă de la ATAC înainte de aterizarea următoare;
  - `check_board`: după repornire, dacă satul advers s-a redeschis, testul alege „Mai târziu”;
  - `check_board_polish`: filtrul „șantier” ignoră emițătorii (opriți) de fum ai avariilor;
  - `check_visual`, `check_animation`: panoul are acum 12 pagini.
- **Bug-uri găsite și reparate în timpul etapei:**
  - ieșirea prematură din satul advers la confirmare (ordinea refresh / fază);
  - panourile întinse pe tot ecranul (înălțime veche după autowrap);
  - cheile chitanței (StringName vs String) și multiplicatorul evenimentului reîncărcat ca număr real — chitanța nu era identică după repornire;
  - simularea DEBUG blocată de acțiunea în așteptare și de tranzacția încă „ocupată”;
  - rândurile prea late ale paginii DEBUG la 720 px.

## Verificări manuale pe Android
- Lizibilitatea satului advers în portret: atingerea clădirilor mici (Mina, Laboratorul) și a butoanelor de clădiri.
- Ritmul animațiilor la x1 / x2, „Sari peste” în orice moment și închiderea aplicației în timpul animației.
- FPS pe calitate Redusă / Medie / Ridicată în timpul jackpotului (coloana de lumină și particulele). Nu există încă măsurători pe telefon.
- Fumul clădirilor cu 2 avarii (6 particule pe clădire) pe telefoanele slabe.

## Limitări cunoscute
- Avariile sunt marcaje (urme, scândură, grindă, fum), nu modele avariate dedicate.
- Satele fictive refolosesc cele 6 modele, cu nuanță diferită; castelul și peisajul rămân aceleași.
- Pufi și Pongo sunt animați procedural, pe rig-uri din piese rigide (fără schelet). Lopata și sacul sunt recuzită procedurală.
- Sunetele refolosesc evenimentele existente (puf, ciocan, aplauze, cristal).
