# Etapa 4.7.1A — Reconstrucția lui Lerik (model 3D și animații)

**Checkpoint înainte de etapă:** tag-ul `checkpoint-before-etapa-4-7-1a`.

**Modelul anterior** este păstrat, recuperabil, în `assets/board/legacy/lerik_v42.glb`. Generatorul lui este în istoricul Git, la tag-ul de mai sus.

**Referință:** fișa cu șase perspective (Față, 3/4 față, Stânga, Spate, Dreapta, 3/4 spate).

**Ce nu s-a schimbat:** Pongo, Pufi, economia, tabla, zarurile, salvările și toate celelalte sisteme.

## Modificări de geometrie (`tools/build_characters.py`, funcția `lerik()`)
Modelul este reconstruit integral, în același pipeline GLB, cu primitive noi:
- `ellipsoid` — volume rotunjite low-poly, colorate pe fețe după poziție (botul și obrajii crem urmează exact suprafața);
- `tube` — membre, coadă, curele;
- `band` — cureaua ochelarilor, eliptică, care urmează capul;
- `decal` — petele maro, așezate pe suprafață, orientate după normală (nu plutesc);
- `disc` — lentilele.

### Capul (element dominant)
- **Forma:** elipsoid deformat — lat sus, obraji plini, spate ușor turtit, bărbie plină.
- **Fața:**
  - bot și bărbie crem;
  - nas mic roz, cu luciu;
  - smocuri crem pe obraji, care dau silueta de râs;
  - 21 de pete maro pe creștet, ceafă și obraji, plus trei semne pe frunte.
- **Urechile:**
  - triunghiuri înalte și late, exterior portocaliu, interior crem-roz;
  - treimea de sus maro închis pe ambele fețe și un smoc negru.
  - Sunt piese separate, mobile independent.
- **Ochii:**
  - globul alb, iris maro cald, pupilă neagră;
  - două reflexe albe;
  - pleoape reale (coajă de culoarea blănii, cu linie de gene), care se închid de la sprânceană în jos;
  - sprâncene separate, stânga și dreapta.
- **Gura:**
  - linia zâmbetului în formă de „w” felin, cu filtrum;
  - gura deschisă (interior închis, limbă roz, un dinte mic) se deschide prin scalare și e ascunsă în repaus.
- **Ochelarii de aviator:**
  - cupe de piele maro, rame metalice gri, lentile albastre cu luciu, punte metalică;
  - stau înclinați pe frunte;
  - cureaua maro e vizibilă lateral și din spate.

### Corpul
- **Partea superioară:**
  - cămașă crem cu mâneci scurte (bufante pe umeri);
  - vestă maro cu reverele mai închise;
  - nasturi;
  - emblema aurie cu lăbuță.
- **Partea inferioară:**
  - centură maro cu cataramă aurie;
  - pantaloni scurți albaștri, cu tiv.
- **Încălțăminte:** cizme maro cu manșetă și talpă mai închise; o porțiune de blană portocalie între cizmă și pantaloni.
- **Mâinile:** mănuși maro mari, cu degetul mare și manșetă.
- **Eșarfa:**
  - inel roșu la gât și nod;
  - vârful bandanei (triunghi) atârnă în față și este animat.
- **Coada:** tub curbat în sus, cu dungi portocaliu/maro și vârf închis.
- **Felinarul (opțional):**
  - ramă metalică, geam galben-auriu, mâner;
  - atârnă din mănușa dreaptă;
  - **ascuns în jocul obișnuit**, fără sursă de lumină.

### Rucsacul — eliminat definitiv
- Piesa `Rucsac` nu mai există.
- Au fost eliminate și curelele pe piept, cheile `pack_pitch`, `pack_roll`, `pack_lift`, arcul secundar al rucsacului și clipul `hitch_pack`.
- Nicio piesă, în afară de coadă, nu trece de z = −0,32 m pe spate; testul verifică asta.

## Structura nodurilor (23 de piese)
| Grup | Piese |
|---|---|
| Corp | `Trunchi` (inclusiv mânecile), `Esarfa`, `CapatEsarfa` |
| Picioare | `PiciorStang`, `PiciorDrept` |
| Brațe | `BratStang`, `BratDrept`, `ManaStanga`, `ManaDreapta` |
| Cap | `Cap`, `UrecheStanga`, `UrecheDreapta` |
| Față | `Ochi`, `Pupile`, `Pleoape`, `SprancenaStanga`, `SprancenaDreapta`, `Gura`, `GuraDeschisa` |
| Ochelari | `Ochelari`, `CureaOchelari` |
| Alte | `Coada`, `Felinar` |

Numele vechi folosite de animații sunt păstrate. Piesele noi sunt cele de față, mâinile, cureaua și felinarul.

