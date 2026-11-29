# Etapa 4.7.3 — Jaful lui Pufi: sat adversar, infiltrare în castel și minijocul slot

Când Lerik aterizează pe o căsuță **JAF** (8, 18, 26), jaful nu se mai rezolvă pe ecranul vechi de jaf. Acum îl joacă Pufi, de la un capăt la altul: jucătorul alege unul din trei sate fictive, Pufi pleacă din satul nostru și zboară spre satul adversarului. Acolo intră pe poarta castelului, trage de maneta unui slot cu trei tamburi în sala comorilor, iese cu prada și se întoarce la zborul lui ambiental. Lerik rămâne pe căsuța lui și jocul continuă.

Toate rezultatele sunt hotărâte și **salvate de `board_save.gd`** înainte să înceapă orice animație. Prezentarea nu trage la sorți nimic și nu plătește nimic.

> **Notă despre nume.** În proiect, ATAC era deja al lui Pufi, iar JAF al lui Pongo (Etapa 4.7). Cererea 4.7.3 spunea „nu modifica ATAC-ul lui Pongo”. Am lăsat **ATAC complet neschimbat** (ecranul, regulile, clipurile lui) și am înlocuit doar prezentarea **JAF** cu jaful lui Pufi. Ecranul vechi de jaf cu Pongo nu mai e folosit pentru JAF. Codul lui rămâne în `raid_screen.gd`, fiindcă ATAC îl folosește în continuare.

## 1. Arhitectură

| Fișier | Rol |
| --- | --- |
| `CONFIG/raids.json` → `heist` | simbolurile (MONEDĂ, SAC, LINGOU), cele 5 categorii (tipar, simbol, monede la x1, pondere), 3 candidați |
| `scripts/economy/raid_service.gd` | reguli pure: `symbols()`, `symbol_name()`, `reels_for(outcome, rng)`, `outcome_of(reels)`, `heist_coins()`, `heist_probability()` |
| `scripts/board/board_save.gd` | tranzacțiile: oferta de 3 sate (`_heist_offer`), `heist_candidates()`, `heist_chosen()`, `choose_heist_village(id)`, `spin_heist()`, `heist_spin()`, `resolve_heist()`, plus validarea și conversia tipurilor la încărcare |
| `scripts/heist/heist_director.gd` | mașina de stări a jafului: zborurile lui Pufi (curbe Bézier), tranzițiile, camerele, reluarea după repornire. Nu plătește și nu trage la sorți |
| `scripts/heist/heist_target_picker.gd` | fereastra „ALEGE SATUL PE CARE VREI SĂ-L JEFUIEȘTI” |
| `scripts/heist/opponent_village.gd` | satul adversarului, construit din modelele jocului |
| `scripts/heist/heist_slot.gd` + `scenes/minigames/pufi_heist_slot.tscn` | interiorul castelului (2D) și slotul |
| `scripts/characters/pufi_character.gd` | nou: `set_reach(side, target, weight)` și `hand_position(side)`, pentru ca Pufi să-și ducă mâna pe manetă |
| `scripts/board/board_game.gd` | creează directorul după Pufi ambiental, trimite JAF spre el (`open_raid`), îl reia la repornire (`_recover_raid`) și blochează tabla cât rulează (`raid_active`) |
| `assets/heist/` | `castle_interior.png` (randarea interioară trimisă, curățată), `lever_knob.png`, `lever_stick.png`, `symbol_coin/sack/bar.png` |
| `tools/heist_art/` | scripturile care au extras arta din randare (`rebuild_interior.py`, `cut_symbols.py`) și sursa originală. Directorul are `.gdignore`, deci Godot nu-l importă |

**Un singur Pufi.** Directorul nu creează alt dragon. Oprește controlat zborul ambiental (`pufi_flight.stop()`), zboară cu aceeași instanță, o împrumută camerei slotului (o mută în `SubViewport`-ul interiorului), o ia înapoi la ieșire și o predă din nou zborului în jurul castelului (`enter_flight_mode`, `start`), din punctul buclei unde ajunge.

## 2. Mașina de stări

```
IDLE → TARGET_SELECTION → PLAYER_VILLAGE_DEPARTURE → OPPONENT_VILLAGE_APPROACH → CASTLE_ENTRY
     → SLOT_READY → SLOT_SPINNING → SLOT_RESULT → CASTLE_EXIT → RETURN_FLIGHT → COMPLETE → IDLE
```

