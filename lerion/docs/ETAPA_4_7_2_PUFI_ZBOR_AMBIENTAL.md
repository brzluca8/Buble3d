# Etapa 4.7.2 — Pufi, dragonul ambiental

> **Actualizare 4.7.2B:** postura de zbor, pivoturile, stările (7) și animația aripilor descrise mai jos au fost înlocuite de versiunea orizontală. Vezi [PUFI_FLIGHT_POSE_IMPLEMENTATION.md](PUFI_FLIGHT_POSE_IMPLEMENTATION.md). Importul, maparea oaselor, bucla din jurul castelului și integrarea în joc rămân cele de aici.

Pufi, modelul Meshy furnizat, zboară continuu în jurul castelului principal, cât timp Lerik joacă normal. Etapa este exclusiv vizuală și ambientală: jafurile, intrarea în castel și minijocul cu sacii nu sunt implementate.

Nu s-au modificat: mașina de stări a jocului, zarurile, energia, recompensele, economia, cele 36 de căsuțe, camera, salvarea, Pongo, Lerik și prezentarea atacurilor și jafurilor.

## Importul modelului

`assets/characters/pufi_meshy/source/Meshy_AI_Gogglewing_the_Tiny_Explorer_20261129_character.glb`. Fișierul este păstrat byte cu byte (SHA-256 `4a191eaa…02b8762f`, verificat de test); imaginile de lângă el sunt extrase de Godot.

| | valoare reală din GLB |
|---|---|
| Geometrie | **15.422 triunghiuri**, 18.906 vârfuri, o plasă închisă (0,03% muchii deschise), fără probleme la `tools/lerik_meshy/inspect_glb.py` |
| Materiale | **1** (`BakedMaterial`, PBR, ambele fețe), deci **1 draw call** |
| Texturi | 2 × 2048 px: culoare, metal/rugozitate (fără hartă normală), fără transparență |
| Schelet | Smart Rig, **47 de oase** `Bone_000`…`Bone_046` |
| Animații | **niciuna** în fișier |
| Orientare, mărime | Y în sus, privește spre +Z, tălpile la y = 0, 1,7 m înălțime, 1,7 m anvergura aripilor |

**Scena reutilizabilă** `scenes/characters/pufi.tscn`:
- `Pufi`: rădăcina, cu `scripts/characters/pufi_character.gd`;
- `Pivot`: centrul corpului, la 0,75 m; înclinarea și balansul se fac în jurul lui;
- `Model`: GLB-ul original, nemodificat.

Orientarea locală nu are nevoie de corecție. Pe tablă, Pufi are scara **1,1** (`PUFI_SCALE` în `board_game.gd`), adică ~1,9 m, cât să se vadă lângă un castel de 8,7 m.

## Maparea oaselor

Am identificat oasele după ierarhie și după pozițiile de repaus. Testul verifică această mapare (aripa stângă la x > 0, vârfurile aripilor, gâtul deasupra pieptului, coada spre spate, labele la sol).

| Componentă | Oase (de la corp spre exterior) | Poziție de repaus |
|---|---|---|
| Rădăcina, bazinul | `Bone_000` → `Bone_001` | y 0,43 / 0,38 |
| Trunchiul | `Bone_004` → `Bone_003` → `Bone_002` (pieptul, de unde pleacă brațele, aripile și gâtul) | y 0,63–0,76 |
| Gâtul, capul | `Bone_033` → `Bone_032` | y 0,92 / 1,28 |
| Maxilarul | `Bone_043` → `Bone_042` | față, y 1,07 |
| Botul | `Bone_046` → `Bone_045` → `Bone_044` | față, z 0,63–0,73 |
| **Aripa stângă** (x > 0) | `Bone_037` (umăr) → `Bone_036` → `Bone_035` (degetul înalt) → `Bone_034` (vârful exterior) | vârful la (0,64; 0,77) |
| **Aripa dreaptă** (x < 0) | `Bone_041` → `Bone_040` → `Bone_039` → `Bone_038` | vârful la (−0,64; 0,77) |
| Brațul stâng / drept | `Bone_031`…`028` / `Bone_027`…`024` | mâinile la y ~0,53 |
| Piciorul stâng / drept | `Bone_009`…`005` / `Bone_014`…`010` | labele la y ~0,03 |
| Coada | `Bone_023` → … → `Bone_015` (9 oase) | până la z −0,75 |

