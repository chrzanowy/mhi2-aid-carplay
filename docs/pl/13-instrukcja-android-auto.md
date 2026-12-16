# Android Auto na AID (instrukcja w aucie)

[English version](../en/13-android-auto-guide.md) · Tło: [aa/README.pl.md](../../aa/README.pl.md)

Android Auto 1.1 (od v1.7.0; 1.0 w v1.6.0, w v1.5.x otwarta alfa 0.1): obraz Google Maps z telefonu z Androidem na AID,
strzałki VW z Google Maps, a od 1.1 także nazwa drogi, pasy, dystans i czas do celu (tylko gdy AID nie pokazuje mapy
Android Auto) i tytuł utworu. Obraz idzie przez własny zapis MOST pmcp; „AA output: CarPlay bridge (fallback, from the next connection)”
w `aa_advanced` przełącza na bridge CarPlay (bez restartu). Od v1.9.0 (feeder v17) AID trzyma mapę Android Auto,
gdy telefon nie wysyła obrazu; gdyby mimo to pokazał ekran ładowania, podłącz telefon ponownie.
Od v2.0.0 instaluje się razem ze wszystkim innym przyciskiem na ekranie głównym (GEM: `=>M.I.B.<=`),
**„1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”**;
osobnego przycisku instalacji Android Auto na karcie wydania nie ma. Szczegóły (logi, usuwanie) są na
ekranie `pmcp_advanced` → `aa_advanced`.
Karty eksperymentalne (nie wydania) mają „AA record” (diagnostyka) na `pmcp_advanced` → `experimental`; ekran główny
instaluje wersję stabilną.

## Najpierw

- Nic nie trzeba przygotowywać: **„1. Install all”** instaluje za jednym razem mapę CarPlay (Android Auto korzysta z drogi
  obrazu mapy CarPlay), pakiet prowadzenia `rg` (strzałki VW, nazwa drogi, pasy i cel dla CarPlay i dla Android Auto),
  `np` (tytuł utworu) oraz Android Auto.

## Włączenie Android Auto

1. Ekran główny → **„1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”** →
   `PMCP_INSTALL_ALL_OK`. Najpierw usuwa każdą wcześniejszą instalację (powrót do zweryfikowanych plików fabrycznych, także
   fabrycznego `gal`, tylko z kopii z fabrycznym hashem; inaczej zatrzymuje się i niczego nie zmienia), potem instaluje zestaw
   tej karty ze wszystkim, także z Android Auto. Android Auto z wcześniejszych wydań i z wcześniejszych kart eksperymentalnych
   jest zastępowane.
2. Restart radia (przytrzymaj pokrętło głośności ~10 s).
3. Telefon z Androidem na kablu, Android Auto, trasa w Google Maps. Nic nie trzeba potwierdzać: zostaje zainstalowane od razu.
4. Obraz pojawia się około 5 s po podłączeniu telefonu (najpierw musi być gotowy AID).
5. Jeśli coś nie działa: **„3. Remove everything (back to factory files)”** (albo `aa_advanced` → „AA remove (factory Android
   Auto back)”), potem restart. Czarny ekran albo pętla restartów: karta ratunkowa (karta 2).

Aktualizacja z dowolnego wcześniejszego wydania (testowana z v1.9.0) wygląda tak samo: „1. Install all”, restart.

(Karty eksperymentalne, których wersja zawiera „-exp-”, nadal mają stary start próbny z „AA Confirm” i „AA Try again” na
`aa_advanced`. Na karcie wydania tych dwóch przycisków nie ma.)

## Znane ograniczenia

- Strumień rusza około 5 s po podłączeniu telefonu.
- Czasem obraz startuje ciemny (albo AID pokazuje ekran ładowania), aż telefon wyśle następną klatkę kluczową. Pomaga
  ponowne podłączenie telefonu.
- Brak strzałki VW na pierwszym kroku trasy („wyjazd”).
- Nazwa drogi, pasy, dystans i czas do celu (1.1) są tylko wtedy, gdy AID nie pokazuje mapy Android Auto (widoki komputera
  pokładowego, zużycia, mediów); z mapą na AID rysuje je Google Maps we własnym obrazie, a nasze są ukryte. Strzałka VW
  i jej dystans są w każdym widoku.
- Nazwa drogi to to, co Google Maps wysyła jako drogę. Na niektórych krokach jest to kierunek („w kierunku: …”) albo sama
  instrukcja, w języku telefonu; pokazujemy ją tak, jak przychodzi.
- Czas do celu jest zaokrąglany w górę do pełnej minuty (jak przy CarPlay): bywa o minutę dłuższy niż w Google Maps.
- Strzałka i pasek VW gasną około 10 s po tym, jak Google Maps przestaje wysyłać nawigację (np. Maps zamknięte bez
  zakończenia trasy); CarPlay trzyma cichą trasę 180 s.
- Karta 2 (ratunkowa) i pakiety Java mają jeden wspólny znacznik wyłączenia (`DISABLED`). „1. Install all”
  (i każde włączenie / aktualizacja Java) go usuwa, a z nim włącza z powrotem hook Android Auto wyłączony kartą
  ratunkową. Żeby Android Auto zostało wyłączone po karcie ratunkowej: „AA remove (factory Android Auto back)”.
