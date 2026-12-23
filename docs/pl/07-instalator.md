# Instalator pmcp: mapa CarPlay na AID, MU1161 / 791

Stan: **przetestowany w aucie (październik 2026; prowadzenie v1.4 listopad 2026).** Kod: [`installer/`](../../installer/).
Build SD tworzy `installer/build_sd.py` (w katalogu wyjściowym `BUILD-MANIFEST.txt` z hashami wszystkich plików, wersja
w GEM `pmcp-2.2.2-mu1161-791-<czas buildu RRRRMMDDGGMM>`, np. `pmcp-2.2.2-mu1161-791-202611291244`; końcówka to lokalny czas
buildu, nie hash).
Kartę instalacyjną składa `installer/build_card_install.py`, kartę ratunkową `installer/build_rescue.py`.

**Profile firmware (od v1.7.1).** Wszystko, co instalator wie o firmware radia, to dane w `profiles/<ID>/`:
`profile.json` (train, MU, przypięte pliki fabryczne, hashe `lsd.jxe`/`lsd.jar`, paczki) i `history.json` (zmienione
nazwy paczek i pliki sterownika iAP2 wcześniejszych kart, które ten instalator nadal zastępuje; wcześniejsze paczki Javy
i zestawy AA od A188 nie potrzebują listy). `install.sh` wybiera profil z `version.txt` backupu
(train i MU muszą pasować do dokładnie jednego profilu; dziś tylko `MU1161`), inaczej się zatrzymuje;
`./install.sh --check-backup` tylko rozpoznaje profil i sprawdza backup. `build_sd.py` bierze go z `PMCP_PROFILE`
(domyślnie `MU1161`). Karty MU1161 są bajt w bajt takie jak w v1.7.0, poza identyfikatorem buildu.

## Paczki (budowane razem, wgrywane partiami przyciskami M.I.B.)

| Paczka | Co zmienia | Status |
|---|---|---|
| 0 Karta ratunkowa | nic w radiu (osobna karta z `installer/build_rescue.py`) | sprawdzona w aucie (`RESULT=OK`; do v1.3 `WYNIK=OK`) |
| A Obraz CarPlay + warianty `core.so` | `dio_manager` → wrapper, `/mnt/app/carplaymaps` | działa |
| B Mechanizm Java + NavActiveIgnore | jeden stały blok w `lsd.sh` + JAR | działa; część głównego przycisku „1. Install all” (od v1.2.0 bez odblokowania) |
| C Parametry mapy iPhone'a w URL | tylko `core.so` (wariant `url-map-hybrid`, `showSpeedLimit=yes`) | w menu; na tej jednostce parametr nic nie pokazuje |
| D Tytuł i wykonawca | JAR `pmcp-np.jar` (`HsmTarget` + `CurrentStationInfo`) | działa ([`nowplaying/`](../../nowplaying/README.pl.md)) |
| E Natywne prowadzenie (port Tomasza) | „Route guidance system” (sterownik iAP2 z bramką logu, `iap2.cfg`, czytnik `pmcp-r1`) + jeden JAR `pmcp-guidance.jar` (paczka `rg`: strzałki, pasy, pasek odległości, ulica, ETA, zastępcze strzałki) | działa ([`rg/`](../../rg/README.pl.md)) |
| F Zoom z kierownicy | JAR `pmcp-zoom.jar` (hook w `DSIKeyPanelDispatcher`, tylko krótkie naciśnięcie) | działa ([`hmiextras/`](../../hmiextras/README.pl.md)) |
| G Dzień/noc mapy na AID | JAR `pmcp-dn.jar` (hooki w `ASLHandler`) | działa ([`hmiextras/`](../../hmiextras/README.pl.md)) |

**Etap A nie dotyka HMI** (Java): najgorszy skutek to brak CarPlay/AA, a GEM i „5. Remove everything” działają.

**Wszystko w Javie przechodzi przez jeden blok w `lsd.sh`** (przed startem J9, nic po nim) z próbnym startem:
- blok czyta jeden plik: `/mnt/app/carplaymaps/HMI_BOOT` = `ID_ZESTAWU JAR JAR …` (ID = `nazwa-8 znaków sha` połączone `+`).
  `pmcp.sh` podmienia go jednym `mv`, więc przy zaniku zasilania start widzi stary albo nowy zestaw, nigdy mieszankę;
- nowy zestaw ładuje się **raz** próbnie (`/mnt/persist/pmcp/trial.<ID>`);
- zostaje na stałe **tylko po naciśnięciu w GEM „2. Confirm” (`confirm`) w trakcie tego startu próbnego**. `lsd.sh` przy każdym starcie najpierw
  usuwa, potem zapisuje `/mnt/persist/pmcp/last-boot` (`set=<ID> use=trial|yes|no`); `confirm` (dla zestawu Java; samo `java-confirm` robi to samo) wymaga `use=trial` dla bieżącego ID,
  braku `ok.<ID>` i braku `DISABLED`. Fabryczny start po nieudanej próbie nie może więc potwierdzić zepsutego zestawu;
- **nie ma automatycznego potwierdzenia**. Żywy proces J9 nie dowodzi działającego HMI;
- bez potwierdzenia **każdy następny start (np. reset pokrętłem) jest fabryczny**; ponowna próba: „3. Try again”;
- **w trybie aktualizacji (`RUN_MODE=swdl`) blok nic nie robi** (fabryczny `lsd.sh` uruchamia HMI także w tym trybie, z kopią `jars/`
  w `/ramdisk`). Karta ratunkowa zawsze trafia na fabryczne HMI;
- `/mnt/persist/pmcp/DISABLED` (karta ratunkowa) wyłącza blok całkowicie.

Szybki powrót do auta, zanim radio uśnie, to nie jest nowy start. Liczy się tylko przebieg `lsd.sh` (zimny start, reset, restart po
instalacji). `boot.log` na `/mnt/persist/pmcp` pokazuje, co się działo, „Status” w GEM pokazuje też `last-boot`.

## Co instaluje

Układ omonob/mathsls na MU1161:

| Element | Źródło | SHA-256 |
|---|---|---|
| `altscreen-most-bridge` | mathsls profil MU1161 (= nasz z poprawką diasdio) | `fed7dce4…44f4` |
| `carplay-cluster-supervisor` | mathsls (poprawka `/ramdisk` → `/dev/null`) | `8e6ac3a8…7569` |
| `libcarplay-security-bridge.so`, `carplay-pairing-helper`, `libCarPlayPairingCore.so` | mathsls = omonob | `1cef6a39…`, `ffb7d4df…`, `90c348f9…` |
| `dio_manager.wrapper.sh` | mathsls (logi na `/dev/null`) | `8c12f697…633d` |
| `core.so` | jeden z 5 wariantów (niżej) | w `BUILD-MANIFEST.txt` |
| `lsd.sh` (etap B+) | wygenerowany na hoście z fabrycznego: fabryczny + jeden blok pmcp przed `export LD_PRELOAD` / `$J9` | `LSD_JAVA` w manifeście |
| JAR-y Java (etap B+) | nasze buildy (`NavActiveIgnore.jar`, `pmcp-np.jar`, `pmcp-guidance.jar` (paczka `rg`), `pmcp-zoom.jar`, `pmcp-dn.jar`) | w `BUILD-MANIFEST.txt` |
| system prowadzenia | sterownik iAP2 `519ea3c5…` (743,272 B), `iap2.cfg` `c61407d9…`, czytnik `rgi-observer` `3166df9b…` (13,552 B), zob. [`rg/`](../../rg/README.pl.md) | w `BUILD-MANIFEST.txt` |

