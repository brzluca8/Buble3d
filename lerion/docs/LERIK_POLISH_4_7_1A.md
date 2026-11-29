# Lerik — finisaj după Etapa 4.7.1A

**Ce este:** un polish controlat al modelului și al animațiilor din 4.7.1A. Personajul nu a fost reconstruit.

**Checkpoint:** tag-ul `checkpoint-before-lerik-polish`. Arborele de lucru era curat: nu au existat modificări necomise de păstrat.

**Ce nu s-a schimbat:** Pongo, Pufi, tabla, zarurile, camera globală, economia, salvările, atacurile și jafurile.

## Baza confirmată
- `assets/board/lerik.glb`: 23 de piese, 6.310 triunghiuri, un material (`pigment.tres`), fără `Rucsac`.
- Modelul vechi rămâne în `assets/board/legacy/lerik_v42.glb`.
- Rig rigid procedural, fără Skeleton3D. Toate animațiile și expresiile au fost păstrate.

## Modificări vizuale (`tools/build_characters.py`)
| Element | Înainte | După | De ce |
|---|---|---|---|
| Smocurile de râs | trei plăci orizontale albe | patru smocuri stratificate care atârnă în jos și în afară de pe maxilar (trei crem, unul portocaliu în spate) și o linie maro pe obraz | silueta de râs (nu vulpe sau pisică), lizibilă și de la distanță |
| Botul | crem, la fel ca obrajii | crem mai luminos (`fff7ec`), puțin mai în față și mai rotunjit | conturul botului se citește pe tablă |
| Ochii | alb fără contur | contur subțire maro închis în spatele globului alb | ochi clari la scara tablei; pleoapa acoperă și conturul la clipire |
| Sprâncenele | ascunse de curea | mai groase, puțin mai jos, cu o fâșie de blană între ele și curea | expresiile (confuz, concentrat, surpriză) se văd |
| Ochelarii | pe frunte, lipiți de sprâncene | urcați 4,0 cm, aproape de creștet, între urechi (ca în fișă); cureaua strânsă pe cap | fața rămâne liberă; aceeași identitate (lentile albastre, rame gri, curea maro) |
| Smocurile urechilor | țepi lungi și subțiri | mai scurți și mai groși | vizibili din camera de joc |
| Brațele | mănușile la nivelul centurii | brațe cu 3,5 cm mai lungi, mănușile sub centură (ca în fișă) | proporție mai echilibrată, întindere cartoon mai mică |

Nu s-au adăugat accesorii noi.
- Eșarfa, vesta, pantalonii, cizmele și coada cu dungi sunt neschimbate.
- Profilul și spatele au fost verificate: nimic nu plutește, nu există ghiozdan și nici rulou.

## Optimizare
| | 4.7.1A | Finisaj |
|---|---|---|
| Triunghiuri | 6.310 | **5.838** (−472) |
| Piese / draw calls | 23 | **21** (−2) |
| Materiale | 1 | 1 |

- **Piese unite:** inelul static al eșarfei a intrat în `Trunchi`, iar linia zâmbetului în `Cap`. Nu se mișcă separat, deci nu au nevoie de noduri proprii.
- **Rezoluție redusă:**
  - capul: de la 22×14 la 20×12 segmente;
  - mânecile, pupilele și pleoapele: mai puține segmente;
  - cureaua ochelarilor: fără peretele interior (ascuns în cap) și cu 18 segmente în loc de 24.
- Felinarul rămâne ascuns în jocul normal (nu se desenează).
- Nu există lumini, shadere sau simulări noi.

## Animații (`scripts/board/lerik_animator.gd`, `lerik_pose.gd`)
- **Întinderea brațelor limitată:** `reach` are maximum 0,5 (de la 1,0), deci cel mult +0,18 m. Brațul superior ajunge la cel mult ×2,1 lungimea lui. Testul verifică toate clipurile.
- **Goggles (coregrafie nouă):**
  - anticipare (capul pe spate, brațele se ridică);
  - mișcare scurtă a capului care face ochelarii să cadă peste ochi;
  - mănușile prind rama la nivelul ochilor (la 2–5 cm de ramă, verificat la t 0,55 și 0,8);
  - zâmbet, apoi o nouă mișcare a capului care aruncă ochelarii înapoi pe creștet.
  Ochelarii de pe creștet sunt prea sus ca să fie apucați fără întinderi exagerate; de aceea s-a ales această coregrafie.
