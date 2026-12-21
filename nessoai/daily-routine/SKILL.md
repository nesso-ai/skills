---
name: daily-routine
description: >-
  Startet das persönliche Daily des angemeldeten Users, verarbeitet das letzte vorhandene Vortages-Daily mit Archivierung oder To-do-Übertrag, stellt das heutige Daily bereit und meldet, wenn die persönliche Inbox den Schwellenwert überschreitet. Deterministischer Tagesablauf mit maximal zwei Interaktionen. Auslöser sind Daily starten, Tagesroutine und Neues Daily.
version: 1.9.0
---

# SKILL

Dieser Skill führt die tägliche Routine des angemeldeten Users aus: Er stellt sicher, dass ein Daily für den heutigen Tag existiert, verarbeitet das letzte vorhandene Vortages-Daily (Archivierung oder To-Do-Übertrag), überträgt offene Aufgaben und meldet am Tagesanfang, wenn die persönliche Inbox des Users mehr als 10 Elemente enthält (Hinweis auf den note-shaper gemäß dem Formations-Workflow der AGENTS.md, Abschnitt 5). Dabei arbeitet er deterministisch und interagiert minimal mit dem User — er mutiert ausschließlich das eigene Daily des angemeldeten Slots und das Archiv.

**Freigabe-Schichtung:** Mutierende Aktionen (`create_vault_file`, `patch_vault_file`, `rename_vault_file`) werden vor Ausführung angekündigt (Ankündigungs-Disziplin, AGENTS.md Abschnitt 4) — dafür ruft der Skill keine zusätzliche Bestätigung auf. Rückfragen (ask_user_questions) sind ausschließlich für genuine inhaltliche Weichenstellungen reserviert: die Archivierungsfrage (Schritte 7 und 10) und die Übertragsfrage (Schritt 8). Eine Ablehnung — ob auf die Ankündigung oder die Rückfrage — ist eine Grenze, kein Fehler: Der Skill wiederholt dieselbe Aktion nicht, sondern wählt einen sicheren Alternativweg (AGENTS.md Abschnitt 4).

## Steps

