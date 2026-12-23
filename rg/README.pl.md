# Paczka E: natywne prowadzenie (paczka `rg`, port tomasz-twardzicki MU1427 v1.2.0 na MU1161)

[English version: README.md](README.md)

Stan: **działa w aucie (MU1161 + AID 791, październik 2026): ETA, dystans do celu i strzałka manewru (po ruszeniu);
pasy z pasami do zawracania od v1.3.0 (2026-10-31); w v1.4 także strzałka na starcie trasy, nazwa ulicy i pasek odległości
przed manewrem (test w aucie 2026-11-04).** Autor rozwiązania: tomasz-twardzicki (GPL-3.0-or-later), dekoder i nazwy typów
manewrów iAP2 wg luka-dev; tablica manewrów dla strzałek zastępczych: harman-f; baza mapy: omonob.
Źródła: `upstream/tomasz` @ `024dd159` (MU1427), `7925a83` (pasy MU1367 v1.4.0), `1d69473` (MU1367 v1.4.3),
`d20527f` (MU1367 v1.4.4), `MU1367-v1.4.5` / `MU1367-v1.4.6` (`6610cbb`, `d680311`).

Od v1.4 jest **jedna** paczka Java prowadzenia, `rg`, budowana przez `rg/build.sh <profil> <lsd.jar> <katalog> lanes-uturn-asf-m` (od v1.5.0 `lanes-uturn-asf-m-aa`, od v1.7.0
`lanes-uturn-asf-m-aa-r`; plik na radiu `pmcp-rg-<sha8>.jar`, w v1.7.x `pmcp-guidance7.jar`).
Zawiera wszystko, co niżej: port MU1427, jego pasy, nasze pasy do zawracania, jego pasek odległości / nazwę ulicy /
odzyskiwanie strumienia i strzałki zastępcze. Paczek `rg` (bez pasów) i `rglu` z v1.3 już nie ma; `java-update` (przycisk 4)
zastępuje je, a także eksperymentalne `rglua`, `rgluasf`, `rgluasfa`, `rgluasfm`, `rgluasfma`, tą paczką `rg`.

Daje na AID:
- strzałki i dystans do manewru w widoku „strzałki” i na HUD (także na starcie trasy i przy skrętach na rondzie, zob.
  strzałki zastępcze niżej);
- dystans i czas do celu na pasku nad mapą;
- natywne pasy ruchu VW, także pasy do zawracania (gdy aplikacja w telefonie wysyła pasy, a w VW włączone są pasy ruchu);
- pasek odległości VW (odliczanie) przed manewrem i nazwę bieżącej ulicy.

## Składniki

| Plik | Skąd | SHA-256 | Gdzie w radiu |
|---|---|---|---|
| `ipod-drvr-iap2.so` (743,272 B) | łańcuch łatek Tomasza na **naszym** sterowniku (`76926bde…`, 743,196 B, wydawany w v1.0–v1.3) + nasza bramka logu (`rg/driver/`) | `519ea3c5…` | `/mnt/app/armle/lib/dll/` |
| `iap2.cfg` (6,079 B) | **nasz** fabryczny + jego `[ident]` | `c61407d9…b491` | `/mnt/system/etc/mm/` |
| `rgi-observer` (13,552 B) | nasz czytnik `pmcp-r1` (`rg/reader/reader.c`, pochodny od jego `release/reader.c`), gotowa binarka w `rg/reader/prebuilt/` | `3166df9b…` | `/mnt/app/carplaymaps/rg/` |
| `pmcp-guidance.jar` (47,817 B) | `pmcp-rg.jar` z `rg/build.sh … lanes-uturn-asf-m`: jego `PatchLive` na **naszych** klasach NavSD + jego helpery i funkcje, nasze zmiany, potem nasz `patcher/GuardLive.java` (każde wywołanie `LiveBridge` osłonięte) | `13ca11c4…` | `/mnt/app/eso/hmi/lsd/jars/` |