Aktualne hashe `core.so` i JAR-ów są w manifeście, który generuje `installer/build_sd.py` dla danego buildu.

Celowo pominięte: `libcardshim.so` mathsls (`zoomFactor` 1.5, `properties`/`uid` wyświetlacza). Wariant `map-square` przejmuje
więc tylko układ safe area mathsls, nie całą ich konfigurację.

Warianty `core.so` (`switch` zmienia tylko ten plik, potem restart, bez „2. Confirm”), wszystkie z `build_core.py`, wszystkie
240×144 mm. Skala mapy AID (bez wiersza na stronie ustawień: iPhone to ignoruje; `/mnt/persist/pmcp/AID_SCALE_CP` 90 / 80):
zainstalowany wariant ma też `core-aid90.so` (267×160 mm) i `core-aid80.so` (300×180 mm), sprawdzone hashem przy zapisie,
z `AID_SCALE_SET` (wariant, SHA-1 i rozmiar każdej kopii) i `FEATURES` (`features aid-scale`, znacznik dla strony ustawień).
Wrapper `dio_manager` od następnego podłączenia telefonu ładuje kopię, gdy jest, `AID_SCALE_SET` nazywa wariant z `VARIANT`
i rozmiar się zgadza; w każdym innym przypadku `core.so`. `switch` sprawdza i przygotowuje kopie nowego wariantu, zanim
cokolwiek zmieni; na czas zmiany `core.so` `AID_SCALE_SET`/`FEATURES` są usunięte. `switch` na już zainstalowany wariant
odpowiada `SWITCH_ALREADY_<wariant>` i nic nie zmienia: brakujące kopie (instalacja ze starszej karty) dokłada
„1. Install all” (menu główne 2, `map-install`). Safe area = x / y / szerokość / wysokość na strumieniu 800×480:

| Wariant | URL | Safe area | Opis |
|---|---|---|---|
| `map-clean` | `maps:/car/instrumentcluster/map` | 200 / 108 / 400 / 296 | Sama mapa, VW pokazuje prowadzenie natywnie |
| `card-clean` | `maps:/car/instrumentcluster` | 200 / 108 / 400 / 296 | z kartą manewru iPhone'a |
| `url-map-hybrid` | `…/map?showSpeedLimit=yes` | 200 / 108 / 400 / 296 | parametr ograniczenia prędkości (bez widocznego efektu) |
| `map-clean-l40` | `maps:/car/instrumentcluster/map` | 160 / 108 / 400 / 296 | przesunięty o 40 kolumn w lewo |
| `map-square` | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | układ mathsls dla MU1161, bliżej kwadratu, 30 kl./s (domyślny do v1.2.0) |
| `map-square-fps40` | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | `map-square` przy 40 kl./s, IDR co 5 klatek (wartość bazowego core, jak u mathsls); domyślny od v1.3.0 do 2.0.0 |
| **`map-square-kf10`** | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | **domyślny (główny przycisk) od 2.0.0**: `map-square` przy 30 kl./s z IDR co 10 klatek, z własnym mostem MOST pmcp-most. Wybrany w testach w aucie 2026-11-29 (wizyta 5) przy kablu; artefakty przy IDR co 30 klatek pochodziły z bezprzewodowego dongla |

## Bramki fail-closed (co musi się zgadzać, zanim cokolwiek zostanie zapisane)

1. **Self test hashowania** na jednostce: fabryczny `/net/rcc/usr/bin/sha1sum`, uruchamiany lokalnie na MMX (tam działają skrypty
   GEM), musi policzyć poprawny SHA-1 pliku `selftest.bin`. Manifest zostaje w SHA-256; `build_sd.py` dokłada do `pmcp.sh` mapę
   SHA-256 → SHA-1 (`HASHMAP`) dla każdego pliku z manifestu i każdego sprawdzanego pliku fabrycznego. Brak wpisu w mapie = odmowa.
   (SHA-256 w `gawk` porzucono: locale „C” na QNX jest wielobajtowe, działało tylko `C-TRADITIONAL`, a szybkość wynosiła
   ok. 10–20 KB/s. Z `sha1sum` akcje trwają sekundy.)
2. **Payload na SD:** hash i rozmiar każdego pliku równy manifestowi wbudowanemu w `pmcp.sh`. Pętla idzie po manifeście w samym
   skrypcie (bez pliku tymczasowego), więc niezapisywalna karta nie może pominąć kontroli.
