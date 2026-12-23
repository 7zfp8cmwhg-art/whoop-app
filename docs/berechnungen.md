# Raster: woher jeder angezeigte Wert kommt

Stand: Rechen-Version `WALGO_VER = 20`, App-Stand `APP_BUILD` / `<meta name="atlas-build">` = `20-2026-10-04a`. Jede Zeile: Rohmessung → Funktion → Zeitfenster → Speicherort → wohin der Wert fließt.
Die Invarianten am Ende prüft der Selbsttest (Bandseite → Selbsttest, Abschnitt 9, `W_INVARIANTS`).

## 0. Rohdaten (WHOOP 4.0 per Bluetooth)

| Rohwert | Takt | Inhalt |
|---|---|---|
| `hr` / `hrSamples` | 1 Hz, gemittelt je 30-s-Epoche | Puls (0 = Band nicht am Arm, zählt nie) |
| `rr` | je Schlag | Schlagabstände in ms (Grundlage für HRV, Phasen, Atmung). Platzhalter 500/333/334 ms bei deutlich längerem lokalem Takt (`_wIsPh`) sind fehlende Schläge: in `wCorrectRr` nie per Spline überbrückt, vor `_wRk`, `_wSdnn` und der Atmung herausgefiltert (`_wNoPh`); gespeichert bleiben sie unverändert |
| `mags` → `enmo`, `msd` | 1 Hz | Beschleunigungsbetrag → Bewegung gegen die Schwerkraft-Referenz bzw. Unruhe innerhalb der Epoche |
| `za` | 1 Hz | Handgelenkwinkel gegen die Schwerkraft (van Hees) |
| `temp` | nur Gen5 | Hauttemperatur in °C |

Gespeichert werden die Epochen der letzten 3 Tage (`_wEpDb`), exportierbar als „Messwerte-Datei“.

## 1. Nachtwerte — `wFinalizeDay`, Nacht = Vortag 12:00 bis heute 12:00 (Tag des Aufwachens)