Ochii, ochelarii și coarnele nu au oase proprii: urmează capul.

## Animațiile implementate

Toate rotațiile se calculează în **spațiul local** al fiecărui os: poza = rotația de repaus, rotită în jurul unei axe fixe din cadrul de repaus al părintelui. Poza de repaus importată nu este suprascrisă: cu `animate = false`, Pufi arată exact ca în fișier. Scheletul Smart Rig rămâne cel din GLB și nu este înlocuit cu unul humanoid.

**Bătaia din aripi**, pe cele 4 oase ale fiecărei aripi:
- **ciclul:** urcare și coborâre în jurul axei înainte-înapoi a corpului, la umăr;
- **cursa:** urcarea folosește 60% din amplitudine, ca aripile să nu atingă coarnele și capul;
- **segmentele:** fiecare segment preia o parte din mișcare (1 / 0,45 / 0,30 / 0,25), cu o întârziere de fază față de cel dinainte (`outer_wing_delay`), deci vârful urmează baza;
- **mișcarea în opt:** o mică mișcare înainte-înapoi a aripii pe ciclu;
- **simetria:** cele două aripi sunt simetrice, cu mici variații naturale de ritm și amplitudine (zgomot lent);
- **în viraj:** aripa de jos bate puțin mai scurt, iar cea de sus puțin mai lung.

Testul verifică lungimile segmentelor (membranele nu se întind), simetria, întârzierea vârfului față de bază și faptul că aripile nu trec prin cap.

**Corpul în zbor:**
- se ridică la fiecare bătaie și plutește lent (prin `Pivot`);
- coada face o undă lentă și se curbează spre exteriorul virajului;
- picioarele stau ușor în spate;
- gâtul compensează înclinarea, iar capul face o mică mișcare pe ritmul aripilor.

Brațele și maxilarul rămân în repaus.

### Parametri ajustabili

`pufi_character.gd`, `@export`, se pot schimba live și în showcase:

| Parametru | Implicit | Ce face |
|---|---|---|
| `flap_frequency` | 2,2 | bătăi pe secundă |
| `flap_amplitude` | 0,5 rad | cursa la umăr |
| `outer_wing_delay` | 0,08 | întârzierea fiecărui segment exterior (fracțiune de ciclu) |
| `hover_amplitude` | 0,06 m | plutirea corpului |
| `variation` | 0,12 | neregularitățile naturale ale ritmului |
| `animate` | true | oprit înseamnă poza originală |

`pufi_flight_controller.gd`:

| Parametru | Implicit |
|---|---|
| `cruise_speed` | 2,4 m/s |
| `speed_variation` | 0,15 |
| `calm_range` (zbor între pauze) | 7–13 s |
| `hover_range` | 1,6–2,8 s |
| `turn_range` | 1,8–2,6 s |
| `max_bank` | 0,42 rad |
| `max_turn_rate` | 2 rad/s |
| `offscreen_stride` | 4 |

## Traseul de zbor

`PufiFlightController.path_around(castel)` construiește traseul la rulare din **cutia reală a castelului**, adică plasele nodului `Castel` din scenă: (−3,65…3,65) × (0…8,67) × (−12,44…−7,15) m. Nu există coordonate inventate.

Pe tablă, traseul este un nod `Path3D` numit `PufiFlightPath`, cu o curbă `Curve3D` cu 20 de puncte:
- **Distanța față de castel:** în fiecare direcție, traseul pleacă de la conturul castelului și adaugă 1,9 m. Variația razei (ca traseul să nu fie un cerc) se face doar spre exterior.
- **Altitudinea:** variază între 62% și 88% din înălțimea castelului (5,4–7,6 m). Traseul trece peste turnurile laterale (5,9 m) și pe lângă turnul central (8,7 m).
- **Netezimea:** tangentele Catmull-Rom sunt convertite în mânere Bézier. Ultimul punct coincide cu primul, cu aceeași tangentă, deci bucla se închide fără salt.

Măsurat de test: 40,7 m lungime, **minimum 1,51 m** de amprenta castelului (aripile au 0,94 m pe o parte), nicio clădire la mai puțin de 1 m sub traseu, pași de mișcare < 0,2 m.