Do v1.3 czytnikiem była gotowa binarka Tomasza `rgi-observer` (16,606 B, `b683cef7…`), a JAR-em `pmcp-rg.jar`
(`717fb53c…`, bez pasów) albo `pmcp-rglu.jar` (`72ab7221…`, pasy + pasy do zawracania). Bez trybu `rg/build.sh` dalej daje
bajt w bajt bazowy `717fb53c`.

## Dowody zgodności

1. **Sterownik:** nasz fabryczny `ipod-drvr-iap2.so` (`7149a3e7…`) po podstawieniu bloku usage z MU1427 (0xae3f0–0xae48f:
   DATE, wersja `61.1`/`61.4`, TAGID, CRC debuglink) ma **dokładnie** hash fabrycznego sterownika MU1427 (`0ac13f43…`).
   Kod jest więc bajtowo ten sam.
2. Łańcuch Tomasza (`patch-driver.py` → `patch-publication.py` → `patch-activation.py`, clang ARM + pyelftools 0.31) na tym
   pliku odtwarza **bit w bit** jego wydany sterownik `3760797a…`.
3. Nasz wynik = jego wynik z naszym blokiem usage. Różnice względem naszego stocku: nagłówek programu ELF (0x94–0xb1),
   6 hooków (0x63f0, 0x909c, 0x9260, 0xe138, 0x10ba8, 0x133a0), dopisany kod (3,271 B). Sprawdzane automatycznie w `build.sh`.
4. **JAR:** 5 z 6 klas NavSD MU1161 = MU1427 bajtowo, `LaneGuidance` = MU1427 + jedna poprawka serializacji (hook na wejściu
   metody pasuje). `PatchLive` przeszedł wszystkie swoje asercje, a jego `TestLive` na naszych klasach: **123 asercje OK** (jak u niego).
5. **Czytnik** (binarka Tomasza, v1.0–v1.3): importuje tylko `libc.so.3`. Wszystkie 43 silne importy są w libc K4525 (`485e2a50…`, wyjęta z `mifs-stage1` K4525).
   3 słabe (`_Jv_RegisterClasses`, `__register_frame_info`, `__deregister_frame_info`) to kod startowy kompilatora.
   Libc MU1161 nie mamy (backup bez stage1); w radiu działał od v1.0.

## Instalacja (przyciski GEM)

Wszystko to robi przycisk „1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)” na
ekranie głównym. Pojedyncze kroki w `pmcp_advanced` → `features`:

1. „Route guidance system on (iAP2 driver, iap2.cfg, reader)”: zapisuje fabryczny sterownik i cfg w `carplaymaps/rollback/`
   (hash), podmienia sterownik i cfg (remount `/mnt/app` i `/mnt/system`), instaluje czytnik, na końcu znacznik
   `rg/SYSTEM_ON`. Nie dotyka HMI; najgorszy skutek: problem z CarPlay/iPod, który cofa „Route guidance system off (factory
   iAP2 driver and iap2.cfg)” albo „5. Remove everything (back to factory files)”.
2. „On rg: route guidance: arrows, lanes, distance bar, street, ETA (needs Route guidance system)”: JAR przez mechanizm
   Java z próbnym startem.
3. Aktualizacja z wcześniejszej karty: robi ją główne „1. Install all” (najpierw usuwa wszystko, potem instaluje wersje z tej karty); osobnych przycisków nie ma. Akcja `rg-update` podmienia
   tylko sterownik v1.0–v1.3 `76926bde…` i czytnik Tomasza `b683cef7…` (kopia robocza, hash, kopie fabryczne zostają;
   wcześniej „Status” pokazuje „Route guidance system: old”). Akcja `java-update` tworzy jeden nowy zestaw, w którym `rg`, `rglu` albo wariant eksperymentalny staje się tą paczką `rg`
   (nowa nazwa pliku JAR, więc stary zestaw zostaje nietknięty, aż przełączy się `HMI_BOOT`; jeden start próbny, potem
   „2. Confirm”).