| Wert | Quelle | Funktion | Zeitpunkt/Fenster | Speicherort | fließt in |
|---|---|---|---|---|---|
| Ruhefenster (SPT) | `za` (sonst `msd`) | `wSleepWindow` = van Hees 2018 / HDCZA: Winkel je 5 s, absolute Änderung, gleitender 5-min-Median, Schwelle 10. Perzentil × 15 (0,13–0,5°); Ruheblöcke ≥ 30 min, Lücken < 60 min überbrückt (`_wSptPick`; Blocklänge und Lücke in **Zeit** aus `t`, nicht in Epochen-Indizes. Ein ruhiger Lauf wird an **jedem Loch ohne Epochen > 10 min** in dichte Teilblöcke geteilt, Randepochen > 2 min neben dem Nachbarn fallen weg, erst dann Länge und Abdeckung (≥ minLen/2 Epochen, ≥ 50 % der Zeitspanne belegt) — vereinzelte stille Epochen hängen nie an der Nacht. Teilblöcke werden über Lücken ≤ 60 min verbunden, **Abdeckung je Verlängerung**: was hinter der Lücke angehängt wird (Teilblock samt der Teilblöcke, die ohne Loch > 10 min an ihm hängen), muss so lang sein wie die Lücke oder mit ihr zu ≥ 50 % mit Epochen belegt sein — kurze stille Schübe (12/40 Epochen alle 55 min) hängen so nie an der Nacht; der verbundene Block beginnt und endet mit einem dichten Teilblock; fällt er durch die Abdeckung, gilt seine längste bestehende Kette aus Teilblöcken (nie null, nie ein Sprung zu einem fremden Block wie dem Nachmittag davor); ein Fenster mit < 120 gemessenen Epochen wird verworfen), nur wenn der Puls in der Lücke unter dem Wachpuls − 3 und ≤ Puls des Nachbarblocks + 10 liegt (Couch-Abend bleibt draußen); längster Block; Puls im Fenster < außerhalb. Ohne Winkel: `wSleepWindowEnmo` (Unruhe, Blöcke ≥ 5 min, gleiche Lückenregel) | Nacht (Vortag 12:00 bis 12:00 Ortszeit, auch an Tagen der Zeitumstellung) | `whoop._slDiag.w0/w1/m` (`hdcza`/`msd`); `hours` = Ende − Beginn + 30 s, `asleepHours` = gemessene ruhige Epochen | Phasen, alles Folgende |
| Phasen Wach/Leicht/Tief/REM | `hr`, `rr` (Rk, SDNN, LF/HF), `hrSamples`, `msd`, `za` | `wSleepStages3` (Viterbi) | Ruhefenster, je 30 s | `slDeep/slRem/slLight/slAwake`, `hyp`, `slWakes` | nur Anzeige (Schätzung, in keinem Score) |
| Einschlafen / Aufwachen | Phasen | `wSleepSummary`: erste / letzte Strecke ≥ 5 min; für den Beginn zählt auch „still bei Schlafpuls“ (keine Bewegung, kein Pulsanstieg, Puls ≤ Schlafmedian + 3) — diese Epochen bleiben Wachzeit | Ruhefenster | `bedHour`, `wakeHour`, `hyp0` | Schlafkonsistenz, Basic „Konstante Schlafzeiten“, Energiekurve (Aufwachzeit), Nickerchen-Suche |
| Einschlaflatenz | `msd`/`enmo` > 0,02 g oder Winkelsprung ≥ 30° | `wFinalizeDay` | letzte aktive Bewegung bis 2 h vor dem Einschlafen | `slLatency` | Anzeige |
| Schlafdauer | Phasen, Schlaf-Blöcke | `wSleepSummary` (Leicht + Tief + REM; Wachphase erst ab 4 Epochen = 2 min, kürzere sind Leicht und zählen als `slMicro`). Blöcke der Nacht `_wSleepBlocks`: Hauptschlaf, weitere Blöcke ≥ 30 min sind **Teil** bei Abstand ≤ 90 min oder ≤ 3 h mit Schlafpuls in der Lücke, sonst **Nickerchen**. ≥ 20 min ohne Puls = abgelegt, zählt nicht als gemessen (`_slDiag.offw`) | Einschlafen bis Aufwachen | `sleepHours` (nur volle Nacht: ohne Teilblock wie bisher, mit Teilblock bei `sleepCover` ≥ 0,85 = `slMeasH`), `slMeasH`, `sleepCover` (null bei abgeschnittenem Rand), `blocks` `[[t0,t1,'h'|'t'|'n']]`, Brücke `dd.sleep.hours` | Schlafleistung, Schlafschuld der Folgetage, Energiekurve, Atlas-Schlaf |
| Effizienz | Phasen | Schlaf / (Aufwachen − Einschlafen) | dto. | `sleepEff` | Anzeige |
| Ruhepuls | `hr` der Schlaf-Epochen aus S1 (Haupt- und Teilblöcke) | `wRhrWhoop`: min(Tiefschlaf-gewichtet, **Median 2. Schlafhälfte nach Zeit**); zu wenig Tiefschlaf: Median 2. Hälfte; ohne Phasen: 5-min-Minimum (`wNocturnalRhr`) | Schlaf | `rhr` (nur 30–85, sonst fehlend + `_rhrNote`), `_rhrMethod` | Erholung (11 %), Basislinie, Zonen/Strain/Kalorien (Bezug), VO₂max |
| HRV (RMSSD) | Schläge der gemeinsamen RR-Kette (`wRrChain`) im Schlafobjekt S1 (Haupt- und Teilblöcke, ohne Nickerchen) | `wHrvWhoop`, Methode 2 (`_hrvV` 2): 5-min-Fenster **nach Zeit** (10 Epochen am Stück) alle 30 s, höchstens 1 Wach-Epoche; Fehlschläge je Lauf korrigiert (`wCorrectRr`, Fenster nur mit ≥ 70 % sauberen Schlägen und Paaren ≥ 70 % der erwarteten Schläge); **Artefakt-Fenster in ln verworfen** (r > Median + 4·max(1,4826·MAD, 0,15); 4.0: zusätzlich Lag-1-Autokorr. < −0,35); **kein Rauschabzug** (nur ein Rundungsraster exakt); gewichtetes **ln-Mittel** (Tiefschlaf, spätere Nacht) der ganzen Nacht. **Mindestdaten**: gültige Fenster decken ≥ 60 min und ≥ 25 % der Schlafzeit in ≥ 2 von 3 Nachtdritteln, sonst keine Zahl (`zu_wenig_saubere_daten`); < 120 min: `_hrvPrelim`. **Kein Rückfall** auf die ganze Nacht. Plausibel 10–180 ms | Schlaf ohne Wach-Epochen | `hrvMs`, `hrvLn`, `_hrvV`, `_hrvOldMs` (alter Wert, Übergang), `_hrvMethod` (`fenster_ln_gewichtet`), `_hrvWin`, `_hrvRej`, `_hrvValidMin`, Diagnose `_hrvAllUnw`, `_hrvDeep`, `_hrvLastSws`, `_hrvFixedPct`, `_hrvCfD` | Erholung (83 %), Basislinie |
| SDNN | `rr` | `wHrvClean` | Schlaf | `sdnnMs` | Anzeige |
| Atemfrequenz | `rr` | `wRespRate` (RSA + RIIV): nur 5-min-Fenster aus 10 lückenlosen Epochen, RSA nur bei ≥ 70 % Schlagabdeckung; Median ≥ 3 Fenster | Schlaf | `respRate` | Anzeige (Gewicht 0 in der Erholung) |
| Erste Schlafstunden belastet | `hr`, 5-min-RMSSD | `wFinalizeDay`: Puls der ersten 3 h − Puls 2. Hälfte ≥ 4 oder HRV früh/spät < 0,75 | Schlaf | `_earlyLoad {hrDelta, hrvRatio}` | nur Hinweis (Schlafübersicht, Coach-Snapshot), ändert keinen Wert |
| Hauttemperatur | `temp` (Gen5) | Median | Ruhefenster | `skinTemp` | „Warum“-Erklärung |
| Abdeckung / Version | Epochen mit Puls | Zählung | Nacht | `_nightEp`, `_avN`, `_ftN` (nur wenn die Nacht neu gerechnet wurde), `_skipN`, `_slNote` | Schutz vor Teil-Daten, Abgleich (s. u.) |
| Nacht unvollständig | Zeitstempel `t` der Nacht-Epochen | `wFinalizeDay`: Loch ohne Epochen ≥ 30 min, das ≤ 15 min vor dem Ruhefenster endet (`luecke_beginn`) oder ≤ 15 min nach ihm beginnt (`luecke_ende`); oder die Daten beginnen ≤ 15 min vor dem Fenster, obwohl der Zeitraum (Vortag 12:00) ≥ 30 min früher anfängt; oder die Nacht-Epochen enden ≥ 30 min vor 12:00 und ≤ 15 min nach dem Fenster, und **danach** gibt es Daten (nach 12:00 oder am Folgetag) — ohne spätere Daten (Abruf am Morgen) zählt das fehlende Ende nicht. **Ruhe am anderen Ende des Lochs** (30 min davor bzw. danach: ≥ 30 Epochen, < 30 % aktive Bewegung, Puls-Median ≤ Fensterpuls + 10): dann zählt das Loch auch, wenn es bis 60 min vor dem Fenster endet bzw. bis 60 min nach ihm beginnt (Ruheblock vor dem Loch, den das Fenster nicht mehr erreicht — z. B. Schlaf bis 2:00, Loch 70/90 min). **Geprüft am gemessenen Einschlafen/Aufwachen** (`wSleepSummary`), vor der Latenz: Beginn — der Schnitt bleibt, wenn Einschlafen < 5 min nach dem Lochende liegt oder die ersten gemessenen Epochen am Loch schon Schlaf sind (keine Wachphase im Fenster vor dem Einschlafen, keine aktive Bewegung zwischen Loch und Fenster); Ende — er bleibt nur, wenn das Aufwachen < 5 min vor dem Lochbeginn liegt **und** danach keine Wachphase/aktive Bewegung gemessen ist. Gestrichen wird ein Schnitt aber nur, wenn am anderen Ende des Lochs keine Daten oder keine Ruhe liegen (Schlaf, Loch, gemessen wach, wieder Schlaf bleibt unvollständig); sonst gilt gemessene Wach-/Latenz-Epochen = Beginn/Ende beobachtet, kein Schnitt. **Löcher im Schlaf**: Zeit ohne Epochen zwischen Einschlafen und Aufwachen (je Schritt − 30 s, ab 2 min) ≥ 30 min zusammen → `luecke_mitte` | Nacht | `_slNote`, `_slCut {s,e,s0,e1,h}` (`s`/`e`: bis/ab wann Daten fehlen; `s0`/`e1`: anderes Ende des Lochs, null = davor/danach keine Daten; `h`: Löcher im Schlaf [von, bis], höchstens 20 gespeichert; `hn`/`hs`: wahre Zahl und Summe in s aller Löcher, im Text „weitere n Löcher“/„zusammen …“), `_slPartH` (Schlaf im gemessenen Teil), `_slPartDrop` | Hinweis „Nacht unvollständig — Loch von 0:00 bis 3:00“ (gab es davor/danach Daten) bzw. „Daten fehlen bis 4:03“ (Schlafübersicht, Bandseite, Coach-Snapshot); **kein** `sleepHours`, keine Brücke `sleep.hours`, kein `bedHour` (Beginn fehlt) bzw. `wakeHour` (Ende fehlt), keine Einschlafdauer und kein „erste Schlafstunden“-Hinweis bei fehlendem Beginn → Schlafleistung fehlt, Schlafschuld überspringt die Nacht. **Erholungs-Eingänge der Teilnacht**: Ruhepuls/HRV/SDNN/Atemfrequenz nur, wenn der gemessene Schlaf ≥ 4 h ist **und** die zweite Nachthälfte abdeckt (Ende gemessen, darin < 15 min ohne Daten) — sonst fehlen sie (`_slPartDrop`, kein `_earlyLoad`) und damit die Erholung; Teilnächte zählen **nie** in die Basislinie (`wBaseline`); eine Erholung aus einer Teilnacht trägt überall den gelben Hinweis „Nacht unvollständig“ (Startseite, Teilwerte, Erholungszeile, Verlauf, WHOOP-Seite) und im Coach-Snapshot `nacht_unvollstaendig` |

