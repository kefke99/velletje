#!/usr/bin/env bash
# Installeert Velletje op deze pc en, als er een tablet aan hangt, ook daarop.
set -u
hier="$(cd "$(dirname "$0")" && pwd)"
doel="$HOME/.local/share/velletje"
apps="$HOME/.local/share/applications"

echo "Velletje op deze pc zetten..."
mkdir -p "$HOME/.local/share" "$HOME/.local/bin" "$apps"
nieuw="$doel.nieuw"
rm -rf "$nieuw" && cp -r "$hier/linux" "$nieuw" || { echo "Kopieren mislukt"; exit 1; }
rm -rf "$doel" && mv "$nieuw" "$doel"
chmod +x "$doel/velletje"
ln -sf "$doel/velletje" "$HOME/.local/bin/velletje"
cat > "$apps/nl.kefke.velletje.desktop" <<D
[Desktop Entry]
Type=Application
Name=Velletje
Comment=Per vel printen op de Fichero A4
Exec="$doel/velletje" %F
Icon=$doel/velletje.png
Categories=Utility;Printing;
MimeType=application/pdf;image/jpeg;image/png;image/webp;text/plain;
StartupWMClass=nl.kefke.velletje
D
command -v update-desktop-database >/dev/null && update-desktop-database "$apps" 2>/dev/null
echo "Klaar. Velletje staat in je startmenu."

ontbreekt="$(ldd "$doel/velletje" "$doel"/lib/*.so 2>/dev/null | grep 'not found' | sort -u)"
[ -n "$ontbreekt" ] && echo "Let op, er missen onderdelen (sudo pacman -S gtk3):" && echo "$ontbreekt"
if command -v systemctl >/dev/null && ! systemctl is-active --quiet bluetooth; then
  echo "Let op: bluetooth staat uit. Aanzetten: sudo systemctl enable --now bluetooth"
fi

echo
adb="$(command -v adb || true)"
for k in "${ANDROID_HOME:-}/platform-tools/adb" "$HOME/Android/Sdk/platform-tools/adb" "$HOME"/development/*/platform-tools/adb; do
  [ -z "$adb" ] && [ -x "$k" ] && adb="$k"
done
if [ -z "$adb" ]; then
  echo "adb niet gevonden: de tablet is overgeslagen. Installeren: sudo pacman -S android-tools"
  exit 0
fi
mapfile -t toestellen < <("$adb" devices | awk 'NR>1 && $2=="device"{print $1}')
if [ "${#toestellen[@]}" -eq 0 ]; then
  echo "Geen tablet gevonden. Sluit hem aan, zet USB-foutopsporing aan en tik op Toestaan."
  exit 0
fi
for t in "${toestellen[@]}"; do
  echo "Installeren op $("$adb" -s "$t" shell getprop ro.product.model | tr -d '\r')..."
  "$adb" -s "$t" install -r "$hier/velletje.apk" && "$adb" -s "$t" shell am start -n nl.kefke.velletje/.MainActivity >/dev/null && echo "Klaar. Velletje is geopend op de tablet."
done
