# UI-Umbau (Wunsch vom 22.11.2026)

Regel: nach jedem Schritt prüfen (Selbsttest, Seiten-Durchlauf, Screenshot iPhone-Breite), Logik und Verknüpfungen im Code gegenlesen, dann committen.

## 1 · Navigation
- Unten: Atlas | Stack & Gesundheit | Heute (Mitte) | Essen | Strength.
- Einstellungen: Zahnrad oben rechts neben „‹ Heute ›“.
- Begrüßung: Guten Morgen (bis 12) / Tag (bis 18) / Abend. Vorhanden, wird beim Öffnen neu gesetzt.
- Stack und Gesundheit raus aus dem Coach, eigener Tab mit Unter-Tabs „Herz“, „Stack“, „Labor“.

## 2 · Einstellungen (STE, kurz, iPhone-Breite)
- Profil: Gewicht, Größe, Geburtstag, Aktivitätslevel. Dazu eine Empfehlung aus den Schritten der letzten 14 Tage.
- Körperfett: gemessen (Waage) oder Schätzung, sichtbar markiert.
- Ziel: Kalorienbedarf plus Ziel, wie bisher.
- Training: Gym-Varianten (GER, West, BRU …) aus dem Trainings-Tracker. Dieselbe Liste in beiden Orten: Ändern an einer Stelle ändert die andere. Vorlagen und Plan bleiben.
- Labor bleibt.
- Verlauf: neue Seite (Schritt 3).
- Verbindungen: Cloud-Sync oben, dann WHOOP-Band, WHOOP-Verlauf, Withings, Apple Health, Health Report. Ganz unten Developer-Test und „Atlas AI testen“.

## 3 · Verlauf neu
- Gruppen je Score: Schlaf, Erholung, Atlas Overall. Darunter jeweils die Werte, die einfließen. Klare Trennlinien.
- Jede Grafik passt zum Wert: Einheit, Achsen, Skala (z. B. 0–100 %, bpm, ms, h, kcal), Zielbereich, Zeitraum 7/30/90 Tage.

## 4 · Herzseite
- Quelle (sourcetms OpenVitals) erneut lesen. Aufbau und Fazit-Logik ableiten.
- Herz-Grafik sauber neu: klare Linien, ruhiger Schlag im echten Takt, kein Flackern.
- Verknüpfungen: Herz-Werte mit Stack (z. B. Blutdruck/Hämatokrit unter Testosteron) und Labor.

## 5 · Gegenprüfung
- Jede Änderung im Code gegenlesen: Verknüpfungen, Daten, Logik. Kritikpunkte verbessern.

## Stand 22.11.
- 1 Navigation: erledigt.
- 2 Einstellungen: erledigt (Aktivitaets-Empfehlung, Waagen-Koerperfett, Gym-Liste synchron, Verbindungen-Reihenfolge).
- 3 Verlauf: erledigt (6 Abschnitte, 26 Grafiken).
- 4 Herzseite: erledigt (3D-Drahtgitter-Herz, 4 Kacheln mit Normalwert, eine Tab-Reihe, Karte Herz & Stack).
- 5 Gegenpruefung: Selbsttest 295/295, alle Seiten und Tabs ohne Fehler, node --check, Screenshots iPhone-Breite.

# Runde 2 (Wunsch vom 22.11. abends)
Erledigt: Stack-Wochendosis nach Kalenderwochen (vorher 350 statt 150), Kontrollplan ausgeblendet, Archiv entfernt.
Offen, in dieser Reihenfolge:
1. Stress wie WHOOP: ERLEDIGT 22.11. Recherche: Skala 0–3, Puls+HRV gegen 14-Tage-Basis, gemessen in Ruhephasen, Sport ueber Bewegung abgetrennt (WHOOP-Seiten hinter Login, Zonen-Farben nicht offiziell belegt). Umgesetzt: eine Linienfarbe, keine Striche, 0–24 Uhr, Zonen als ruhige Baender, neutrale Helligkeits-Skala statt Ampel. Training/Bewegung grau. OFFEN: Detailansicht pruefen.
2. Dashboard: ERLEDIGT (SpO2 und Hauttemperatur immer sichtbar mit MG, Blutdruck-Erinnerung).
3. Herzseite: ERLEDIGT (Einschaetzung SpO2/Haut/Krankheit/EKG, Herz & Stack mit allen Pflichtwerten aufklappbar, Blutdruck-Sprung). War: Einschaetzungen statt nur Werte (Tagesfazit, SpO2-Aussage, Hauttemperatur + Krankheitserkennung, EKG-Ergebnis), Blutdruck eintragen direkt darunter + taegliche Erinnerung, "Herz & Stack" aufklappbar mit ALLEN Pflichtwerten aus den Guides.
4. Herz-Grafik: ERLEDIGT (Ring entfernt, dichteres Gitter).
5. Heute-Tab: ERLEDIGT (Tag auf einen Blick: Schritte gegen Zielband, Strain mit WHOOP-Einstufung, Pulszonen, Stress; Dopplungen entfernt).
6. Labor-Seite: ERLEDIGT (Ueberblick, Umschaltung Blut/Vitamine/Methylierung, einheitliche Zeilen mit Lage im Zielbereich; Detector 0 Funde).
7. Aerztlicher Report: ERLEDIGT (Einstellungen + Verbindungen, HTML ueber Teilen-Menue).
Grenzen: EKG braucht Finger am Band (kein Automatik-EKG moeglich), Blutdruck liefert das Band nicht.

