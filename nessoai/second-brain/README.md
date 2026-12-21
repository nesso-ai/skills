# Second Brain

Zentrale Skills für das Second Brain: Tagesrhythmus anstoßen, den Wissensbestand prüfen und Notizen formieren. Die Skills arbeiten über den Obsidian MCP-Connector direkt im Vault — Voraussetzung ist der verbundene Connector in Lumo Desktop. Diese Datei ist das README der Skill-Sammlung: Sie dokumentiert Zweck, Auslöser und Grenzen; offiziell wird ein Skill durch seinen Bau und den Import in Lumo, nicht durch diesen Eintrag. **Such-Standard:** Alle Skills mit Suchanteil folgen dem verbindlichen Such-Standard aus AGENTS.md Abschnitt 4.1 — Abweichungen sind in der jeweiligen SKILL.md deklariert und begründet.

## Skills

- **/daily-routine**: Legt das Daily des Tages für den aktuellen User-Slot an oder aktualisiert es. 11 deterministische Schritte, Slot-Mapping über Config, Archiv-Kriterien und Doomloop-Guards inklusive. Use für „Daily starten“, „heutiges Daily anlegen“.
- **/note-validator**: Read-only Prüfer der Knowledgebase, scannt flächig auf Duplikat-Verdacht, Frontmatter-Abweichungen, Atomaritätsverstöße, Schichten-Verstöße, Verzeichnis-Strukturen und Verlinkungslücken, schreibt persistente Findings in den State-Ordner und eine verlinkte Checkliste nach 40 Reports. Use für „Knowledgebase prüfen“, „Validator-Lauf“.
- **/note-shaper**: Worker-Skill, der Notizen in Form bringt, verarbeitet Inbox-Elemente, arbeitet Validator-Findings ab und formt Einzelnoten um durch Tiefenprüfung, zweistufige Duplikatrecherche, Zerlegung, Merge und Carve-out. Use für „Notiz formieren“, „Inbox abarbeiten“, „Findings abarbeiten“.