**Schreibregel Nacht:** Neu gerechnet wird nur mit mindestens 95 % der Nacht-Epochen der letzten Rechnung (alte Stände: Fensterlänge bzw. Schlafstunden als Untergrenze). Dann werden **alle** Nachtfelder (`W_NIGHT_F`) neu gesetzt oder gelöscht — nie bleibt ein Wert einer früheren Rechnung neben neuen stehen. Schlafdauer, Effizienz, Bett-/Aufwachzeit und die Brücke `sleep.hours` nur mit Phasen-Ergebnis (`wSleepSummary`); ohne Phasen `_slNote='keine_phasen'` und dann **auch kein Ruhepuls, keine HRV, keine Atemfrequenz, keine Hauttemperatur** (die Erholung bekäme sonst Werte aus einem Fenster ohne Schlaf-Ergebnis). Teilnacht siehe Zeile „Nacht unvollständig“. Mit weniger Daten (Teil-Datei, Live-Abgleich mitten in der Nacht eines schon gerechneten Tages) bleibt die Nacht unverändert (`_skipN`).

## 2. Tageswerte — `wFinalizeDay`, Kalendertag 0–24 Uhr

| Wert | Quelle | Funktion | Fenster | Speicherort | fließt in |
|---|---|---|---|---|---|
| Kalorien (Band) | `hr` | `wDayKcal` mit `wHrKcalMin` (23.12., an 119 WHOOP-Workouts geeicht, Abweichung ca. 7 %): ab 30 % der Herzfrequenzreserve Grundumsatz/1,188 · (0,41 + 24,45·q²), q = Anteil der Reserve; nie über Keytel, nie unter Grundumsatz; darunter und nicht getragen = Grundumsatz | Tag (≥ 50 % getragen) | `kcalBand`, `_kcalCov` | Anzeige; Strain nur ohne Puls-Last |
| Pulszonen | `hr` | `wZoneOf` (Karvonen, Z1 ab 40 %, Z2 60 % … Z5 90 % HFR) | Tag | `zMin`, `z13Min`, `z45Min`, `z2BoutMin` | Anzeige, Cardio-Wertung |
| Tages-Strain | `hr` | `wLoad`: Last L = Summe Minuten · q³ ab q = 0,28; `wStrainFromLoad` = 3,833 + 7,666·ln(1 + L/7,177), ohne Last 0 (23.12., Fit an 119 WHOOP-Workouts, Abweichung 0,23 Punkte, vorher 1,2). Alte Tage ohne Rohdaten: L ≈ 0,22·TRIMP + 2 (`wDayLoad`) | Tag | `loadDay` (alt `trimpDay`) → `strain` = `dayStrain`; Abdeckung `_dayEp` | Schlafbedarf des Folgetags (2,85 min je Punkt), Anzeige — unter 2600 Epochen mit „x von 24 h gemessen“ |
| Erkannte Einheiten | `hr`, `msd` | `wZoneDay` (≥ 10 min ab Zone 2) und `wCardioBouts` (≥ 10 min ab 40 % HFR mit Gehbewegung oder direkt am Krafttraining) | Tag | `bandWorkouts`, Laufen und Gehen → `cardioSessions` (auto) | Cardio-Wertung im Trainings-Score; Diktat ohne Uhrzeit wird über die Dauer zugeordnet |
| Nickerchen | `za`, `msd`, `hr` ≤ Ruhepuls + 8 | `wDetectNaps` (≥ 20 min) | Aufwachen + 30 min bis 21 Uhr | `naps`, `napMin` | Schlafbedarf des Folgetags (abgezogen) |
| Trainingswerte | `hr`, Satz-Uhrzeiten | `wTrainLoad`: „Training beginnen“ bis „Beenden“, **höchstens 2 h**; ohne Ende: Puls fällt 10 min unter Ausgang + 12 | Einheit | `trainLoad[sid]` (Spitzenpuls je Satz, Belastung, Strain, Erholung 2 min) | Trainings-Score Intensität (30 %, nur bestehende Einheiten: `_trainEffort`) |
| Bewegungsvolumen | `enmo` | Summe | Tag | `_moveIdx` | Anzeige |
| Maxpuls | `hr` ≥ 100 mit Bewegung, 2 min gehalten; WHOOP-Export | `wHrMaxObs` (Zonen); VO₂max: `vo2HrMax` = Tanaka 208 − 0,7·Alter, gemessen nur in Tanaka −5 … +12 und an ≥ 2 Tagen ≥ 97 % | laufend | `whoopBand.hrMaxObs`, `whoopRef.hrMax`, Tageswert `whoop.hrMaxDay` | Zonen, Strain, Kalorien, VO₂max |