## Stările și orientarea

| Stare | Ce face |
|---|---|
| **FLYING** | urmează bucla; viteza respiră ±15%, cu ușoară aplecare în față |
| **HOVERING** | încetinește până aproape de oprire la mijlocul stării, plutește, bate din aripi mai tare, apoi pleacă |
| **TURNING** | corpul se întoarce progresiv cu până la 40° spre interiorul buclei (spre sat) și înapoi, cu o mică înclinare, fără să oprească zborul |

- **Ordinea stărilor:** FLYING → (HOVERING sau TURNING, la întâmplare) → FLYING. Duratele sunt aleatorii (generator cu sămânță fixă), în intervalele de mai sus, iar tranzițiile sunt netede (viteză, privire, înclinare).
- **Orientarea:** direcția urmează deplasarea, cu o viteză de rotire limitată (fără salturi și fără zbor cu spatele), iar corpul se înclină în viraje, proporțional cu viteza de rotire. Rotirea se face pe rădăcină; înclinarea și aplecarea se fac pe `Pivot`, în jurul centrului corpului.

Testul simulează 150 s și verifică:
- că apar toate cele trei stări;
- direcția de zbor față de deplasare (cel mai rău cos > 0,8);
- privirea sub 40°;
- viteza de rotire ≤ 2 rad/s;
- înclinarea.

## Funcționarea cu jocul

`board_game.gd` adaugă la pornire bucla, scena Pufi (`PufiAmbient`) și controllerul (`ZborPufi`). Acestea sunt noduri independente: jocul nu așteaptă după ele, iar ele nu citesc și nu scriu salvarea.
- **Fără selectare din greșeală:** Pufi nu are coliziuni, iar clădirile și căsuțele nu se aleg prin fizică, deci Pufi nu poate fi atins în locul lor.
- **Camera:** rămâne neschimbată și nu se mută spre Pufi.
- **Comutatorul de animații ambientale** din Developer Panel (pagina „Animații și momente”) oprește și repornește zborul.
- **Un singur Pufi pe scenă:** cameo-urile existente cu Pufi vechi (strănutul, trezirea regatului, atacul) intră, cât sunt pe scenă, în grupul `pufi_on_stage`. Cât timp grupul nu e gol, Pufi ambiental se ascunde, apoi reapare. Cameo-urile și atacurile folosesc în continuare modelul vechi (`assets/board/pufi.glb`, neschimbat).
- **Reutilizare:** controllerul primește scena Pufi și un `Path3D` oarecare. Pentru zborul spre castelul adversarului, aterizare și intrare (etape viitoare), aceeași scenă se poate folosi cu altă buclă sau cu alt controller. Nu există nicio legătură fixă cu castelul principal.

## Performanță

| | |
|---|---|
| Geometrie | 15.422 triunghiuri, 1 draw call, 47 de oase de skinning |
| Animație | ~30 de rotații de oase pe cadru (aripi 8, coadă 9, picioare, gât, cap), calculate în GDScript; nicio modificare a geometriei pe CPU |
| Fără | lumini noi, particule, fizică, coliziuni, a doua instanță |
| În afara cadrului | `VisibleOnScreenNotifier3D` reduce actualizările la una din 4 cadre; timpul se acumulează, deci la revenirea în cadru nu există salt |
| Texturi | originalele de 2048 px, importate cu compresie VRAM (ETC2/ASTC pe Android) |

Estimare: un personaj în plus de 15.000 de triunghiuri, cu un singur draw call, este o încărcătură mică față de tabla întreagă. **Nu s-a măsurat FPS-ul pe telefon**, iar 60 FPS nu sunt garantați fără test pe dispozitiv.

## Limitările Smart Rig

- Oasele au nume generice; maparea de mai sus vine din poziții și ierarhie și este verificată de test. Un export nou din Meshy poate renumerota oasele, caz în care maparea trebuie refăcută.
- Fișierul nu are nicio animație. Bătaia din aripi și restul mișcărilor sunt procedurale, în spațiul local al oaselor.
- Membranele aripilor urmează 4 oase pe aripă. Amplitudinea e limitată (0,5 rad la umăr, urcare 60%), pentru că la curse mai mari membrana s-ar putea întinde vizibil între oase.
- Ochii, gura (dincolo de maxilar), ochelarii și coarnele nu au oase: nu există expresii.
- Pufi zboară „în picioare”, cu o ușoară aplecare: corpul nu se întinde orizontal, pentru că scheletul nu e gândit pentru o poză de zbor culcată.

