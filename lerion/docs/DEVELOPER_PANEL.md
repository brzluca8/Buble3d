# Developer Panel

Panoul folosește scena separată `scenes/DeveloperPanel.tscn` și apare numai când `OS.is_debug_build()` este adevărat și setarea `lerion/developer_panel` este activată. Godot pornit din editor folosește această condiție DEBUG.

## Folosire

1. Pornește buildul DEBUG sau scena board.tscn din editor. Apasă butonul ⚒ din dreapta, imediat sub solduri.
2. Apasă „Intră în profilul de dezvoltare”. Aplicația încarcă o scenă cu progresul local de test și butonul „⚒ D”. Profilul pornește cu resursele inițiale configurate, separat de partida existentă.
3. Alege secțiunea din lista derulantă. Controalele numerice acceptă tastatura numerică și săgețile. Panourile lungi se derulează vertical. Butonul Închide rămâne în partea de sus.
4. Folosește „Înapoi la progresul normal” pentru revenirea la partida anterioară. La repornirea aplicației se deschide progresul normal. Reintrarea în profilul DEBUG reia salvarea sa.

Panoul se deschide după terminarea aruncării. Editările resurselor și nivelurilor refuză operațiile în timpul mersului. Schimbarea profilului așteaptă și încheierea sau anularea unei simulări.

## Comenzi implementate

- Monede — setează, adaugă, zero.
- Fragmente, energie, puncte de construcție și jetoane de aventură — setează și zero. Energia profilului este limitată la 100.
- Energie peste plafon — test separat pe o copie în memorie. Pornește cu 101–10000 energie și simulează perechea 1 + 1 de pe START. Raportează energia inițială, finală și chitanța. O valoare de 150 devine 149: căsuțele nu mai acordă energie. Profilul persistent rămâne intact.
- Zaruri — pregătește fiecare valoare 1–6 pentru o singură aruncare sau revine la aleatoriu. Perechea se consumă numai după salvarea reușită. La restart se revine la aleatoriu.
- Traseu — mutare la orice indice 0–35 fără premiu și fără tură nouă. Teste dedicate pentru 34 + 5 și 34 + 2 folosesc butonul normal de aruncare și aceeași tranzacție.
- Viteză — 1×, 3× sau instantaneu pentru anticiparea zarurilor și mers. Modul instantaneu folosește finalizarea existentă, comună cu Grăbește. Setarea este locală sesiunii.
- Clădiri — nivel 0–3 pentru fiecare clădire, actualizarea imediată a modelului și a bonusurilor globale. Panoul afișează premiile celor patru niveluri. „Testează upgrade-ul cu cost” folosește achiziția normală, inclusiv costul și efectul vizual. Resursele necesare se acordă din secțiunea Resurse.
- Salvări — salvare manuală, reîncărcare, checkpoint de test și restaurarea lui. Resetarea cere confirmare și afectează exclusiv profilul DEBUG.
- Diagnostic — starea completă, istoricul ultimelor 30 de aruncări cu chitanțe și solduri, plus export JSON cu ultima simulare.

## Izolare și salvare

Fișierele profilului sunt `user://lerion_developer/profile_board_v3.0.json` și `profile_board_v3.1.json`. Mecanismul existent scrie alternativ, prin fișier temporar și redenumire. Profilul folosește schema economică existentă și adaugă numai câmpurile locale de diagnostic `debug_history` și `debug_future`.

Checkpointul este `user://lerion_developer/checkpoint.json`. Exportul este `user://lerion_developer/diagnostic.json`. Mesajul după export arată calea efectivă pe dispozitiv. Pe desktop, folderul se deschide prin Project → Open User Data Folder. Pe Android, fișierul este în spațiul privat al aplicației și poate fi extras dintr-un build debuggable cu Android SDK, de exemplu prin `adb shell run-as com.lerion.regat`.

Fiecare scriere din profilul dezvoltator verifică DEBUG, configurarea și prefixul local fix. Redirecționarea către un prefix normal este refuzată. Operațiile folosesc salvări locale, fără apeluri de rețea sau API-uri de inventar. O integrare viitoare cu serverul trebuie să păstreze această implementare locală și separată.

## Simulări

