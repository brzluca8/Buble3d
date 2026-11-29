# AGENTS.md — Lerion: Regatul Trăsniților (reguli active)

Actualizat la Etapa 4.7.2. Versiunea anterioară, cu reguli V3 depășite, este în [`docs/istoric/AGENTS_V3_ISTORIC.md`](docs/istoric/AGENTS_V3_ISTORIC.md); indexul documentelor istorice este în [`docs/istoric/README.md`](docs/istoric/README.md).

## Prioritate
0. Instrucțiunile actuale ale utilizatorului și regulile de siguranță ale mediului.
1. Acest fișier și documentele de etapă din `docs/` (cea mai recentă etapă are prioritate la conflict).
2. `LERION_DECIZII_V3.md`, `TRASEU_LOOP_GEOMETRIE.md`, `REGULI_ZARURI_ECONOMIE.md` (cu actualizările din etape), `MIGRARE_FARA_PIERDERI.md`.
3. Codul funcțional și testele din `tools/` sunt adevărul despre comportamentul actual.

## Jocul, așa cum este acum
- Android portret, Godot 4.7.2, renderer **GL Compatibility**. Scena principală `scenes/board.tscn` (modul V3). Modul V2 (`scenes/main.tscn`, cristal cu 3 simboluri) rămâne în cod doar pentru migrare.
- Hartă continentală cu castel, fântână cu cristal central și **6 clădiri**: niveluri 0–5, **Mina de Cristale 0–3** (maxim pe clădire, Etapa 4.5; detalii în `docs/ETAPA_4_5_CLADIRI_ECONOMIE_MINA.md`): Mina de Cristale, Moara Trăsnită, Atelierul lui Pongo, Laboratorul lui Pufi, Piața Poznașă, Hanul Aventurierilor. Amplasarea și geometria traseului nu se schimbă fără cerere explicită.
- **Circuit închis cu 36 de căsuțe**, START la 0. **Două zaruri 1–6** independente; Lerik avansează cu suma, **la orice multiplicator**. Premiu numai la aterizare; START +100 monede la traversare sau oprire, o singură dată, **nemultiplicat**.
- **Tabla Etapei 4.4** (sursă unică: `assets/board/economy.tres`; detalii în `docs/ETAPA_4_4_TABLA_MULTIPLICATOR.md`): 7 monede mici (100), 4 medii (200), 2 mari (400), 6 construcție, 5 ATAC, 3 JAF, 3 MAGIE, 3 ENERGIE (+1/+2/+3), 2 SCUT, START. Tipurile vechi CRYSTAL și QUEST nu mai sunt pe tablă; fragmentele și jetoanele salvate rămân.
- **Multiplicator** x1/x2/x3/x5/x10, ales înainte de aruncare: costă N energie și înmulțește monedele, construcția, energia și MAGIA căsuței. Nu înmulțește zarurile, START, scuturile, cuferele, nivelurile, punctele de eveniment sau încărcarea Super Cristalului. Energie insuficientă = refuz clar, fără consum.
- Bonusurile clădirilor sunt **globale** și folosesc **nivelul funcțional** (construit − avarii): Piața (100…450% pe toate monedele), Atelierul (3…18 construcție), Laboratorul (10…20 MAGIE), Hanul (+0…50% la atac/jaf, plătit o dată atacatorului), Moara (+0…25% la toată energia din premii, un singur calcul în `energy_service.gd`), Mina (1/2/3 cristale rare pe ciclu manual de 24 h).
- Costuri: 1.000/10, 3.000/25, 8.000/45, 16.000/70, 30.000/100; satul întreg 302.000 monede, 1.330 puncte, 28 upgrade-uri. Avarii max 2, fără upgrade cât e avariată; reparare 25% din monedele nivelului (Mina 100%), fără puncte. Mina poate fi atacată doar când celelalte 5 clădiri au fiecare o avarie („Ultima linie de apărare”).
- **SCUT**: reîncarcă toate scuturile satului la capacitate (3). **MAGIE**: puncte `magic_points`, diferite de fragmente; în 4.4 doar se acumulează (roțile vin în 4.6). **ATAC/JAF** (Etapa 4.7, `docs/ETAPA_4_7_ATAC_JAF_SATE_FICTIVE.md`, config `CONFIG/raids.json`): aruncarea salvează o acțiune în așteptare (multiplicatorul aruncării, sat fictiv); nicio aruncare nouă până la rezolvare; jucătorul alege clădirea; atac blocat 100 / reușit 350 (scut întâi, max 2 avarii, regula Minei), jaf limitat la monedele satului; Hanul se adaugă separat. **Din Etapa 4.7.3 JAF-ul îl joacă Pufi** (`docs/ETAPA_4_7_3_PUFI_HEIST_SLOT.md`, `scripts/heist/`): 3 sate fictive salvate la aruncare, alegerea salvată, Pufi zboară în satul advers și intră în castel, slot cu 3 tamburi (MONEDĂ/SAC/LINGOU; jackpot 1500 5%, 3 saci 1000 10%, 3 monede 700 15%, pereche 450 50%, toate diferite 175 20% la x1). Tragerea se salvează ÎNAINTE de animație, plata o dată la final. ATAC rămâne neschimbat. Numai sate FICTIVE locale; fără server, fără jucători reali.
- Energie: cost 1 × multiplicator, capacitate 100, regenerare +1 la 10 minute, oprită la ≥100; premiile (inclusiv căsuțele de energie) pot depăși 100 până la plafonul tehnic (Etapele 3.5, 4.4).
- **Super Cristal** (Etapa 4.6, `docs/ETAPA_4_6_SUPER_CRISTAL_CUFERE.md`): se încarcă **numai** cu puncte MAGIE (plafon 200, fără încărcare din aruncări); jucătorul alege manual Roata Albastră (50), Verde (100) sau Mov (200); se scade doar costul roții. Configurație unică: `CONFIG/super_crystal.json`. Premiul se salvează înaintea animației.
- **Cufere și cărți**: 5 cufere — bani (numai monede, valoare fixată la câștig), lemn 1, argint 2, aur 3, legendar 5 cărți (minim o rară, 25% pe cufăr pentru o foarte rară); 36 de cărți în 6 colecții, duplicate păstrate; rarități Comună/Rară/Epică/Foarte rară (argintiu/albastru/mov/auriu). Salvare v7 (Etapa 4.1); v8 `shields`, `wallet.magic_points` (4.4); v9 `damage`, `mine` (4.5); v10 `chests.legendary`, `money_chests`, `album` (4.6); v11 `pending_action`, `last_action`, `villages`, `raid_log` (4.7). Interfața albumelor și schimburile NU sunt implementate (doar datele).
- **Evenimente**: „Festivalul lui Pufi” (puncte la aterizare, praguri cu revendicare unică) (Etapa 3.5).
- **Developer Panel**: numai în build DEBUG, profil separat `user://lerion_developer/`.
- Prezentare: Etapa 4.0 (polish) și Etapa 4.2 (animație, cameră, VFX, audio; vezi `docs/ETAPA_4_2_PREMIUM.md` și `docs/ETAPA_4_3.md`) — **numai vizual**, fără efect asupra stării. Pongo, Pufi și Lerik procedural (rezervă) sunt rig-uri din piese rigide (fără schelet); numele pieselor din GLB sunt contract pentru animație. Lerik Meshy are schelet Mixamo (71 de oase) și clipul real `Running`; restul reacțiilor vin din `LerikAnimator`, aplicate pe oasele lui.