3. **Firmware:** `lsd.jxe` = 55,830,309 B (MU1161).
4. **Stan jednostki:**
   - `STOCK`: brak `/mnt/app/carplaymaps`, brak JAR-ów nawigacji/sterowania, `lsd.sh`, `dio_manager`, `gal`, sterownik iAP2 i `iap2.cfg` fabryczne.
     Tylko w tym stanie wolno `install`. Pozostałość `.carplaymaps-old-*` po przerwanym `restore` nie przeszkadza (sprząta ją `install`).
   - `VIDEO` (etap A): wrapper aktywny, `lsd.sh` fabryczny, brak naszych JAR-ów.
   - `JAVA` (etap B+): jak `VIDEO` plus blok w `lsd.sh` i spójny zestaw JAR-ów (każdy z hashem z manifestu, `HMI_BOOT` dokładnie zgodny).
     Zestaw może też zawierać wcześniejsze wersje paczek tej karty (od A188 bez żadnej listy hashy: nazwa paczki mówi,
     która to paczka, albo `java_renamed` w `history.json` dla wariantów rg: `rg-aa`, `rglu`, `rglua`, `rgluasf`, `rgluasfa`,
     `rgluasfm`, `rgluasfma`; JAR to zwykły plik `pmcp-*.jar` o nazwie innej niż nazwa tej karty). Wtedy `java-on`
     i `java-off` odmawiają (`JAVA_SET_HAS_OLD_PACKAGES_RUN_JAVA_UPDATE_FIRST`), dopóki `java-update` nie zastąpi ich na
     miejscu, a „Status” pokazuje „packages of an earlier card: …”. Nazwy JAR-ów tej karty niosą ich treść
     (`pmcp-<paczka>-<sha8>.jar`), więc nowa treść zawsze dostaje nową nazwę pliku. Cokolwiek innego w zestawie (nazwa,
     której nie ma żadna paczka, JAR spoza `pmcp-*.jar`, inna treść pod nazwą pliku tej karty, uszkodzony JAR) daje
     pomieszaną część Javy (`PARTIAL`): 4 cofa ją do sprawdzonych plików fabrycznych, potem instaluje.
   - System prowadzenia (`RGSYS`, pokazuje go „Status”): `off`, `on`, `old` (włączony, ale ze sterownikiem i/lub czytnikiem
     wcześniejszej karty, `RG_KNOWN`: sterownik v1.0–v1.3 `76926bde…`, czytnik Tomasza `b683cef7…`; zastępuje je `rg-update`)
     albo `unknown`.
   - `PARTIAL`: przerwana akcja albo pliki wersji, której ta karta nie obsługuje; kopie fabryczne nienaruszone. Wolno:
     `restore`, `rg-system-off` oraz naprawę pomieszanej części z menu głównego: 2 / `map-install` (pliki mapy: `restore`,
     potem instalacja), 3 / `aa-install` (pliki Android Auto: `aa_off`, potem instalacja), 4 / `features-reset` (pliki
     prowadzenia lub Javy: powrót do sprawdzonych plików fabrycznych, potem 4 instaluje).
   - `UNKNOWN`: cokolwiek innego, np. inny mod albo zmieniony `lsd.sh`; „Check card and unit” podaje warunek.
     Znany mod (mathsls 1.2.2 / omonob z jawnym `carplaymaps`, NavActiveIgnore z MQB Toolbox, M.I.B. albo MacsInSpace,
     linia `HMI_JXE` z MQB Toolbox) „1. Install all” przejmuje jednym naciśnięciem: każdy plik fabryczny z samego radia
     (plik, kopia zostawiona przez mod albo `lsd.sh` bez dokładnie znanych linii moda), każdy sprawdzony hashem; pliki
     moda są przenoszone, nigdy kasowane, do `/mnt/app/pmcp-foreign/<YYYYMMDDHHMM>/`; potem zwykła instalacja.
     „Remove everything” robi to samo i kończy na plikach fabrycznych (decyzja użytkownika 2026-12-21);
     po przejęciu wypisuje, co przeniósł, dokąd i jak wrócić do moda (zainstalować go ponownie jego narzędziem). Przerwane przejęcie to `PARTIAL`, kończy je
     ponowne 1 (albo Remove everything); pozostałe przyciski poza tymi tylko do odczytu odmawiają. Czego nie da się sprawdzić (nieznany
     mod, nieznana zmiana, brak kopii fabrycznej, nasza instalacja zmieszana z innym modem): **wszystko jest
     odrzucane**, nic nie jest zapisywane, a „Check another mod (read-only)” (diagnostics) pokazuje powód
     (`PMCP_TAKEOVER_REFUSED=<kod>`). Folder kwarantanny ma `MANIFEST.txt` (ścieżka, SHA-1 i rozmiar każdego pliku)
     i `MOVED.txt`; pomocnicze procesy CarPlay moda są zatrzymywane przed przeniesieniem jego folderu (potem restart
     i „Forget This Car” na iPhonie: parowania moda są w kwarantannie). Znane ograniczenie: `mm-ipod`, `gal.json`,
     `smartphone_integrator.json` i pliki `pf*.conf` nie są przypięte, więc ukryty tam hak innego moda przetrwa
     przejęcie.
   - Android Auto (`AASYS`, od v1.5.0, pokazuje go „Status”): `off`, `on` (zestaw tej karty), `old` (cały zestaw
     wcześniejszej karty w dowolnej wersji: nasz wrapper, sprawdzona kopia fabrycznego `gal`, `libdmdt_flush.so` i poprawny
     `AA_BOOT`, od A188 bez listy hashy; „1. Install all” / `aa-install` aktualizuje go na miejscu) albo `unknown`
     (zły `AA_BOOT`, brakujące pliki, przerwane usuwanie: stan radia to wtedy `PARTIAL`; `aa-install` najpierw
     go usuwa, tak jak `aa-remove`, potem instaluje zestaw tej karty). Przycisk 4 nigdy go nie zmienia (przy `unknown`
     zatrzymuje się z `FEATURES_NEED_ANDROID_AUTO_REPLACED_FIRST_PRESS_3`). `aa-remove` („AA remove”, też pierwszy krok `restore`)
     zapisuje tylko na instalacji pmcp i tylko gdy `gal` jest fabryczny albo `carplaymaps/aa/gal.real` ma fabryczny hash:
     fabryczny `gal` jest kopiowany z tej kopii, sprawdzany i przenoszony, potem znikają pliki i znaczniki AA. Ponowne
     uruchomienie kończy przerwane.
5. **Każda skopiowana kopia** (staging) jest hashowana przed przełączeniem; `chmod` sprawdzany, `dio_manager` musi być wykonywalny.
   Bezpośrednio przed przełączeniem jeszcze raz sprawdzamy, czy `lsd.sh` i `dio_manager` są dalej fabryczne.
6. **Po przełączeniu** stan musi być oczekiwany, a `core.so` mieć oczekiwany hash. Inaczej automatyczny rollback.
7. **Zapis na dysk:** `sync` na MMX (`on -f mmx sync`), bo tam są pliki; `sync` RCC nie jest wymagany.

Kolejność przełączania:
- etap A: stare znaczniki próby usunięte → katalog `carplaymaps` → `dio_manager`;
- `java-on`: JAR → `HMI_BOOT` (nowy ID = nowy próbny start) → `lsd.sh` (tylko przy pierwszej paczce);
- `java-off`: `HMI_BOOT` → usunięcie JAR-a; ostatnia paczka: najpierw fabryczny `lsd.sh`, potem JAR i `HMI_BOOT`;
- `restore`: `lsd.sh` → `dio_manager` → JAR-y → system prowadzenia → znaczniki próby → `carplaymaps` jednym `mv` do `.carplaymaps-old-<pid>`,
  dopiero potem `rm -rf`.
- system prowadzenia (`rg-system-on`): `/mnt/system` wraca na read-only po zapisie;
- `rg-update`: sterownik i czytnik z tej karty skopiowane i zhashowane → czytnik zatrzymany → `mv` sterownika → `mv` czytnika;
  podmieniane są tylko pliki z `RG_KNOWN`, `iap2.cfg`, `SYSTEM_ON` i kopie fabryczne zostają (droga powrotu: `rg-system-off`).
  Ponowne uruchomienie po przerwaniu kończy robotę;
- `java-update`: nowe JAR-y (nazwa pliku, której nie używała żadna wcześniejsza karta, np. `pmcp-guidance.jar`) → `HMI_BOOT`
  (nowy ID = nowy start próbny) → usunięcie starych JAR-ów. Do przełączenia `HMI_BOOT` stary zestaw zostaje nietknięty.

**Test zaników zasilania** (`installer/test/fault_inject.sh`): dla każdej akcji łańcucha
install → java-on nai → java-on np → rg-system-on → java-on rg → switch → java-off np → java-off rg → rg-system-off → java-off nai → restore
skrypt jest zabijany przed 1., 2., 3. … poleceniem zmieniającym jednostkę. Dla każdego punktu: symulowany **następny start**
(blok `lsd.sh` z zabitego drzewa) nie może załadować bez próby zestawu, którego użytkownik nie potwierdził; stan musi być
STOCK/VIDEO/JAVA/PARTIAL, a `restore` (albo install+restore przy STOCK) musi dać drzewo fabryczne.

## Użycie w aucie: przyciski w GEM

