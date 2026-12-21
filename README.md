# Agent Skills

Zentrales Verzeichnis für freigegebene Agent Skills.

## Repository-Struktur

- `skills/`: ausschließlich freigegebene und produktiv einsetzbare Skills. Jeder
  direkte Unterordner ist ein eigenständiger Skill mit einer `SKILL.md`.
- Alle anderen Ordner enthalten Arbeitsmaterial, Quellen oder noch nicht
  freigegebene Bearbeitungen. Jeder dieser Arbeitsordner enthält eine
  `package.json`.
- `config.sources` darf optional GitHub-Quellen für externe Skills konfigurieren.
- `publishConfig.skills` ist die einzige Freigabeliste. Nur dort eingetragene
  Unterordner werden nach `skills/` kopiert.

## Skill freigeben

Die gewünschten Skills werden in der `package.json` des Arbeitsordners
eingetragen:

```json
{
  "name": "nessoai",
  "version": "1.0.0",
  "private": true,
  "publishConfig": {
    "skills": [
      "daily-routine",
      "note-shaper"
    ]
  }
}
```

Danach werden alle direkt im Repository liegenden Pakete ausgewertet und ihre
konfigurierten Skills gespiegelt:

```powershell
.\tools\Publish-Skill.ps1
```

Alternativ wird nur ein bestimmter Arbeitsordner ausgewertet:

```powershell
.\tools\Publish-Skill.ps1 -Package nessoai
```

Als Paketargument sind auch mehrere Ordner oder Pfade zu `package.json`
zulässig. Die Werte in `publishConfig.skills` sind Pfade relativ zum jeweiligen
Paketordner. Der Zielordner wird aus dem `name`-Feld des YAML-Frontmatters
gelesen.

Ist ein in `publishConfig.skills` eingetragener Skill lokal nicht vorhanden,
wird er anhand seines Frontmatter-Namens aus den in `config.sources`
konfigurierten GitHub-Repositories per HTTP bezogen. Das gesamte
Skill-Verzeichnis wird für die Freigabe temporär geladen; ein Checkout des
Repositories findet nicht statt.

Vor der Freigabe werden Änderungen mit `-DryRun` geprüft. Bestehende
Freigaben werden bei jedem erfolgreichen Publish als vollständiger Satz
ersetzt. Das Zielverzeichnis wird dabei nicht vorzeitig geleert: Zuerst wird
der neue Stand in einem Staging-Verzeichnis aufgebaut und erst danach atomar
als `skills/` übernommen. Fehler lassen den bisherigen Stand unangetastet:

```powershell
.\tools\Publish-Skill.ps1 -Package nessoai -DryRun
.\tools\Publish-Skill.ps1
```

`-Force` bleibt aus Kompatibilitätsgründen akzeptiert, ist für den vollständigen
Deploy aber nicht mehr erforderlich.

Das Skript validiert sämtliche Manifeste und Skills vor dem Kopieren, lehnt
Pfade außerhalb ihres Paketordners sowie symbolische Verknüpfungen ab und
spiegelt den gesamten Quellordner. Dadurch werden bei einer Ersetzung auch
entfernte Hilfsdateien aus der freigegebenen Version entfernt.

## Externe Skills auflisten

Arbeitsordner mit `config.sources` kennzeichnen externe Skill-Quellen. Der
folgende Befehl liest diese Git-Quellen per HTTP direkt aus und listet alle
dort vorhandenen `SKILL.md`-Pfade auf. Weder werden Remote-Repositories
ausgecheckt noch lokale Arbeitsordner ausgewertet:

```powershell
.\tools\List-ExternalSkills.ps1
```

Mit `-Name` wird genau ein Skill anhand seines im Frontmatter deklarierten
Namens gesucht. Dadurch werden die einzelnen `SKILL.md` geladen und Name,
vollständige Raw-URL sowie Description angezeigt:

```powershell
.\tools\List-ExternalSkills.ps1 -Package openai -Name yeet
```

Die Ausgabe kann wie bei der Freigabe auf bestimmte Pakete begrenzt werden:

```powershell
.\tools\List-ExternalSkills.ps1 -Package anthropics,openai
```

## Externen Skill als Vorlage importieren

Ein externer Skill kann für lokale Bearbeitung per HTTP vollständig in den
Arbeitsordner geladen werden:

```powershell
.\tools\Import-ExternalSkill.ps1 -Package openai -Name yeet
```

Das Skript speichert den Skill standardmäßig als `openai/yeet/`, ohne ihn in
`publishConfig.skills` aufzunehmen. Bestehende lokale Bearbeitungen werden
geschützt; eine absichtliche Ersetzung benötigt `-Force`. Alternativ kann mit
`-Destination` ein anderer Arbeitsordner gewählt werden:

```powershell
.\tools\Import-ExternalSkill.ps1 -Package anthropics -Name pdf -Destination nessoai
```

Erst nach Prüfung und Anpassung sollte der importierte Skill manuell in
`publishConfig.skills` eingetragen und anschließend veröffentlicht werden.
