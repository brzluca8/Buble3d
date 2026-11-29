# Etapa 4.7.1 — Lerik reconstruit după randarea de referință

Pornire: proiectul curat din `Lerion_Etapa_4_7.zip` (identic cu commitul Etapei 4.7). Scop: Lerik refăcut ca model 3D real, cât mai aproape 1:1 de fișa „Lerik — Râsul aventurier” (Față, 3/4 Față, Profil, Spate, 3/4 Spate), **fără rucsac**. Nu s-au modificat: tabla, traseul, zarurile, energia, economia, clădirile, Super Cristalul, cuferele, cărțile, atacurile, jafurile, salvarea, Pongo și Pufi.

## Cum a fost refăcut

Au fost evaluate două căi:

1. **Modelul GLB primit (prima fișă)**: curățat, decimat și segmentat automat în piese animabile. Rezultatul a fost respins după comparație: urechi asimetrice (una pliată), cap rotit față de corp, spate cu geometrie dezordonată, brațe în șolduri (fișa le are pe lângă corp), coadă supradimensionată, umbrire „mozaic” după decimare. Pipeline-ul nu a rămas în proiect.
2. **Model procedural nou (varianta livrată)**: `tools/build_characters.py`, funcția `lerik()`, construiește personajul din primitive low-poly fațetate (elipsoizi cu puține segmente, tuburi, plăci extrudate, piramide), cu normale plate și culori pe față. Fișa este referința de design. GLB-ul primit a servit doar la proporții. Modelul e simetric și curat din toate unghiurile.

Ce conține modelul (față la +Z, tălpile la y = 0, ~1,64 m înainte de scara 1,2 a pionului):

| Zonă | Detalii |
|---|---|
| Cap | rotund, fațetat, lărgit la obraji; jumătatea de jos crem (bărbie, obraji); bot crem proeminent; nas roz; câte un smoc pe obraz (portocaliu sus, crem jos), orientat în jos și în afară |
| Ochi | mari: alb, contur maro închis, iris maro, pupilă neagră, două reflexe; pleoape portocalii animate; sprâncene groase maro închis |
| Gură | zâmbet deschis (interior închis la culoare, limbă roz, doi colți albi) — fața de repaus din fișă |
| Urechi | triunghiuri înalte, interior crem, vârf maro închis cu smoc; ușor rotite spre exterior |
| Ochelari | pe frunte: cupe din piele maro, ramă aurie, lentile albastre cu reflex, punte aurie; curea maro care coboară în diagonală pe spatele capului (ca în Profil și Spate) |
| Haine | bandană roșie cu lăbuță albă (vârf mobil în față, vârf și pe spate), cămașă crem cu mâneci scurte bufante, vestă albastră deschisă cu revere și nasturi, curea maro cu cataramă aurie, pantaloni scurți albaștri cu tiv, gambe portocalii, cizme maro cu manșetă deschisă |
| Brațe | portocalii, pe lângă corp, mănuși mari maro cu manșetă |
| Coadă | groasă, portocalie cu dungi maro și vârf maro închis, îndreptată în spate, în sus și spre stânga (vizibilă din Spate și 3/4 Spate, ca în fișă) |
| Rucsac | **eliminat** (geometrie și logică) |

**Buget:** 3415 triunghiuri, 21 de piese, un singur material comun (`pigment.tres`). Etapa 4.7: 2243 triunghiuri, 14 piese. Bugetul cerut era 2500–4000 triunghiuri.

Piese (contract pentru animație): `Trunchi`, `CapatEsarfa`, `Cap`, `Ochi`, `Pupile`, `PleoapaStanga`, `PleoapaDreapta`, `SprancenaStanga`, `SprancenaDreapta`, `GuraDeschisa`, `Ochelari`, `CureaOchelari`, `UrecheStanga`, `UrecheDreapta`, `Coada`, `PiciorStang`, `PiciorDrept`, `BratStang`, `BratDrept`, `ManaStanga`, `ManaDreapta`.

Regenerare (numai Lerik; Pongo, Pufi și cuferele rămân identice la nivel de octet):
```
python3 tools/build_characters.py lerik
godot --headless --import
```

## Rig și animații

`scripts/board/lerik_pose.gd` este un rig din piese rigide, cu pivoți constanți în spațiul modelului: gât, umeri, șolduri, baza urechilor, ochi, sprâncene, gură, lentile, coadă și nodul bandanei. Chei noi și adaptate:

- `reach_l/r`: brațul se întinde, iar mănușa îl urmează (mâna ajunge la bandană și la bărbie);
- `goggles`: ochelarii coboară pe ochi, iar cureaua coboară odată cu ei;
- `brow_l/r`, `brow_tilt`: sprâncenele;
- `mouth` (offset față de zâmbetul deschis; ≤ −0,75 îl închide), `mouth_round`;
- `blink`, `wink_l/r`, `lid`, `happy_eyes`, `eye_wide`, `look_x/y`;
- `scarf`: vârful bandanei (mișcare secundară).

`scripts/board/lerik_animator.gd` (aceleași stări IDLE / WATCH / RUN, aceleași clipuri și aceleași semnale):

