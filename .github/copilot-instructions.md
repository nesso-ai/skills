# Copilot-Anweisungen

Dieses Repository ist das zentrale Verzeichnis für Agent Skills.

## Deployment-Grenze

- `skills/` enthält ausschließlich freigegebene, produktiv einsetzbare Skills.
- Alles außerhalb von `skills/` ist Arbeitsmaterial oder externe Quelle.
- Bearbeite Arbeitsmaterial nicht direkt im Ordner `skills/`.
- Ein geänderter Skill wird erst über den Publish-Mechanismus in `skills/`
  freigegeben.
- Kopiere oder lösche keinen Skill manuell in `skills/`.

## Arbeitsstruktur

- Jeder direkte Arbeitsordner enthält eine `package.json`.
- `config.sources` dokumentiert optional die externe Herkunft.
- Fehlt ein konfigurierter lokaler Skill, wird er aus `config.sources` per HTTP
  anhand seines Frontmatter-Namens bezogen.
- `publishConfig.skills` ist die einzige Freigabeliste eines Arbeitsordners.
- Ein Eintrag in `publishConfig.skills` ist ein Pfad relativ zum jeweiligen
  Arbeitsordner.
- Verwende in `publishConfig.skills` nur bewusst freizugebende Skills.

## Skill-Format

- Jeder Skill besitzt eine `SKILL.md` im Wurzelverzeichnis.
- `SKILL.md` beginnt mit YAML-Frontmatter.
- `name` und `description` sind Pflichtfelder.
- `name` verwendet ausschließlich Kleinbuchstaben, Ziffern und Bindestriche.
- Hilfsdateien bleiben im jeweiligen Skill-Ordner und werden gemeinsam
  veröffentlicht.

## Freigabe

Prüfe Änderungen zuerst:

```powershell
.\tools\Publish-Skill.ps1 -DryRun
```

Veröffentliche alle konfigurierten Skills:

```powershell
.\tools\Publish-Skill.ps1
```

Veröffentliche nur einen Arbeitsordner:

```powershell
.\tools\Publish-Skill.ps1 -Package nessoai
```

Verwende `-Force` nur, wenn eine bestehende Freigabe absichtlich aktualisiert
werden soll. Das Skript validiert vor dem Kopieren alle betroffenen Manifeste
und Skills.

Externe Skills aus den in `config.sources` angegebenen Git-Quellen werden
mit `.\tools\List-ExternalSkills.ps1` aufgelistet. Dieses Skript liest die
`SKILL.md`-Pfade per HTTP und checkt Remote-Repositories nicht aus. Die
einzelnen Frontmatter-Beschreibungen werden mit `-Name` gesucht und geladen.

Externe Skills werden mit
`.\tools\Import-ExternalSkill.ps1 -Package <paket> -Name <skill>` als
Bearbeitungsvorlage importiert. Der Import nimmt den Skill nicht automatisch
in `publishConfig.skills` auf; bestehende lokale Bearbeitung wird nur mit
`-Force` ersetzt.
