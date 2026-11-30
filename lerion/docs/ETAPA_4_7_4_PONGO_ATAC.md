# Etapa 4.7.4 — Pongo 3D (Meshy) și atacul cu ciocan

Pongo, constructorul verde cu cască galbenă, salopetă albastră și mănuși maro, este acum modelul Meshy livrat, nereconstruit și nemodificat. Are două roluri:

1. **Se plimbă prin satul principal** cât timp Lerik joacă.
2. **Când Lerik aterizează pe ATAC**, jucătorul alege unul din trei sate fictive și atinge cu degetul o clădire care strălucește. Pongo vine în fugă, scoate un ciocan uriaș, îl ridică deasupra capului și lovește:
   - **fără scut**: clădirea se zguduie, un nor de praf stilizat o acoperă, sar scânduri, pietre, țigle și unelte, iar clădirea primește exact o avarie;
   - **cu scut**: apare un scut albastru, ciocanul ricoșează și îl lovește pe Pongo în bot, el este aruncat înapoi, se așază amețit cu stele în jurul capului și se ridică. Clădirea rămâne neatinsă și se consumă un scut.

Economia, zarurile, salvarea și tranzacțiile de atac sunt **neschimbate**: prezentarea primește chitanța deja salvată și nu hotărăște nimic.

> **Notă despre nume.** Fișierul GLB furnizat se numește „Gogglewing the Tiny Explorer…” (numele modelului lui Pufi din Etapa 4.7.2), dar conține Pongo: constructorul verde. Nu l-am confundat cu Pufi. Copia din proiect se numește `Meshy_AI_Pongo_animated_mixamo_All_animation.glb`. În etapa 4.7.3 JAF-ul a trecut la Pufi. Acum ATAC trece la Pongo, ca în storyboard. Codul cu Pufi pentru ATAC (cameo-ul procedural) nu mai este folosit.

## 1. Modelul importat

| | |
| --- | --- |
| Fișier | `assets/characters/pongo_meshy/source/Meshy_AI_Pongo_animated_mixamo_All_animation.glb` (13,5 MB), **neschimbat** (md5 `e9c09c33b5980c83f0481eef31590b24`, verificat în test). Este și rezerva originală |
| Geometrie | o singură plasă, **15.541 de triunghiuri** |
| Material | `BakedMaterial` cu trei texturi PNG (culoare, normale, metalic-rugozitate), neatins |
| Schelet | **Mixamo, 50 de oase** (`mixamorig_Hips` … degetele, plus oase pentru păr, urechi și `headfront`, punctul din fața feței) |
| Clipuri | 8: `Walking` (1,03 s), `Running` (0,63 s), `Heavy_Hammer_Swing` (1,83 s), `Arm_Circle_Shuffle`, `Backflip_Sweep_Kick` (+ `_inplace`), `Breakdance_1990`, `ymca_dance`. Rămân în fișier. Folosesc doar primele trei |
| Orientare și origine | privește spre +Z, originea la picioare, scara 1 în metri; înălțime **1,75 m** (capul mare, cu casca, ocupă 0,99–1,75) |
| Scara pe tablă | 1,0: înălțimea e apropiată de a lui Lerik |

Modelul are un rig valid. Nu a fost nevoie de soluții de rezervă. Mersul și alergarea nu deformează plasa (verificat vizual).

## 2. Animațiile

Pongo nu folosește `AnimationTree`. Am scris un automat mic (`pongo_character.gd`) care trece prin patru straturi. `AnimationPlayer` rămâne doar eșantionatorul clipurilor reale.

- **bază**: un clip real eșantionat la un moment controlat, sau poza de repaus a scheletului;
- **strat procedural**: rotații ale oaselor **reale** (șold, coloană, gât, cap, brațe, antebrațe, picioare), date în spațiul personajului și aplicate în jurul fiecărei articulații;
- **rădăcina**: mici deplasări ale modelului (săritură, aruncare, așezat);
- **tranziție fluidă**: fiecare acțiune se amestecă (slerp) cu poza cadrului dinainte.

Nicio mișcare nu se face rotind tot modelul. Nodul Pongo este mutat doar de un controler.