4. Czytnik startuje z naszego bloku `lsd.sh` w tle, tylko gdy jest `SYSTEM_ON` i zestaw Java się ładuje
   (z argumentami Tomasza: `start-live /dev/ipod0/rgi-events /ramdisk/carplay-route-guidance`).

## Różnice wobec Tomasza i rzeczy do zrobienia

- Format czasu: jak u Tomasza, AID domyślnie pokazuje czas pozostały (decyzja projektowa: nie zależy od strefy czasowej
  telefonu). Godzina przyjazdu na zdjęciu `IMG_1083` (18:42) to fabryczna nawigacja VW, nie nasza ścieżka. Od RC po 2.2.1
  wiersz ustawień „Time on AID” = Arrival time (`/mnt/persist/pmcp/AID_TIME_ARRIVAL`, rg/lanes/eta.py, `AidTimeMode.java`)
  wysyła `timeInfoType` 1 z godziną przyjazdu w czasie auta: zegar radia (cel daty HMI, ten sam obiekt co fabryczny
  `ASLTimeAndDateServiceTarget`) plus sekundy do celu z telefonu, do najbliższej minuty, z przejściem przez północ;
  12/24 h jak fabryczne `setTimeInfo`. Brak zegara auta = czas pozostały. Tylko CarPlay.