**Schreibregel Tag:** wie Nacht, Schwelle 98 % der Tages-Epochen (`_dayEp`; alt: gemessene `_kcalCov`/`_moveCov`, fehlen beide, aber `trimpDay`/`zMin` stehen da: 2400). Version/Zeit `_avD`/`_ftD` nur, wenn der Tag neu gerechnet wurde; `_av` = min(`_avN`, `_avD`). Trainingswerte mit Teil-Daten: fehlende Einheiten ergänzt, eine vorhandene nur ersetzt, wenn die neuen Daten mindestens so viel ihrer Zeit abdecken.

## 3. Abgeleitete Werte — `wDeriveDay`, immer aufsteigend über `wDeriveFrom(ab Tag)`

| Wert | Eingänge | Formel | Speicherort | fließt in |
|---|---|---|---|---|
| Schlafkonsistenz | `bedHour`, `wakeHour` dieser Nacht und der 4 Nächte davor (eine darf fehlen) | `wSleepConsFormula`: m = Minuten mit unterschiedlichem Zustand gegen diese Nacht, Gewichte 0,4/0,3/0,2/0,1; 100·e^(−m/389) (23.12., Fit am eigenen WHOOP-Export: Abweichung 6,1, vorher 9,8) | `sleepCons` | Schlafleistung, Pace of Aging |
| Schlafbedarf | Grundbedarf (`whoopRef.needBase`, sonst Altersnorm), `dayStrain` und `napMin` des Vortags, Bedarf und Schlaf der letzten Nacht | Grund + 2,85·Strain + Schuld − Nickerchen, 6–11 h; Schuld wie die WHOOP-API = min(127,8; ½·(Bedarf − Schlaf)) der letzten Nacht mit Schlaf, nie negativ; Nacht ohne Schlaf: Schuld bleibt (`wSleepDebtFormula`) | `sleepNeed`, `sleepDebt` | Schlafleistung, Energiekurve, Schuld der Folgetage |
| Schlafleistung | `sleepHours`, `sleepNeed`, `sleepCons` (fehlt: eigener typischer Export-Wert, sonst 60), `sleepEff` (fehlt: 92) | `wSleepPerfFormula`: 95,9 − 8,264·x^−1,823 + 0,279·(Konsistenz − 80) + 0,429·(Effizienz − 92), x = Schlaf/Bedarf, 0–100 (23.12., Fit an 213 eigenen WHOOP-Nächten seit 15.5.2025: Abweichung 2,7, vorher 5,4). Grenze: bei 50–60 % des Bedarfs ca. 12 Punkte zu hoch. Tief/REM und HRV ohne Gewicht | `sleepPerf`, Brücke `dd.sleep.quality` = SP/10 | Erholung, **Atlas-Schlaf-Teilwert (identisch)**, Energiekurve |
| Erholung | `hrvMs`/`hrvLn`, `rhr`, Basislinien (`wRecBase`: bis 45 Tage davor, ab 4 Nächten, ohne Band-Nächte älterer Rechen-Version und ohne Teilnächte; sonst WHOOP-Export, nie für MG-HRV), `sleepPerf` | Gleitendes Mittel und Streuung mit Halbwertszeit 10 Nächte, Ausreißer auf Median ± 4 Streuungen gekappt; unter 14 Nächten Streuung mit Vorwert gemischt (HRV 20 % vom Mittel, Ruhepuls 3,5). HRV in ms; MG-Nächte alter Methode über δ umgerechnet. zH, zR je ±3; logit = 0,64 + 1,03·zH + 0,11·zR + 0,17·(SP − 80)/10 → 1–99 % (`wRecFormula`, 23.12., Abweichung zu WHOOP ca. 5 Punkte, vorher 6,4); **ohne HRV keine Erholung**. Gegenprobe: `wRecCheck()` | `recoveryScore`, `_recIn`, Brücke `dd.recovery.hrv` = Score/10 | Atlas-Erholung (20 %), Energiekurve, „Warum“-Erklärung |
| Strain | `trimpDay`; ohne Band: Sätze, Cardio-Minuten, Kalorien | s. o. | `strain`, `dayStrain` | Schlafbedarf Folgetag |
| Basics automatisch | `bedHour/wakeHour` (±30 min vom Median 14 Nächte); Einschlafen vs. letzte Mahlzeit des Vortags (≥ 2,5 h) | `wAutoBasics` | `protocol.sleepreg`, Vortag `protocol.nofood` | Basics-Score |

Jeder abgeleitete Wert wird gesetzt **oder gelöscht**; Brücken (`_band_*`) nur, solange dort noch der Bandwert steht (Handeingaben bleiben). Ein Zeitstempel `_bt` entsteht nur, wenn sich etwas geändert hat.

## 4. Verbraucher