Se pot rula 100, 1000 sau 10000 de aruncări. Două copii în memorie pornesc din starea de test, cu aceeași sămânță 2801. Prima folosește nivelurile curente, a doua nivelul 0 pentru toate clădirile. Ambele folosesc metoda normală de aruncare, calculul central al premiului și bonusul START.

Energia se reumple cu 100 doar când ajunge la zero. Raportul numără separat energia introdusă de simulator. Această alegere permite rularea întregului lot și păstrează plafonarea premiilor de energie.

Raportul conține numărul efectiv de aruncări, opririle pe categorii, recompensele pe resurse, energia consumată și câștigată, energia introdusă, traversările START și monedele de tură. Valorile `rewards` și `baseline_rewards` compară nivelurile curente cu nivelul 0. Lotul cedează controlul interfeței la fiecare 50 de aruncări și poate fi oprit.

## Super Cristal și cufere

Secțiunea „Super Cristal și cufere” lucrează numai pe profilul DEBUG:

- încărcare instantanee, progres 49/50 și 99/100, progres zero;
- deschiderea Ruletei Magice;
- forțarea premiului următoarei rotiri (o singură rotire, se resetează la repornire);
- simularea a 100/1000/10000 de rotiri pe o copie în memorie, cu frecvențe observate și așteptate;
- inventarul de cufere (adăugare, golire);
- testul de recuperare: salvează o rotire fără animație, repornește scena și verifică afișarea unică a premiului.

Deschiderea cuferelor, cărțile și albumul rămân dezactivate („indisponibil”). Detalii în [ETAPA_3_0_SUPER_CRISTAL.md](ETAPA_3_0_SUPER_CRISTAL.md).

## Export

Presetul Android produce buildul DEBUG de test. Pentru livrarea publică folosește presetul **Android Release** și configurează cheia proprie de semnare. Acest preset exclude `scripts/developer/*` și `scenes/DeveloperPanel.tscn`. Verificarea `OS.is_debug_build()` oprește și crearea panoului în orice runtime RELEASE.

APK-ul DEBUG livrat folosește aceeași cheie locală de debug ca livrările anterioare. Păstrarea progresului la instalarea peste alt APK necesită aceeași semnătură. Nu dezinstala aplicația cu progres valoros pentru a rezolva o nepotrivire de semnătură.

## Verificări executate

Checkpointul anterior implementării este `checkpoint-before-developer-panel`, la d9fccaf.

- Cele șapte suite existente au trecut înainte și după modificări, împreună cu pornirea scenei.
- Testul dezvoltator a trecut 119 verificări și acoperă resurse, forțarea zarurilor, reîncercarea după scriere eșuată, START, viteza 3× și instantanee, toate nivelurile, restaurare, reîncărcare, simulări de 100/1000/10000, resetarea cu confirmare și integritatea salvărilor normale.
- Layoutul celor șase pagini a fost verificat la 720×1280, 720×1600 și 768×1024. Au fost folosite evenimente InputEventScreenTouch pentru deschiderea și închiderea panoului.
- Capturile sunt randate efectiv în Godot cu panoul deschis.
- Pachetul Android Release de control a fost inspectat și nu conține resursele de dezvoltator.
- Un executabil Linux cu șablonul oficial RELEASE 4.7.2 a confirmat DEBUG fals, absența panoului și o aruncare normală finalizată fără schimbări suplimentare ale soldului.
- APK-ul DEBUG a trecut verificarea apksigner și zipalign la 16 KiB.

Testele automate se rulează într-un director de date temporar separat, deoarece creează și resetează propriul profil DEBUG.

```sh
XDG_DATA_HOME=/tmp/lerion-dev-tests godot --headless --fixed-fps 60 --script tools/check_developer.gd
```

Testarea pe telefon fizic, tastatura Android, zonele sigure reale și extragerea diagnosticului de pe telefon rămân de verificat pe dispozitiv. APK-ul RELEASE de control a fost exportat fără semnare într-o copie temporară, exclusiv pentru verificarea conținutului.

## Extensii Etapa 3.5

Pagini: Resurse, **Energie**, Zaruri și traseu, Clădiri, Super Cristal, **Cufere**, **Evenimente**, Salvări și diagnostic, Simularea economiei. Toate scrierile trec prin profilul DEBUG separat.

