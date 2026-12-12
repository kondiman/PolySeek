# PolySeek 0.3

Enkel Soulseek-søgning i PolyPlays look. Du søger på artist, album og evt. title. PolySeek venter ca. 10 sekunder, samler alle svar og viser én færdig liste med de bedste albums.

## Brug
- **artist / album / title**: når du har skrevet en kunstner, kan du vælge albummet fra kunstnerens udgivelser (MusicBrainz). Klikker du i artist efter en søgning, tømmes alle tre felter, så du starter forfra.
- **wav · flac · mp3**: PolyPlay-taster, der lyser grønt, når formatet er valgt. Dioderne under mp3 sætter mindste bitrate (160, 192 eller 320 kbps).
- **søg-tasten** eller Retur starter søgningen.
- **Dobbeltklik** på et album for at hente det. Op til 5 hentes ad gangen, resten venter.
- **downloads** nederst: proceslinjen er rav, mens der hentes, grøn når den er færdig og rød ved fejl. Krydset stopper og lægger det hentede i papirkurven. Ved færdige hentninger fjerner krydset kun linjen.
- **Dock-ikonet** lyser grønt, når PolySeek er klar, og blinker rav (hvert 0,8 s, som pause i PolyPlay), mens der hentes.

## settings (⌘,)
Soulseek-bruger og adgangskode (gemmes i nøgleringen), port (standard 50300, åbn den i routeren), hvilken mappe der hentes til (standard ~/Musik/PolySeek) og valgfri deling af en mappe.

## albumlisten: Discogs eller MusicBrainz
Uden token kommer listen under album-feltet fra MusicBrainz. Med en gratis personlig token fra discogs.com › Settings › Developers (indsættes i settings) kommer den fra Discogs, som har flere ep'er, 12"-plader og white labels. Listen huskes højst 3 timer.

PolySeek uses Discogs' API but is not affiliated with, sponsored or endorsed by Discogs. Data provided by Discogs (https://www.discogs.com). Album data without a token comes from MusicBrainz (https://musicbrainz.org).

## Byg
GitHub bygger ved hvert push (`.github/workflows/build.yml` på macos-15-intel). Appen ligger under Actions → kørslen → Artifacts → *PolySeek*.
Lokalt: `./build.sh` (kræver Xcode og internet). Bygges kun til Intel, med Intel-udgaven af slskd. Kører også på Apple Silicon via Rosetta.

Efter download fra GitHub, første gang:
```
xattr -dr com.apple.quarantine /Applications/PolySeek.app
```

## Filer
- `PolyKit.swift`: PolyPlays egne byggeklodser (tema, linjer, lufthuller, lampe, taster, tasteklik, dock-ikon)
- `ContentView.swift`: vinduet og settings
- `AppModel.swift`: søgning, kø med 5 pladser, stop og papirkurv
- `Engine.swift`: starter og stopper slskd (kun på 127.0.0.1, beskyttet med en tilfældig nøgle)
- `Ranking.swift`: filtre og point · `MusicBrainz.swift`: albumlisten · `Settings.swift`: indstillinger

slskd er open source under AGPL-3.0. Hvad du henter, er dit eget ansvar.


## Huskeliste og Discogs (0.4)
- Klik på **lufthullerne** øverst for at åbne huskelisten. Skriv "kunstner – album" og tryk retur for at tilføje. Dobbeltklik på en linje for at søge, × for at fjerne. Esc lukker.
- Mappen `chrome-extension` er en Chrome-udvidelse til discogs.com med to taster: **pile ned** søger i PolySeek, **pen** lægger albummet på huskelisten. Se `chrome-extension/README.md`.