| Anzeige | liest |
|---|---|
| Atlas Score (`dayScore`) | Gewichte Schlaf .25, Erholung .20, Training .18, Ernährung .17, Basics .12, Supplements .04, Gesundheit .04. Schlaf = `sleepPerf`, sonst eigene Formel mit Handangaben; Erholung = `recoveryScore`, sonst Handangaben |
| Energiekurve (`energyModel`) | `wakeHour`, `sleepNeed`, `sleepHours` (gemessen vor eingetragen), Erholung, `sleepPerf`, Koffein-Uhrzeiten |
| VO₂max (`wVo2At`, `wUpdateVo2max`) | Profil (Alter, Gewicht, Größe) Pflicht. Ruhepuls: Median der letzten 14 vollständigen Nächte desselben Bandtyps (≥ 7, sonst kein Wert). Passiv Jurca 2005 (±6). GPS-Läufe (`vo2Run`): stabiler Teil (ab Minute 3, Drift ≤ 3 bpm/5 min, Tempo-CV ≤ 12 %), ≥ 134 m/min, Steigung < 5 %, %HFR 0,55–0,92; ACSM + Swain; gewichteter Median der bis zu 5 Läufe in 90 Tagen (1–2: vorläufig, ≥ 3: ±4/±6). Ältere Läufe: Versatz (±12) klingt nach 90 Tagen ab (±5). Labortest (`profile.vo2Lab`): Versatz ab Testtag (±3). Anzeige ganze Zahl ± Spanne; „vorläufig“ unter 14 vollständigen Nächten in 21 Tagen → `whoopBand.vo2max`, `whoop.vo2max` nur aus Läufen |
| Rhythmus (`wRhythmDay`, `rhy.v` 2) | Schläge der RR-Kette (letzte Nacht + heute), Qualitätstor je 5 min (`wRhythmGate`: ruhig, ≥ 85 % der Schläge, wenige kurze Lücken, Platzhalter < 5 %; MAD ≤ 15 % nur für Einzelereignisse), Klassen nach plan-rhythmus 6.2 (`wRhythmClassify`: vorzeitig, Aussetzer, lange Pause, Doppelschlag, Wechselmuster, unklar), Score 0–100 (`wRhythmScore`), Rate je saubere Stunde (≥ 2 h), Stufen < 3 / 15 / 30 pro Stunde; Einzelereignisse in unregelmäßigen Fenstern zählen nicht; unregelmäßige Phase ab 30 min. 30-s-EKG: `ecgEctopy`. Alte `rhy` ohne `v` bleiben lesbar, Mehrnacht zählt nur `v` 2 |
| Coach-Snapshot | dieselben gespeicherten Objekte `whoop`, `sleep`, `recovery` und die Teilwerte (inaktive Teilwerte laut `dayActive` als `null`, nie als Standardwert — heute und je Tag im Verlauf `historie_alle_tage`); `nacht_unvollstaendig` (true bei `luecke_*`) + Hinweistext, im Verlauf je Tag |
| Bandseite | Ruhepuls, HRV (Methode, Fenster, verworfene Fenster, Güte), Schlaf, VO₂max, Ruhefenster-Diagnose |
| Schlafübersicht (`sleepOverviewTile` → `sleepHypnogram`) | `hyp`/`hyp0` (Bahnen Wach/REM/Leicht/Tief, Zeitachse Einschlafen–Aufwachen; Achsenende = gespeichertes Aufwachen `_slDiag.off`, sonst `wakeHour`; fehlende 30-s-Schritte stehen in `hyp` als `g<n>` und bleiben leer, Bettzeit ≈ Einschlafen − `slLatency`); Minuten und Anteile aus demselben Verlauf (ohne Verlauf: `sl*`-Summen); erholsamer Schlaf = Tief + REM; `_earlyLoad`-Hinweis |

## 5. Wann gerechnet wird

| Anlass | Ablauf |
|---|---|
| Band-Abgleich | je fertigem Tag `wFinalizeDay` → `wDeriveFrom(frühester Tag)` → VO₂max |
| Messwerte-Datei | `wFinalizeDay` je Tag der Datei → `wDeriveFrom(erster Tag)` → VO₂max |
| neue Rechen-Version | jedes Gerät beim Start (auch ohne Band) einmal `wRecomputeStored`: lokale Epochen neu, `wRepairOld` → `wDeriveFrom()`, VO₂max, dann hochladen. Merker nur lokal (`localStorage` `…wRawVer`), nicht im Konto |
| neue App-Version | offener Tab prüft alle 5 min und beim Zurückkehren den Kopf der ausgelieferten Datei (`atlas-build`); ist er neuer: `_atlasStale` — kein `wFinalizeDay`, kein Upload — und Neuladen, sobald kein Band-Abgleich, Lauf, Cardio, Krafttraining, keine Eingabe, kein Diktat, kein Upload und 20 s nichts gespeichert. iPhone-App (gebündelt): kein Neuladen, Schutz über den Server-Abgleich |
| WHOOP-Export | Cloud-Tage + `whoopRef`, dann `wDeriveFrom()` |
| Abgleich zwischen Geräten | Nacht- und Tagesteil getrennt (`_wMergeBand`): je Teil höhere Rechen-Version (`_avN`/`_avD`, alt `_av`), dann mehr Rohdaten (`_nightEp`/`_dayEp`), dann neuere Rechnung (`_ftN`/`_ftD`); gemischte Tage werden neu abgeleitet (`_wAfterMerge`). **Server (Worker `POST /state`) wendet dieselbe Regel an**: geschützt sind nur Bandtage (`whoop._src='band'`) — deren Nacht- bzw. Tagesteil von einem Client mit älterer Rechen-Version, weniger Rohdaten oder älterer Rechnung nicht überschrieben wird; bleibt der Nachtteil vom Konto, nimmt der Server auch die vom Band geschriebenen Brücken `sleep.hours`/`quality` und `recovery.hrv` (samt `_band_*`) vom Konto, sofern der gesendete Wert selbst eine Band-Brücke ist oder fehlt (von Hand Eingetragenes bleibt); alle übrigen Felder schreibt der Client wie gesendet. Der Client leitet danach jeden Bandtag neu ab, dessen whoop sich gegenüber dem lokalen Stand ändert oder dessen Brücken nicht zum eigenen whoop passen (`_wBridgeOff`), ab dem frühesten solchen Tag (`wDeriveFrom`) — beim Abruf (`pullState`) **vor** dem Vergleich (ändert das Ableiten etwas: neu zeichnen und hochladen), vor jedem Upload auch bei gleichem Stand, sobald Brücken abweichen, und nach einer `merged`-Antwort (ändert das Ableiten etwas: erneut hochladen); Antwort `merged` + Stand, den der Client übernimmt; `reload`, wenn die mitgeschickte Rechen-Version (`algo` im Body) älter ist |

Alte Werte vor Version 10 ohne Rohdaten: Ruhepuls/HRV/Erholung zählen nicht mehr, die Zahlen bleiben in `_oldVals` nachvollziehbar.

## 6. Diktat

| Schritt | Funktion | Regel |
|---|---|---|
| Sprache → Text | Browser-Spracherkennung | — |
| Text → JSON | Worker `/voice` (Groq oder Haiku) | Katalog (ids + Namen) im Prompt; Mittel als `{id, name}`, unbekannt `id: null`; Verneintes nicht; Uhrzeiten nur, wenn genannt |
| JSON → Vorschau | `voiceItems` | Tag = angezeigter Tag (oder Vortag bei `day: -1`); Supplements/Medikamente/Peptide per id, sonst Name (`_vMatch`: exakt, Wortanfang ≥ 4, Teilstück ≥ 6 Zeichen), dazu Suche im Diktat an Wortgrenzen (`_vInText`): Verneinung je Teilsatz (Trennung an . , ; ! ? „aber“, „sondern“, „und dann“; kein*/nicht/nichts/ohne/vergessen irgendwo im Teilsatz); Funde nur aus dem Text erscheinen als „im Text erkannt“; keine Dubletten; unbekannte ids/Mittel → „Nicht zugeordnet“; neues Supplement nur aus einem Namen, beim Speichern nie doppelt |
| Anwenden | `voiceCommit` | gleiche Felder wie die Handeingabe: `supp/med/pep[id]` = Tagesziel, `stim.caffeine` + `cafAt` (Uhrzeit, heute sonst „jetzt“, anderer Tag ohne Uhrzeit leer), `_saveCardio` (Minuten in `cardioMin`; ohne Uhrzeit `estT`), `training[]`, Schlaf nur ohne Bandschlaf |