| Fază | Ce se vede | Ce se salvează |
| --- | --- | --- |
| TARGET_SELECTION | fereastra cu cele 3 sate. „Mai târziu” închide fereastra, iar jaful rămâne în așteptare | oferta era deja salvată la aruncare |
| PLAYER_VILLAGE_DEPARTURE | Pufi iese din bucla lui, accelerează (ease 2.2) în sus și afară din cadru | `choose_heist_village` (`chosen = true`) |
| OPPONENT_VILLAGE_APPROACH | tranziție, satul advers, camera largă care coboară spre poartă, Pufi venind din spatele camerei | — |
| CASTLE_ENTRY | ultima porțiune, mai rapidă, prin poarta calculată din dimensiunile castelului | — |
| SLOT_READY | interiorul: Pufi intră zburând, aterizează și se întoarce spre aparat. Butonul „Trage de manetă!” | — |
| SLOT_SPINNING | Pufi zboară la bilă, o apucă și trage. Tamburii pornesc și se opresc stânga, centru, dreapta | `spin_heist` **înainte** de animație: categoria, tamburii și baza |
| SLOT_RESULT | evidențierea liniei, animația pe nivel, totalul | `resolve_heist`, **o singură plată**, la oprirea ultimului tambur |
| CASTLE_EXIT | Pufi iese pe poartă cu sacul de pradă | — |
| RETURN_FLIGHT | satul nostru, camera noastră. Pufi coboară din cer pe bucla lui | — |
| COMPLETE | monedele zboară în HUD, apare mesajul „+N monede · jaf la …” | `acknowledge_action` |

Cât rulează jaful, tabla e blocată: `raid_active()` include `heist.active()`, deci nu se poate arunca. `_abort(reason)` este ieșirea de siguranță: revine pe tablă, Pufi zboară din nou, iar jaful salvat rămâne neatins și se reia la următoarea deschidere.

**Reluarea după repornire** (`_recover_raid`):
- jaf neales → fereastra de alegere, cu **aceleași** 3 sate;
- ales, netras → direct interiorul (SLOT_READY);
- tras, neplătit → interiorul joacă tragerea **salvată** (aceiași tamburi) și o plătește o dată;
- plătit, neconfirmat → interiorul arată rezultatul din chitanță (`resume_paid`). Nu se plătește din nou; urmează ieșirea și întoarcerea.

## 3. Generarea adversarilor

La aterizarea pe JAF, `_open_action` alege 3 sate **fictive** diferite, toate cu monede (`coins > 0`). Primul e satul ales după regula din 4.7, celelalte sunt amestecate din satele eligibile. Dacă nu sunt destule, se completează cu `_replace_exhausted_except`. Ofertele se salvează în `pending_action.candidates` împreună cu `chosen = false`. După repornire apar aceleași sate, în aceeași ordine.

Fereastra arată pentru fiecare sat numele, emblema (inițiala satului, în culoarea steagului), „Sat fictiv · nivel N”, un castel mic în culorile lui, vistieria și butonul **JEFUIEȘTE**. Nu prezintă nicăieri un sat local ca jucător real. O intrare cu `kind = "real"` ar primi eticheta „Prieten”, ca pregătire pentru multiplayer. Multiplayer real nu există încă.

**Satul adversarului** (`opponent_village.gd`) e o scenă ușoară, refolosibilă, făcută din asset-urile existente: pajiște, crânguri, castelul, cele 6 clădiri ale satului la nivelurile și avariile salvate, bordurile curții. Are tenta și steagul satului, plus pietre și tufe așezate din `hash(id)`. Nu are tablă și nici căsuțe. Stă departe de satul nostru (`OFFSET = (0, 0, -2400)`), are camera ei și se eliberează la întoarcere. Poarta (`gate()`) se calculează din AABB-ul real al castelului: mijlocul feței din față, la înălțimea ușii.

## 4. Animațiile lui Pufi