- „AA save log” w trakcie aktywnej sesji Android Auto może odpowiedzieć `AA_LOG_COPY_SHORT` (log urósł w czasie
  kopiowania). Odłącz telefon i naciśnij jeszcze raz w tym samym starcie.
- `guidance-evidence.txt` (liczniki wiadomości rg, obok `adapter-status.txt`) liczy Android Auto i CarPlay razem.

## Gdy coś nie działa: co sfotografować

**W tym samym starcie, bez odłączania telefonu:**

1. `aa_advanced` → **„AA status and stream analysis (read-only)”**: zdjęcie każdej strony. Najważniejsze linie: `Android Auto:` (stan),
   `dawkowanie:`, `przerwy:` (przerwy między klatkami), `klatki co 10s` / `KB co 10s` (ostatnie 5 minut), `duze klatki`,
   `sync startu:`, `pierwsze IDR` i linie „Manoeuvres for rg”.
2. **„AA save log: copy this start's AA log to the unit (for the log card)”** → `PMCP_AA_LOG_SAVED file=logs/aa-log-N.txt`.
   Radio trzyma do 5 logów. Jeśli pokaże `AA_LOG_COPY_SHORT`: odłącz telefon i naciśnij jeszcze raz (ten sam start).
3. **„2. Status (read-only)”** na ekranie głównym: też zdjęcie (zestaw Java, prowadzenie, Android Auto).
4. Potem odłącz i podłącz telefon.

Przy problemie z CarPlay: `diagnostics` → **„CP save log: copy this start's CarPlay log to the unit (for the log
card)”** → `PMCP_CP_LOG_SAVED file=logs/cp-log-N.txt`.

W domu: karta 3 (logi) w trybie aktualizacji kopiuje logi Android Auto i CarPlay do `PMCP_LOGS/` na tej karcie (radio
tylko czyta). Potem, na głównym ekranie, **„4. Delete saved logs: CarPlay and Android Auto (after the log card copied
them)”**.

### Karta 3 (logi)

Wydania mogą mieć gotową kartę logów (`mhi2-aid-carplay-logcard-<data>.zip`): rozpakuj na pustą kartę FAT32 i postępuj
według `PMCP_LOGS_README.txt` (zapis logu w GEM z kartą 1, potem ta karta w SD1; wysyłasz tylko `PMCP_LOGS/`, prywatnie).
Pendrive FAT32 (do 32 GB, bez kart w slotach SD) jeszcze nie testowany.

`install.sh` jej nie buduje. Na komputerze, w repozytorium (potrzebny ten sam zip M.I.B. 3.6.0 w `mib/downloads/` co dla
karty ratunkowej):

```
python3 -I installer/build_logcard.py build/karta3-logi
```

Zawartość `build/karta3-logi` skopiuj na pustą kartę FAT32 (osobną, nie kartę 1 ani 2). W aucie: slot SD1, odczekaj do
60 s, na pytanie odpowiedz Continue, nie wyjmuj karty w trakcie aktualizacji. Żeby pobrać logi, karta uruchamia pełny
`stuff.sh` M.I.B. 3.6.0 w trybie aktualizacji (SWDL), jak przy instalacji M.I.B.: radio po drodze instaluje ponownie
M.I.B. 3.6.0. Na końcu `PMCP_LOGS/PMCP_LOGS_RESULT.txt` kończy się `RESULT=OK copied=N aa_logs=A cp_logs=C` (albo
`RESULT=NO_LOGS`: w GEM nic wcześniej nie zapisano). M.I.B. rozbraja kartę po każdym użyciu
(`Swdlautorun.txt` -> `_Swdlautorun.txt`); żeby użyć jej ponownie, zmień nazwę z powrotem na komputerze. Szczegóły:
`PMCP_LOGS_README.txt` na karcie.

**Prywatność:** log Android Auto (`aa-log-N.txt`) zawiera surowe komunikaty nawigacji Google Maps: nazwy ulic,
instrukcje i **adres celu**, oraz log widoku AID z godzinami. Przejrzyj go przed dołączeniem do publicznego zgłoszenia
i usuń albo zamień adresy.

## Wyłączenie Android Auto

- `aa_advanced` → **„AA remove (factory Android Auto back)”**: fabryczny `gal` (odbiornik Android Auto radia) wraca z kopii sprawdzonej
  hashem, pliki i znaczniki Android Auto są usuwane. CarPlay i pakiety Java zostają. Restart przed ponownym podłączeniem
  telefonu z Androidem.
- **„3. Remove everything (back to factory files)”** na ekranie głównym najpierw zdejmuje Android Auto, potem resztę.
- Karta 2 (ratunkowa) wyłącza hook Android Auto razem z naszymi pakietami Java; pliki usuwa potem „AA remove” albo
  „3. Remove everything”.

## Co mówi status

`Android Auto: off | on mode=gamma | old mode=… | unknown`

- **on**: zestaw Android Auto tej karty (także ten zainstalowany przez v1.5.0, to ten sam zestaw).
- **old**: pliki Android Auto z wcześniejszej karty, w dowolnej wersji; „1. Install all” na ekranie głównym
  je zastępuje.
- **unknown** daje stan radia PARTIAL (pliki z różnych zestawów, przerwana akcja, nieznany zestaw karty eksperymentalnej):
  „1. Install all” na ekranie głównym najpierw je usuwa (wraca fabryczny `gal`) i instaluje zestaw tej karty.
