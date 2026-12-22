# Checkliste: Signaturschlüssel und Veröffentlichung

Persönliche Schritte des Projektverantwortlichen. Hintergründe und Regeln stehen in
[DISTRIBUTION.md](../DISTRIBUTION.md#signed-updates). Alle Befehle laufen im Projektordner, in einem eigenen
Terminalfenster.

Private Schlüssel und Kennwörter nie in einen Chat, eine Datei oder ein Bildschirmfoto übernehmen. Der öffentliche
Schlüssel ist unkritisch.

## Einmalig: Schlüssel erzeugen und sichern

1. [ ] Schlüssel erzeugen. Angezeigt wird nur der öffentliche Schlüssel.

   ```bash
   scripts/update-key.sh create
   ```

2. [ ] Datenbank in KeePassXC speichern und sperren. Dann den Schlüssel verschlüsselt sichern. macOS
   fragt in einem Fenster nach dem Passwort für den Schlüsselbund „Anmeldung“: Das ist das Benutzerkennwort
   des Macs. **Erlauben** wählen, nicht **Immer erlauben**. Danach fragt KeePassXC im Terminal zweimal nach dem
   Kennwort der Datenbank. Verwendet sie eine Schlüsseldatei, `--key-file <Datei>` anhängen.

   ```bash
   scripts/update-key.sh backup "<Pfad der Datenbank>.kdbx"
   ```

3. [ ] Sicherung prüfen. Es muss **BESTANDEN** erscheinen, mit demselben öffentlichen Schlüssel wie in Schritt 1.

   ```bash
   scripts/update-key.sh check-backup "<Pfad der Datenbank>.kdbx"
   ```

4. [ ] Die räumlich getrennten Sicherungen der Datenbank erneuern und Schritt 3 mit einer dieser Kopien
   wiederholen.
5. [ ] Öffentlichen Schlüssel weitergeben, damit er in `scripts/update-settings.json` eingetragen wird. Nach
   dem Eintrag mit der Ausgabe von `scripts/update-key.sh public` vergleichen.

Den Schlüssel im Schlüsselbund nie löschen, auch nicht zur Probe. Auf einem neuen Mac holt ihn
`scripts/update-key.sh restore "<Pfad der Datenbank>.kdbx"` zurück.

## Bei jeder Veröffentlichung

1. [ ] Release-Kandidat, CI-Lauf und manuelle Abnahme sind abgeschlossen, der Checkout steht auf dem
   Release-Commit.
2. [ ] Der Release-Ordner ist mit `prepare` vorbereitet und meldet **GEPRÜFT**. Beide Versionshinweise gelesen:
   `nachweise/hinweise-de.txt` und `nachweise/hinweise-en.txt`.
3. [ ] Prüfsumme mit der Datei aus dem CI-Lauf vergleichen, dann signieren. Der Zugriff auf den Schlüssel wird
   für DMG und Appcast abgefragt: Anmeldekennwort, **Erlauben**. Es muss **BESTANDEN** erscheinen.

   ```bash
   <Layout-Python> scripts/update-release.py sign <Release-Ordner>
   ```

4. [ ] Auf GitHub einen **Entwurf** anlegen: Tag `v<Version>`, Ziel ist der Release-Commit, genau die drei
   Dateien aus `upload/`.
5. [ ] Die drei Dateien aus dem Entwurf in einen leeren Ordner laden und vergleichen.

   ```bash
   <Layout-Python> scripts/update-release.py compare <Release-Ordner> <Download-Ordner>
   ```

6. [ ] Veröffentlichen, mit **Set as the latest release** und ohne **Set as a pre-release**.
7. [ ] Öffentliche Dateien prüfen. Direkt nach dem Veröffentlichen kann GitHub einige Minuten brauchen.

   ```bash
   <Layout-Python> scripts/update-release.py published <Release-Ordner>
   ```

8. [ ] Mit einer installierten vorherigen Version nach Updates suchen und das Update installieren.

Bei **ABBRUCH** nichts veröffentlichen und keine Datei von Hand anpassen. Das Vorgehen steht unter
[fehlerhafte Releases](../DISTRIBUTION.md#incomplete-or-faulty-releases).

## Im Notfall

- **Mac verloren oder Schlüsselbund gelöscht:** mit `restore` aus KeePassXC zurückholen.
- **Schlüssel vielleicht in fremden Händen:** nichts mehr veröffentlichen, GitHub-Konto sichern, dann
  [Schlüssel wechseln](../DISTRIBUTION.md#signing-key).
- **Schlüssel und alle Sicherungen verloren:** Bestehende Installationen bekommen keine Updates mehr. Neuer
  Schlüssel, neuer Release, einmalige manuelle Installation für alle.
