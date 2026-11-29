# Etapa 4.7.1 — Lerik Meshy integrat în joc

Lerik de pe tablă este acum modelul generat în Meshy și aprobat vizual: geometria, texturile, scheletul și clipul lui de alergare sunt cele din fișierul primit. Personajul nu a fost reconstruit și nu i s-a schimbat aspectul. Modelul procedural de până acum rămâne în proiect ca rezervă și poate fi repus printr-o setare.

Nu s-au modificat: traseul și cele 36 de căsuțe, zarurile, energia, multiplicatorii, economia, clădirile, Mina, Super Cristalul, roțile, cuferele, colecțiile, atacurile, jafurile, satele fictive, salvarea, Pongo și Pufi.

## Fișierul Meshy (verificat efectiv)

`assets/characters/lerik_meshy/source/Meshy_AI_Vulpoiul_Aventurier_20261129_animated_mixamo_Running.glb`. Fișierul este păstrat byte cu byte (SHA-256 `a0fd4bb2…c42701d`, verificat de test). Imaginile lângă el sunt extrase automat de Godot la import.

| | |
|---|---|
| Geometrie | **10.394 triunghiuri**, 13.986 vârfuri, o singură plasă (`output_unwrapped`), suprafață închisă (0,08% muchii deschise). Inspecție: `python3 tools/lerik_meshy/inspect_glb.py <fișier>`, fără probleme |
| Materiale | **1 material** (`BakedMaterial`, PBR, ambele fețe), deci **1 draw call** |
| Texturi | 3 × 2048 px: culoare, hartă normală, metal/rugozitate (metal = 0 în textură, rugozitate ~0,5). Fără transparență |
| Schelet | **71 de oase**: Mixamo (bazin, coloană 3, gât, cap, umeri, brațe, antebrațe, mâini cu degete, picioare, labe) + **urechi** (`Bone_058–061` dreapta, `Bone_062–065` stânga, câte 4) + **coadă** (`Bone_005–008`, 4) + `headfront` + 5 oase suplimentare la mâna stângă (`Bone_024`, `Bone_054–057`) |
| Animații | **un singur clip: `Running`** (0,633 s, un ciclu de doi pași, 156 de piste, pe loc). **Nu există** Idle, Walk, Celebrate, Surprise sau reacții |
| Orientare, origine | Y în sus, privește spre **+Z** (ca Lerik vechi), tălpile la y = 0, 2,4 unități înălțime cu urechi, centrul tălpilor la z ≈ +0,13 |

## Cum este integrat

`scenes/characters/lerik_meshy.tscn`:
- `LerikMeshy`: rădăcina, cu `scripts/characters/lerik_meshy_rig.gd`; ia locul nodului `Lerik/Corp`.
- `Adaptor`: scara 0,68 și deplasarea z −0,095, ca tălpile să stea centrate pe căsuță și înălțimea să fie cea a lui Lerik vechi (1,96 m pe tablă, cu scara 1,2 a pionului). Orientarea nu trebuie corectată.
- `Model`: instanța GLB-ului original.

`scripts/characters/lerik_model.gd` instalează modelul ales în locul lui `Lerik/Corp`, cu același nume și aceeași transformare de repaus. Alegerea vine din setarea de proiect **`lerion/lerik_model`**:
- `"meshy"` (implicit);
- `"procedural"` (rezerva: `assets/board/lerik.glb` + `lerik_pose.gd`, neschimbate).

În Developer Panel, pagina „Animații și momente” are butoanele „Lerik Meshy” și „Lerik procedural (rezervă)”, care comută modelul doar în sesiunea curentă. `board.tscn` nu a fost modificat.

**Jocul nu s-a schimbat:** `board_game.gd` mută pionul `Lerik` pe traseu și îl orientează după tangenta drumului exact ca înainte. Camera urmărește același pion. `LerikAnimator` păstrează stările, clipurile, semnalele, „Grăbește” și `settle()`. Animatorul transmite în plus rig-ului starea, faza alergării și săritura de pe ultima căsuță (`drive_state`); rig-ul procedural ignoră aceste informații.