| Acțiune | Din ce e făcută |
| --- | --- |
| **Idle** | procedural: respirație, balans, privit în jur |
| **Walk** | clipul real `Walking`, ciclul legat de distanța parcursă |
| **Run** | clipul real `Running`, la fel |
| **Hammer Equip** | ciocanul apare în ambele mâini (cu sclipiri); poza e primul cadru al clipului `Heavy_Hammer_Swing` |
| **Hammer Anticipation** | clipul real `Heavy_Hammer_Swing` de la început până sus: întâi un mic genunchi îndoit, apoi ciocanul urcă și stă **vertical deasupra capului** (capul lui la ~1,7 m), iar corpul tremură ușor în timpul pauzei. Este o anticipare de desen animat |
| **Hammer Smash** | același clip, de sus la contact în ~0,26 s (accelerat), cu **hit-stop** de 0,12 s la contact, apoi continuarea până la capăt |
| **Impact Recovery** | revine la poza de gata (amestec), apoi strânge ciocanul |
| **Victory** | procedural: ghemuit, săritură cu pumnii sus, a doua săritură mică, piept scos |
| **Shield Recoil** | procedural: lovitura se oprește, ciocanul ricoșează, bonk în bot, capul și trunchiul pe spate, brațele zboară, picioarele se ridică, aruncat înapoi 1,25 m pe un arc și așezat |
| **Dizzy** | procedural, în buclă: șezut, capul se rotește, trunchiul se clatină; stelele se învârt |
| **Recover / Get up** | procedural: se sprijină în mâini, se ridică cu un clătinat tot mai mic |
| Reacții ambientale | stretch, scratch (se scarpină sub cască), startle (săritură speriată), inspect (se apleacă și privește o clădire) |

Frânarea după alergare (`brake`) este tot procedurală.

### Ciocanul

Ciocanul este un **obiect 3D separat** (`Ciocan`, construit în cod: mâner de lemn, cap octogonal de piatră cu bandă de fier și emblemă de angrenaj galbenă, ca în storyboard). Nu face parte din plasa corpului.

- Cât este ținut, mânerul trece mereu prin **ambele mâini**: poziția lui se calculează în fiecare cadru din oasele `LeftHand` și `RightHand`, iar capul urmează direcția mânerului. Testul măsoară abaterea maximă a mâinilor față de mâner (< 0,12).
- La ricoșeu iese din mâini, se mută în lumea lui Pongo (nu îl mai urmărește când este aruncat), revine la bot cu capul înainte, cade și rămâne pe jos.
- Se strânge înapoi în corp la sfârșit.
- Poziția capului în clipul real la contact e calibrată: la **0,87 m în față** și **0,48 m în dreapta** față de origine. Directorul îl așază pe Pongo astfel încât capul ciocanului să cadă la baza clădirii.

## 3. Pongo în satul principal

`scripts/characters/pongo_patrol.gd`. Pongo își vede de treabă: merge între locuri, se oprește, se uită în jur, se întinde, se scarpină, tresare, se duce să privească o clădire. Nu are intrare de la jucător și nu salvează nimic.

**Unde poate merge** se calculează o singură dată din scena reală, pe o grilă de 0,5 m. O celulă este închisă dacă:

- este la mai puțin de **1,0 m** de axul traseului celor 36 de căsuțe (traseul e eșantionat des);
- cade în parcela unei clădiri (cu margine), sub castel sau pe fântână;
- nu e văzută clar de camera jucătorului: sub bara de sus, sub dock sau la marginile ecranului (se verifică pentru picioare și vârful căștii).

Zona cea mai mare dintre cele rămase este a lui. **Pe tabla reală este iarba din interiorul buclei**, în mijlocul ecranului, pe care traseul o închide singur: nu calcă nicio căsuță și nu blochează drumul lui Lerik. Pentru fiecare clădire are un loc de unde o privește. Rutele se caută pe grilă (A\*, 8 vecini, fără tăiat colțuri) și se scurtează unde drumul e liber. Pongo se întoarce cu viteză limitată (4,2 rad/s) și încetinește în viraje, deci nu există teleportări.

În testul de 100 s: cea mai mică distanță față de axul traseului este 1,0+ m, niciun pas peste 0,03 m pe cadru și nicio intrare în clădiri, castel sau fântână.

