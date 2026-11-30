# Predare — stare curentă și pași rămași

Ramura de lucru: `ccr-b40a0280-sp0hf6` (proiectul Godot este în subfolderul `lerion/` al repository-ului).

## Etapa 4.2 — progres
| Fază | Stare | Commit |
|---|---|---|
| A — audit, documentație, checkpoint `checkpoint-before-etapa-4-2` | gata | (acest commit) |
| B — Lerik (model segmentat, rig, animator), zaruri, cameră | gata | faza B |
| C — cristal (invitație, scufundare în fațete), cufere 3D cu coregrafie pe tip, ceremonia aurului | gata | faza C |
| D — regatul viu (vânt, apă, fum, bule, felinare, păsări), Pongo și Pufi, trezirea regatului | gata | faza D |
| E — 20 de sunete noi sintetizate, cărți cu întoarcere în perspectivă și chenare pe raritate, intrări UI unificate | gata | faza E |
| F — panou „Animații și momente”, calitate, `check_animation.gd`, benchmark, documentație, capturi | gata | faza F |

## Comenzi
```sh
godot --headless --import                                   # reimport după schimbarea asset-urilor
XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_board.gd
# suitele: check_board, check_board_polish, check_board_rewards, check_crystal, check_developer,
# check_map, check_premium, check_village_flow, check_super_crystal, check_energy_events,
# check_cards, check_visual, check_animation, check_construction, check_board_v44, check_buildings_v45,
# check_raids_v47, check_lerik_v471, check_lerik_meshy, check_pufi_flight, check_pufi_heist, check_pongo_attack
XDG_DATA_HOME=$(mktemp -d) godot --headless --script tools/sim_economy_v45.gd   # simularea economiei
python3 tools/build_characters.py   # regenerează Lerik, Pongo, Pufi și cuferele 3D (Etapa 4.2)
python3 tools/build_board_audio.py  # regenerează sunetele
```
Capturile din joc se fac cu `xvfb-run -a godot --rendering-driver opengl3 --script <script>` (randare software).

## Pași rămași (sugestii pentru etapa următoare)
- Verificare pe telefon: FPS pe Low/Medium/High, lizibilitatea cadrelor de cameră, volumul sunetelor.
- Modele cu schelet pentru Lerik, Pongo și Pufi (aceleași nume de piese) și ilustrațiile finale ale cărților.
- Înlocuirea sunetelor sintetizate cu sunete produse de un sound designer (`event_streams`).

## Etapa 4.3
Puncte de construcție în HUD și fereastră dedicată, panou de upgrade nou, confirmări în Developer Panel, rafinări de lumină, animație, zaruri și cameră. Detalii, cauzele bug-ului raportat și checklist pentru telefon: [ETAPA_4_3.md](ETAPA_4_3.md).

## Etapa 4.4
Tabla definitivă (36 de căsuțe, 11 tipuri), multiplicator x1–x10, monede mici/medii/mari, energie +1/+2/+3, scuturi, puncte MAGIE, atac și jaf pregătite; salvare v8. Detalii și stările intermediare: [ETAPA_4_4_TABLA_MULTIPLICATOR.md](ETAPA_4_4_TABLA_MULTIPLICATOR.md).

## Etapa 4.5
Clădiri cu niveluri 0–5 (Mina 0–3), costuri progresive, bonusuri pe nivel funcțional, Mina de Cristale cu cicluri de 24 h, avarii, reparații, „Ultima linie de apărare”, Moara cu bonus unic pe toată energia din premii, salvare v9, simulare economică. Detalii: [ETAPA_4_5_CLADIRI_ECONOMIE_MINA.md](ETAPA_4_5_CLADIRI_ECONOMIE_MINA.md).

## Etapa 4.6
Super Cristalul încărcat numai cu MAGIE (plafon 200), trei roți (Albastră 50, Verde 100, Mov 200) într-un singur popup, cinci cufere (bani, lemn, argint, aur, legendar), fundația datelor pentru albume, salvare v10. Detalii: [ETAPA_4_6_SUPER_CRISTAL_CUFERE.md](ETAPA_4_6_SUPER_CRISTAL_CUFERE.md).

## Etapa 4.7
Atacurile lui Pufi și jafurile lui Pongo pe sate FICTIVE locale: acțiune salvată odată cu aruncarea, alegerea clădirii prin atingere, scuturi, avarii vizibile, regula Minei, jaf mic/mare/jackpot limitat la monedele satului, bonusul Hanului, jurnalul satului, recuperare la repornire, salvare v11, pagina DEBUG „Atac și jaf”. Detalii: [ETAPA_4_7_ATAC_JAF_SATE_FICTIVE.md](ETAPA_4_7_ATAC_JAF_SATE_FICTIVE.md).