## Showcase

Deschide `scenes/pufi_flight_showcase.tscn` și apasă **F6**. Scena folosește castelul real (același model, aceeași poziție și scară ca pe tablă), aceeași buclă și același controller.
- Camere: „Cameră joc” (poziția și unghiul camerei de pe tablă), „Orbită” (tragere, rotiță, ciupire) și „Urmărește Pufi”.
- Butoane: „Pornește / oprește zborul”, „Hover”, „Viraj (turning)”, plus „Traseu 3D” și „Schelet” pentru desenele de debug, care există doar aici.
- Slidere pentru `flap_frequency`, `flap_amplitude`, `outer_wing_delay` și `hover_amplitude`.
- Bara de sus arată starea, viteza, înclinarea, triunghiurile și oasele.

## Fișiere

| Fișier | Schimbare |
|---|---|
| `assets/characters/pufi_meshy/source/*.glb` (+ imagini) | modelul Meshy, nou, neschimbat |
| `scenes/characters/pufi.tscn`, `scripts/characters/pufi_character.gd` | noi: scena reutilizabilă, harta oaselor, aripile, corpul |
| `scripts/characters/pufi_flight_controller.gd` | nou: bucla, stările, orientarea, reducerea actualizărilor în afara cadrului |
| `scenes/pufi_flight_showcase.tscn`, `scripts/characters/pufi_flight_showcase.gd` | showcase-ul |
| `scripts/board/board_game.gd` | adaugă Pufi ambiental; comutatorul ambiental îl oprește și îl pornește |
| `scripts/board/cameo.gd` | cameo-ul cu Pufi vechi intră în grupul `pufi_on_stage` |
| `tools/check_pufi_flight.gd` | test nou |

## Teste

`XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/<suită>.gd`

| Suită | Rezultat |
|---|---|
| **check_pufi_flight** (nou) | **56 verificări, 0 erori** |
| check_board | 1532, 0 erori |
| check_board_polish | 323, 0 erori |
| check_board_rewards | 6903, 0 erori |
| check_crystal | 70, 0 erori |
| check_developer | 138, 0 erori |
| check_map | 0 erori |
| check_premium | 329, 0 erori |
| check_village_flow | 47, 0 erori |
| check_super_crystal | 1197, 0 erori |
| check_energy_events | 458, 0 erori |
| check_cards | 479, 0 erori |
| check_visual | 129, 0 erori |
| check_animation | 143, 0 erori |
| check_construction | 319, 0 erori |
| check_board_v44 | 424, 0 erori |
| check_buildings_v45 | 281, 0 erori |
| check_raids_v47 | 321, 0 erori |
| check_lerik_v471 | 150, 0 erori |
| check_lerik_meshy | 81, 0 erori |

`check_pufi_flight` verifică:
- **modelul:** SHA-ul, cele 15.422 de triunghiuri, materialul și texturile, cele 47 de oase, harta oaselor, lipsa coliziunilor, faptul că Pongo, Pufi vechi și ambii Lerik sunt identici byte cu byte;
- **aripile:** poza originală când animația e oprită, urcarea și coborârea aripilor, simetria, întârzierea vârfului, lipsa contactului cu capul, lungimea segmentelor;
- **traseul:** închis, fără salt, altitudine variabilă, nu e un cerc, departe de castel, de clădiri și de tablă;
- **zborul (150 s simulate):** stările, orientarea, viteza de rotire, înclinarea, continuitatea mișcării, reducerea actualizărilor în afara cadrului, oprirea;
- **pe tablă:** o singură instanță; aruncarea și deplasarea lui Lerik până pe căsuța 7, cât timp Pufi zboară; energia și salvarea neschimbate în afară de aruncare; camera care revine la Lerik; reîncărcarea; ascunderea în timpul cameo-ului și revenirea; comutatorul ambiental;
- **showcase-ul.**

Capturile sunt făcute în Godot (randare software llvmpipe, xvfb), la distanța reală a camerei de joc.

Neexecutat: build APK/AAB (exclus explicit), test pe telefon real și măsurarea FPS.