1. **User ermitteln:** Lies `99 System/Config/user.txt` via `get_vault_file` und mappe den Namen über die Slot-Regel der AGENTS.md auf Inbox- und Daily-Pfad des eigenen User-Slots: User N → `0(N-1) Inbox` / `1(N-1) Daily`.
2. **Heutiges Datum bestimmen:** Verwende das aktuelle Datum als `{{today}}` im Format `YYYY-MM-DD`. `{{today}}` ist die einzige Datumsvariable des Skills.
3. **Letztes Vortags-Daily ermitteln:** Nutze `list_vault_files`, um alle Dateien im eigenen Daily-Ordner aufzulisten, und wähle die Datei mit dem größten Datum kleiner `{{today}}` als `{{prev_daily}}` — so werden auch Montage sauber verarbeitet, weil das Wochenend-Daily nicht strikt dem Kalendergestern entsprechen muss. Existiert kein solches Daily (frischer Slot oder erster Tag), bleibt `{{prev_daily}}` leer, und der Skill springt direkt zum Anlegen des heutigen Dailies.
4. **Inbox-Schwellenwert prüfen:** Nutze `list_vault_files`, um die Elemente der persönlichen Inbox des eigenen User-Slots zu zählen. Enthält sie mehr als 10 Elemente, meldet der Skill im Abschlussbericht (Schritt 11) einen Hinweis auf die Abarbeitung durch den note-shaper — ausdrücklich nur als Hinweis, keine automatische Verarbeitung. Der Formations-Workflow selbst ist nicht Teil dieses Skills (siehe `## Komposition`).
5. **Offene To-Dos prüfen:** Lies `{{prev_daily}}.md` via `get_vault_file` und zähle die offenen Checkboxen (`- [ ]`). Existiert kein Vortages-Daily, entfällt dieser Schritt (Zählung = 0).
6. **Heutiges Daily sicherstellen:** Prüfe via `search_files_by_name` bzw. `list_vault_files`, ob `{{today}}.md` im eigenen Daily-Ordner existiert. Existiert es bereits, lies es via `get_vault_file` und prüfe deterministisch: (a) H1-Header vorhanden und entspricht dem Datum, (b) kein YAML-Frontmatter-Block am Dateianfang, (c) die Template-Sektionen (`## ✅ Aufgaben & To-Dos`, `## 🧪 Entwürfe in Entwicklung`, `## 🔗 Verknüpfungen`, `## 📝 Notizen & Verlauf`) in dieser Reihenfolge intakt. Die Navigationszeile zum Vortag ist ausdrücklich kein Prüfkriterium — sie ist Skill-Konstruktion, kein Template-Bestandteil; bestehende Zeilen aus früheren Läufen werden weder geprüft noch angefasst. Bei einer Abweichung bricht der Skill nicht ab, sondern meldet die Abweichung dem User und setzt mit dem vorhandenen Daily fort. Existiert das Daily nicht, schreibe es mit `create_vault_file` nach dem Template aus dem Abschnitt `## Template (Daily)` dieser Datei (das Template trägt ausschließlich `{{today}}` als Platzhalter) und fülle `{{today}}`. Existiert ein `{{prev_daily}}`, baue die Navigationszeile „← Vortag: `[[1X Daily/{{prev_daily}}|{{prev_daily}}]]`" — mit dem Daily-Ordner des eigenen User-Slots, ordnerqualifiziert gegen Namenskollisionen zwischen den Slots, im gleichen Format wie der Übertrag-Link aus Schritt 9 — in dieselbe `create_vault_file`-Operation im Abschnitt 🔗 Verknüpfungen ein. Die Zeile steht bewusst nicht im Template: Der Skill setzt sie ausschließlich im Regelfall und ausschließlich ordnerqualifiziert; ohne Vortages-Daily entfällt sie ersatzlos. Das Anlegen des heutigen Dailies wird vor der Ausführung angekündigt (Ankündigungs-Disziplin) — keine gesonderte Rückfrage nötig.
7. **Vortages-Daily ohne offene To-Dos:** Sind keine offenen Checkboxen vorhanden (oder existiert gar kein Vortages-Daily), prüfe zuerst via `search_files_by_name`, dass im `60 Archive` noch keine Datei `{{prev_daily}}.md` existiert (Kollisionsprüfung vor der Weichenstellung). Bestätigt die Kollisionsprüfung eine existierende Archiv-Datei, bricht der Skill die Verschiebung mit klarer Meldung ab und belässt das Daily im Daily-Ordner — keine Umbenennung, keine Umgehung. Ist der Archiv-Pfad frei, stelle dem User per Rückfrage (ask_user_questions) die Frage, ob das Daily `{{prev_daily}}` jetzt nach `60 Archive/` verschoben (archiviert) werden soll — mit klaren Optionen („Ja, archivieren" / „Nein, behalten"). Nach Freigabe verschiebe das Daily per `rename_vault_file` mit Backlink-Erhalt nach `60 Archive/`. Bei Ablehnung bleibt das Daily im Daily-Ordner liegen, ohne dass derselbe Call wiederholt wird.
8. **Vortages-Daily mit offenen To-Dos:** Sind offene Checkboxen vorhanden, frage per Rückfrage (ask_user_questions) mit Optionen („Ja, übernehmen" / „Nein, im Daily lassen"), ob die offenen To-Dos ins heutige Daily übernommen werden sollen. Bei Ablehnung bleibt alles unverändert, und der Skill endet mit dem Abschlussbericht.
9. **To-Dos übertragen:** Bei Zustimmung extrahiere die offenen Checkboxen aus `{{prev_daily}}` und füge sie via `patch_vault_file` ins heutige Daily unter `## ✅ Aufgaben & To-Dos` unterhalb des Übertrag-Markers ein. Im Vortages-Daily setze jede übertragene Checkbox deterministisch auf `- [x]` mit dem Zusatz `→ übertragen nach [[1X Daily/{{today}}|{{today}}]]` (mit dem Daily-Ordner des eigenen User-Slots) — so bleibt das Tasks-Dashboard sauber, weil übertragene To-Dos dort nicht doppelt erscheinen.
10. **Abschlussprüfung des Vortages-Dailies:** Nach erfolgreichem Übertrag und Abhaken ist `{{prev_daily}}` formal erledigt, da keine offenen Checkboxen mehr übrig sind. Stelle deshalb dieselbe Prozedur wie in Schritt 7 bereit: Kollisionsprüfung via `search_files_by_name` zuerst, bei Kollision Abbruch mit Meldung, sonst Archivierungs-Frage per Rückfrage (ask_user_questions) („Ja, archivieren" / „Nein, behalten"), bei Freigabe Verschiebung per `rename_vault_file` nach `60 Archive/` — und lasse das Daily bei Ablehnung unangetastet liegen.
11. **Abschluss melden:** Fasse das Ergebnis zusammen (heutiges Daily gestartet oder verifiziert, Vortages-Daily archiviert, offene To-Dos übertragen oder nichts zu tun) und schließe — falls der Inbox-Schwellenwert aus Schritt 4 überschritten wurde — mit dem Hinweis ab, dass die Inbox mehr als 10 Elemente enthält und über den note-shaper abgearbeitet werden kann.

## Komposition

- **Nicht zuständig für die Inbox-Abarbeitung:** Die Verarbeitung der Inbox-Elemente (Sichtung, Zerlegungsprüfung, Klassifikation, Merge/Neuanlage/Parken/Verwerfen) folgt dem Formations-Workflow der AGENTS.md und ist vollständig Sache des `note-shaper`. Dieser Skill meldet ausschließlich den Schwellwert, er verarbeitet nichts.
- **Nicht zuständig für Bestandsprüfung und Notizen-Pflege:** Die flächige Prüfung der Knowledgebase gehört zum `note-validator`, das Formieren und der Feinschliff bestehender Notizen zum `note-shaper` — beides fremde Use Cases. Dieser Skill lädt keinen weiteren Skill nach (Kettentiefe 0).

