# Velletje

Per vel printen op de Fichero A4-rolprinter van Action (model 6181), via bluetooth. Voor Linux en Android.

![Pauze na elke pagina](docs/pauze.png)

## Wat het doet

- Stopt na elke pagina: afscheuren, dan zelf de volgende starten (of automatisch na een paar seconden)
- Afbeeldingen schalen, verslepen, draaien en spiegelen, met keuze in resolutie
- Zeven printstijlen, vijf sterktes, en een teststrook om sterktes te vergelijken
- PDF, foto's, eigen tekst, QR-codes en posters uit meerdere stroken
- A4, A5, A6, eigen lengte, of zo lang als de inhoud

## Installeren

Download het pakket bij [Releases](../../releases), pak het uit en start `installeer.sh`. Hangt er een
Android-toestel met USB-foutopsporing aan de pc, dan komt de app daar ook op. Alleen Android: open `velletje.apk`.

## Zelf bouwen

    flutter pub get
    flutter test
    flutter build linux --release
    flutter build apk --release --target-platform android-arm64

De APK wordt ondertekend met `android/velletje.jks` en `android/key.properties`. Die staan bewust niet in deze
repository. Zonder die bestanden krijgt de APK een testsleutel en kan hij de bestaande app niet bijwerken.

Bluetoothlaag testen zonder printer: start `tool/fake_bluez.py` op een eigen D-Bus en draai
`flutter test test/linux_link_check.dart`.

## Dank

Zie [THIRD_PARTY.md](THIRD_PARTY.md). Dit project hoort niet bij Fichero, Karsten International of Action.

## Licentie

[MIT](LICENSE). Je mag de code gebruiken en aanpassen, zolang de naamsvermelding blijft staan.