- **Energie:** 0/1/50/99/100/500 sau valoare liberă (până la 9999); regenerare activă/oprită; salt de timp 10 min / 1 oră / 24 ore (ceasul profilului, câmp `debug_skew`); timp rămas până la +1 și până la plin, actualizat de două ori pe secundă; testul de energie peste plafon.
- **Zaruri și traseu:** pereche fixată, «Aterizează pe căsuța X» (mută Lerik fără premiu dacă ținta nu e la 2–12 pași, apoi folosește aruncarea normală), mutare directă, simulare 100/1000/10000 pe copie izolată cu statistici (premii, energie consumată, puncte de eveniment).
- **Super Cristal:** încărcare setată, 49/50, 99/100, activare instantanee (încarcă și deschide ruleta), premiu forțat, simulare rotiri, test de restart în timpul rotirii, istoric premii.
- **Cufere:** +1 / +10 / +100 pentru lemn, argint, aur; golire; verificarea salvării (memorie vs disc).
- **Evenimente:** pornire, oprire, resetare, puncte manuale, simulare aterizare pe categorie, forțare prag, expirare (început revendicare / închis), verificare revendicări duplicate pe copie izolată.
- **Salvări și diagnostic:** export JSON, snapshot și restaurare, istoricul ultimelor 40 de tranzacții (`debug_log`), resetare selectivă cu confirmare (energie, cufere, cristal, evenimente, poziție, niveluri, solduri, ceas simulat), resetare completă.

Câmpuri locale de profil: `debug_log`, `debug_skew`, `debug_regen_off`. Funcțiile nu există în salvarea normală.

## Extensii Etapa 4.1

Pagina „Cufere” conține acum și: deschidere reală de cufere, raritate forțată, simulare de 10/100/1.000 de cufere, testul de salvare și redeschidere, testul de restart în timpul deschiderii și resetarea selectivă „Cărți și deschideri”. Vezi [ETAPA_4_1_CUFERE_CARTI.md](ETAPA_4_1_CUFERE_CARTI.md).

## Extensii Etapa 4.0

Pagina «Efecte vizuale»: comutatoare pentru efecte ambientale, speciale, bloom și scântei HUD; test ruletă cu premiu ales; test cufăr; test câștig resurse; aterizare, START, upgrade și puls cristal. Vezi [ETAPA_4_0_VISUAL_POLISH.md](ETAPA_4_0_VISUAL_POLISH.md).

## Extensii Etapa 4.2

Pagina „Animații și momente”: comutatoare pentru animații ambientale, particule, efecte de lumină, mișcarea cinematică a camerei, sunete și calitatea Low/Medium/High; declanșare separată pentru zaruri (numai vizual), aruncare cu urmărire, aterizare, premiu obișnuit și special, bonus START, upgrade cu Pongo, clipurile lui Lerik, Pufi, cristal încărcat, activarea cristalului, ruleta cu premiu energie sau cufăr, deschiderea fiecărui cufăr, carte rară și cele trei momente WOW. Vezi [ETAPA_4_2_PREMIUM.md](ETAPA_4_2_PREMIUM.md).

## Extensii Etapa 4.3

Pagina „Resurse” face **modificări reale**, salvate numai în profilul DEBUG: Setează, Adaugă și Zero pentru monede, fragmente, puncte de construcție și jetoane, cu „Sold actual” și o confirmare persistentă (✔ sau ✖, cu soldul înainte și după). Efectele din „Efecte vizuale” sunt **demonstrații** marcate ca atare și nu schimbă și nu afișează niciun sold.

## Extensii Etapa 4.4

„Resurse”: puncte MAGIE și scuturi (0–3). „Zaruri și traseu”: alegerea multiplicatorului (același cu cel din HUD), aterizare forțată prin tranzacție reală pe fiecare dintre cele 11 tipuri de căsuță și testul „x10 cu 7 energie” (refuz verificat, fără consum). Vezi [ETAPA_4_4_TABLA_MULTIPLICATOR.md](ETAPA_4_4_TABLA_MULTIPLICATOR.md).

## Extensii Etapa 4.5

„Clădiri”: nivel construit (Mina 0–3, restul 0–5), avarii 0–2 (fără scuturi), nivel funcțional și bonus afișate, Repară 1 / Repară complet, Atac complet (scut întâi, regula Minei), Mina (pornește, +12 h pe ceasul DEBUG, termină ciclul, colectează, atacabilitate, fereastră), calculatoarele Han și Moară. Vezi [ETAPA_4_5_CLADIRI_ECONOMIE_MINA.md](ETAPA_4_5_CLADIRI_ECONOMIE_MINA.md).