Wymaga: M.I.B. zainstalowany ([01-mib-instalacja-backup.md](01-mib-instalacja-backup.md)) i **karta instalacyjna** zbudowana przez
`installer/build_card_install.py`: kompletna karta = nietknięte drzewo `MIB_V3.6.0.zip` (autorun rozbrojony, `_Swdlautorun.txt`) +
build SD z `installer/build_sd.py` (`pmcp/`, `esd/Launcher-sda0.esd`), złożona przez
`python3 -I installer/build_card_install.py <build SD> <katalog karty>` (każdy plik buildu sprawdzony z `BUILD-MANIFEST.txt`, odmowa przy
uzbrojonym autorunie albo plikach karty ratunkowej). Hashe wszystkich plików: `PMCP_CARD_MANIFEST.txt`, instrukcja
`PMCP_INSTRUKCJA.txt`. Kopiujesz **całą zawartość** katalogu na pustą kartę (FAT32), zamiast dogrywać `pmcp/` na kartę M.I.B. ręcznie.

Jak to działa: jednostka ma w GEM symlink `engdefs/z_Launcher-sda0.esd` → **plik menu na karcie**
(`/net/mmx/fs/sda0/esd/Launcher-sda0.esd`, założony raz przez M.I.B. przy jego instalacji). Od v2.0.0 ten plik na
naszej karcie to tylko nasze menu: ekran `=>M.I.B.<=` (ta sama nazwa i miejsce, więc dowiązanie w jednostce go znajduje)
z głównymi przyciskami i `pmcp_advanced`; na karcie nie ma ekranów ani plików M.I.B. W jednostce nic się nie zmienia.

1. Na komputerze: skopiuj całą zawartość katalogu karty instalacyjnej na pustą kartę (katalog główny karty).
   Sprawdź w GEM w nagłówku ekranu pmcp wersję: musi być ta z pierwszej linii `BUILD-MANIFEST.txt`.
2. W aucie: GEM → `=>M.I.B.<=` (menu jest odchudzone: na karcie nie ma plików M.I.B., a ten ekran pokazuje od razu nasze
   główne przyciski, bez dodatkowych kliknięć). Ekran główny karty wydania (po angielsku):
   - „1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”:
     najpierw usuwa każdą wcześniejszą instalację (powrót do zweryfikowanych plików fabrycznych; na fabrycznym radiu nie ma
     czego usuwać), potem instaluje od nowa: mapę (`map-square-kf10`, 30 kl./s, IDR co 10 klatek, nasz most pmcp-most),
     system prowadzenia (sterownik iAP2, `iap2.cfg`, reader), paczki Java nai, np, rg, zoom, dn, ui (jeden zestaw, jeden
     start próbny) i Android Auto. Kończy się `PMCP_INSTALL_ALL_OK`. Aktualizacja z dowolnego wcześniejszego wydania
     (testowana z v1.9.0) to tylko ten przycisk, restart i „2. Confirm”. Opcjonalna paczka `sl` i jej tryb ograniczenia
     prędkości nie są przez niego zachowywane (włącz `sl` ponownie w `pmcp_advanced` → `features`, jeśli chcesz);
   - „2. Confirm: everything works (in the first start after 1)” → `confirm` (`PMCP_CONFIRM_OK`): jedno
     potwierdzenie dla startu próbnego zestawu Java i dla próby Android Auto (pierwsze połączenie AA w starcie po 1);
     gdy w próbie jest tylko jedno, potwierdza to jedno i pisze, dlaczego nie drugie (np. „connect the phone
     first, then 2 again”);
   - „3. Try again: the next start is a new trial” → `retry` (obie próby, która nie jest potwierdzona);
   - „4. Status (read-only)” (`status`): krótki, jedna linia na część — `CP: <wersja> - OK`, `WL: <wersja> -
     running`, `AA: <id zestawu> - on`, `Java: <paczki w kolejności ładowania> - confirmed|trial`, `Bridge: pmcp-most -
     OK`, `Route guidance: on|off` — potem `Problems: none` albo jedna linia na problem (np. `rg: not this card's (1.
     Install all)`, `unused JAR: ...`, `WL: not running`, stan `PARTIAL`/`UNKNOWN` z krótkim powodem). Nie uruchamia
     własnego statusu WL (jest na ekranie WL);
   - „5. Remove everything (back to factory files)” → `restore`;
   - „6. Delete saved logs: CarPlay and Android Auto (after the log card copied them)” (`log-clear`), jedyny przycisk
     kasowania: logi AA i CarPlay, nagrane wideo z telefonu, niedokończony plik przełącznika AA, `boot.log` i `boot.log.1`,
     starsza połowa `gem.log`; przełączniki AA i wszystkie znaczniki instalacji zostają;
   - podekran `pmcp_advanced` („Advanced” na ekranie, pod 6) z trzema podekranami:
     `diagnostics` (tylko odczyt i logi): najpierw „Status details (read-only)” (`status-details`, każda karta:
     wszystko, co Status pokazywał do 2.2.2 — wersja każdego pliku, każdy JAR, `lsd.sh`, zestaw mostu, sterownik iAP2,
     `gal`, rejestr, paczki karty, stan jednostki, znaczniki prób i boot log; najwyżej 48 znaków w linii, bez statusu
     WL); na kartach eksperymentalnych dalej „Flags and settings (read-only): every feature flag and config value on
     the unit” (`flags`, zob. „Flagi i ustawienia” niżej), „Check another mod (read-only): what 1. Install all would take over” (`takeover-check`, każda karta), „Check card and unit (read-only)” (`verify`), „Diagnostics (read-only, photograph the screen)” (działa nawet wtedy, gdy `pmcp.sh`
     zatrzyma się na self teście), „Start timeline: …”, „RG last maneuver: …” (co wysłał iPhone i jaką strzałkę VW daje
     ścisłe mapowanie; gdzie pokazuje main 0, paczka `rg` może jeszcze pokazać strzałkę zastępczą), „Navigation
     diagnostics: …”, „CP save log: copy this start's CarPlay log to the unit (for the log card)” (`cp-log-save`),
     oraz „Speed limit status: …”;
     `features` (pojedyncze funkcje włącz/wyłącz; pierwszy start po zmianie jest próbny): „Route guidance system on (iAP2 driver, iap2.cfg, reader)”,
     „Route guidance system off (factory iAP2 driver and iap2.cfg)”, potem „On …” i „Off …” dla każdej paczki (nai, np,
     rg, zoom, dn i opcjonalnej `sl`, którą instaluje tylko ten ekran). Akcje `rg-update` i `java-update` nie mają
     przycisku: „1. Install all” zastępuje sterownik, reader i paczki Javy z wcześniejszej karty; obie akcje nadal istnieją
     w wierszu poleceń. Nie ma
     też przycisków układu mapy (instaluje się tylko domyślny `map-square-kf10`; `pmcp.sh switch <wariant>`
     i `install <wariant>` zostają w wierszu poleceń);
     `aa_advanced` (szczegóły Android Auto): „AA Confirm: AA works (only in the start of the AA trial; 2 does the same)”, „AA Try again: the next
     AA connection is a new trial”, „AA status and stream analysis (read-only)”, „AA save log: …”, „AA remove (factory Android Auto back)”. Karty eksperymentalne (nie wydania) dodają swoje
     eksperymentalne oprogramowanie Android Auto tylko na tym ekranie.
     `diagnostics` kończą „Bridge status (read-only)” i „Teardown shim: off/on” (zob. „Własny most MOST” niżej). Karty eksperymentalne zachowują stare
     przyciski części (Check, Install CarPlay, Install Android Auto, Install additional features, Reinstall) na ekranie głównym.
   Żadna akcja nie wymaga pliku odblokowania (do v1.1.0 akcje Java i systemu prowadzenia wymagały `pmcp/ODBLOKUJ_ETAP_B`).
