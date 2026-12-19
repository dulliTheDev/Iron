# Iron – Trainingserweiterungen

Basis ist main bei de02504. Für Liquid Glass wird Xcode 26 mit iOS-26-SDK benötigt. Für die Installation auf einem eigenen Gerät müssen Team, Bundle-IDs, App Groups und Signierung der Targets zusammenpassen.

## Bedienung

- Im laufenden Training eine Übung öffnen. Unter „Equipment & progression“ (iOS 14+) werden die Gerätenotiz pro Übung und die Schrittweite je Einheit lokal gespeichert. Die automatische Progression lässt sich dort für alle Übungen abschalten.
- Die Progression füllt leere Standardsätze aus der letzten Einheit vor. Bei gleichem Gewicht und ohne Sondermarkierungen oder RPE 10 steigt die niedrigste Wiederholungszahl um eins. Bei Erreichen der Obergrenze steigt das Gewicht um eine Stufe. Standardbereich 8–10, sonst gelten die Planziele. Vorschläge vor dem Training prüfen.
- Der Plateau-Hinweis vergleicht die besten geschätzten 1RM nach Brzycki aus drei Einheiten mit 1–12 Wiederholungen. Er erscheint, wenn keine der letzten beiden Einheiten die drittletzte übertrifft.
- Vor Abschluss des ersten Satzes mit Gewicht lassen sich zwei Aufwärmsätze hinzufügen. Einzelne Sätze können über das Tag-Menü als Warm-up markiert werden. Gewichte an verfügbare Scheiben anpassen.
- Feed → Training volume & muscle groups (iOS 15+) zeigt vier oder acht Kalenderwochen einschließlich der laufenden Woche. Volumen ist Gewicht × Wiederholungen ohne Warm-ups. Die Heatmap ordnet jeden Arbeitssatz einmal der primären Gruppe zu.
- Live Activities (iOS 16.2+) zeigen Dauer und Satzfortschritt einschließlich Aufwärmsätzen. Die App muss zum Start im Vordergrund und Live Activities müssen erlaubt sein.

## CSV

Backup & Export → Workout Data → CSV bzw. Import CSV ab iOS 14. UTF-8, Komma als Trennzeichen, Dezimalpunkt. Die Kopfzeile muss exakt übereinstimmen.

```
workout_id,start_unix,end_unix,exercise_index,exercise_id,kg,reps,tag,rpe,exercise_name
```

Eine Zeile pro abgeschlossenem Satz in Trainingsreihenfolge. Zeiten in Unix-Sekunden. UUIDs für Training und Übung, Übungsindex ab 0 pro Training. Tag leer oder warmUp, dropSet, failure. RPE leer oder 7–10 in Halbschritten. Der Name dient nur der Anzeige. Übungs-IDs müssen auf dem Gerät vorhanden sein. Bereits gespeicherte Trainings-IDs werden übersprungen. Für Notizen, eigene Übungen, Pläne und Zielbereiche weiterhin Iron-Backups verwenden.

## Prüfung auf dem Mac

1. Iron.xcodeproj öffnen, Pakete auflösen und Iron sowie IronWidget bauen. IronTests mit Product → Test starten.
2. Drei vergleichbare Einheiten anlegen, 8 und 10 Wiederholungen sowie abweichende Planziele testen. Warm-ups hinzufügen, Training beenden und Wochenwerte prüfen.
3. CSV exportieren und erneut importieren. Es sollten keine Duplikate entstehen. Auf einem separaten Testgerät mit denselben Übungen die Satzreihenfolge prüfen.
4. Auf dem iPhone Training starten, Gerät sperren und nach jedem Satz den Zähler prüfen. Beenden und Abbrechen müssen die Aktivität entfernen.