## Etapa 4.7.1
Lerik reconstruit după fișa de referință „Lerik — Râsul aventurier”: model procedural low-poly fațetat (3415 triunghiuri, 21 de piese), fără rucsac, față animată (ochi, pupile, pleoape, sprâncene, gură), ochelari care coboară pe ochi, bandană cu vârf mobil, brațe care se întind. Scenă de inspecție `scenes/lerik_showcase.tscn` (F6). Regenerare: `python3 tools/build_characters.py lerik` (numai Lerik; Pongo, Pufi și cuferele rămân identice). Test: `tools/check_lerik_v471.gd`. Detalii: [ETAPA_4_7_1_LERIK_MATCH_REFERINTA.md](ETAPA_4_7_1_LERIK_MATCH_REFERINTA.md).

## Etapa 4.7.1 — Lerik Meshy
Pe tablă stă modelul Meshy aprobat (10.394 triunghiuri, 1 material, schelet Mixamo de 71 de oase, clipul real `Running`), condus de `LerikAnimator` printr-un rig adaptor. Modelul procedural rămâne rezervă (setarea `lerion/lerik_model`, butoane în Developer Panel). Showcase: `scenes/lerik_meshy_showcase.tscn`. Lipsesc din export clipurile Idle, Walk, Celebrate și Surprise. Detalii: [ETAPA_4_7_1_LERIK_MESHY.md](ETAPA_4_7_1_LERIK_MESHY.md).

## Etapa 4.7.2 — Pufi, dragonul ambiental
Pufi (modelul Meshy, 15.422 triunghiuri, Smart Rig de 47 de oase, fără clipuri) zboară continuu în jurul castelului, pe o buclă calculată din dimensiunile reale ale castelului, cu stările FLYING, HOVERING și TURNING și cu aripile animate în spațiul local al oaselor. Lerik joacă neschimbat. Showcase: `scenes/pufi_flight_showcase.tscn`. Detalii: [ETAPA_4_7_2_PUFI_ZBOR_AMBIENTAL.md](ETAPA_4_7_2_PUFI_ZBOR_AMBIENTAL.md).

## Etapa 4.7.2B — Pufi, postura de zbor V2
Pufi zboară orizontal (burta în jos, capul ridicat, aripile deschise lateral), cu GROUND_POSE (vertical, poza GLB) păstrată pentru jafuri. Pivoturile sunt HeadingPivot, BankPivot și FlightPosePivot. Stările sunt GROUND_IDLE, TAKEOFF, FLYING, GLIDING, HOVERING, TURNING și LANDING, iar API-ul pregătește jafurile. Detalii: [PUFI_FLIGHT_POSE_IMPLEMENTATION.md](PUFI_FLIGHT_POSE_IMPLEMENTATION.md).

## Etapa 4.7.3 — Jaful lui Pufi (sat adversar, castel, slot)
Pe JAF (8, 18, 26): alegerea dintre 3 sate fictive salvate, plecarea lui Pufi (aceeași instanță ambientală), satul advers construit din modelele jocului, intrarea pe poarta castelului, sala comorilor (randarea interioară) cu slotul de 3 tamburi (MONEDĂ, SAC, LINGOU), ieșirea cu prada și întoarcerea la zborul ambiental. Rezultatul se salvează la tragere, înainte de animație; plata (multiplicator, plafonul victimei, Han o dată) se face la oprirea tamburilor; orice repornire reia faza salvată fără dublare. ATAC neschimbat. Test: `tools/check_pufi_heist.gd` (73 verificări). Toate cele 21 de suite: 0 erori. Detalii: [ETAPA_4_7_3_PUFI_HEIST_SLOT.md](ETAPA_4_7_3_PUFI_HEIST_SLOT.md).

## Etapa 4.7.4 — Pongo și atacul cu ciocan
Pongo (modelul Meshy, 50 de oase Mixamo, clipurile reale Walking / Running / Heavy_Hammer_Swing + strat procedural pe oasele reale) se plimbă prin satul principal (în interiorul buclei, fără a călca traseul) și atacă. La ATAC: fereastra cu trei sate fictive, selecția clădirii cu degetul (contur luminos pe clădirile atacabile), Pongo aleargă, echipează un ciocan separat, îl ridică deasupra capului și lovește; **reușit** = zguduire, nor de praf, fragmente, unelte, o avarie; **scut** = scut albastru, ciocanul ricoșează în botul lui Pongo, aruncat, amețit cu stele, ridicat. Rezultatul și plata se salvează înainte de animație; o singură plată și o singură avarie. Test: `tools/check_pongo_attack.gd` (96 verificări). Scenă de inspecție: `scenes/pongo_showcase.tscn`. Toate cele 22 de suite: 0 erori. Detalii: [ETAPA_4_7_4_PONGO_ATAC.md](ETAPA_4_7_4_PONGO_ATAC.md).