3. Wynik jest na ekranie GEM. Karta SD jest w GEM tylko do odczytu (nawet `mount -uw` się nie udaje), więc logu nie da się
   zapisać na kartę. Wynik każdego przycisku trafia więc do radia: `/mnt/persist/pmcp/gem.log` (najwyżej ~2 x 32 KB,
   starsza połowa w `gem.log.1`; tylko gdy pmcp już utworzył `/mnt/persist/pmcp`), kopiuje go karta logów, „6. Delete saved
   logs” go czyści, „Remove everything” usuwa. Przyciski tylko do odczytu nie zmieniają niczego zainstalowanego; ich wynik
   też jest dopisywany do gem.log. Gdy nie da się zapisać nigdzie: `PMCP_WARN=NO_LOG_WRITABLE`, akcja działa dalej. **Rób zdjęcia ekranu.** Jeśli karta jest zapisywalna, log trafia też do `/pmcp/log/pmcp-<akcja>-<pid>.log`.

Wszystkie etykiety są po angielsku (od v1.4) i w czystym ASCII.

Kolejność (jedna wizyta w aucie):
1. „1. Install all” (zob. wyżej), oczekiwane `PMCP_INSTALL_ALL_OK`, potem pełny restart (pokrętło głośności ~10 s). Jeśli na AID
   nie ma obrazu CarPlay: w iPhonie Ustawienia → Ogólne → CarPlay → auto → „Zapomnij to auto” i podłączyć ponownie (iPhone
   pamięta stare wyświetlacze auta). Przyciski układu mapy usunięto z menu (instaluje się tylko domyślny `map-square-kf10`).
2. Ten pierwszy start jest próbny: sprawdzić HMI i funkcje (z Android Auto: podłączyć telefon) → **w tym samym starcie**
   „2. Confirm” → restart. Bez potwierdzenia następny start jest fabryczny.
3. Wycofanie: „5. Remove everything (back to factory files)” i restart.

Aktualizacja z dowolnego wcześniejszego wydania (testowana z v1.9.0): „1. Install all”, restart (start próbny), „2. Confirm”
w tym starcie (albo „Save: everything works” na stronie ustawień). Przy przejściu z v1.0–v1.3 zrób też nową kartę ratunkową
(niżej). Karta ratunkowa jest na awarię po potwierdzeniu; wcześniejszy test jest opcjonalny. Sprawdzenie tylko do odczytu
(„Check card and unit (read-only)”, na fabrycznym radiu `PMCP_VERIFY_OK state=STOCK`) jest w `pmcp_advanced` → `diagnostics`.

Szczegółowy przewodnik po kolejnych krokach w aucie: [09-tutorial-w-aucie.md](09-tutorial-w-aucie.md).

## Własny most MOST (pmcp-most), domyślny od v2.0

Każda karta MU1161 (A227; do v1.9.0 tylko karty eksperymentalne). Tło: `bridge/README.md`, `docs 23`. Potwierdzone w
aucie 2026-11-22 (A222) kartą eksperymentalną: CarPlay po kablu i bez kabla (WL), bez zgubionych klatek, kanał MOST
wraca do mapy VW po odejściu telefonu. Przed wydaniem otwarte: zimny start i test odłączenia kabla bez odbiornika WL.

- Payload: `PMCP_MOST` = nasz most, `PMCP_MOST_SUP` = nasz nadzorca MOST (zbudowane i przypięte w `bridge/prebuilt/`,
  więc `install.sh` nie potrzebuje narzędzi QNX) oraz `PMCP_MOST_WRAPPER` = `installer/pmcp-most/dio_manager.wrapper.sh`,
  czyli `dio_manager.wrapper.sh` mathsls bez zmian plus jeden blok przed `exec`: zapisuje właściciela kontraktu MOST
  `v=1 src=wired pid=<swój pid> gen=<poprzedni+1, bez 0> since_ms=0 kind=proxy` i `wired.session` do
  `/ramdisk/most-src/` (tmp + rename). Od wydania po 2.2.1 pmcp-most jest jedynym mostem: mostu, nadzorcy i wrappera
  mathsls nie ma już na karcie (jego pliki parowania CarPlay zostają).
- „1. Install all” na fabrycznym radiu instaluje pmcp-most, jego wrapper i naszego nadzorcę (pod ścieżkami, których
  używają wrappery), ze sprawdzonymi kopiami tych trzech plików w `carplaymaps/bridge/`.
- Instalacja wcześniejszej karty z mostem mathsls (każda karta do 2.2.1, z wyborem „Bridge: mathsls” albo bez) jest dalej
  rozpoznawana (`pmcp.sh` zna trzy pliki mathsls tylko po hashu, stałe `OLD_MATHSLS_*`): część mapy liczy się jako
  zainstalowana, „4. Status” i „Bridge status (read-only)” nazywają pliki mathsls, a przycisk 2 (karty eksperymentalne)
  albo „1. Install all” wstawia zestaw pmcp-most, pisze, że mostu mathsls nie ma już na tej karcie, i usuwa resztki
  (`carplaymaps/dio_manager.wrapper.sh`, `carplaymaps/bridge/mathsls`, `carplaymaps/bridge/carplay-cluster-supervisor.mathsls`,
  znaczniki wyboru `/mnt/persist/pmcp/most-bridge` i `most-sup`). Kto wybrał mathsls, dostaje pmcp-most. Potem restart
  (wrapper czytany raz na start radia).
- GEM `pmcp_advanced` → `diagnostics`: „Bridge status (read-only)” (`pmcp.sh bridge-status`): aktywny most z sha8,
  wrapper, shim teardown, nadzorca, resztki mostu mathsls i stan mostu w tym starcie (`/ramdisk/most-src/consumer`).
  Przełącznika mostu już nie ma; zestaw, który nie jest tej karty, naprawia „1. Install all” (albo 2 na kartach
  eksperymentalnych).
- Shim teardown (`pmcp-teardown.so`, każda karta od 2.2.1): „Teardown shim: off (dio_manager without pmcp-teardown.so;
  from the next unit start)” i „Teardown shim: on (default; from the next unit start)” na ekranie `diagnostics` każdej
  karty, także wydania (`pmcp.sh teardown off|on`, flaga `/mnt/persist/pmcp/TEARDOWN_SHIM_OFF`).