Rig-ul adaptor (`lerik_meshy_rig.gd`) lucrează în trei straturi:
1. **Clipul real `Running`**, cât timp Lerik aleargă pe tablă. Ciclul lui e sincronizat cu distanța parcursă: un ciclu la 0,9 m, ca pasul să nu alunece. În rest rulează **Repaus**, adică poza de repaus a scheletului din fișier (o cheie pe os, nicio mișcare inventată). Trecerea dintre ele e un cross-fade de 0,18 s.
2. **Stratul de oase:** canalele animatorului care există deja în joc (privirea capului, urechile, coada din arcurile secundare, gesturile brațelor și picioarelor din reacții) rotesc oasele reale corespunzătoare. Brațele și picioarele sunt lăsate clipului `Running` cât timp acesta rulează.
3. **Rădăcina:** salt, aplecare, rotire, turtire, ca la toate personajele. Cât rulează `Running`, care are propriul balans, săltarea animatorului e redusă la 30%.

**Curățarea ponderilor (în memorie, fișierul rămâne neschimbat).** Rig-ul automat Meshy lega mănușile de bazin și coapse (și umerii de cap): ridicarea brațului întindea o fâșie maro de la mănușă la șold. Rig-ul atribuie fiecare dintre cele 3.003 vârfuri amestecate părții care îl domină (umerii își păstrează amestecul) și ascunde cele 115 triunghiuri care uneau mănușa de șold. Materialul rămâne cel original, cu ambele fețe: prin micile deschideri de sub mănuși se vede interiorul mănușii, nu fundalul.

## Animațiile cerute

| Cerință | Ce rulează | Sursa |
|---|---|---|
| Run (deplasarea pe tablă) | clipul `Running`, sincronizat cu pasul | **GLB (real)** |
| Idle | poza de repaus + respirația, privirea și urechile animatorului (pe oase) | schelet + animatorul jocului |
| Reacția la zaruri (`watch`, `wow` / `hmm` / `nod`) | privire spre zaruri, legănare, cap și brațe pe oase | animatorul jocului |
| Aterizare (`land`), Celebrate (`land_big`), Surprise (`surprise`), Confused, Wobble, START | salturi, rotiri și brațe sus (limitate la 2,1 rad), aplicate pe oasele reale | animatorul jocului |
| **Walk** | **nu există**: jocul folosește doar alergarea, iar butonul Walk din showcase e dezactivat | — |
| Expresii faciale, clipit, gură, sprâncene, ochelari coborâți, vârful bandanei | **imposibil**: fața, ochelarii și bandana fac parte din textură și din aceeași plasă, fără oase | — |

Reacțiile nu sunt clipuri noi: sunt clipurile existente ale jocului (`lerik_animator.gd`), mutate de pe piesele rigide ale modelului vechi pe oasele modelului nou. Nu am inventat animații Idle, Walk, Celebrate sau Surprise.

**Ce trebuie exportat din Meshy pentru animații complete.** Același personaj, cu același rig, câte un GLB pentru fiecare clip:
- Idle (respirație);
- Walk;
- Celebrate / Cheer (bucurie, brațe sus);
- Surprised (tresărire);
- opțional un clip scurt de „privit în jos / gândit” pentru zaruri.

Cu acest rig, clipurile se pot adăuga în `lerik_meshy_rig.gd` pe stările existente (IDLE, clipurile `land_big` și `surprise`); adaptorul are deja cross-fade și selecție pe stare. Pentru expresii faciale, Meshy ar trebui să exporte fie blend shapes, fie oase pentru ochi și gură. Exportul actual nu le are.

## Limitările rig-ului

