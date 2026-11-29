# Pufi — postura de zbor V2 (Etapa 4.7.2B)

Pufi zboară acum în jurul castelului aproape orizontal: burta spre sol, capul ridicat și privind înainte, aripile deschise lateral și bătând natural, coada în continuarea corpului, labele trase înapoi. Postura verticală (GROUND_POSE, poza originală din GLB) rămâne disponibilă pentru viitoarele jafuri.

Toate se fac pe **același model Meshy**, cu aceleași texturi, materiale și schelet Smart Rig. Nu există model nou, reconstrucție sau modificări ale geometriei. Lerik, Pongo, jocul, camera și salvarea nu au fost modificate. Mecanica jafului nu este implementată.

## Analiza (verificată pe fișier)

| | |
|---|---|
| Rădăcina personajului | `Pufi` (Node3D): poziția în lume, scara 1,1 pe tablă; mutată de controller |
| Orientarea modelului | Y în sus, privește spre **+Z**, aripa stângă la **+X** (verificat din pozițiile oaselor și din randări) |
| Poza de repaus | în picioare, aripile deschise lateral-sus, coada spre −Z, aproape la sol; tălpile la y = 0 |
| Animații în GLB | **niciuna**: toate mișcările sunt procedurale |
| Coada | **are oase** (9, `Bone_023` → `Bone_015`): se poate controla independent |
| Deplasarea pe traseu | `pufi_flight_controller.gd`, pe bucla `PufiFlightPath` calculată din cutia reală a castelului (neschimbată față de Etapa 4.7.2) |

### Maparea oaselor

Constanta `BONES` din `scripts/characters/pufi_character.gd` conține maparea. Oasele au nume generice (`Bone_000`…`Bone_046`), așa că le-am identificat după ierarhie și după pozițiile de repaus. Testul verifică maparea. Indicii sunt căutați o singură dată, la inițializare.

| Componentă | Oase (spre exterior) |
|---|---|
| Rădăcina, bazinul | `Bone_000`, `Bone_001` |
| Trunchiul | `Bone_004` → `Bone_003` → `Bone_002` (pieptul) |
| Gâtul, capul | `Bone_033`, `Bone_032` |
| Maxilarul, botul | `Bone_043`, `042` · `Bone_046`, `045`, `044` |
| Aripa stângă (+X) | `Bone_037` (rădăcina, umărul) → `036` → `035` (degetul înalt) → `034` (vârful) |
| Aripa dreaptă (−X) | `Bone_041` → `040` → `039` → `038` |
| Brațele | `Bone_031`…`028` (stâng) · `Bone_027`…`024` (drept) |
| Picioarele | `Bone_009`…`005` (stâng) · `Bone_014`…`010` (drept) |
| Coada | `Bone_023` → `022` → … → `015` |

## Structura sistemului

```
Pufi                 poziția în lume (controllerul)               pufi_character.gd
└ HeadingPivot       direcția de deplasare (yaw)                   controllerul
  └ BankPivot        înclinarea în viraje (roll) + plutirea; stă în centrul corpului (0; 0,6; 0,28)
    └ FlightPosePivot postura: 0° în picioare … 72° în zbor (pitch) + botul sus la urcare
      └ Model        GLB-ul + Skeleton3D: aripi, cap, gât, coadă, picioare, brațe
```

Fiecare rotație are nodul ei. Controllerul scrie doar poziția și direcția și transmite înclinarea și urcarea. Personajul scrie postura, înclinarea pe pivoturi și scheletul.

**Ordinea de aplicare**, la fiecare cadru, într-un singur loc (`advance()`):
1. postura;
2. ponderile modurilor de aripi;
3. faza bătăii;
4. oasele, fiecare pornind de la **rotația de repaus**;
5. pivoturile.

Nu există `AnimationPlayer` și niciun alt sistem care să scrie aceleași oase.

**Oasele în spațiul local:** fiecare os = rotația de repaus, rotită în jurul unor axe exprimate în cadrul de repaus al părintelui său. Nimic nu se acumulează de la un cadru la altul. Poza de repaus nu este suprascrisă: cu postura 0 și aripile în repaus, scheletul revine exact la poza din GLB (verificat de test).

**Axele corpului** se calculează din postura de moment, deci aceleași formule merg vertical, orizontal și la orice punct intermediar:
- înainte = (0, sin p, cos p);
- sus = (0, cos p, −sin p).

Bătaia aripilor se face în jurul axei „înainte” a corpului: în picioare este axa Z, în zbor devine axa lungă a corpului.