- Enkoder VW zostaje przy fabrycznej ścieżce MOST: nadzorca zabiera mu kanał i oddaje przez `dmdt`. Ścieżka enkodera
  przez nasze dowiązanie (`dm-path`) zostaje tylko na kartach eksperymentalnych (A226).
- Logi CarPlay leżą w `/mnt/ota/pmcp/logs` (`bridge.log`, `events.log`, `sup.log`, `diag.log`, `launcher.log`), najwyżej
  512 KB, a przy wolnym miejscu poniżej 1 MB nic się nie zapisuje; w `/ramdisk` nie ma logów. „CP save log” je kopiuje
  (razem z plikami `most-src/`: `owner`, `wired.session`, `wireless.session`, `isotx2`, `consumer`); „6. Delete saved logs” je czyści.
- Android Auto sam pisze do MOST (feeder, „direct”); wyboru wyjścia przez most CarPlay już nie ma, a przycisk 3 usuwa
  linię `PMCP_AA_OUTPUT` zostawioną przez wcześniejszą kartę w `/mnt/persist/pmcp/aa-extra.conf`.
- „5. Remove everything” usuwa wszystko (carplaymaps, znaczniki); drzewo jest znowu fabryczne.
- Zanik zasilania w trakcie 2 albo 1 na instalacji wcześniejszej karty z mathsls: pod ścieżką nadzorcy zawsze jeden z dwóch
  sprawdzonych mostów, `carplay-cluster-supervisor` jeden z dwóch sprawdzonych nadzorców, dio_manager jeden z dwóch
  wrapperów (`fault_inject.sh`, `PMCP_FAULT_SCOPE=bridge`); ten sam przycisk jeszcze raz kończy.
- Testy: `run_tests.sh` sekcja [57] (domyślna instalacja, instalacja wcześniejszej karty z mathsls z wyborem i bez,
  resztki, przyciski teardown, linie wrappera, log CP, dokładny powrót do fabryki).

## Pakiety i wspólna karta eksperymentalna (2.2.2)

- **Pakiety.** Każda karta instaluje listę pakietów. Opisy pakietów CP, AA i JAR-a wl są w `installer/packages.json`,
  WL ma własny `wlcp/package.json`. `build_sd.py` sprawdza te opisy i zapisuje po jednej linii `PKG` na pakiet do
  `pmcp.sh`. Na karcie te linie są też w `PMCP_PACKAGES.txt`. Ten plik jest na liście w `PMCP_CARD_MANIFEST.txt`,
  a linie manifestu dalej mają postać `SHA ROZMIAR ŚCIEŻKA`. „1. Install all” usuwa wszystko, potem instaluje pakiety z tej listy po kolei.
  Build odrzuca listę, która nie daje tych samych kroków co wcześniej.
- **Rejestr.** `carplaymaps/INSTALLED` ma jedną linię na każdy zainstalowany pakiet (`id wersja card=...`). „Status”
  pokazuje go na każdej karcie. „Remove everything” usuwa go razem z `carplaymaps`.
- **Pojedyncze pakiety.** Karta eksperymentalna ma akcję `pmcp.sh pkg-install <id>`, na razie bez przycisku. Akcja:
  - sprawdza pliki pakietu na karcie;
  - odmawia na fabrycznym radiu;
  - odmawia, gdy w rejestrze brakuje wymaganego pakietu (np. `ui` wymaga `rg` w wersji 202612172334 lub nowszej).

  Pakiety Java zmieniają zestaw jednym `mv`. `pkg-install map` instaluje zawsze główny układ mapy
  (`map-square-kf10`), tak jak „1. Install all”.
- **WL w rejestrze.** Przyciski na ekranie WL (instalacja, odinstalowanie) nie zapisują `INSTALLED`. Linia `wl`
  pokazuje tylko ostatni krok WL wykonany przez ten instalator. Po nieudanym kroku WL linia ma postać
  `wl unsure failed=...`. „Status” pokazuje wersję WL i czy działa (plik pid `wlcpd`); pełny status WL jest na
  ekranie WL.
- **Wspólna karta eksperymentalna.** Budowanie z `PMCP_WL_CARD_TREE=<drzewo karty WL>`. Pliki `wlcp/`,
  `WLCP_CARD_MANIFEST.txt` i `WLCP_README.txt` są kopiowane bajt w bajt. Build odrzuca drzewo, gdy:
  - jego wersja nie jest wersją przypiętej paczki WL;
  - pliki w `wlcp/` różnią się od plików z paczki;
  - `wl-screen.json` lub `package.json` jest błędny.

  Przyciski WL są na ekranie „WL” (=>M.I.B.<= -> WL), generowanym z `wlcp/menu/wl-screen.json`. „1. Install all”,
  „Remove everything” i przycisk usuwania logów uruchamiają też `wlcp/wlcp.sh` z karty, tak jak na karcie
  wydania. `card1_swap.py` i `verify_card.py` sprawdzają oba manifesty.

## Flagi i ustawienia (Flags and settings)

Wszystko, co kod CarPlay (CP) i Android Auto (AA) czyta na jednostce jako przełącznik albo ustawienie. Ścieżki bez
katalogu leżą w `/mnt/persist/pmcp`. Plik-flaga działa przez to, że istnieje; jego treść nie ma znaczenia. „Remove
everything” i „1. Install all” usuwają cały `/mnt/persist/pmcp`, czyli przywracają domyślne wartości wszystkiego z tej
listy.
Tylko „1. Install all” zapisuje potem z powrotem cztery wybory ze strony ustawień: `AID_MAP_OFF`, `AID_TIME_ARRIVAL`,
`ROAD_NAME_NEXT` i poprawne `AID_SCALE_AA` (po jednej linii `PMCP_SETTING_KEPT`; nieudany zapis to
`PMCP_SETTING_NOT_KEPT`, a nie nieudana instalacja; instalacja przerwana przed wgraniem mapy je traci).

Karta eksperymentalna pokazuje je przyciskiem GEM `pmcp_advanced` → `diagnostics` → „Flags and settings (read-only):
every feature flag and config value on the unit” (`pmcp.sh flags`). Przycisk nie ma własnej listy. Każdy pakiet
instaluje listę flag (`FLAGS 1`, generowaną przy budowie z tych samych tabel, których używa jego kod), a przycisk czyta
je ze stałych ścieżek: CP `carplaymaps/FLAGS` (`installer/cp_flags.py`, na każdej karcie, kładą ją Install all i menu
główne 2), AA `carplaymaps/aa/FLAGS` (`aa/unit/FLAGS`, instalowana z zestawem AA, także gdy zestaw się nie zmienia; nie
wchodzi do id zestawu, bez próby) i WL `/mnt/app/wlcp/bt/FLAGS` (karta WL). Dla każdego pakietu: nagłówek (`CP:`, `AA:`
z id zestawu AA, `WL:`), wersja, potem jedna linia na pozycję, `NAZWA: on|off|<wartość> (default <d>)`, ucięta do 48
znaków; dalej, dla każdego katalogu wskazanego w liście (`dir`), pliki, których żadna lista nie zna (tylko nazwy), na
końcu `PMCP_FLAGS_OK`. Pozycja z dwóch list pojawia się raz. Pakiet bez listy: `no flag list (older install)`, lista
w innym formacie: `flag list unreadable`. Przycisk niczego nie zmienia. Wartości: tylko klucze wskazane w liście, tylko
krótkie słowa lub liczby, nigdy klucz wyglądający na adres, klucz, SSID, numer seryjny czy nazwę; nieznane pliki tylko
z nazwy. Tabele poniżej to inwentarz (lista CP z nich wynika; konfiguracji AA pokazuje lista AA).