## Template (Daily)

Das Daily wird nach folgendem Template gebaut. Der Platzhalter `{{today}}` wird beim Anlegen durch das aktuelle Datum ersetzt — das Template selbst ist unveränderliches Asset des Skills:

````markdown
# {{today}}

## ✅ Aufgaben & To-Dos

_Übertragene offene To-Dos vom Vortag:_

## 🧪 Entwürfe in Entwicklung

*Aktuelle Drafts aus der Knowledgebase — Live-Abfrage, Stand beim Öffnen:*

```dataview
LIST FROM "50 Knowledgebase" WHERE status = "draft" SORT modified DESC LIMIT 20
```

## 🔗 Verknüpfungen

*Notizen aus der Knowledgebase, die heute bearbeitet, erstellt oder aus diesem Daily formiert wurden:*

## 📝 Notizen & Verlauf

*Gedanken, Links, Code-Schnipsel, Meeting-Notes — alles, was im Laufe des Tages anfällt. Einfach am Ende anfügen:*
````

## Constraints

- **Freigabe-Schichtung:** Mutationen (`create_vault_file`, `patch_vault_file`, `rename_vault_file`) werden vor Ausführung angekündigt (Ankündigungs-Disziplin, AGENTS.md Abschnitt 4). Rückfragen (ask_user_questions) ausschließlich für die echten Weichenstellungen: Archivierung (Schritte 7 und 10) und To-Do-Übertrag (Schritt 8). Keine doppelten Freigaben — eine Rückfrage, die nur eine Routine-Mutation zusätzlich bestätigt, unterbleibt (Rückfrage-Diät gemäß AGENTS.md Abschnitt 4).
- Ablehnung = Grenze: Egal ob Ankündigung oder Rückfrage — abgelehnte Aktionen werden nie identisch wiederholt, sondern über einen sicheren Alternativweg gelöst (AGENTS.md Abschnitt 4).
- Der Skill arbeitet ausschließlich im Daily-Ordner des eigenen User-Slots (via Mapping) und im 60 Archive; fremde Daily-Ordner und fremde Inboxen werden nie angefasst.
- 60 Archive ist Write-Once: ausschließlich lesen; die einzige erlaubte Mutation ist das `rename_vault_file` mit Backlink-Erhalt nach Kollisionsprüfung vor der Archivierungs-Frage (AGENTS.md Abschnitt 4, Ausnahme daily-routine). Bei Archiv-Kollision Abbruch mit Meldung statt Umbenennung.
- Kein Frontmatter in Dailies: Das Daily wird ohne YAML-Frontmatter nach dem Template erstellt.
- Keine Archivierung ohne Rückfrage: Erst nach Freigabe der Archivierungsfrage wird das Vortages-Daily verschoben — in beiden Zweigen (Schritte 7 und 10).
- Inbox-Meldung ohne Verarbeitung: Der Skill zählt und meldet lediglich den Schwellwert (mehr als 10 Elemente) als Hinweis auf den note-shaper — er startet niemals selbst eine Formierung oder sonstige Verarbeitung der Inbox-Elemente.
- Übertragene To-Dos werden im Vortages-Daily deterministisch auf `- [x]` mit Übertrag-Wikilink gesetzt; es gibt keine freie Wahl zwischen Alternativmarkierungen.
- **Platzhalter-Strenge:** Skill-Variablen sind ausschließlich `{{today}}` und `{{prev_daily}}`. Das Template trägt nur `{{today}}` als Platzhalter; die Navigationszeile zum Vortag wird nicht im Template vorgehalten, sondern vom Skill ausschließlich bei existierendem Vortages-Daily in derselben `create_vault_file`-Operation ordnerqualifiziert konstruiert (`[[1X Daily/{{prev_daily}}|{{prev_daily}}]]` mit dem Daily-Ordner des eigenen User-Slots, im Format des Übertrag-Links aus Schritt 9). Nackte Daily-Wikilinks ohne Ordnerqualifikation sind im Multi-Slot-Betrieb mehrdeutig — der Dateiname `YYYY-MM-DD` existiert je belegtem Slot — und werden vom Skill nie gesetzt. Bestehende Navigationszeilen aus früheren Läufen werden nicht nachträglich qualifiziert; der Skill schreibt nur eigene Neuanlagen.
- Duplikat-Prüfung vor jedem Schreiben (AGENTS.md Abschnitt 4). Bei Treffer Rückfrage, nie überschreiben.
- **Temp-Losigkeit:** Der Skill legt keine Zwischenstände in `99 System/Temp` an und benötigt deshalb kein `delete_vault_file` — das Prinzip „Temp ist kein zweites Archiv" wird hier durch Vermeidung statt Aufräumen erfüllt (AGENTS.md Abschnitt 4).
- Doomloop-Guard (AGENTS.md Abschnitt 4): Schlägt dieselbe Operation mehr als zweimal fehl, stoppt der Skill und fragt den User.
- Keine Annahmen über reale Personennamen: Stets über `user.txt` + Slot-Mapping arbeiten.