**Cameo-ul de la upgrade** (Pongo ciocănește lângă clădirea îmbunătățită, o dată prea tare, și se bucură) folosește acum **același Pongo**, nu un al doilea model. El merge în locul din care privește clădirea, echipează ciocanul, lovește de trei ori (ultima mai tare) și se bucură. Lovește pământul din interiorul buclei, nu clădirea, pentru că de acolo nu poate ajunge la ea fără să calce traseul.

## 4. Fluxul atacului

```
aterizare pe ATAC → fereastra „ALEGE SATUL PE CARE VREI SĂ-L ATACI” (3 sate fictive)
 → alegerea (salvată) → tranziție (fade) → satul adversarului, clădirile atacabile strălucesc
 → atingi o clădire → ATACĂ! → Pongo aleargă → frânează → echipează → anticipare → lovitură
 → [reușit: praf, fragmente, avarie, bucurie] sau [scut: recul, bot, aruncat, amețit, ridicat]
 → rezultatul → ÎNAPOI ÎN SAT (camera revine, Pongo reia plimbarea) → jocul continuă
```

Fereastra de alegere are pentru fiecare sat: **nume, emblemă** (inițiala satului în culoarea steagului), **nivel**, **castelul în miniatură**, **scuturi** și butonul ATACĂ. Este fereastra din 4.7.3, folosită și aici (`heist_target_picker.gd`, modul `attack`). Textul „Sate fictive” este mereu vizibil, fără jucători reali.

**Satul adversarului**: în 4.7 satul propriu era deja „îmbrăcat” în nivelurile, avariile și culoarea satului fictiv, cu traseul, Lerik și zarurile ascunse. Am păstrat metoda: tranziția este un fade, camera arată satul din aceeași perspectivă, iar la ieșire totul revine exact cum era salvat.

**Selecția cu degetul.** Clădirile atacabile primesc:

- **contur luminos** care pulsează discret (`outline.gdshader`, strălucire pe margine pusă ca `material_overlay` peste model, fără geometrie în plus);
- o **săgeată** care se mișcă deasupra lor.

Clădirea aleasă primește contur mai puternic, săgeată mai mare și un inel pe pământ. O clădire care nu poate fi aleasă (neconstruită, **Mina protejată**, 2 avarii) nu strălucește deloc și are o cruce gri. Cardul de jos spune motivul. Atingerea se rezolvă pe modelele 3D (`Village.pick`). Selecția are doi pași, ca în 4.7: atingi clădirea și apeși **ATACĂ!**. O atingere accidentală nu pornește un atac. Din clipa confirmării, selecția este blocată până la sfârșit (cardul dispare, atingerile sunt ignorate, iar dublu-tap-ul dă o singură tranzacție).

**Regulile existente** (neschimbate, în `board_save.gd`): Mina poate fi atacată doar când celelalte cinci au fiecare o avarie; maxim două avarii pe clădire; scutul se consumă primul; nivelul funcțional și multiplicatorul aruncării vin din chitanță.

## 5. Efectele

Toate din `scripts/attack/attack_effects.gd`, **construite o dată și refolosite** (pooling), fără corpuri fizice, cu număr fix de obiecte:

| Efect | Cum |
| --- | --- |
| Nor de praf | 14 sfere low-poly (9×5) care se umflă și se estompează, desprinse din baza clădirii |
| Fragmente | 26 de bucăți (scânduri, pietre, țigle) pe traiectorie balistică, o săritură, apoi se micșorează. Sunt fragmente **temporare**: modelul clădirii nu se strică |
| Unelte | cheie, șurubelniță și ciocan mic care sar din nor |
| Lumină și inele | `polish.ring_burst` / `sparkle_burst` (existente) |
| Zguduirea clădirii | tremur scurt și strivire/întindere a modelului, apoi revine la poziția și scara exacte |
| Cameră | zguduire foarte scurtă la impact și la bonk; nu schimbă permanent camera principală |
| Scutul | sferă cu `shield.gdshader`: margine strălucitoare, undă care pleacă din punctul loviturii, sparge la final |
| Cuvinte | `BUM!`, `CLONC!`, `BONK!` (Label3D) |
| Stele | 5 stele 3D care se învârt în jurul căștii cât e amețit |
| Sunete | doar evenimentele audio existente (`hammer_big`, `hammer`, `hud_pop`, `dice_settle`, `cheer`…) |