## Principii ferme
- Personaje originale: **Lerik** (râs aventurier: ochelari cu ramă aurie pe frunte, bandană roșie cu lăbuță, vestă albastră, mănuși și cizme maro; **fără rucsac** din Etapa 4.7.1, vezi `docs/ETAPA_4_7_1_LERIK_MATCH_REFERINTA.md`; pe tablă: **modelul Meshy** din Etapa 4.7.1, `scenes/characters/lerik_meshy.tscn`, setarea `lerion/lerik_model`, vezi `docs/ETAPA_4_7_1_LERIK_MESHY.md`; modelul procedural `tools/build_characters.py` rămâne rezervă), **Pongo** (constructor verde, cască galbenă; niciodată „Bubu”), **Pufi** (dragon mic mov/roz; din Etapa 4.7.2 **modelul Meshy** `scenes/characters/pufi.tscn` zboară ambiental în jurul castelului, orizontal (FLIGHT_POSE), cu GROUND_POSE vertical păstrată pentru jafuri, vezi `docs/ETAPA_4_7_2_PUFI_ZBOR_AMBIENTAL.md` și `docs/PUFI_FLIGHT_POSE_IMPLEMENTATION.md`; cameo-urile și atacurile folosesc încă `assets/board/pufi.glb`; în jaful 4.7.3 zboară aceeași instanță Meshy, niciodată un al doilea Pufi). Nu copia artă, UI sau branding din alte jocuri.
- Nu modifica economia, probabilitățile, rezultatul zarurilor sau recompensele prin prezentare. Animațiile primesc chitanțe deja salvate și nu acordă nimic.
- O singură tranzacție per acțiune (aruncare, rotire, deschidere, revendicare, atac/jaf). Dublu tap, Grăbește, închiderea aplicației și repornirea nu pot dubla sau pierde recompense.
- Nu șterge progres salvat; schimbările de schemă se fac prin migrare versionată, testată.
- Nu introduce backend, multiplayer, IAP, reclame sau mecanici noi fără cerere explicită.
- Nu prezenta placeholder-e drept artă finală; marchează-le (`art.status = "placeholder"`, documentație).
- Nu genera APK/AAB și nu rula export Android decât la cerere explicită.

## Arhitectură (pe scurt)
- Reguli pure, fără noduri: `scripts/economy/` (energie, evenimente, cărți, atac/jaf `raid_service.gd`), `scripts/crystal/super_crystal_service.gd`, `assets/board/economy.tres`, `rules.tres`.
- Tranzacții și salvare: `scripts/board/board_save.gd` (v11), profil DEBUG `scripts/developer/dev_profile.gd`.
- Orchestrare scenă: `scripts/board/board_game.gd` — leagă tranzacțiile de prezentare; nu adăuga aici efecte mari, folosește controlerele de prezentare (`polish.gd`, camera, animatorul lui Lerik, controlerul zarurilor, ecranele din `scripts/crystal/`).
- Prezentarea trebuie să poată fi întreruptă, accelerată sau oprită fără efect asupra stării; nodurile temporare se eliberează singure.

## Inginerie și livrare
- Lucrează pe ramură dedicată, cu checkpoint (tag) înainte de fiecare etapă și commit pe fază.
- Rulează suitele din `tools/check_*.gd` cu `XDG_DATA_HOME` separat (vezi `docs/PREDARE.md`); raportează exact ce a fost executat și ce rămâne de verificat pe telefon.
- Performanță: țintă 60 FPS pe telefoane compatibile, stabil la 30 FPS pe cele slabe; niveluri de calitate Redus/Mediu/Ridicat și „Efecte vizuale reduse”. Nu raporta estimări drept FPS măsurat pe telefon.
- Asset-urile 3D se generează reproductibil cu scripturile Python din `tools/` (`build_*.py`); nu edita GLB-urile manual. Excepție: modelele importate (Lerik Meshy, `assets/characters/`) se păstrează byte cu byte, iar ajustările se fac în scene sau scripturi adaptor.
