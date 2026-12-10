# PolySeek 0.1

Enkel Soulseek-søgning i PolyPlay-stil. Du søger på kunstner, album og evt. track. PolySeek venter ca. 10 sekunder, samler alle svar og viser så én færdig liste med de bedste match. Listen hopper ikke rundt undervejs.

## Byg
**På GitHub:** læg mappen i et repo. `.github/workflows/build.yml` bygger ved hvert push. Hent appen under Actions → seneste kørsel → Artifacts → *PolySeek*. Under "Run workflow" kan du vælge en bestemt slskd-version; tom betyder seneste. Et tag som `v0.1` laver også en Release.

**På din Mac:** `./build.sh` (kræver Xcode eller Command Line Tools og internet). Den henter selv motoren slskd til både Intel og Apple Silicon og lægger den ind i appen.

Første gang efter download fra GitHub, i Terminal:
```
xattr -dr com.apple.quarantine /Applications/PolySeek.app
```
Ellers kan macOS blokere den indbyggede motor. Appen er kun signeret til eget brug.

## Første start
1. Luk SoulseekQt. Samme konto kan kun være logget ind ét sted.
2. Skriv dit Soulseek-brugernavn og din adgangskode. De gemmes i macOS' nøglering. Kontoen kan ændres senere med ⌘, (Soulseek-konto …).
3. Giv PolySeek adgang til Skrivebordet, når macOS spørger.
4. For de bedste forbindelser: åbn **TCP-port 50300** i routeren til denne Mac.

## Brug
- **Kunstner:** når du har skrevet et navn, henter PolySeek kunstnerens udgivelser fra MusicBrainz. Klik i **Album**-feltet for at vælge fra listen, eller skriv selv for at filtrere den.
- **Track** (valgfrit): udfyldt søger du efter enkelte numre i stedet for hele albums.
- **Format:** WAV/AIFF, FLAC og MP3 slås til og fra hver for sig. **Drejeknappen** sætter mindste MP3-bitrate: 160, 192 eller 320 kbps.
- **Søg** (eller Retur). Efter ca. 10 sek. kommer listen, sorteret efter kvalitet, om albummet er komplet, og hvor hurtig og ledig kilden er.
- **Dobbeltklik** på en linje for at hente. Alt gemmes på **Skrivebordet** i en mappe med albummets navn.
- **Op til 5 albums** hentes ad gangen. Flere står som "Venter" og starter automatisk.
- **Stop** (den runde knap): hentningen stoppes, og det hentede flyttes til papirkurven. Fandtes mappen i forvejen, fjernes kun de nye filer. Færdige hentninger fjernes kun fra listen; filerne bliver liggende.

## Sådan rangeres
- **Kvalitet (42 %):** WAV/AIFF 24 bit > FLAC 24 bit > WAV/AIFF 16 bit > FLAC 16 bit > MP3 320 > 256 > 192 > 160.
- **Fuldstændighed (36 %):** antal numre i forhold til det antal, flest kilder har.
- **Tilgængelighed (22 %):** uploadhastighed, ledig plads og kø.
- Mapper, hvor albumnavnet ikke indgår, eller hvor kunstneren ikke findes, sorteres fra.

## Filer
- `Sources/PolySeek/Engine.swift`: starter og stopper slskd (kun på 127.0.0.1:5039, beskyttet med en tilfældig nøgle)
- `Sources/PolySeek/AppModel.swift`: søgning, kø med 5 pladser, stop og papirkurv
- `Sources/PolySeek/Ranking.swift`: filtre og point
- `Sources/PolySeek/MusicBrainz.swift`: albumlisten
- `Sources/PolySeek/ContentView.swift`: vinduet
- Motorens log og indstillinger: `~/Library/Application Support/PolySeek/slskd/`

## Godt at vide
- slskd er open source under AGPL-3.0. Til eget brug er det uproblematisk. Skal PolySeek deles eller sælges, skal licensen læses først.
- PolySeek deler ingen mapper. Nogle brugere på Soulseek afviser folk, der ikke deler noget.
- Hvad du henter, er dit eget ansvar.
- Prototype: ikke kompileret eller testet før første build.