Cu „Efecte vizuale reduse” fragmentele scad la 12, iar norul de praf la 60% din puffuri. Totalul este **un număr fix de obiecte** (sub 60) indiferent de câte atacuri se joacă; testul verifică că nu crește.

**Viteză și „Sari peste”.** Viteza x1/x2 înmulțește toate ceasurile. „Sari peste” rulează aceeași secvență în pași mici până la capăt (milisecunde), deci starea finală este exact cea jucată: avaria apare, efectele dispar, ciocanul e strâns.

## 6. Cameră

Camera principală este cea a satului (`kingdom_camera`). Când atacul începe, ea arată satul și se apropie de clădirea aleasă în timp ce Pongo alergă (rază 15 → 9,6, înclinare 38° → 27°). La anticipare coboară și se apropie (8,6). La ricoșeu se retrage (10,8) ca să-l vedem aruncat. Zguduirea de la impact este un tremur de câteva zeci de milisecunde, care se stinge singur. La ieșirea din satul advers camera revine în poziția anterioară (`return_home`).

## 7. Salvare și economie

- Atacul salvat la aterizare are acum, ca și jaful, `candidates` (trei sate fictive diferite, fiecare cu cel puțin o clădire de atacat) și `chosen`. Funcții noi în `board_save.gd`: `action_candidates()`, `action_chosen()`, `choose_action_village(id)`. Funcțiile `heist_*` rămân ca alias.
- O alegere refuză (nimic nu se schimbă) un sat din afara ofertei sau fără clădiri atacabile.
- **Identificatorul unic** al atacului este `pending_action.id` din etapa 4.7. Același id ajunge în chitanță, în jurnal și în confirmare, iar `resolve_action` nu poate rula de două ori pe el.
- Rezultatul (blocat sau avariat) și plata se **salvează înainte de animație**, în aceeași tranzacție. Dacă aplicația se închide în timpul animației, la repornire se afișează rezultatul din chitanță. Avaria apare o singură dată, nimic nu se plătește a doua oară.
- Salvările vechi (atac în așteptare fără oferte) se consideră alese, iar satul se deschide direct.
- Valorile economice (350 / 100 pe atac, regula Minei, Han, multiplicator) nu au fost atinse.

## 8. Fișiere

| Fișier | Rol |
| --- | --- |
| `assets/characters/pongo_meshy/source/…` | GLB-ul furnizat (rezerva originală) |
| `scenes/characters/pongo_meshy.tscn` | adaptorul: scena cu modelul și scriptul |
| `scripts/characters/pongo_character.gd` | personajul: acțiuni, ciocanul, stelele |
| `scripts/characters/pongo_patrol.gd` | plimbarea ambientală, locurile, cameo-ul de upgrade |
| `scripts/attack/pongo_attack.gd` | secvența atacului din chitanță |
| `scripts/attack/attack_effects.gd` | efectele refolosite |
| `scripts/attack/building_glow.gd` | conturul și săgețile |
| `scripts/attack/attack_flow.gd` | fereastra cu satele și tranziția |
| `assets/attack/outline.gdshader`, `shield.gdshader` | conturul și scutul |
| `scripts/board/raid_stage.gd` | partea 3D a atacului (folosește cele de mai sus) |
| `scripts/characters/pongo_showcase.gd`, `scenes/pongo_showcase.tscn` | scena de inspecție |
| `tools/check_pongo_attack.gd` | testul etapei |

## 9. Meniul de dezvoltator și scena de test

- **Scena de inspecție**: `scenes/pongo_showcase.tscn` (F6). Fiecare acțiune pe rând, „Atac REUȘIT” și „Atac BLOCAT”, cameră din lateral sau din față, viteză normală sau încetinită.
- **Panou DEBUG** (numai în build DEBUG) → pagina **Atac și jaf** → secțiunea **ATAC cu Pongo**: Patrula lui Pongo (stare), Alegerea adversarului, Satul adversarului, Selecția clădirii, Atac reușit, Atac blocat de scut, Reacția de amețeală, Atac asupra Minei, Clădire cu 2 avarii, Întoarcerea în sat, Continuă jocul. Fiecare buton pregătește un atac **real** (o aruncare salvată) pe primul sat oferit.

## 10. Teste

`tools/check_pongo_attack.gd` (**96 de verificări**):