**CarPlay**

| Nazwa | Ścieżka, rodzaj | Domyślnie | Co robi | Kto ustawia | Karty |
|---|---|---|---|---|---|
| `MAP_LAYOUT` | `/mnt/app/carplaymaps/VARIANT`, treść pliku | `map-square-kf10` | który układ mapy (`core.so`) jest zainstalowany | „1. Install all” (`map-install`), przyciski keyframe A/B na kartach eksperymentalnych (`switch`) | wszystkie; A/B tylko exp |
| `DISABLED` | plik-flaga | off | wyłączenie z karty ratunkowej: blok `lsd.sh` nie ładuje naszych JAR-ów, supervisor MOST i hook AA nie startują | karta ratunkowa; usuwają „Try again”, „1. Install all”, `java-on` | wszystkie |
| `TEARDOWN_SHIM_OFF` | plik-flaga | off | wrapper dio_managera nie ładuje `pmcp-teardown.so`, od następnego startu | GEM diagnostics „Teardown shim: off/on” | wszystkie z shimem |
| `DM_PATH` | `/mnt/system/etc/eso/production/displaymanager.json` | `factory` | ścieżka MOST enkodera VW: `factory` albo `pmcp` (nasz link `/dev/pmcp-isoTX2`), od następnego startu | GEM experimental „VW encoder: …” (`dm-path`) | exp |

**Android Auto**

| Nazwa | Ścieżka, rodzaj | Domyślnie | Co robi | Kto ustawia | Karty |
|---|---|---|---|---|---|
| `AA_DISABLED` | plik-flaga | off | wrapper gal uruchamia fabryczny gal (bez hooka, bez mapy AA na AID) | nikt (tylko ręcznie); usuwa go AA remove | wszystkie |
| `PMCP_AA_CAPTURE_S` | `aa-extra.conf`, klucz=wartość `0`/`60` | 0 | feeder nagrywa pierwsze N s wideo z telefonu do `aa-stream.h264` przy każdym połączeniu | GEM experimental „AA record” (`aa-capture`) | exp |
| `PMCP_AA_SEC_REASSERT` | `aa-extra.conf`, klucz=wartość `0`/`3` | 0 | hook AA oddaje klastrowi fokus po zmianie na głównym ekranie (test kamery cofania) | GEM experimental „AA cluster re-grant” (`aa-regrant`) | exp |
| `PMCP_AA_KEEPALIVE_MS` | `aa-extra.conf`, klucz=wartość `0`/`1000` | 1000 (domyślne feedera) | obrazy „nic się nie zmieniło”, gdy telefon nic nie wysyła, żeby AID nie gubił mapy | GEM experimental „AA map keep-alive” (`aa-keepalive`) | exp |
| ustawienia feedera | `/mnt/app/carplaymaps/aa/feeder.conf`, klucz=wartość | wartości karty | `PMCP_AA_MODE`, `PMCP_AA_SETTLE_MS`, `PMCP_AA_SYNC_HOLD_MS`, `PMCP_AA_SYNC_REPEAT_MS` (stałe, sprawdzane hashem) | instalowane z zestawem AA | wszystkie z AA |
| ustawienia hooka gal | `/mnt/app/carplaymaps/aa/gal-hook.conf`, klucz=wartość | wartości karty | klucze `GAL_` hooka MacsInSpace: protokół 1.7, strumień klastra 800x480, marginesy, `GAL_PMCP_RG` (stałe, sprawdzane hashem) | instalowane z zestawem AA | wszystkie z AA |

**Strona ustawień** (App-Connect → Settings → AID navigation configuration, paczka `ui`; działa od razu, bez karty)

| Nazwa | Ścieżka, rodzaj | Domyślnie | Co robi | Kto czyta | Karty |
|---|---|---|---|---|---|
| `AID_MAP_OFF` | plik-flaga | off | „Navigation map on AID: Off”: supervisor nie bierze kanału AID (oddaje go od razu); feeder AA v23 tak samo | `pmcp-most-sup` (co 0,5 s), `aa-most-feeder` | wszystkie |
| `AID_TIME_ARRIVAL` | plik-flaga | off | „Time on AID”: godzina przyjazdu zamiast pozostałego czasu (CarPlay) | `rg` (najwyżej raz na sekundę) | wszystkie |
| `ROAD_NAME_NEXT` | plik-flaga | off | „Road name on AID”: ulica następnego manewru zamiast bieżącej (CarPlay) | `rg` (najwyżej raz na sekundę) | wszystkie |
| `AID_SCALE_CP` | treść pliku `100`/`90`/`80` (jedna linia) | 100 (brak pliku; cokolwiek innego = 100) | bez wiersza na stronie ustawień od 2026-12-23 (iPhone to ignoruje): fizyczny rozmiar ekranu wysyłany do telefonu, 240x144 mm * 100/procent (90 = 267x160 mm, 80 = 300x180 mm): więcej mapy, mniejsze napisy; od następnego połączenia telefonu | bezprzewodowo: `airplayd` z kompilacji WL, której `wlcp/bt/FLAGS` ma linię `feature|aid-scale`; przewodowo: `core.so` (później) | wszystkie |
| `AID_SCALE_AA` | treść pliku `100`/`90`/`80` (jedna linia) | 100 (brak pliku; cokolwiek innego = 100) | „AID map scale (Android Auto)”: DPI strumienia dla zegarów 138 * procent/100 (90 = 124, 80 = 110); od następnego połączenia telefonu | hook gal g4 (`7e1c0eba`, przy każdym starcie gal) | wszystkie z AA |
| `native-speedlimit-mode` | treść pliku `off`/`turnto`/`street` | `off` (brak pliku) | natywny limit prędkości VW (paczka `sl`); także `pmcp.sh speedlimit-mode`; karta ratunkowa go usuwa | `sl` | wszystkie z `sl` |
| `pmcp-ui-off (RAM)` | `/ramdisk/pmcp-ui-off`, plik-flaga | off | strona ustawień zostaje fabryczna do następnego startu | `ui` | wszystkie (tylko ręcznie) |

**Przestarzałe (Obsolete)** (funkcje już usunięte; instalator nadal zna te pliki, a „1. Install all” je usuwa)

| Nazwa | Czym było |
|---|---|
| `most-bridge`, `most-sup` (+ `.pmcp-new`) | wybór mostu i supervisora (mathsls / pmcp-most) na kartach do 2.2.1 |
| `aa-capture` | znacznik przechwytu nawigacji AA 1.7 ze starszych kart: `pmcp.sh` go usuwa i nigdy nie zapisuje, ale wrapper gal nadal raz by go wykonał |
| `PMCP_AA_OUTPUT=` w `aa-extra.conf` | wybór wyjścia AA (direct / ring), usunięty 2026-12-17; feeder v24 go ignoruje |
| pliki mostu mathsls | `carplaymaps/dio_manager.wrapper.sh`, `carplaymaps/bridge/mathsls`, `carplaymaps/bridge/carplay-cluster-supervisor.mathsls` |