## Postura orizontală (FLIGHT_POSE)

| Element | Cum | Valoare |
|---|---|---|
| Trunchiul | `FlightPosePivot` rotit în jurul X (verificat: +X duce capul înainte și burta în jos) | `POSE_PITCH` = 72°; măsurat: trunchi la 17° față de orizontală, normala burții −0,95 |
| Capul | pieptul 22% + gâtul 40% + capul 38% din `head_lift` × înclinarea | `head_lift` = 0,9; privirea (0,02; −0,51; 0,86): înainte, ușor în jos |
| Coada | îndoită înapoi în linia corpului, distribuită pe 9 oase | `tail_follow` = 1,15 (forma de repaus urcă spre vârf) |
| Picioarele | coapsele +0,3 rad, genunchii −0,1, gleznele și labele +0,25 / +0,35 (degetele spre spate) | |
| Brațele | antebrațele −0,35 rad (aproape de piept) | |
| Aripile | deschise lateral în postura rotită: membrana ajunge orizontală | |

## Aripile

**Ciclul complet:**
1. urcare (85% din amplitudine în zbor, 60% în picioare, ca aripile să nu atingă coarnele);
2. punctul de sus;
3. coborâre (amplitudine completă);
4. punctul de jos;
5. revenire.

**Detaliile mișcării:**
- **Segmentele:** cele 4 segmente preiau 1 / 0,45 / 0,30 / 0,25 din cursă, fiecare cu o întârziere `outer_wing_delay` față de cel dinainte. Vârful urmează baza (verificat).
- **Mișcarea în opt:** o mică mișcare înainte-înapoi a aripii, pe axa „sus” a corpului.
- **Sincronizarea:** cele două aripi sunt sincronizate vizual. Semnele axelor sunt opuse pentru partea stângă și cea dreaptă (`side`), iar simetria e verificată de test.
- **Ritmul:** frecvența crește ușor cu efortul (urcare) și se schimbă lin. Faza se integrează continuu, deci nu există salt când se schimbă frecvența. La zbor lent, aripile bat mai larg; la hover, mai des și mai scurt.
- **Moduri:** REST, FLAP (bătaie), GLIDE (aripi ținute deschise cu `glide_wing_spread`), HOVER, FOLD (pliate înapoi și în jos cu `wing_fold_amount`). Trecerea între moduri e netezită, cu o constantă de timp de ~0,3 s.
- **Viraje:** aripa de jos bate puțin mai scurt.

**Coada, capul, picioarele, brațele, trunchiul:**
- **Coada:** undă lentă, mai amplă spre vârf; vârful răspunde la viraje cu întârziere (fiecare os are filtrul lui, mai lent spre vârf), iar baza rămâne stabilă.
- **Capul:** privește înainte, se nivelează în înclinări, se uită puțin în viraj și ridică botul la urcare.
- **Picioarele și brațele:** fixe în poziția de zbor, fără mișcare de mers.
- **Trunchiul:** se ridică puțin la fiecare coborâre a aripilor și plutește lent.
- **Expresia feței:** nemodificată.

### Parametri

`pufi_character.gd`, toți `@export`, se pot schimba live în showcase:

| Parametru | Implicit | Rol |
|---|---|---|
| `flap_frequency` | 2,0 | bătăi/s în zbor (×0,85…1,15 cu efortul) |
| `hover_flap_frequency` | 3,0 | bătăi/s la hover |
| `flap_amplitude` | 0,55 rad | cursa la umăr |
| `outer_wing_delay` | 0,08 | întârzierea pe segment (fracțiune de ciclu) |
| `wing_fold_amount` | 0,45 | cât se pliază aripile (aterizare, sol) |
| `glide_wing_spread` | 0,22 rad | unghiul aripilor la planare |
| `hover_amplitude` | 0,05 m | plutirea corpului |
| `head_lift` | 0,9 | cât din înclinarea corpului recuperează gâtul și capul |
| `tail_follow` | 1,15 | cât din înclinare recuperează coada |
| `variation` | 0,1 | mici neregularități naturale |

`POSE_PITCH` = 72° este constantă.

## Stările și tranzițiile

`pufi_flight_controller.gd`, `enum State`:

| Stare | Ce face |
|---|---|
| **GROUND_IDLE** | vertical, poza originală, aripile pliate; coada respiră ușor |
| **TAKEOFF** | aripi în HOVER, se ridică pe o curbă Bézier până în cel mai apropiat punct al buclei; din primul sfert al urcării postura trece în ~1,4 s, cu easing, din vertical în orizontal; apoi FLYING |
| **FLYING** | urmează bucla, corpul orizontal, bătaie constantă; viteza respiră ±15% |
| **GLIDING** | 2–3,5 s, aripile ținute deschise, puțină bătaie, puțin mai rapid |
| **HOVERING** | încetinește aproape până la oprire, bătaie mai rapidă, corpul ușor ridicat (82% din postură), plutire |
| **TURNING** | intră automat când curba buclei cere o rotire > 0,7 rad/s și iese sub 0,45 rad/s; înclinare interpolată |
| **LANDING** | încetinește, coboară pe o curbă spre locul ales, în ultima parte revine la vertical, aripile se pliază, labele coboară; apoi GROUND_IDLE și semnalul `landed` |

**Cum sunt făcute tranzițiile:**
- **Postura** se mută liniar cu o viteză dată (`set_posture(țintă, durată)`) și se folosește cu easing (smoothstep). Nimic nu se schimbă instantaneu în afară de comutarea explicită „la moment” (`instant`, la pornirea jocului).
- **Direcția** are o viteză de rotire limitată (2 rad/s): nu există rotiri bruște de 180°.
- **Înclinarea și rata de rotire** sunt filtrate.
- **La aterizare și decolare**, poziția trece continuu între „centrul corpului pe buclă” și „tălpile pe sol”.
- **Pornire, întrerupere, oprire:** orice stare pornește din poza curentă, iar `enter_ground_mode()` / `enter_flight_mode()` aduc oricând sistemul într-o stare validă. Testul măsoară salturile la decolare și aterizare: maximum 0,3 rad pe os pe cadru și 0,25 m pe cadru.

### API pentru jafurile viitoare

Controllerul nu e legat de castelul principal: primește orice `Path3D` (`setup`, `set_path`).

| Funcție | Rol |
|---|---|
| `enter_flight_mode(instant)` / `enter_ground_mode(instant)` | comutare FLIGHT_POSE / GROUND_POSE |
| `play_takeoff(de_unde)` | decolare de pe sol până pe buclă |
| `play_landing(unde)` | aterizare într-un loc; semnalul `landed` |
| `set_flight_speed(m/s)` | viteza de croazieră |
| `pause_ambient_flight()` / `resume_ambient_flight()` | (alias `stop()` / `start()`) |
| `state_name()` | numele stării curente |

Personajul are API-ul lui (`pufi_character.gd`), pentru alte controllere:
- `enter_flight_mode()` / `enter_ground_mode()`;
- `set_posture()`, `set_wings()`, `set_flight()`;
- `posture_amount()`, `in_flight_pose()`, `in_ground_pose()`.

## Zborul în jurul castelului

Bucla din Etapa 4.7.2 a rămas aceeași: 40,7 m, 5,4–7,6 m altitudine, cel puțin 1,5 m de amprenta castelului.

Cu corpul orizontal, testul verifică pe 150 s de zbor simulat, la fiecare al zecelea cadru, vârfurile aripilor, botul, capul, vârful cozii și labele: **cea mai mică distanță față de castel este 0,84 m**, sub înălțimea maximă a castelului. Trunchiul a rămas sub 40° față de orizontală în toate cele 450 de eșantioane.

Pe tablă, Pufi pornește direct în FLYING, în postura orizontală, fără decolare: așa e vizibil zburând imediat ce se deschide jocul.

## Compatibilitatea cu jocul

În afară de animația lui Pufi, nu s-a schimbat nimic.
- `board_game.gd`, `cameo.gd`, camera, Lerik, zarurile, economia și salvarea sunt cele din Etapa 4.7.2. Noul controller păstrează aceeași interfață (`setup`, `start`, `stop`, `is_running`, `curve`, `suppressed`).
- Pufi nu are coliziuni, deci nu poate fi atins în locul clădirilor sau căsuțelor.
- Pufi ambiental se ascunde în continuare cât timp un cameo cu Pufi vechi e pe scenă.

## Performanță

- Același GLB: 15.422 de triunghiuri, 1 draw call, 47 de oase. Nicio modificare de geometrie pe CPU, nicio fizică, nicio lumină nouă.
- ~35 de rotații de oase pe cadru, cu indici și cadre de repaus calculate o singură dată, fără căutări prin oase și fără alocări în bucla de animație.
- În afara cadrului: o actualizare la 4 cadre, cu timpul acumulat, deci fără salt la revenire.
- FPS-ul **nu a fost măsurat pe telefon**.