- Jego instalator przyjmuje tylko MU1427. Nasz jest własny (pmcp), z hashami zamiast samych rozmiarów.
- Jego czytnik kończy się na dobre, gdy odczyt ze sterownika się zawiesi; nasz nie (czytnik `pmcp-r1` niżej).
- Ograniczenie prędkości: prowadzenie iAP2 nie przenosi liczbowego ograniczenia prędkości (badania
  [maxim-smirnov/mhi2-carplay-cluster](https://github.com/maxim-smirnov/mhi2-carplay-cluster) na iOS 26.6/27), więc nie ma
  czego przekazać do licznika VW.

## Natywne pasy ruchu VW z zawracaniem (od v1.3.0)

Port pasów ruchu Tomasza z MU1367 v1.4.0 (`upstream/tomasz` @ `7925a83`, w aucie u niego działa). Pliki `rg/lanes/stage.py`,
`LaneData.java` i `TestLanes.java` są skopiowane bez zmian i przypięte hashami. `apply_lanes.py` uruchamia jego `stage.guidance()`
na tych samych przypiętych źródłach mostka co wersja bazowa; źródła mostka na `7925a83` są bajt w bajt te same co na `024dd159`.

- Dane: iAP2 RouteGuidanceLaneGuidanceInformation `0x5204` (już w naszym `iap2.cfg` i czytniku).
- Do AID przez fabryczny `LaneGuidance.computeFullLaneGuidanceList`: dwa wywołania `getLaneGuidance` -> `laneIterator`,
  `getRouteGuidanceState` -> `descriptorRouteState`, `isSetupLaneGuidanceActive` -> `lanesVisible` (patcher sprawdza 2/1/1;
  nasza klasa ma ten sam układ). Fabryczne okno 6 pasów, ustawienie „pasy ruchu” w menu VW działa dalej.
- `GuardLive ... lanes`: 6 osłoniętych wywołań w `LaneGuidance`; przy błędzie pomocnika `laneIterator` i `lanesVisible`
  wracają do fabrycznych `getLaneGuidance()` / `isSetupLaneGuidanceActive()`.
- Pasy do zawracania: tablica pasów Tomasza nie ma strzałki zawracania. `rg/lanes/uturn.py` (na kopiach roboczych, jego pliki
  zostają bez zmian) mapuje pas do zawracania na symbole pasów VW 114 (w lewo) i 146 (w prawo) i dopisuje te przypadki do
  `TestLanes`. Sprawdzone w aucie (MU1161 + AID 791, 2026-10-31): pas do zawracania ma własną strzałkę.
- Pasy pokażą się tylko, gdy aplikacja w telefonie je wysyła i w VW włączone są pasy ruchu.

## Pasek odległości, nazwa ulicy i odzyskiwanie strumienia (v1.4)

Trzy funkcje z MU1367 v1.4.3 tomasz-twardzicki (`upstream/tomasz` @ `1d69473`, `MU1367/integration/src/guidance`), nałożone
przez `rg/lanes/asf.py` jako liczone zmiany na nasze źródła z pasami i zawracaniem:
- **a**: natywny pasek odległości VW przed manewrem (`ArrowProgress`): okno 200 m, 2000 m dla zjazdów z autostrady
  (typy iAP2 8/22/23), tylko dla fabrycznych elementów głównych `verifiedBapBargraphSetting`.
- **s**: bieżąca ulica w polu „skręć w” VW (`RoadName`, 7. łatana klasa NavSD `TurnToInfo`, osłonięta jak pozostałe: przy
  błędzie tekst fabryczny).
- **f**: `FeedRecovery`: błąd odczytu skrzynki nie zatrzymuje już prowadzenia do następnego startu; ponowna próba po 1 s od
  świeżej bazy, pierwszy błąd w `failure-first.txt` (maks. 768 B).
- Niewzięte z v1.4.3: strzałka zastępcza Tomasza, nowe kodowanie pasów, LaneEvidence, diagnostyka przejmowania.
- Testy: jego TestArrow / TestRoad / TestRecovery (skopiowane bez zmian, przypięte), obok TestLive i TestLanes.

## Strzałki zastępcze (v1.4)

`rg/lanes/maneuvers.py`. `LiveModel.map()` Tomasza nie pokazuje strzałki, gdy iOS pominie pole (kąt zjazdu, typ
skrzyżowania, strona ruchu); najbardziej widać to na starcie trasy (typ 11 bez kąta), gdzie pierwsza strzałka pojawiała się
dopiero przy drugim manewrze. Wszystko, co ścisłe mapowanie już mapuje, zostaje dokładnie takie samo; uzupełniane są tylko
jego wyniki „bez strzałki” (main 0), według harman-f/mhi2_altscreen_carplay `MibrRgiManeuvers.java` (git `c01bbdc`, Skoda
MU1440, te same elementy główne VW BAP, GPL-3.0): start trasy / zjazd z promu bez kąta -> prosto, skręty bez typu
skrzyżowania -> kierunek samego typu, brak strony ruchu -> ruch prawostronny, zjazdy bez kąta -> lekko w stronę ruchu
(ruch prawostronny, gdy strony brak: auto jeździ w Polsce). Typ skrętu na rondzie (skrzyżowanie 1) staje się symbolem ronda
z kierunkiem zjazdu zamiast zwykłego skrętu. Zmiana autostrady (51) i zjazdy z ronda 28-46 bez kąta zostają puste (bez
zgadywania). Pasek odległości pokazuje się też przy tych strzałkach. Test: `TestManeuvers` (każdy typ x skrzyżowanie x
strona x próbka kąta: wyniki ścisłe bez zmian, tylko używane elementy główne VW; strzałki zastępcze; start trasy od
początku do końca). Zestaw `TestLive vectors` Tomasza porównuje z jego ścisłym mapowaniem i na tym JAR-ze ma prawo się
różnić. Przycisk GEM „RG last maneuver” pokazuje ścisłe mapowanie; gdzie jest main 0, paczka `rg` może jeszcze pokazać
strzałkę zastępczą.

## Przeliczanie trasy, strzałka zastępcza, strona zawracania, nazwy Map Apple (v1.7.0, MU1367 v1.4.5/v1.4.6)

`rg/lanes/v146.py` (tryb budowania `lanes-uturn-asf-m-aa-r`, po `aa.py`) przenosi poprawki prowadzenia CarPlay z MU1367
v1.4.5 (tag `MU1367-v1.4.5`, Java z v1.4.5-e `6610cbb`) i v1.4.6 (tag `MU1367-v1.4.6`, Java z v1.4.6-e `d680311`)
tomasz-twardzicki jako liczone zmiany na naszych źródłach. Jego `GuidanceEvidence.java` i testy (`TestReroute`,
`TestSourceName`, `TestUturnSide`, `TestPlaceholder`, `TestQuietQnx`) są skopiowane bez zmian do `rg/lanes/v146/`
i przypięte hashem. Ani u niego („no vehicle result”), ani u nas jeszcze nie sprawdzone w aucie.

**Od v1.7.0, Android Auto 1.1 (audyt A171):** w trybie `lanes-uturn-asf-m-aa-r` budowanie uruchamia też
`rg/lanes/aa11.py` (po `v146.py`). Hook AA wysyła teraz nazwę drogi, pasy oraz dystans i czas do celu z Google Maps;
LiveBridge publikuje je przy Android Auto tylko wtedy, gdy `com.pmcp.kv.KombiView.mapShown()` = 0, czyli AID nie
pokazuje mapy AA (datapool 1110045, który w jeździe 2026-11-11 śledził każde przełączenie widoku; nieznany widok też
ukrywa). Ukryte: pusty TurnToInfo, brak pasów, DistanceToDestination / TimeToDestination nieważne; strzałka i dystans
do manewru zostają. Zmiana widoku wysyła te cztery funkcje ponownie przy następnym takcie 250 ms. Test:
`rg/lanes/TestAa11.java` (`AA11_PASS`). Plik na karcie `pmcp-rg-<sha8>.jar` (v1.7.x: `pmcp-guidance7.jar`).

- **Przeliczanie trasy.** Przeliczenie przychodzi jako stany trasy 1, 5, 0, 3, 1 w około pół sekundy, potem nowa lista
  zaczyna się od kroku startu z 0 m. Dotąd to była nowa trasa: dystans, pasek, ulica i przyjazd znikały. Teraz licznik
  pokazuje symbol VW „wyznaczanie trasy” (`CALC_ROUTE`, element 9), a dystans, pasek, ulica i przyjazd zostają, aż
  telefon poda prawdziwy dystans. Po powrocie telefonu do prowadzenia (stan 1) to czekanie trwa najwyżej 20 s albo 5 s
  ciszy telefonu, potem przytrzymany dystans znika (pmcp: inaczej nasza strzałka startu pokazałaby dystans starej
  trasy). Telefon, który zostaje w stanie 3/5, jest trzymany jak każda cicha trasa, do 180 s (`HOLD_MS`, jak u Tomasza).
  Stop w trakcie przeliczania kończy prowadzenie
  po 1,5 s. Koniec trasy, nowy cel, inna aplikacja, rozłączenie i nawigacja VW dalej czyszczą od razu.
- **Strzałka zastępcza.** Aktywna trasa bez żadnego manewru pokazuje prostą strzałkę `DIRECTION_TO_DESTINATION`
  (element 2) bez dystansu. Nasza różnica: tylko gdy nie ma żadnego znanego manewru i nie przy Android Auto. Znany manewr,
  którego nie mapuje ani ścisłe mapowanie, ani nasze zastępcze strzałki, zostaje pusty (zmiana autostrady, zjazd z ronda
  bez kąta), a start trasy dalej ma naszą strzałkę prosto z dystansem (`maneuvers.py`).
- **Strona zawracania.** Pas z kątem dokładnie 180° nie ma strony: zostaje zawracaniem w lewo (114), chyba że telefon
  poda ruch lewostronny (wtedy 146). Główna strzałka zawracania przy dokładnie ±180° idzie za stroną ruchu, gdy telefon
  ją wysyła; w ruchu prawostronnym to teraz zawracanie w lewo (dotąd w prawo dla +180). Nie dla Android Auto: nasz hook
  AA sam podaje znak kąta (−180 w lewo, +180 w prawo) i zawsze stronę 0, więc jego strzałka się nie zmienia.
- **Nazwy Map Apple.** Niektóre telefony przełączają w jednej trasie „Apple Maps” i nazwę przetłumaczoną („Mapy Apple”).
  Każda zmiana była brana za inną aplikację i czyściła zapamiętane manewry i pasy, których Mapy Apple nie wysyłają
  ponownie. Nazwy ze słowem „Apple” to teraz ta sama aplikacja. `guidance-evidence.txt` dostaje `route_clears source=…
  destination=…` i ograniczony log `source_flips` (czas, stan trasy, co niosła wiadomość; nigdy tekst).
- Testy: pięć jego testów na naszym JAR-ze (`TestReroute`: dwie linie oczekują naszej strzałki prosto na starcie zamiast
  jego pustej; `TestArrow`/`TestRoad` z jego zmianami z v1.4.5) i `TestPmcp146` dla naszych różnic (znak zawracania
  Android Auto, brak strzałki zastępczej dla znanego manewru i przy Android Auto, stare pasy znikają przy przeliczaniu).

## Nazwa drogi na AID: bieżąca lub następna (2.2, zgłoszenie #12)

`rg/lanes/roadnext.py` (tryb `-wl`, po `wl.py`) na przygotowanych źródłach, z `RoadNameMode.java` i `TestRoadNext.java`:
- Wiersz strony ustawień „Road name on AID” (pakiet `ui`) zapisuje `/mnt/persist/pmcp/ROAD_NAME_NEXT` dla **Next road**
  i usuwa go dla **Current road** (domyślnie). `RoadNameMode` sprawdza plik najwyżej raz na sekundę (w międzyczasie
  z pamięci, cofnięcie zegara czyta ponownie); każdy błąd znaczy „bieżąca”.
- Następna droga = droga najbliższego manewru, iAP2 0x5202 klucz 4 (to pole, które `passedRoad()` czyta dla manewrów
  minionych), z tą samą ważnością trasy co bieżąca droga. Gdy manewr nie ma drogi (albo trasa jest przeliczana), pole
  wraca do bieżącej drogi jak dotąd (0x5201 klucz 3, inaczej droga manewru na pewno minionego), inaczej jest puste. Jak dla drogi z 0x5201 brak klucza 4 to stan bez zmian: odświeżenie
  tego samego indeksu manewru bez klucza 4 zostawia drogę, obecny klucz 4 (też pusty) ją zastępuje, nowy indeks zaczyna
  od pustej, a przeliczenie trasy, koniec trasy lub zmiana źródła ją kasują.
- Bez pliku `RoadName.shown()` to dokładnie `RoadName.current()`, więc wynik jest taki jak wcześniej. Android Auto
  (połączenie 3) zawsze pokazuje bieżącą drogę i flaga nie jest czytana (jego hook nie wysyła drogi manewru).
- `adapter-status.txt` zostawia `road_present` bieżącej drogi. Testy: `TestRoadNext` (model, błędy flagi, częstość
  odczytu, prawdziwy łatany etap fabryczny), wszystkie wcześniejsze zestawy bez zmian.

## Trwały log zmian (2.2)

`rg/lanes/rglog.py` (tryb `-wl`, po `roadnext.py`) z `RgLog.java` i `TestRgLog.java`: raz na sekundę
`LiveBridge.status()` (własny wątek mostu) nadal zapisuje `adapter-status.txt` i `guidance-evidence.txt` w RAM, a potem
przekazuje stany (tryb, kontekst, telefon, źródło kabel/wl/aa, błąd, błąd trwały czytnika, prowadzenie, pasy, nazwa
drogi jest/nie ma) i liczniki (porażki, błędy i powroty czytnika, odrzucone, niezastosowane, zmiany źródła, czyszczenia
trasy) do `RgLog`. Zmiana stanu to jedna linia w `/mnt/ota/pmcp/logs/pmcp-rg.log` najwyżej raz na sekundę, same liczniki
najwyżej raz na minutę (scalane), najwyżej 6 linii stanu na minutę (ciągle przełączający się stan liczony jako `flaps=N` w linii następnej minuty), 16 KB, potem jeden starszy `.1`, tylko gdy katalog logów istnieje (jak
`pmcp-kombi-view.log`). Tylko stany i liczby, nigdy nazwa drogi, cel ani inny tekst z telefonu. Każdy błąd jest
połykany. `cp-log-save` dołącza go do logu CarPlay, karta logów kopiuje katalog, „Delete saved logs” go czyści, restore
usuwa.

## Niepełne odświeżenia manewru (zgłoszenie #12, 2026-12-23)

`rg/lanes/sticky.py` (tryb `-wl`, po `eta.py`) z `TestSticky.java`:
- 0x5202 bez typu (klucz 3) to niepełne odświeżenie: przy tym samym numerze manewru zostają typ, strona ruchu, typ
  skrzyżowania i kąt wyjazdu (klucze 3, 8, 9, 11), tak jak wcześniej sama nazwa drogi (klucz 4). Dotąd nazwa zostawała, a
  strzałka zmieniała się w zastępczą „prosto”. Klucz obecny w odświeżeniu wygrywa; komunikat z typem jest pełny.
- Numery mogą się powtarzać: miniony manewr niczego już nie przekazuje, także nazwy drogi (pomysł:
  tomasz-twardzicki, MU1367 v1.6.6-e, `LiveModel`).
- `pmcp-rg.log` dostaje jedną linię `arrow=<main>/<kierunek>` na zmianę pokazanej strzałki, najwyżej jedną na sekundę i 12
  na minutę (`skipped=N` = zmiany niezapisane): typ i numer manewru, `placeholder`, `kept`, czy są odległość i następna
  droga, metry, liczba niepełnych odświeżeń. Same liczby. Strzałka prosto z `placeholder=0` przyszła z telefonu,
  z `placeholder=1` typ nigdy nie dotarł.
- Manifest JAR-a zawiera tylko id budowania: Java odrzuca cały JAR, gdy linia manifestu przekracza 512 bajtów.

## Bramka logu w sterowniku iAP2 (v1.4, `rg/driver/`)

Hook B2 Tomasza zapisuje każdy odebrany komunikat prowadzenia bajt po bajcie do `/dev/shmem/iap2.log`, w wątku odbioru
iAP2, zawsze. `rg/driver/log-gate.S` (76 bajtów, zassemblowane bajty w repozytorium jako `rg/driver/log-gate.bin`,
przypięte) dopisuje do wstrzykniętego segmentu `patch-log-gate.py`, który przestawia jeden skok: log działa tylko wtedy,
gdy istnieje plik `/dev/shmem/pmcp-rgi-debug` (domyślnie wyłączony). Każdy inny bajt sterownika zostaje bez zmian
(sprawdzane). Wynik `519ea3c5…` (743,272 B). Docker ani toolchain QNX nie są potrzebne; `PMCP_GATE_REBUILD=1` assembluje
bajty ponownie w Dockerze (`rg/driver/build-gate.sh`) i musi dać te same bajty.

## Czytnik `pmcp-r1` (v1.4, `rg/reader/`)

Gotowy czytnik Tomasza (`b683cef7…`) kończył się na dobre 1,5 s po tym, jak odczyt ze sterownika przestał dawać dane,
i prowadzenie było martwe do następnego startu radia. `rg/reader/reader.c` (GPL, pochodny od jego `reader.c`; proces
roboczy, sprawdzanie migawek i format skrzynki RGM1 bez zmian) dodaje nadzorcę: gdy odczyt procesu roboczego się zawiesi,
po 1 s zapisuje jeden rekord „invalid”, po 10 s zabija proces roboczy i uruchamia nowy z rosnącym opóźnieniem, a sam nigdy
nie kończy się na dobre. Blokada pliku (`reader.lock`) nie dopuszcza drugiego czytnika do tego samego katalogu. Binarka jest
w repozytorium jako `rg/reader/prebuilt/rgi-observer` (`3166df9b…`, 13,552 B); `rg/reader/build.sh` buduje ją ponownie
w Dockerze (opcjonalnie).