## Rig-ul (`scripts/board/lerik_pose.gd`)
Rămâne un rig din piese rigide, fără Skeleton3D, pe infrastructura `part_rig.gd`. Pivoții au fost recalibrați pentru geometria nouă:

| Pivot | Poziție |
|---|---|
| gât | (0; 0,78; 0) |
| umăr | (±0,25; 0,66) |
| șold | (±0,115; 0,34) |
| ureche | (±0,19; 1,25) |
| ochi | (0; 1,055; 0,30) |
| marginea de sus a pleoapei | y 1,165 |
| sprâncene | (±0,133; 1,188) |
| gură | (0; 0,93; 0,29) |
| lentile | (0; 1,27; 0,26) |
| coadă | (0; 0,33; −0,14) |
| nodul eșarfei | (0; 0,74; 0,20) |

### Chei de poză noi
- **Fața:**
  - `lid` (pleoapă pe jumătate, concentrare);
  - `eye_wide`;
  - `look_x` / `look_y` (pupilele);
  - `brow_l` / `brow_r` / `brow_tilt`;
  - `mouth_open`.
- **Felinarul:** `lantern`.
- **Brațele:**
  - `cross_l` / `cross_r` — rotesc brațul spre piept;
  - `reach_l` / `reach_r` — întind brațul în stil cartoon.

### De ce `reach`
Cu proporțiile din referință (cap foarte mare, brațe scurte), mănușile nu pot ajunge fizic la ochelari.

`reach` alungește doar tubul brațului, iar mâna alunecă exact cât s-a întins brațul. Testul verifică pentru fiecare poză că mâna rămâne prinsă de braț.

Este folosit numai în clipurile „ochelari”, „eșarfă”, „hmm” și „confuz”.

### Ochelarii
- `Ochelari` (lentile și cupe) se rotesc și coboară exact în fața ochilor.
- `CureaOchelari` doar alunecă puțin în jos.

## Animațiile (`scripts/board/lerik_animator.gd`)
API-ul public folosit de joc este neschimbat: `watch_dice`, `react_to_dice`, `start_run`, `drive_run`, `cheer_pass`, `land`, `play`, `settle`, `busy`.

| Animație | Ce s-a schimbat |
|---|---|
| Idle | respirație, privire în jur, iar pupilele urmăresc privirea; clipire automată (uneori dublă); urechi și coadă cu mișcare secundară |
| Mers / alergare | ciclu pe distanța reală (neschimbat ca ritm); gură ușor deschisă, privirea în direcția curbei, urechile pe spate |
| Privirea spre zaruri | concentrare: sprâncene încruntate, pleoape pe jumătate, pupile în jos spre zaruri, urechile tresar |
| Aterizare | comprimare, săritură scurtă, gură deschisă, revenire |
| Recompensă mare (`land_big`) | piruetă, ochi mari, gură larg deschisă, sprâncene sus, brațele sus |
| Surpriză | capul se retrage, ochi mari, gura „O”, urechile ridicate, brațele deschise |
| Confuzie | cap înclinat, o sprânceană sus și una jos, mâna la tâmplă, privire rotită |
| Ochelari | mâinile prind rama pe frunte, coboară ochelarii peste ochi, Lerik zâmbește, apoi îi ridică la loc |
| **adjust_scarf** (nou) | înlocuiește `hitch_pack`: ambele mănuși trag de nodul bandanei, vârful eșarfei se balansează |
| Bucurie / START / wow / wobble / întindere | amplitudini păstrate, plus expresii faciale |

**Expresii** (`LerikAnimator.EXPRESSIONS`): neutru/zâmbitor, bucuros, surprins, confuz, concentrat. Clipirea funcționează în toate.

**Mișcarea secundară:**
- arcuri amortizate pe urechi, coadă și vârful bandanei;
- pași interni de 1/120 s, independenți de FPS;
- delta limitat la 1/15 s.

**`settle()` și Grăbește:** revin la repaus valid. Brațele, ochelarii, gura, pleoapele și întinderea brațelor sunt verificate după întreruperea unui clip.

## Cost geometric
| | Înainte (4.2) | După (4.7.1A) |
|---|---|---|
| Triunghiuri | 2.243 | 6.310 |
| Piese (draw calls) | 14 | 23 |
| Materiale | 1 (vertex colors) | 1 (același `pigment.tres`) |

- Creșterea vine mai ales din cap (fața are prioritate).
- Nu există texturi, lumini per piesă sau simulări fizice.
- Felinarul e ascuns implicit.
- Nu există măsurători pe telefon. Nu se raportează FPS.