- Repaus: respirație, privire în jur, urechi; clipire automată, uneori dublă.
- Privirea spre zaruri: concentrare (privire în jos, pleoape, sprâncene), legănare calmă de 1 Hz, fără tremur.
- Mers și alergare: `LEG_SWING` recalibrat la ±0,45 rad pentru picioarele noi (șold la 0,516 m pe tablă), astfel încât pasul acoperă 0,45 m fără alunecare; brațele balansează pe lângă corp; săritura de pe ultima căsuță a fost păstrată.
- Reacție la zaruri, aterizare, recompensă mare (`land_big` cu ochi „^^” și brațele sus), surpriză (gură rotundă, ochi mari), confuz și `hmm` (mâna la bărbie), `wobble`, `stretch`.
- `goggles`: mâinile urcă, ochelarii coboară pe ochi, apoi revin.
- `adjust_scarf`: ambele mâini la bandană, vârful bandanei se mișcă. Înlocuiește `hitch_pack`, iar arcurile secundare `pack_*` au fost scoase.
- `settle()`: revenire neutră, inclusiv clipirea întreruptă.
- Expresii pentru prezentare (`EXPRESSIONS`): neutral, happy, delighted, surprised, confused, focus, wink.

## Showcase

Deschide `scenes/lerik_showcase.tscn` și apasă **F6**:

- șase unghiuri (tastele 1–6): Față, 3/4 față, Stânga, Spate, Dreapta, 3/4 spate (ultimul e orientat ca în fișă);
- rotire prin tragere sau „Rotire automată”;
- zoom cu rotița, prin ciupire sau din slider;
- butoane: Idle, Run, Watch Dice, Land, Big Reward, Surprise, Confused, Goggles, Adjust Scarf.

## Diferențe rămase față de fișă

- Fișa este o ilustrație randată, cu umbrire moale. Jocul folosește culori plate pe vârfuri și lumina tablei, așa că tonurile diferă ușor (ochelarii par mai închiși pe tablă).
- Ochii sunt geometrie, nu pictură: conturul și reflexele sunt mai simple decât în ilustrație. Ochii „^^” sunt pleoape închise, nu arcuri curbate.
- În Profil, botul iese mai puțin în față, iar ceafa e mai rotundă decât în fișă.
- Smocurile de pe obraji sunt piramide fațetate, mai simple decât în fișă. Dungile de pe frunte sunt în mare parte acoperite de ochelari și de curea.
- Urechile sunt plăci subțiri, deci din profil par înguste.
- Brațele sunt scurte (proporții chibi): în `goggles`, mâinile ajung lângă cap, nu chiar pe lentile. Gestul e stilizat.
- Rig din piese rigide, fără schelet: coatele și degetele nu se îndoaie.

## Fișiere

| Fișier | Schimbare |
|---|---|
| `tools/build_characters.py` | `lerik()` rescris; ajutorul `tilted()`; argumentul `lerik` reconstruiește doar Lerik |
| `assets/board/lerik.glb` | modelul nou (generat) |
| `assets/board/legacy/lerik_etapa_4_7.glb` | modelul Etapei 4.7, păstrat pentru comparații |
| `scripts/board/lerik_pose.gd` | rig nou: pivoți, față, ochelari, bandană, `reach`; fără rucsac |
| `scripts/board/lerik_animator.gd` | clipuri adaptate, expresii, `adjust_scarf`, fără `hitch_pack` și fără arcuri `pack_*`, `LEG_SWING`, `WATCH_BOUNCE`, `settle()` |
| `scenes/lerik_showcase.tscn`, `scripts/board/lerik_showcase.gd` | scena de inspecție (nouă) |
| `scripts/developer/developer_panel.gd` | rând nou de clipuri (`adjust_scarf`, `look_around`, `land`) |
| `tools/check_lerik_v471.gd` | test nou (150 de verificări) |
| `tools/check_animation.gd` | lista de piese și pozele de test pentru rigul nou; prag de balans recalibrat (motivul e scris în test) |
| `tools/check_construction.gd` | canalul de arc `pack_pitch` → `tail_pitch` |
| `AGENTS.md`, `docs/PREDARE.md`, `docs/DEVELOPER_PANEL.md` | Lerik fără rucsac, Etapa 4.7.1 |

## Teste

`XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/<suită>.gd`

| Suită | Rezultat |
|---|---|
| check_board | 1532 verificări, 0 erori |
| check_board_polish | 323, 0 erori |
| check_board_rewards | 6903, 0 erori |
| check_crystal | 70, 0 erori |
| check_developer | 138, 0 erori |
| check_map | 0 erori |
| check_premium | 329, 0 erori (după ce s-a readăugat proprietatea `head` a rigului, folosită de test) |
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
| **check_lerik_v471** (nou) | **150, 0 erori** |

Verificare vizuală: cele 5 unghiuri ale fișei, randate în showcase cu aceeași cameră, puse lângă fișă; prim-plan pe față; expresii și clipuri; tabla reală (distanță normală, alergare, aterizare, prim-plan, recompensă mare).

`check_lerik_v471` verifică: importul, piesele, lipsa rucsacului (nicio piesă și niciun volum pe spate în afară de coadă), înălțimea, bugetul, Pongo și Pufi identici la nivel de octet (SHA-256), pivoții (umeri, șolduri, urechi, gât, coadă, bandană), brațul care se întinde, ochelarii care coboară, clipirea, „năzdrăvanul”, „^^”, ochii mari, pupilele, sprâncenele, gura (repaus, închisă, deschisă rotund), fiecare expresie, mâinile la bandană și la bărbie, lipsa logicii de rucsac, potrivirea pasului cu solul, privirea fără tremur, apoi jocul real (aruncare, privire, alergare până pe căsuța 7, aterizare, recompensă mare, surpriză, întreruperea unui clip + `settle()`, „Grăbește”, clipul eșarfei, salvarea v11 neschimbată) și showcase-ul (6 unghiuri, toate acțiunile, Run, rotire).

Neexecutat: build APK/AAB (exclus explicit) și test pe telefon real.