## Testele executate

`tools/check_pufi_flight.gd`: **81 de verificări, 0 erori**. Pe lângă cele din Etapa 4.7.2:
- **postura de zbor:** trunchi 17°, burta −0,95, privirea înainte, coada în linie, labele în spate;
- **postura de sol:** verticală (0,9+), poza din GLB;
- **bătaia în zbor:** amplitudine, simetrie, întârziere, fără contact cu capul și coarnele;
- **deformarea suprafețelor**, calculată prin skinning pe toate vârfurile (vezi mai jos);
- **zborul de 150 s:** toate stările de zbor apar (FLYING, GLIDING, HOVERING, TURNING), direcția, viteza de rotire, înclinarea, continuitatea, distanța corpului orizontal față de castel, „nu zboară vertical”;
- **aterizare și decolare:** stările finale, locul, salturile;
- **comutarea la cerere** a posturilor;
- **pe tablă:** FLIGHT_POSE;
- **showcase-ul:** decolare și aterizare la cerere.

**Deformarea suprafețelor.** Fiecare vârf al plasei e calculat cu ponderile lui din GLB. Pentru fiecare regiune se ia percentila 99 a raportului dintre lungimile muchiilor în poză și în repaus, în 5 poze: bătaie sus, bătaie jos, planare, hover la 50%, sol cu aripile pliate. În repaus raportul este exact 1,00, deci metoda e validată.

| Regiune | Raport maxim | Prag | Explicație |
|---|---|---|---|
| Membranele aripilor | 1,28 | 1,3 | rotații pe 4 oase |
| Coada | 1,31 | 1,4 | compresie pe interiorul îndoirii, distribuită pe 9 oase |
| Gâtul și capul | 1,34 | 1,4 | îndoire distribuită pe piept, gât și cap |
| Picioarele | 1,36 | 1,4 | coapsă, genunchi și gleznă |

Prima variantă ajungea la 1,54 la picioare și 1,40 la gât. Am redus-o distribuind îndoirile pe mai multe oase.

Toate cele 20 de suite ale proiectului au fost rulate; rezultatele sunt în `docs/ETAPA_4_7_2_PUFI_ZBOR_AMBIENTAL.md` și în raportul de livrare.

**Observații vizuale** (capturi reale din Godot, randare software llvmpipe, plus un GIF de ~16 s din cadre randate):
- **Profil, față, 3/4 în viraj, spate în planare:** dragon orizontal, membranele netede, capul privește înainte.
- **Pe tablă:** Pufi orizontal în jurul castelului, la distanța reală a camerei. Silueta se citește bine din lateral; din față pare compact, cum e firesc.
- **Aterizare și decolare:** trecerea vertical ↔ orizontal se vede progresivă, fără sărituri.

## Limitările rămase

- Privirea rămâne ușor în jos (~30°): gâtul și capul preiau 90% din înclinarea corpului, iar mai mult ar comprima vizibil ceafa. Pentru o privire perfect orizontală ar fi nevoie de un os de gât suplimentar sau de ponderi refăcute în Blender.
- Vârful cozii urcă puțin (forma lui de repaus e curbată în sus).
- La articulațiile îndoite (baza cozii, gâtul, genunchii), ponderile Smart Rig comprimă pielea pe interior cu până la 1,36 (vezi tabelul). Pe tablă nu se vede; în prim-plan foarte apropiat se poate observa o mică cută. Corectarea ar cere ponderi refăcute în Blender, fără schimbarea geometriei.
- Brațele și maxilarul au oase, dar rămân în poziția de zbor sau de repaus: nu există expresii.
- Aterizarea și decolarea sunt pregătite și testate (showcase, API), dar nu sunt folosite în zborul ambiental de pe tablă: jafurile le vor folosi.

## Showcase

Deschide `scenes/pufi_flight_showcase.tscn` și apasă **F6**.
- **Camere:** Cameră joc, Orbită, Urmărește, Profil, Față, 3/4, Spate. Ultimele patru urmăresc pe Pufi.
- **Butoane:** Pornește / oprește zborul, Postură sol, Postură zbor, Decolare, Aterizare, Planare, Hover, Traseu 3D, Schelet.
- **Slidere** pentru parametrii aripilor.
- **Bara de sus** afișează starea, procentul de postură, viteza și înclinarea.

Desenele de debug există doar în showcase.