## 7. Invarianten (Selbsttest)

| id | Regel |
|---|---|
| I1 | Ruhepuls nie über dem Median-Puls der zweiten Schlafhälfte; synthetische Nacht: 51 ± 1 |
| I2 | HRV: Artefakt-Fenster fallen weg, Wert bleibt der der sauberen Nacht (±10 %); synthetische Nacht: 24,6 ± 1 ms, Faktor 1 |
| I3 | Weniger Rohdaten ersetzen nie Nacht- oder Tageswerte aus mehr Rohdaten |
| I4 | Gleiche Rohdaten ergeben exakt gleiche Nachtwerte |
| I5 | Volle Nacht ohne Schlaf: alte Nachtwerte und Brücke verschwinden |
| I6 | Ohne Rohdaten der Nacht kein Ruhepuls, keine HRV, kein Schlaf |
| I7 | Ableitung aufsteigend ist ein Fixpunkt; Nachrechnen ohne Änderung setzt keinen neuen Zeitstempel |
| I8 | Erholung rechnet sich exakt aus den gespeicherten Eingängen nach; feste Formelwerte 71 / 89 / 21 |
| I9 | Schlafleistung aus Schlaf, gespeichertem Bedarf und Konsistenz (SP-C2, `wSleepPerfFormula`); realer Fall 25./26.11.: 5:49 h bei 8,25 h Bedarf = 82 |
| I10 | Schlafbedarf aus Grundbedarf, Strain und Nickerchen des Vortags und Schuld |
| I11 | Brücken `dd.sleep` / `dd.recovery` gleich ihrer Quelle |
| I12 | Atlas-Teilwerte Schlaf/Erholung und Strain lesen dieselben Zahlen |
| I13 | Nicht mehr belegte abgeleitete Werte und Brücken werden gelöscht |
| I14 | Abgleich: höhere Rechen-Version schlägt späteres Nachrechnen mit alten Rohwerten |
| I15 | Trainingsfenster: Start bis Beenden, höchstens 2 h |
| I16 | Trainings-Belastung nur aus Einheiten, die es im Tag noch gibt |
| I17 | Diktat: Supplements per id, Name und Wortgrenze, verneinte nicht, keine Dubletten |
| I18 | Diktat: unbekannte ids/Mittel nie eingetragen, sondern angezeigt |
| I19 | Diktat: neues Supplement genau einmal angelegt und abgehakt |
| I20 | Diktat: Koffein-Uhrzeiten, Cardio mit/ohne Uhrzeit und Minuten wie bei Handeingabe |
| I21 | Cardio ohne Uhrzeit bekommt den Puls der passenden erkannten Phase, nie aus geratener Zeit |
| I22 | Schlaffenster: kurze Unruhe teilt die Nacht nicht (Nacht 3./4.10. nachgebaut: Beginn ≤ 1:30, Ende ≥ 10:00, Couch-Abend draußen) |
| I23 | Abgleich je Teil: übersprungene Nacht mit alten Werten verliert gegen volle Nacht der aktuellen Version |
| I24 | Alter Tag ohne Zähler, aber mit Strain/Zonen: Teil-Datei überschreibt ihn nicht |
| I25 | Platzhalter-Schläge nie überbrückt, nie in SDNN/Rk |
| I26 | Atemfrequenz nur aus lückenlosen 5-min-Fenstern |
| I27 | Basislinie ohne Band-Nächte alter Rechen-Version, Export-Tage zählen |
| I28 | Strain: Banister-Gewichtung je Geschlecht |
| I29 | Hypnogramm: vier Bahnen, Minuten/Anteile aus demselben Verlauf |
| I30 | Veralteter Tab rechnet und lädt nichts hoch; Rohdaten-Version nur lokal |
| I31 | Ruhezeit nach Zeit: stilles Nickerchen, 9 h ohne Epochen, Nacht → nur die Nacht; Loch < 60 min in der Nacht zählt zur Fensterlänge |
| I32 | Hypnogramm: fehlende Epochen als `g<n>` gespeichert, leer gezeichnet, Achsenende = gespeichertes Aufwachen |
| I33 | Abgleich: Bandtag mit geändertem whoop oder abweichender Band-Brücke wird ab dem frühesten Tag neu abgeleitet |
| I34 | Ruhezeit nur aus gemessener Ruhe (12 stille Epochen im Abstand von 55 min → kein Fenster, keine Schlafdauer); erzwungen ohne Phasen (`wSleepStages3` → null): `keine_phasen`, keine Schlafdauer/Uhrzeiten, Brücke weg, kein Ruhepuls/HRV/Atemfrequenz |
| I35 | Abgleich (`whoopSyncSelfTest`, fetch-Attrappe): Abruf, Upload und `merged`-Antwort — neu abgeleitete Brücken werden gezeichnet und hochgeladen |
| I36 | Dichte 7-h-Nacht + 4/8/12 stille Einzel-Epochen bzw. 4/8 stille Schübe à 12 und 40 Epochen im Abstand von 55 min, dann wach: Fenster ≈ 7 h, Ende = Ende der dichten Nacht (± 3 min), über Winkel (`hdcza`) und Bewegung (`msd`) |
| I37 | Wie 3./4.10. ohne Winkel: ruhiger Nachmittag 14:00–16:30, Nacht dicht 23:30–3:00, danach nur alle 55 min eine Epoche → Fenster 23:30–3:00, nie am Nachmittag |
| I38 | Nacht wie I22 ohne Epochen 0:00–3:00 → `luecke_beginn`, `_slCut.s` = 3:00, kein `bedHour`/`sleepHours`/Brücke/Schlafleistung, Ruhepuls bleibt (≥ 4 h mit 2. Hälfte), Text „Loch von 0:00 bis 3:00“; ohne Epochen 6:00–8:00 → `luecke_ende`, kein `wakeHour`, kein Ruhepuls/HRV/Erholung, „Loch von 6:00 bis 8:00“; Loch 5:00–14:00 mit Daten bis 16:00 → `luecke_ende`, keine Schlafdauer/Aufwachzeit/Brücke, „Loch von 5:00 bis 14:00“; Schlaf, Loch 2:00–3:15, gemessen wach 3:15–3:27, wieder Schlaf → `luecke_*` mit `s0` = 2:00, kein `sleepHours`/`bedHour`/Brücke; Aufwachen 5:00, 3,5 min gemessen wach, Loch bis 14:00 (Daten bis 16:00) → kein Hinweis, dieselben Werte wie ohne spätere Daten; Schlaf bis 2:00 + Loch 70/90 min → `luecke_beginn`, `s0` = 2:00, `s` = Lochende; gespiegelt Loch ab 6:00 70/90 min, danach Ruhe → `luecke_ende`; dieselbe Nacht ohne spätere Daten (Abruf am Morgen) → kein Hinweis; volle Nacht → kein Hinweis |
| I39 | Daten beginnen 11 min vor dem Ruhefenster, gemessene Wachepochen vor dem Einschlafen (wie Sa 3.10. 1:59/2:10/2:29) → kein Hinweis, volle Schlafdauer (≥ 8 h, ± 0,25 h zur vollen Nacht), Bettzeit und Brücke da |
| I40 | Drei Löcher à 55 min im Schlaf (3:00, 5:00, 7:00) → `luecke_mitte`, `_slCut.h` mit 3 Löchern, Text „Loch von 3:00 bis 3:55“, kein `sleepHours`/Brücke/Schlafleistung, Bett- und Aufwachzeit bleiben; Loch in der 2. Hälfte → kein Ruhepuls/HRV/Atemfrequenz/Erholung (`_slPartDrop`); `hn` = 3, `hs` ≈ 3 × 55 min; Loch 2:00–2:50 → `luecke_*`, keine Schlafdauer/Brücke/Schlafleistung, „Loch von 2:00 bis 2:50“; Text mit `hn` = 25 bei 4 gespeicherten Löchern → „weitere 22 Löcher“, Summe aus `hs` |
| I41 | Teilnacht mit HRV 200/Ruhepuls 40 zählt nicht in die Basislinie (n = 4, Median 50/56); Coach-Snapshot: `nacht_unvollstaendig` true, inaktive Teilwerte `null` — auch im Verlauf (Tag mit Schlaf, ohne Mahlzeiten → `nut` null) |