## Extensii Etapa 4.6

„Super Cristal”: MAGIE 0/49/50/99/100/199/200, roată + categorie forțate, scuturi 0/3 și 3/3 (substituție), Moara 0–5 + energie forțată, simulări pe fiecare roată, recuperare după restart. „Cufere”: legendar și bani (500/1500/3500), deschiderea celor 5 tipuri, simulări inclusiv pentru legendar. Vezi [ETAPA_4_6_SUPER_CRISTAL_CUFERE.md](ETAPA_4_6_SUPER_CRISTAL_CUFERE.md).

## Extensii Etapa 4.7

Pagina nouă „Atac și jaf”: multiplicatorul testelor, aterizare reală pe ATAC / JAF, ATAC / JAF instant cu alegerea clădirii, sate fictive (creare, alegere, scuturi, monede, avarii), jaf forțat (numai DEBUG), teste pe tranzacțiile reale (blocat, reușit, Mina protejată / deblocată, 2 avarii, x10, mic / mare / jackpot, victimă fără monede, Han 0–5, repetare, repornire, întrerupere, anulare, distribuție 10.000), jurnalul satului. Resetarea selectivă are partea „Atacuri, jafuri și sate fictive”. Vezi [ETAPA_4_7_ATAC_JAF_SATE_FICTIVE.md](ETAPA_4_7_ATAC_JAF_SATE_FICTIVE.md).

## Extensii Etapa 4.7.1

Pagina „Animații și momente” are un rând nou cu clipurile lui Lerik `adjust_scarf` (își aranjează bandana; înlocuiește vechiul `hitch_pack`, fiindcă rucsacul a fost eliminat), `look_around` și `land`. Inspecția completă a modelului se face în `scenes/lerik_showcase.tscn`. Vezi [ETAPA_4_7_1_LERIK_MATCH_REFERINTA.md](ETAPA_4_7_1_LERIK_MATCH_REFERINTA.md).

Lerik Meshy (Etapa 4.7.1): pe aceeași pagină, butoanele „Lerik Meshy” și „Lerik procedural (rezervă)” schimbă modelul de pe tablă doar în sesiunea curentă (numai prezentare). Modelul implicit vine din setarea de proiect `lerion/lerik_model`. Vezi [ETAPA_4_7_1_LERIK_MESHY.md](ETAPA_4_7_1_LERIK_MESHY.md).

Pufi ambiental (Etapa 4.7.2): comutatorul „animații ambientale” oprește și repornește și zborul lui Pufi în jurul castelului. Vezi [ETAPA_4_7_2_PUFI_ZBOR_AMBIENTAL.md](ETAPA_4_7_2_PUFI_ZBOR_AMBIENTAL.md).

## Etapa 4.7.3 — Jaful lui Pufi
Pe pagina „Atac și jaf”: rezultatul de jaf forțat după tamburi (Aleator, 3 lingouri / JACKPOT, 3 saci, 3 monede, Două la fel, Toate diferite); fazele jafului direct, fiecare pregătind un jaf real cu multiplicatorul de teste (Alegerea satului, Plecarea lui Pufi, Satul advers + intrarea, Interiorul (slot), Ieșirea și întoarcerea); „Închidere după tragere + reluare” (tragerea salvată se regăsește identic într-o copie a profilului și se plătește o dată). Vezi [ETAPA_4_7_3_PUFI_HEIST_SLOT.md](ETAPA_4_7_3_PUFI_HEIST_SLOT.md).

## Etapa 4.7.4 — ATAC cu Pongo
Pe pagina „Atac și jaf”, secțiunea „ATAC cu Pongo”: Patrula lui Pongo (stare), Alegerea adversarului, Satul adversarului, Selecția clădirii, Atac reușit, Atac blocat de scut, Reacția de amețeală, Atac asupra Minei, Clădire cu 2 avarii, Întoarcerea în sat, Continuă jocul. Fiecare buton pregătește un atac real (o aruncare salvată) pe primul sat oferit și îl duce în faza cerută. Vezi [ETAPA_4_7_4_PONGO_ATAC.md](ETAPA_4_7_4_PONGO_ATAC.md).
