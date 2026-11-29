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
# check_raids_v47, check_lerik_v471
XDG_DATA_HOME=$(mktemp -d) godot --headless --script tools/sim_economy_v45.gd   # simularea economiei
python3 tools/build_characters.py   # regenerează Lerik, Pongo, Pufi și cuferele 3D (Etapa 4.2)
python3 tools/build_characters.py lerik   # numai Lerik (Etapa 4.7.1A); apoi godot --headless --import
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

## Etapa 4.7.1A
Lerik reconstruit după fișa de referință (fără rucsac): cap nou, ochi cu pleoape, sprâncene și gură expresive, ochelari de aviator, eșarfă, vestă, mănuși, cizme, coadă cu dungi, felinar opțional; rig recalibrat și animații refăcute (`adjust_scarf` în loc de `hitch_pack`). Scena de inspecție: `scenes/lerik_showcase.tscn` (F6). Detalii: [ETAPA_4_7_1A_LERIK_REDESIGN.md](ETAPA_4_7_1A_LERIK_REDESIGN.md).

### Finisaj Lerik
Smocuri de râs, ochi conturați, sprâncene lizibile, ochelari pe creștet, brațe proporționate, animații fără întinderi exagerate; 5.838 de triunghiuri și 21 de piese. Detalii: [LERIK_POLISH_4_7_1A.md](LERIK_POLISH_4_7_1A.md).