- Fără oase pentru ochi, pleoape, gură, sprâncene, ochelari și bandană: aceste canale ale animatorului sunt ignorate.
- Urechile și coada au oase, dar nu au animație în fișier. Primesc doar mișcarea secundară a animatorului.
- Ponderile automate Meshy erau imperfecte la mâini și șold; sunt corectate în memorie, cu urmele descrise mai sus. La brațe ridicate peste ~2 rad ar putea apărea întinderi pe umeri, de aceea ridicarea este limitată la 2,1 rad.
- `Running` este pe loc, iar deplasarea o face jocul: dacă pionul s-ar mișca mult mai repede, rig-ul accelerează clipul doar până la 1,6×.

## Android și performanță

- 10.394 triunghiuri, 1 draw call, 71 de oase de skinning: o încărcătură obișnuită pentru un personaj principal pe mobil. **FPS-ul nu a fost măsurat pe telefon**; un model de 10.000 de triunghiuri nu garantează 60 FPS.
- Texturi: originalele de 2048 px, importate cu compresie VRAM (ETC2/ASTC pe Android, cu `compress/mode=2`; harta normală are `normal_map=1`). Memorie video estimată: ~3 × 2,7 MB cu mipmap-uri. Dacă pe telefoanele slabe e nevoie, următorul pas ar fi `process/size_limit=1024` pe harta normală și pe metal/rugozitate (culoarea rămâne la 2048), cu o comparație vizuală înainte.
- Fără transparențe și fără reflexii scumpe (fără sondă, fără SSR). Materialul are ambele fețe; diferența față de o singură față se poate compara în showcase.
- Plasa e reconstruită în memorie pentru curățarea ponderilor, deci se pierd LOD-urile generate de Godot la import. La 10.000 de triunghiuri pentru un singur personaj, impactul e mic.

## Grafica

Texturile Meshy nu au fost modificate. Pe tablă, cu lumina jocului (soare 0,8, ambient 0,41), culorile sunt cele din fișier, cu sau fără umbre. Showcase-ul folosește aceeași lumină, fiindcă sub lumina mai puternică a showcase-ului procedural texturile PBR deveneau galbene. Showcase-ul nu are umbra soarelui în timp real, pentru că în scena mică și luminoasă a showcase-ului texturile ieșeau decolorate. Pe tablă, umbrele funcționează normal.

**Diferențe față de fișierul Meshy:**
- scara 0,68 și centrarea tălpilor;
- ponderile curățate și cele 115 triunghiuri ascunse;
- mișcările capului, urechilor, cozii și brațelor adăugate de animator.

Geometria, UV-urile, texturile și materialul sunt cele originale.

## Showcase

Deschide `scenes/lerik_meshy_showcase.tscn` și apasă **F6**.
- Unghiuri: Față, 3/4 față, Stânga, Spate, Dreapta, 3/4 spate (tastele 1–6), „Rotire 360°”, rotire prin tragere.
- Zoom: rotița, ciupirea sau sliderul.
- Acțiuni: Idle, Run (clipul real), Walk (dezactivat, nu există), Watch Dice, Dice Reaction, Land, Celebrate, Surprise, Confused.
- Materiale: original (ca în joc), fețe spate ascunse (comparație), doar culoare, gri.
- „Comparație cu Lerik vechi” pune modelul procedural alături.
- Bara de sus afișează triunghiurile, vârfurile, draw call-urile, materialele, texturile, oasele, clipurile din GLB și clipul care rulează.

Showcase-ul procedural `scenes/lerik_showcase.tscn` rămâne pentru modelul de rezervă.

## Fișiere