- **Plecarea**: din poziția și direcția curente, în postura de zbor (FLIGHT_POSE), accelerând spre un punct proiectat deasupra cadrului.
- **Apropierea**: cadrul portret e îngust, așa că Pufi vine de deasupra și din spatele camerei, pe mijlocul imaginii, spre castel. Camera trece în 3,2 s de la planul larg la planul pe poartă.
- **Intrarea**: o curbă scurtă (0,85 s, accelerată) care trece la mai puțin de 0,8 m de poartă și se termină în interiorul ei (`gate_inside`). Urmează o tranziție caldă.
- **Interiorul**: Pufi apare în sală printr-un `SubViewport` 3D transparent cu cameră ortografică (100 px pe unitate), deci e același model 3D animat. Zboară la bilă, își duce mâna dreaptă pe ea (`set_reach`, rotirea umărului spre țintă), o ține cât coboară maneta și o eliberează.
- **Rezultatul**: pentru „nimic”, un ridicat de umeri comic cu aripile lăsate; mic și mediu, unul sau două salturi; mare, o piruetă în zbor; jackpot, două piruete mai înalte.
- **Ieșirea**: Pufi iese pe poartă cu sacul de pradă (`Sprite3D` cu simbolul SAC) și urcă spre cer.
- **Întoarcerea**: Pufi coboară din cer pe tangenta buclei din jurul castelului nostru, apoi `flight.start()`.

Durata unui jaf complet e de aproximativ 25–30 s. Cu „Mișcare redusă” totul rulează de 1,6 ori mai repede.

## 5. Interfața slotului (Android portret)

Sala comorilor este randarea interioară trimisă (941×1672), încadrată „contain” pe ecran, cu un fundal estompat pentru marginile ecranelor mai lungi. Pe ea stau 3 tamburi decupați exact în ferestrele aparatului, linia de plată (y 822), maneta (tija și bila desenate separat, cu pivot), titlul, butonul mare de jos și rezumatul.

Tamburii sunt benzi de simboluri care se repetă. În mișcare au neclaritate de viteză, iar la oprire coboară cu un mic recul pe simbolul salvat. Se opresc la 1,15 s / +0,6 s / +0,6 s: stânga, centru, dreapta. Linia câștigătoare se aprinde. Monedele sunt `CPUParticles2D`, în număr care crește cu nivelul. Rezumatul arată „FURAT”, „BONUS HAN”, „TOTAL CÂȘTIGAT” și un banner cu numele categoriei.

**Performanță.** Cât e deschis interiorul, viewport-ul 3D principal e oprit (`disable_3d`). Viewport-ul lui Pufi randează la 0,75 din rezoluție, cu MSAA 2x, și doar cât sala e vizibilă. Satul advers există numai în fazele lui.

## 6. Probabilități și recompense

| Categorie | Tamburi | Monede la x1 | Pondere | Probabilitate |
| --- | --- | ---: | ---: | ---: |
| JACKPOT | LINGOU · LINGOU · LINGOU | 1500 | 5 | 5% |
| Mare | SAC · SAC · SAC | 1000 | 10 | 10% |
| Mediu | MONEDĂ · MONEDĂ · MONEDĂ | 700 | 15 | 15% |
| Mic | două la fel + unul diferit | 450 | 50 | 50% |
| Consolare | toate diferite | 175 | 20 | 20% |

Valoarea așteptată la x1 este **540 de monede**, apropiată de jaful din Etapa 4.7 (~550: 250/600/1200 la 40/45/15%). Economia nu se schimbă. Valorile sunt provizorii și se revizuiesc odată cu Etapa 4.8.

- Categoria se trage o dată, în `spin_heist`. `reels_for` construiește tamburii care o arată exact (perechea și „toate diferite” sunt amestecate). `_valid_raids` respinge o tragere salvată incoerentă, cu tamburi diferiți de categorie.
- **Plata**: `furat = min(bază × multiplicatorul aruncării, vistieria satului)`. Bonusul Hanului se calculează o singură dată, pe suma furată. Total = furat + Han. Satul pierde doar suma furată.
- Nu există energie suplimentară, pariu, miză sau bani reali. Maneta se trage o dată pe jaf, iar jaful e plătit de aruncarea care a ajuns pe JAF.
- Chitanța (`last_action`) păstrează `result`, `reels`, `base`, `stolen`, `inn_bonus`, `total` și `building = "Castelul"`.

## 7. Compatibilitate

- Salvarea rămâne la versiunea curentă. Câmpurile noi (`candidates`, `chosen`, `spin`) sunt opționale. Un jaf în așteptare salvat înainte de 4.7.3 (fără oferte) se consideră ales, cu satul salvat, și merge direct în castel.
- `check_raids_v47` a fost actualizat **pentru regulile noi documentate** (simboluri, cinci categorii, x10 = 15.000 la jackpot, plafonul victimei). Nu a fost slăbit: aceleași garanții, cu valorile noi.
- ATAC, zarurile, construcția, Super Cristalul, cuferele, energia și evenimentele sunt neschimbate.