## Diferențe față de referință (documentate)
- **Stilul:** low-poly cu fețe plate, nu randarea netedă din fișă. Volumele sunt rotunjite cu un număr moderat de fețe, ca să rămână coerente cu satul.
- **Blana:** petele sunt mici pete plate; blana nu e sculptată, iar smocurile obrajilor sunt plăci triunghiulare.
- **Brațele:** în clipurile ochelari / eșarfă se alungesc cartoon („rubber-hose”). Pe proporțiile referinței, brațele rigide nu ajung la cap.
- **Vesta:** are o croială simplificată (fără buzunare sau cusături). Cureaua diagonală nu a fost adăugată, ca să nu sugereze un rucsac.
- **Ochii:** de aproape, sunt ușor mai mici decât în randare, ca să nu domine botul la scara tablei.
- **Profilul:** urechile sunt subțiri, ca în orice siluetă de plăci extrudate.

## Scena showcase
`scenes/lerik_showcase.tscn` (script `scripts/board/lerik_showcase.gd`). Se deschide în editor și se rulează cu F6 (Run Current Scene).
- **Șase unghiuri fixe:** butoane sau tastele 1–6. Cameră cu FOV 30, aceeași distanță și aceeași lumină pentru comparații.
- **Rotire:** tragere cu mouse-ul sau degetul, plus „Rotire automată”.
- **Zoom:** rotița, pinch sau slider.
- **Animații:** Idle, Run, Watch Dice, Land, Big Reward, Surprise, Confused, Goggles, Adjust Scarf, plus butonul „Felinar”.
- Folosește modelul și animatorul reale ale jocului. Nimic nu se salvează.

## Integrare în joc
- `scenes/board.tscn` folosește același `assets/board/lerik.glb`, cu scara 1,2, fără modificări de traseu sau cameră.
- În Developer Panel, la „Animații și momente”, au fost adăugate: `adjust_scarf`, `look_around`, `land` și „Felinar on/off” (numai DEBUG).

## Teste
`tools/check_lerik_v471.gd` — 156 de verificări:
1. importul GLB-ului nou și păstrarea celui vechi;
2. existența celor 23 de piese;
3. lipsa rucsacului (nicio piesă `Rucsac`, niciun volum pe spate);
4. silueta (capul domină) și înălțimea;
5. pivoții: umeri, mâini prinse de brațe inclusiv cu `reach`, șolduri, baza urechilor, gâtul pentru toate piesele capului, baza cozii, nodul eșarfei;
6. clipirea (pleoapa acoperă ochiul și pupilele);
7. expresiile (fiecare schimbă cel puțin două piese ale feței); sprâncene independente; gura ascunsă în repaus, deschisă la cerere;
8. ochelarii pe frunte în repaus și în fața ochilor când sunt coborâți;
9. mâinile la ramă (t 0,28 și 0,5) și pe nodul eșarfei (t 0,42);
10. `adjust_scarf` înlocuiește `hitch_pack`; nu mai există arcuri de rucsac;
11. scena reală: privirea spre zaruri (concentrare), camera, alergarea, aterizarea pe căsuța corectă, recompensa mare, surpriza, confuzia;
12. `settle()` după un clip întrerupt; Grăbește;
13. felinarul ascuns în joc și comutabil din DEBUG;
14. salvarea neatinsă de animații;
15. showcase-ul: 6 unghiuri, cele 9 acțiuni, rotirea, felinarul.

**Mutații de control:** pleoapa de repaus închisă pe jumătate produce 1 eroare; mâna care nu urmează brațul întins produce 8 erori. Ambele sunt prinse, iar fișierul a fost restaurat după fiecare.

**Toate cele 18 suite** (cele 17 anterioare și `check_lerik_v471`) trec cu 0 erori.

**Suite vechi actualizate legitim:**
- `check_animation` — lista de piese fără `Rucsac` și cu piesele noi; canalele de test fără `pack_pitch`, cu canale de față;
- `check_construction` — arcul `pack_pitch` înlocuit cu `tail_pitch`, aceeași verificare a independenței de FPS;
- `check_animation` — compară cu poza neutră a rig-ului, nu cu GLB-ul brut (o pleoapă închisă coincide cu geometria brută).

## Limitări
- Fără schelet: animațiile sunt procedurale și pe cadre-cheie, pe piese rigide.
- Smocurile obrajilor și urechile sunt plăci, deci subțiri în profil.
- Felinarul nu emite lumină reală; e doar culoare.

## Finisaj ulterior
Polish-ul de după această etapă (smocuri de râs, contur pentru ochi, sprâncene, ochelari pe creștet, brațe mai lungi, `reach` limitat, alergare fără alunecare, 5.838 de triunghiuri și 21 de piese) este descris în [LERIK_POLISH_4_7_1A.md](LERIK_POLISH_4_7_1A.md).