- modelul: md5-ul GLB, 50 de oase, 15.541 de triunghiuri, cele trei clipuri reale, toate cele 19 acțiuni cu oase finite, pozele diferă;
- ciocanul: obiect separat, ambele mâini pe mâner, ajunge deasupra capului, impact o singură dată, recul complet (ricoșeu → bot → aruncat → aterizare → amețit), stele, ridicare, strâns;
- salvarea: trei sate, alegerea și repornirea, refuzuri, id unic, o singură plată, o singură avarie, salvare veche;
- plimbarea: o singură instanță, nu calcă traseul, nu intră în clădiri, fără teleportări, întoarceri line, Lerik neatins, cost pe cadru;
- fluxul pe tabla reală (reușit): fereastra, alegerea, tranziția, contururi doar pe clădirile atacabile, atingerea cu degetul, Mina protejată, dublu tap, a doua selecție blocată, plata o singură dată, toate fazele, efectele se termină, întoarcerea (Pongo liber, ciocan strâns, Lerik pe loc), jocul continuă;
- blocat: scutul consumat, fazele recul / amețeală / ridicare, scutul și stelele apar, clădirea neatinsă;
- „Sari peste”, repornire în mijlocul animației, repornire înainte de alegere, „Mai târziu”;
- atac asupra Minei, clădire cu două avarii, a treia lovitură refuzată, toți pașii DEBUG, număr fix de obiecte de efecte.

Testele vechi care presupuneau fluxul de dinainte au fost **actualizate pentru regulile noi**, nu slăbite: `check_raids_v47` (fereastra cu trei sate înainte de selecție), `check_pufi_heist` (ecranul atacului) și `check_animation` (cameo-ul lui Pongo este acum Pongo Meshy: trei lovituri și bucurie). Toate cele 22 de suite trec cu 0 erori (lista e în `docs/PREDARE.md`).

## 11. Limitări cunoscute

- **Plimbarea.** Pe tabla reală, singura zonă văzută clar și accesibilă fără a calca traseul este iarba din interiorul buclei. Pongo se plimbă acolo, în mijlocul ecranului, și privește clădirile de la distanță. Nu ajunge lângă ele, fiindcă traseul le separă de el. Zonele de lângă clădiri sunt la marginea ecranului și s-au dovedit prea mici și greu de văzut.
- **Clădirile nu se sparg.** Fragmentele sunt vizuale și temporare. Avaria vizibilă este cea a modelului existent (`Village.set_damage`).
- Ciocanul este construit în cod (nu e din Meshy), după storyboard.
- Poza lungă a loviturii (`Heavy_Hammer_Swing`) apleacă tare corpul, iar casca acoperă fața o clipă. E clipul real.
- Satul adversarului este satul jucătorului „îmbrăcat” în datele satului fictiv, cu tranziție prin fade, nu o scenă separată. Metoda a fost păstrată din 4.7 pentru a nu risca regresii. Codul vechi cu Pufi pentru ATAC și cu Pongo pentru JAF din `raid_stage.gd` și `cameo.gd` rămâne în fișiere, dar nu mai este folosit.
- Nu există multiplayer real. Satele sunt fictive și locale.
- **FPS-ul pe telefon nu a fost măsurat.** În test rulează headless: un cadru de Pongo costă ~0,03 ms de CPU, iar efectele sunt un număr fix de obiecte. Nu am generat APK/AAB.

## 12. Pași de test manual

1. Pornește jocul. Pongo se plimbă în mijlocul ecranului, iar Lerik aleargă pe traseu.
2. Din panoul DEBUG, „Aterizare pe ATAC”. Se deschide fereastra cu trei sate. Apasă **ATACĂ** la unul.
3. Satul adversarului: clădirile atacabile strălucesc, iar Mina are o cruce. Atinge o clădire, apoi **ATACĂ!**.
4. Urmărește alergarea, frânarea, ciocanul care apare, anticiparea și lovitura. Apoi praful, fragmentele și rezultatul.
5. Repetă după ce din panou setezi „Atac blocat de scut”: scutul albastru, ciocanul care ricoșează în botul lui Pongo, amețeala cu stele.
6. „ÎNAPOI ÎN SAT”: camera revine, Pongo își reia plimbarea. Aruncă zarurile din nou.