| Fișier | Schimbare |
|---|---|
| `assets/characters/lerik_meshy/source/*.glb` (+ imaginile extrase) | modelul Meshy, nou, neschimbat; texturile în VRAM, harta normală marcată |
| `scenes/characters/lerik_meshy.tscn` | nou: adaptorul modelului |
| `scripts/characters/lerik_meshy_rig.gd` | nou: clip real, poză de repaus, strat de oase, curățarea ponderilor |
| `scripts/characters/lerik_model.gd` | nou: alegerea reversibilă a modelului |
| `scenes/lerik_meshy_showcase.tscn`, `scripts/characters/lerik_meshy_showcase.gd` | showcase-ul |
| `scripts/board/board_game.gd` | instalarea modelului ales înainte de animator; `use_lerik()` |
| `scripts/board/lerik_animator.gd` | transmite starea, faza alergării și săritura rig-urilor cu clipuri (`drive_state`) |
| `scripts/board/lerik_pose.gd` | `head_transform()` (aceeași interfață ca rig-ul nou) |
| `scripts/developer/developer_panel.gd` | butoanele de comutare a modelului |
| `project.godot` | setarea `lerion/lerik_model="meshy"` |
| `tools/check_lerik_meshy.gd` | test nou |
| `tools/check_premium.gd` | citește capul prin `head_transform()`, valabil pentru ambele modele |
| `tools/lerik_meshy/inspect_glb.py` | verificarea unui GLB înainte de folosire |

Încercarea anterioară (GLB-ul „optimizat” corupt, uneltele de reconstrucție și testul de schelet pe modelul procedural) a fost scoasă din proiect; rămâne în istoricul git.

## Teste

`XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/<suită>.gd`

| Suită | Rezultat |
|---|---|
| **check_lerik_meshy** (nou) | **81 verificări, 0 erori** |
| check_board | 1532, 0 erori |
| check_board_polish | 323, 0 erori |
| check_board_rewards | 6903, 0 erori |
| check_crystal | 70, 0 erori |
| check_developer | 138, 0 erori |
| check_map | 0 erori |
| check_premium | 329, 0 erori (după trecerea la `head_transform()`) |
| check_village_flow | 47, 0 erori |
| check_super_crystal | 1197, 0 erori |
| check_energy_events | 458, 0 erori |
| check_cards | 479, 0 erori |
| check_visual | 129, 0 erori |
| check_animation | 143, 0 erori |
| check_construction | 319, 0 erori |
| check_board_v44 | 424, 0 erori |
| check_buildings_v45 | 281, 0 erori |
| check_raids_v47 | 320, 0 erori |
| check_lerik_v471 | 150, 0 erori (partea de joc comută pe modelul de rezervă, pe care îl testează) |

Toate suitele rulează cu Lerik Meshy pe tablă (setarea implicită).

`check_lerik_meshy` verifică:
- **fișierul:** SHA-ul, triunghiurile, materialul, texturile, scheletul și oasele cerute, clipul `Running` și lipsa celorlalte clipuri; Lerik procedural, Pongo și Pufi identici byte cu byte;
- **rig-ul:** tălpile pe sol, înălțimea, centrarea, curățarea ponderilor, Repaus ↔ Running, ieșirea din `Running` la săritura de pe ultima căsuță, capul, urechile și coada pe oase, faptul că stratul de oase nu se aplică de două ori în același cadru, rădăcina și revenirea în repaus;
- **jocul pe tablă:** modelul instalat ca `Corp` și condus de animator, privirea spre zaruri, camera, `Running` în timpul deplasării, orientarea după direcția de mers la curbe, sosirea centrată pe căsuța 7 (3 + 4), Running → Repaus, bucuria, surpriza, `settle`, „Grăbește”, salvarea v11 neschimbată, reîncărcarea cu aceeași poziție, comutarea la modelul procedural și înapoi;
- **showcase-ul:** numerele afișate, unghiurile, toate acțiunile, `Running` real, vederile de material, comparația.

Capturile sunt făcute în Godot (randare software llvmpipe, xvfb), nu pe telefon.

Neexecutat: build APK/AAB (exclus explicit), test pe telefon real și măsurarea FPS.