Der Selbsttest sichert `S` beim Start und setzt es am Ende immer zurück (kein 2020-Testtag bleibt stehen); Testtage früherer Läufe (`2020-*`, Band, ohne Mahlzeiten/Training/Journal) werden dabei entfernt (nur lokal gespeichert, kein Upload).

## Tagesstress und Sauna (ab Version 21)

| Wert | Quelle | Funktion | Zeitpunkt/Fenster | Speicherort | fließt in |
|---|---|---|---|---|---|
| Stress im Training | Tagesstress-Abschnitte des Trainings (Code 100+x) | openTrainHr | je Satz (Abschnitt 1 min vor dem Abhaken), je Übung (Mittel über ihren Zeitraum), Kurve auf der Zeitachse der Pulskurve | – (aus whoop.stress) | Trainingswerte; zählt nicht zum Tagesstress |
| Tagesstress 0–3 je 5 min | Puls je 30 s, Bewegung (ENMO, 2- und 10-min-Mittel), RMSSD je 5 min (selten tagsüber) | wDayStress | 0:00 bis letzte Messung (auch wach nach Mitternacht vor dem Einschlafen); nicht bewertet: Schlaf, Nickerchen, Training/Cardio (±5 min), Sauna samt Abklingen, „Nach Belastung" (bis 30 min nach ≥ 10 min Training, solange Puls > Basis + 10). Bewegung (ENMO ≥ 0,05, ≥ 2 min) wird bewertet und markiert (stress.mv); Training/Cardio und „Nach Belastung" werden in der Kurve gezeigt (Codes 100+x bzw. 200+x, gestrichelt im markierten Bereich), zählen aber nicht zum Tageswert; Verdauung wird nicht abgezogen, sondern nach geloggten Mahlzeiten markiert (60/90/120 min je nach kcal, stress.dig) | whoop.stress {avg, lo, mid, hi, act, t0, ser (Codes −1 Bewegung, −2 Sauna, −3 nach Belastung), hb, h0, k1, k2, kSrc, cal, avg7, pk, cm, post, meals, tr} | Dashboard-Kachel „Tagesstress", Detailansicht |
| Zusatzpuls (Additional Heart Rate) | Puls − (ruhiger Wachpuls + k1·log10(1+ENMO₂/0,01) + k2·log10(1+ENMO₁₀/0,01)) | wDayStress | k1/k2 je Person: Median der Vortage (≥ 2), sonst robuste Regression dieses Tages (≥ 300 Epochen), sonst 12/8 | stress.k1, stress.k2 | Stress = 3 × Mittel(Zusatzpuls/(20 % HFR), HRV-Anteil); ohne Schläge 2,7 × Puls-Anteil |
| Ruhiger Wachpuls | 25. Perzentil des ruhigen Wachpulses je Tag (h0) | wDayStress | Basis = Median der h0 der letzten 14 Tage (≥ 3), bei 2 Tagen der niedrigere, sonst Ruhepuls + 20; „vorläufig" bis 5 Tage | stress.hb, stress.h0, stress.cal | Zusatzpuls |
| HRV-Anteil | ln(Tagesbasis / RMSSD) / ln 3, 0..1 | wDayStress, _wRmssdSlot | Tagesbasis = Median der b0 der letzten 14 Tage (≥ 3), sonst 75 % der Nacht-HRV-Basis | stress.base, stress.b0 | Stress |
| Sauna | Puls je 30 s, Bewegungsstärke (ENMO) | wDetectHeat | Gipfel (lokales Max. ±3 min, ≥ Ruhepuls + 30, mind. 85) → Beginn: zurück, solange der Puls 1 min früher niedriger war, bis zum Ausgangsniveau → Ende: Plateau bis Gipfel − 5; Abklingen separat (bis Ausgang + 10, max. 30 min); Gänge ≤ 25 min Pause = eine Sitzung (≥ 5 min) | whoop.heat [{s, e, rounds, peak, pre, min, dec}]; Ja/Nein in dd.heatAns | Stress (ausgenommen), Kachel/Detail (Bereich „Sauna") |

**Keine falschen Lücken (23.12., `stress.sv` = 2):** Jeder 5-min-Abschnitt mit mindestens einem Pulswert bekommt eine Zahl. Bei gemischten Abschnitten gilt die Art mit den meisten Werten; Sauna zeigt den Puls (Code 200+), unruhiger Schlaf zählt als Schlaf. Nur ohne Puls bleibt der Abschnitt leer. Die Kurve (`stressChartSVG`) ist eine durchgehende Linie: Leerstellen bis 20 min werden verbunden, längere sind gepunktet („kein Puls gemessen“). Alte Tage rechnet `_wHealNights0` einmal neu, wenn Rohdaten da sind.

Sauna gegen Cardio (auch ungeloggt) — alle Prüfungen müssen passen: Bewegungsstärke gering (ENMO < 0,06 in ≥ 80 % der Epochen, Median ≤ 0,045; echte Sauna 5.10.: 0,025 trotz Händebewegung, Gehen/Cardio 0,08–0,10); 80 % des Anstiegs frühestens nach 3 min; ≤ 20 % Minuten mit Abfall > 3 bpm im Anstieg; nie mehr als +14 bpm je Minute (echte Gänge: +7/+10); Gipfel ≥ Ausgang + 15 und ≥ Tagesniveau (unteres Fünftel 10–30 min davor) + 18; Beginn höchstens 15 über dem Tagesniveau (nicht mitten in einer Belastung); Verlassen: binnen 5 min ≥ 8 bpm Abfall (Rad bleibt auf dem Plateau), in 2 min < 40; Gang 4–40 min; Anstieg ≥ 40 % der Gangdauer. Folgegänge (≤ 30 min nach einem erkannten) nur gegen ihren Ausgang. Stresstest: 7 Zufallsserien, 560 Saunen mit Händebewegung, 6.160 Fallen: 528 erkannt (verpasst nur extrem steile Kurzgänge), 13 Fehlalarme (0,2 %, nur Standrad mit regungslosen Händen ohne Log — dafür die Ja/Nein-Abfrage), Beginn/Ende 95 % ≤ 1–2,5 min. Echte Sauna 5.10.: 16:40–16:48 und 16:55–17:07 (Selbsttest I43).

Fremd abgeholte Daten: Steht der Lesezeiger des Bandes beim Verbinden > 30 min hinter der letzten von Atlas gelesenen Messung, hat ein anderes Gerät die Zeit dazwischen geholt (whoopBand.lostGaps) — Hinweis im Dashboard.

**Plan-Tests (Selbsttest Abschnitt 10, `_planSelfTest`):** Umsetzung von docs/plan-review.md Abschnitt 8. Nummern wie in den Plänen (HRV T1–T13, Schlaf I42–I55 als „Schlaf I…“, Rhythmus 1–14, VO₂ T1–T20). Abweichungen mit Grund im Testkommentar: HRV T3 (zwei Fehlschläge in Folge werden geschnitten, nicht ersetzt), Schlaf I43 (`luecke_ende` nach I38), Schlaf I48 (bekannte Lücke bis zur Messung an echten Nächten).

## Geprüfte Quellen (23.12.2026)

Jede Quelle wurde in PubMed, PMC oder bei der EFSA nachgeschlagen. Nicht aufgeführte Quellen sind noch offen.

| Thema | Quelle | Folge in Atlas |
|---|---|---|
| Schritte (Pace of Aging) | Paluch 2022, PubMed 35247352: Mediane 3553/5801/7842/10901, HR 1/0,60/0,55/0,47 | Stützpunkte korrigiert (vorher 3500/7000/9000/10900) |
| Intensive Minuten | Lee 2022, 35876019: 150–299 min 21–23 % weniger Sterblichkeit | HR 0,78 statt 0,71 |
| Koffein | Gardiner 2023, 36870101: 107 mg ≥ 8,8 h, 217,5 mg ≥ 13,2 h vor dem Schlaf; kein Beleg für 90–120 min Warten (PMC10930107) | „Koffein ab jetzt“ entfernt, Stopp-Text neu |
| Raumtemperatur | 37474050 (ältere Menschen, 20–25 °C) | „18°“ gestrichen, Beleg moderat |
| Sauna | Laukkanen 2015, 25705824: 4–7×/Woche, > 19 min | Text ~80 °C |
| Kälte, Atmung | Cain 2025, 39879231; Balban 2023, 36630953 | Kälte abgeschwächt, zyklisches Seufzen genannt |
| Pausen im Krafttraining | Singer 2024, 39205815: > 60 s kleiner Vorteil, > 90 s keiner sicher | Kommentar in `restRec`, Werte unverändert |
| Alkohol und Erholung | Pietilä 2018, 29549064 | falscher Link ersetzt |
| Oxalat, Innereien, Emulgator, Soja | 15826055, 35321287, 34774538, 33383165 | vier falsche Links ersetzt |
| Obergrenzen | EFSA: B6 12 mg, Mg (Supplement) 250 mg, Zink 25 mg, Selen 255 µg, Kupfer 5 mg | Dosen in `MICROS`, `SUPP_KB` darunter |
| Vitamin D, K2 | 42451097, 38828931; AVADEC 35465686 | kein Testosteron-Effekt, kein Gefäßschutz |
| Bor, Nattokinase, NMN, Glutamin | 7889885, 33843667, 39531138, 29784526: ohne Effekt | Beleg schwach |
| Kollagen | Bischof 2024, 39060741; Haut 40324552 | Beleg moderat, Haut gestrichen |
| Alpha-GPC, Omega-3 | 34817582 (Schlaganfall), 34612056 (Vorhofflimmern) | Warnhinweise |
| Taurin, Ashwagandha, Tongkat, Melatonin | 40472098, 42199854, 36013514, 38888087 | Texte korrigiert |
| NAC, Spermidin, DIM, Maca | 28102488, 35616942, 36111381, 20691074 | Beleg herabgestuft |
| Inositol, Glucosamin, Astaxanthin | 38163998, 29980200, 34578794 | Texte korrigiert |
| Schlafphasen und Alter | Boulos 2019, 31006560: Anteile N2, N3, REM kaum altersabhängig | `SLREF` unverändert, Prozentwerte noch offen |