## 8. Meniul DEBUG (numai profilul DEBUG)

Pagina „Atac și jaf” are acum:
- **Rezultat de jaf forțat**: Aleator, 3 lingouri (JACKPOT), 3 saci, 3 monede, Două la fel, Toate diferite;
- **Faze direct**: Alegerea satului, Plecarea lui Pufi, Satul advers + intrarea, Interiorul (slot), Ieșirea și întoarcerea. Fiecare buton pregătește un jaf real, cu multiplicatorul de teste;
- **Închidere după tragere + reluare**: salvează tragerea, verifică că o copie a profilului citește aceeași tragere și reia jaful așa cum ar face-o o repornire.

## 9. Teste

`tools/check_pufi_heist.gd` are **73 de verificări**:
- **regulile**: trei simboluri, EV ≈ 540, tamburii care arată exact categoria (300 de trageri pe categorie);
- **salvarea**: JAF pe 8/18/26, trei sate diferite cu monede, nicio aruncare cât jaful așteaptă, alegere refuzată în afara ofertei, aceleași sate și aceeași alegere după repornire, tragerea salvată fără plată și fără energie, idempotentă la a doua tragere și la repornire, satul blocat după tragere, plata cu Hanul o dată, nicio a doua plată, chitanța, toate cele 5 categorii, plafonul victimei, salvarea veche, respingerea unei trageri incoerente;
- **tabla reală**: un singur Pufi, fereastra cu 3 adversari, energie doar pentru aruncare, nicio aruncare în timpul jafului, alegerea, oprirea zborului ambiental, satul advers cu camera lui, trecerea prin poartă (< 0,8 m), același Pufi în sală, butonul activ, rezultatul salvat înainte de animație, mâna lui Pufi la bilă (< 12 px) și maneta coborâtă, tamburii opriți pe simbolurile salvate, plata o dată, ieșirea cu sacul, eliberarea satului advers, revenirea camerei, Pufi înapoi pe buclă, Lerik pe aceeași căsuță care apoi joacă mai departe, ATAC neschimbat;
- **reluarea**: repornire după tragere (aceiași tamburi, o plată) și după plată (rezultatul din chitanță, fără plată nouă);
- **DEBUG**: fazele DEBUG, ieșirea de siguranță.

Toate cele 21 de suite rulate pentru etapă trec cu 0 erori (lista e în `docs/PREDARE.md`).

## 10. Limitări cunoscute

- Pufi era pictat în randarea primită. Zona din spatele lui (peretele, o parte a podelei și marginea din stânga a aparatului) e **reconstruită** din fragmente ale aceleiași imagini (detaliu și lumină separate). De aproape se vede că e refăcută. Șanțul manetei are o mică pată unde era tija pictată.
- Simbolurile sunt decupate din randare, cu strălucirea lor, nu desenate vectorial.
- Satul adversarului e același castel, cu aceleași clădiri recolorate. Variația vine din niveluri, avarii, tentă și decor. Nu are tablă proprie.
- Sate fictive locale: nu există server și nici multiplayer real.
- FPS-ul pe telefon nu a fost măsurat. Testele rulează headless și capturile sunt făcute cu OpenGL pe Xvfb.
- Nu s-a generat APK sau AAB.

## 11. Pași de test manual

1. Pornește în profilul DEBUG. În meniul DEBUG → „Atac și jaf”, alege „3 lingouri (JACKPOT)” și multiplicatorul x2.
2. Aruncă până pe un JAF, sau folosește „Aterizare reală pe JAF”. Apar trei sate fictive. Apasă JEFUIEȘTE la al doilea.
3. Urmărește plecarea, satul advers și intrarea pe poartă. În sală, apasă „Trage de manetă!”.
4. Verifică dacă tamburii se opresc pe trei lingouri, apare bannerul JACKPOT, iar totalul este 3000 (dacă satul are destule monede) + bonusul Hanului. Apasă „Pleacă cu prada”.
5. Pufi iese cu sacul și se întoarce în jurul castelului. Monedele din HUD cresc cu totalul, Lerik e pe aceeași căsuță și poți arunca din nou.
6. Repetă cu „Închidere după tragere + reluare” sau închide aplicația imediat după tragere. La redeschidere se reiau aceiași tamburi și plata se face o singură dată.
7. Apasă „Mai târziu” în fereastra de alegere. Jaful rămâne în așteptare, iar butonul „JEFUIEȘTE CU PUFI · xN” îl redeschide.