**Pliki pomocnicze (nie ustawienia)**: `ok.*`, `trial.*`, `aa-ok.*`, `aa-trial.*` (znaczniki prób), `last-boot`,
`boot.log(.1)`, `gem.log(.1)`, `aa-stream.h264*` (nagrane wideo z telefonu), `wifi-test.log(.1)`, `*.pmcp-new` (kopie
robocze), a w `/mnt/app/carplaymaps`: `HMI_BOOT`, `aa/AA_BOOT`, `INSTALLED`, `PMCP_VERSION`. `pmcp.sh flags` tylko je
liczy; wypisuje je „Status details”.

## Testy na hoście

`installer/test/run_tests.sh SD_BUILD mksh ksh` (z `PMCP_RESCUE_SD=<karta ratunkowa>`): drzewo jednostki z backupu (prawdziwe
`lsd.sh`, `dio_manager`, `jars`, sterownik iAP2, `iap2.cfg`; `lsd.jxe` jako plik o właściwym rozmiarze),
shelle `mksh` (rodzina pdksh, jak QNX) i `ksh` (ksh93). Kod wyjścia = liczba nieudanych kontroli. Obejmują m.in.:

- `verify` niczego nie zapisuje; zły wariant, uszkodzony bajt payloadu (też przy niezapisywalnym katalogu logów), uszkodzony self test,
  zły rozmiar `lsd.jxe`, zmieniony `lsd.sh` i obcy mod są odrzucane bez zmian w drzewie;
- pełny łańcuch install → paczki Java (1, 2 i 5 naraz) → system prowadzenia → switch → restore daje drzewo **bajtowo identyczne** z fabrycznym;
- **próbny start na prawdziwym bloku `lsd.sh`** połączony z `pmcp.sh`: próba → start bez potwierdzenia fabryczny →
  „2. Confirm” odrzucone → retry → start w trybie `swdl` niczego nie ładuje i kasuje `last-boot` → potwierdzenie tylko w starcie próbnym →
  potwierdzony zestaw ładuje się zawsze → `DISABLED` wyłącza i blokuje potwierdzenie;
- `lsd.sh` po łatce = fabryczny + jeden blok (sprawdzane `diff`);
- pozostałości (`.carplaymaps-new-*`, `.carplaymaps-old-*`, `*.pmcp-*`, stare znaczniki `ok.*`) sprząta `install`; przerwany `restore`
  (katalog już przeniesiony) nie blokuje narzędzia;
- karta ratunkowa: zdrowe radio bez zmian; radio `JAVA` → fabryczny `lsd.sh`, JAR-y usunięte, `DISABLED`; radio z systemem
  prowadzenia → fabryczny sterownik i `iap2.cfg`, `SYSTEM_ON` i `last-boot` usunięte; brak kopii albo brak `lsd.sh` → uczciwe
  `RESULT=UNSURE` (wynik niepewny);
- menu GEM: liczba skryptów = liczba wpisów menu, składnia, dozwolone akcje, główny przycisk = `map-square-kf10`,
  wersja z ID buildu ta sama w `pmcp.sh`, menu i `BUILD-MANIFEST`.

`installer/test/fault_inject.sh SD_BUILD mksh`: test zaników zasilania (wyżej).

Czego testy hosta nie pokrywają: ścieżki QNX (`on -f mmx`, `mount`, `slay`, tłumaczenie ścieżek `/net/mmx`) i fabryczny `sha1sum`
są w trybie testowym pomijane (host liczy SHA-1 przez `shasum -a 1`); uprawnienia plików nie są w `snapshot`; łańcuch
`Swdlautorun` → `stuff.sh` jest testowany tylko na skrypcie. Te elementy sprawdzono w aucie.

## Karta ratunkowa (paczka 0)

Osobna karta (`installer/build_rescue.py`, instrukcja `PMCP_RESCUE_README.txt` na karcie). Uzbrojony `Swdlautorun.txt` →
radio samo wchodzi w tryb aktualizacji (`RUN_MODE=swdl`; nasz blok nic wtedy nie ładuje) → M.I.B. 3.6.0 `stuff.sh` →
`pmcp-rescue/pmcp-rescue.sh`:
- fabryczny `lsd.sh` z `/mnt/app/carplaymaps/rollback/`;
- usunięcie naszych JAR-ów;
- `/mnt/persist/pmcp/DISABLED`, usunięcie `last-boot`;
- system prowadzenia: fabryczny sterownik iAP2 i `iap2.cfg` z kopii (po rozmiarach; zna oba nasze sterowniki: 743,196 B
  z v1.0–v1.3 i 743,272 B z v1.4), usunięcie `SYSTEM_ON`.

Obraz (etap A) zostaje, resztę sprząta potem „5. Remove everything” w GEM. Na zdrowym radiu bez pmcp skrypt nic nie zmienia, tylko zapisuje log
`PMCP_RESCUE_LOG.txt` (`=== PMCP RESCUE start ===` … `RESULT=OK` albo `RESULT=UNSURE` … `=== PMCP RESCUE end ===`).
Autorun M.I.B. w trybie aktualizacji P4512 działa bez interakcji z HMI (sprawdzone w aucie).

Do v1.3 karta była po polsku (`pmcp-ratunek/`, `PMCP_RATUNEK_LOG.txt`, `WYNIK=OK` / `WYNIK=NIEPEWNY`); pomocniki kopiowania
czytają obie nazwy logu. Karta ratunkowa sprzed v1.4 działa dalej w radiu ze sterownikiem z v1.3, ale **nie** przywraca
sterownika z v1.4 (zna tylko 743,196 B): po aktualizacji do v1.4 zrób nową kartę ratunkową (pomocnik kopiowania, opcja 2).

Po użyciu M.I.B. rozbraja kartę (`Swdlautorun.txt` → `_Swdlautorun.txt`), więc nie zapętli się. Ponowne uzbrojenie na
komputerze (pomocnik kopiowania, opcja 3, albo ręczna zmiana nazwy). Od v1.2.0 instalator nie wymaga testu karty ratunkowej
przed akcjami Java; jest zalecany, nie wymuszany.

## Zabezpieczenia startu J9 z naszymi JAR-ami

Klasy w wersji 46, odwołania sprawdzone względem klas `java/*` jednostki (RefCheck), każde wywołanie z kodu fabrycznego osłonięte
(narzędzia w [`buildtools/`](../../buildtools/)). Skrypty używają konstrukcji ksh z instalatora mathsls (backticki, `while read`,
heredoc, `case`, `read` z przekierowaniem). Zabezpieczenie na wypadek błędu: próbny start z ręcznym potwierdzeniem, potem karta
ratunkowa. Czarny ekran w starcie próbnym (przed „2. Confirm”): pokrętło głośności 10 s, następny start jest bez naszych JAR-ów.