- **Adjust Scarf:** mâinile ajung pe nodul eșarfei fără întindere (`reach` 0).
- **Confused / hmm:** mâna la tâmplă cu `reach` 0,2 (înainte 0,5).
- **Run:**
  - balansul picioarelor redus de la 0,85 la 0,62 rad, ca pasul (~0,48 m) să se potrivească cu cei 0,45 m parcurși pe pas (fără alunecare);
  - brațele de la 0,95 la 0,8;
  - orientarea pe curbe, privirea în direcția curbei și oscilațiile capului și cozii sunt păstrate.
- **Watch Dice:** balansul de așteptare a scăzut de la 13 la 6,3 rad/s, cu amplitudine mai mică, iar urechile mișcă doar ±0,03. Nu mai există tremur continuu.
- **Idle:** neschimbat (clipire la 2,2–5,7 s, uneori dublă; urechi și coadă discrete).
- **`settle()`:** oprește și o clipire începută (pleoapa nu rămâne pe jumătate închisă). Testele verifică revenirea după `goggles` întrerupt și după „Grăbește”. După o schimbare de scenă, animatorul pornește din repaus.

## Capturi reale (Godot, randare software Mesa llvmpipe)
Trimise în conversație:
- `Lerik_finisaj_6_unghiuri.jpg` — 4.7.1A față de finisaj, din cele 6 unghiuri ale showcase-ului (aceeași cameră, zoom și lumină);
- `Lerik_finisaj_animatii.jpg` — ochelarii în cădere, mâinile pe ramă, eșarfa, confuzia, surpriza, felinarul (showcase);
- `Lerik_finisaj_pe_tabla.jpg` — `scenes/board.tscn`:
  - la distanța normală de joc, după aterizarea pe căsuța 34;
  - de aproape, cu o cameră plasată în fața lui Lerik, în lumina scenei.

## Teste executate
- `tools/check_lerik_v471.gd` — **161 de verificări, 0 erori.** Verificări noi:
  - ≤ 6.310 triunghiuri și ≤ 23 de piese;
  - smocurile lărgesc maxilarul (≥ 0,8 m);
  - sprâncenele nu se lipesc de curea;
  - mâinile ajung la ramă, la eșarfă și la tâmplă;
  - `reach` ≤ 0,5 în toate clipurile (braț ≤ ×2,1);
  - pasul alergării se potrivește cu solul (±15%);
  - fără tremur la zaruri;
  - `settle()` oprește clipirea.
- **Suite vechi actualizate:** `check_animation` și `check_lerik_v471` — lista de piese (`Esarfa` și `Gura` sunt acum unite în `Trunchi` și `Cap`), cu documentarea motivului.
- **Toate cele 18 suite rulate cu Godot 4.7.2 headless: 0 erori.**

  | Suită | Verificări |
  |---|---|
  | check_board | 1.532 |
  | check_board_polish | 323 |
  | check_board_rewards | 6.903 |
  | check_crystal | 70 |
  | check_developer | 138 |
  | check_map | fără număr |
  | check_premium | 329 |
  | check_village_flow | 47 |
  | check_super_crystal | 1.197 |
  | check_energy_events | 458 |
  | check_cards | 479 |
  | check_visual | 129 |
  | check_animation | 150 |
  | check_construction | 319 |
  | check_board_v44 | 424 |
  | check_buildings_v45 | 281 |
  | check_raids_v47 | 321 |
  | check_lerik_v471 | 161 |

## Limitări
- Smocurile obrajilor și urechile sunt plăci extrudate, deci subțiri în profil.
- La „Goggles”, brațele se întind tot vizibil (cel mult ×2,1), într-un stil cartoon moderat.
- Pe tablă, în timpul alergării, camera îl vede de regulă din spate: fața se vede la aterizare și în prim-planuri.
- Nu există măsurători pe telefon. FPS-ul pe Android rămâne de verificat.

## Showcase
Deschide `scenes/lerik_showcase.tscn` în Godot 4.7.2 și apasă F6 (Run Current Scene).
- **Unghiuri:** tastele 1–6 sau butoanele de unghi.
- **Rotire și zoom:** tragere pentru rotire; rotița, pinch sau slider pentru zoom.
- **Animații:** butoanele Idle … Adjust Scarf, plus „Felinar”.