8. Withings: ERLEDIGT 22.11. Abholen beim Oeffnen (>5 min), jede Minute bei offener App, Zeitstempel alle 30 s.

# Gestaltung seit Build 114 (23.12.2026)
- Grau auf dunklerem Grau, eine Akzentfarbe für Daten, Türkis nur für Cardio, Grün/Gelb/Rot nur für Status.
- Jeder Wert ist eine lange, dünne Zeile: Name links, Zahl rechts, Balken darunter. Nie zwei Spalten für Wertelisten. Einzige Ausnahme: Kalorien, Protein, Belastung stehen auf der Startseite nebeneinander.
- Startseite: Ringe, Heute, Stress (Grafik immer offen), Energiekurve (zu, Tippen öffnet), Erholung, Schlaf (Grafik immer offen), dann ein Abstand und der Rest ohne Überschriften. Die Scores für Ernährung, Training und Basics sowie Krafttraining und Cardio stehen nicht auf der Startseite. Pace of Aging steht dort groß mit Bio-Alter.
- Das Menü unten hat immer fünf Knöpfe und dieselbe Breite. Das Diktat ist eine Zeile unter Foto, Barcode, Suchen.
- Vier Knopfarten: Hauptknopf, Nebenknopf, Zeilenknopf, Symbolknopf. Fünf Textarten: Einordnung, Hinweis, Berechnung, Daten, Verbessern.
- Das Leuchten der Score-Bögen wächst mit dem Wert.
- Kein Tagebuch. Labor gehört zur Gesundheitsseite. Login beim ersten Öffnen: fertig (Build 116).

# Konto (Build 116, 23.12.2026)
- Ohne Anmeldung zeigt die App nur den Login. Angemeldete Geräte bleiben angemeldet.
- `atlas_owner` nennt das Konto, dem die Daten auf dem Gerät gehören. Ein Tab mit einem anderen Konto schreibt und lädt nichts.
- Abmelden: erst hochladen, dann alles Lokale in die Ablage je Konto (IndexedDB `atlas_konten`), dann leeren. Rohdaten des Bandes: eigene Datenbank je Konto (`atlas_epdb`).
- Anmelden holt zuerst den Stand vom Konto. Erst danach ändert sich etwas auf dem Gerät. Daten ohne Konto: Die App fragt, ob sie übernommen werden.
- Worker: `/auth/password` (nur mit Anmeldung), `/auth/logout`. Der Link `#pair=` ist entfernt.
- E-Mail ändern (Build 119): `/auth/email` zieht Stand, Waage und Rechte auf die neue E-Mail um. Der alte Stand bleibt als Sicherheit liegen.
- Neues Konto: drei Schritte (Über dich, Dein Ziel, Dein Band). `S.obStep` merkt sich den offenen Schritt. Unter 18 oder unter BMI 18,5 bietet der Start kein Abnehmen an.

# Coach und Basics (Build 121, 23.12.2026)
- `aktueller_stand` im Coach-Snapshot nennt jeden der letzten 14 Tage, auch ohne Training, dazu letztes Training, letzte Nacht, letztes Essen mit Abstand in Tagen.
- Vom Chat-Verlauf gehen nur die letzten 12 Stunden an das Modell. Ältere Antworten machten den Coach veraltet.
- Basics (Build 122): alle Gewohnheiten stehen immer da, feste Reihenfolge nach Gewicht, alle abhakbar. Alle zählen im Prozent mit ihrem Gewicht (`hpParts`), Cardio anteilig. Kein Hinzufügen, kein Verschieben.

# Herzseite (Build 122, 23.12.2026)

- Reihenfolge: Fazit, Puls heute, Werte und Ziele, Rhythmus mit EKG, Blutdruck, Atlas fragen. Keine Alterung (steht auf der Startseite), keine Erholungskarte (steht unter Erholung).
- Werte und Ziele: eine Zeile je Wert mit dem Ziel darunter. Kein Zielbild mit „Jetzt, Nächster Schritt, Optimum“.
- Rhythmus im Schlaf und EKG: je eine Zeile mit Ergebnis und „n in Folge“. Einzelheiten nur nach dem Tippen. Keine Stundengrafik: Das Band liest einzelne Schläge nur in ruhigen Minuten, Lücken sind normal. Urteil ab 2 h.
- Keine Prozentzahl für Messfehler. Unsichere Messungen heißen „Diese Messung ist unsicher.“
- Ein auffälliges EKG bleibt im Fazit, bis es als ärztlich abgeklärt markiert ist, auch wenn spätere EKGs regelmäßig sind.
