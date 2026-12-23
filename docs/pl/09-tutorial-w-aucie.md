# Tutorial w aucie: instalacja krok po kroku (Passat B8, MHI2 MU1161, AID 791)

Wersja instalatora: **`pmcp-2.2.2-mu1161-791-…`** (końcówka to czas buildu, RRRRMMDDGGMM, np. `pmcp-2.2.2-mu1161-791-202611291244`; jest w pierwszej linii
`BUILD-MANIFEST.txt`, w `PMCP_INSTRUKCJA.txt` na karcie 1 i na górze ekranu zielonego menu).
Wszystkie napisy zielonego menu są po angielsku (od v1.4); niżej cytowane dokładnie tak, jak na ekranie.

Wszystko robisz **podczas jednej wizyty w aucie**:

```
karta 1:  1. Install all  →  restart  →  test  →  działa od teraz
          (Android Auto jest częścią 1; zob. 13-instrukcja-android-auto.md)
```

Główny ekran karty wydania (GEM → `=>M.I.B.<=`):

1. „1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”
2. „2. Status (read-only)”: po jednej linii dla CarPlay, bezprzewodowego CarPlay, Android Auto, paczek Java, mostu MOST
   i prowadzenia, potem `Problems: none` albo problemy (szczegóły: `pmcp_advanced` → `diagnostics` → „Status details
   (read-only)”)
3. „3. Remove everything (back to factory files)”
4. „4. Delete saved logs: CarPlay and Android Auto (after the log card copied them)”

Nie ma startu próbnego i nie ma nic do potwierdzania. Co zainstalujesz, zostaje zainstalowane od razu. Potem restart.
(Karty eksperymentalne, których wersja zawiera „-exp-”, nadal mają stary start próbny z Confirm. Ten poradnik dotyczy kart wydania.)

Niżej jest `pmcp_advanced` (diagnostyka z „Status details (read-only)”, „Check card and unit (read-only)”, zapis logów, pojedyncze funkcje włącz/wyłącz
z opcjonalną paczką `sl`, „Bridge status (read-only)”, „Teardown shim: off/on”, szczegóły Android Auto).
Od 2.2.1 instalacja dodaje też małą bibliotekę do fabrycznego `dio_manager`, dzięki czemu odpięcie kabla CarPlay kończy
sesję czysto (bez czarnego ekranu). Gdyby po odpięciu CarPlay działał źle: `pmcp_advanced` → `diagnostics` → „Teardown shim: off
(dio_manager without pmcp-teardown.so; from the next unit start)”, potem restart; „Teardown shim: on (default; from the
next unit start)” przywraca bibliotekę. Usuwa ją też „3. Remove everything (back to factory files)”.

## Karty

| Karta | Opis | Co robi | Uwagi |
|---|---|---|---|
| **1 – instalacyjna** | `INSTALL` | M.I.B. 3.6.0 + instalator, wszystko z zielonego menu, jedna akcja naraz | nic nie startuje samo |
| **2 – ratunkowa** | `RESCUE - DO NOT INSERT` | po włożeniu radio **samo** wchodzi w tryb aktualizacji i cofa zmiany Javy | tylko na awarię; nie trzymaj jej w slocie |

Obie karty robi pomocnik kopiowania z paczki wydania (`README-FIRST.txt`). Zawsze **tylko jedna karta w radiu**,
zawsze slot **SD1**.

## Zasady dla każdego kroku

- Zasilanie: prostownik/booster albo pracujący silnik (na zewnątrz). Zapłon ON.
- **Nie przerywaj** akcji w zielonym menu (bez „Wstecz”, nie wyjmuj karty), aż wynik pojawi się na ekranie.
- Każda akcja kończy się linią `PMCP_..._OK` (dobrze) albo `PMCP_FAIL ...` (nic nie zmieniono albo wycofano). Przy `FAIL`
  nic więcej nie naciskaj, zrób zdjęcie ekranu.
- Karta SD w zielonym menu jest tylko do odczytu, więc instalator zapisuje wynik każdego przycisku w radiu
  (`/mnt/persist/pmcp/gem.log`, ok. 64 KB; kopiuje go karta logów; przyciski tylko do odczytu jedynie dopisują tam wynik). **Fotografuj wynik każdej akcji.**
- Wejście do zielonego menu: przytrzymaj **MENU ~10 s** → `=>M.I.B.<=` (od razu nasze główne przyciski, bez dodatkowych kliknięć). Nagłówek musi pokazać
  wersję twojego buildu (`pmcp-2.2.2-mu1161-791-…`); inna wersja = stop.
- „Restart” = **przytrzymaj pokrętło głośności ~10 s** (radio się wyłącza i startuje). Wyłączenie i włączenie auta od razu
  to nie restart (radio jeszcze nie zasnęło).

---

## Krok 1. Install all

1. Włóż **kartę 1**. Zielone menu → `=>M.I.B.<=` (od razu nasze główne przyciski).
2. **„1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”**.
   Najpierw usuwa każdą wcześniejszą instalację (powrót do zweryfikowanych plików fabrycznych; na fabrycznym radiu nie ma
   czego usuwać), potem instaluje od nowa: mapę (`map-square-kf10`, 30 klatek na sekundę z IDR (klatką kluczową) co 10
   klatek, z własnym mostem MOST pmcp-most), system prowadzenia po trasie, paczki Java nai, np, rg, zoom, dn, ui oraz
   Android Auto. Kończy się linią **`PMCP_INSTALL_ALL_OK`**. Przy innym firmware instalator się zatrzyma i niczego nie zmieni.
3. Restart (pokrętło ~10 s).

(`map-square-kf10` to układ domyślny: układ forka mathsls, sama mapa, bliżej kwadratu; tak jak wybrano w testach w aucie
2026-11-29. Po instalacji manewr, ETA i dystans pokazuje natywnie VW.)

Gdy coś jest niejasne, w `pmcp_advanced` → `diagnostics` są przyciski tylko do odczytu, które niczego nie zmieniają:
**„Check card and unit (read-only)”** (kilka sekund, hashe liczy fabryczny `sha1sum` radia), **„Diagnostics (read-only,
photograph the screen)”** (stan radia), „Start timeline” (sekundy od startu radia do CarPlay, MOST, nawigacji),
„RG last maneuver” (co iPhone ostatnio wysłał i jaką strzałkę VW daje ścisłe mapowanie; gdzie jest main 0, paczka prowadzenia
może jeszcze pokazać strzałkę zastępczą, np. na starcie trasy albo na rondzie) i „Navigation diagnostics” (dlaczego nawigacja
VW nie startuje).

## Krok 2. Restart i test

Paczki Java zmieniają start ekranu radia. Nic nie trzeba potwierdzać: zestaw ładuje się przy każdym starcie.

1. Restart (pokrętło ~10 s).
2. Podłącz iPhone'a (CarPlay), włącz Apple Maps albo Google Maps i **uruchom prowadzenie do celu**. Na AID przełącz widok na
   nawigację/mapę. Sterowanie AID w tym aucie (prawa strona kierownicy): **przyciski widoku** (układ licznika), między nimi
   **OK**, obok **góra/dół** (zakładki/menu licznika). Lewa strona kierownicy to asystenci.
   Ustaw zakładkę **Nawigacja** (góra/dół), potem przejdź przyciskami widoku przez układy: mapa CarPlay jest w małej tarczy
   w środku i w dużym układzie na całą szerokość.
3. Sprawdź:
   - radio startuje normalnie (ekran, radio, menu), **CarPlay się łączy** (po kablu; raz odłącz i podłącz) i mapa CarPlay jest
     na AID, nic nie wchodzi pod tarcze i paski VW;
   - pasy: na skrzyżowaniu z pasami wyświetlanie pasów VW na AID (pasy ruchu muszą być włączone w ustawieniach VW i wysyłane
     przez aplikację w telefonie); pas do zawracania ma własną strzałkę;
   - szczegóły prowadzenia: strzałka od razu na starcie trasy, pasek odległości odliczający przed manewrem, nazwa bieżącej
     ulicy i symbol ronda z kierunkiem zjazdu przy skrętach na rondzie;
   - prowadzenie w Apple Maps: mapa CarPlay **zostaje** na AID (NavActiveIgnore); czas i dystans do celu na pasku VW i w lewej
     tarczy; strzałka manewru i dystans do manewru (strzałka pojawia się po ruszeniu). Google Maps pokazuje
     to samo; Waze tylko w wersji beta, publiczna nie wysyła tych danych
     ([tabela aplikacji](../../README.md#carplay-navigation-apps-on-the-aid));
   - muzyka z CarPlay (Spotify/Apple Music): tytuł i wykonawca w widoku mediów AID;
   - widok mapy na AID: **krótkie** naciśnięcie strzałki góra/dół na kierownicy przybliża/oddala (przytrzymanie nic nie robi);
   - dzień/noc: po starcie w dzień ze zgaszonymi światłami (nie AUTO) mapa na AID jest jasna; przy włączonych światłach ciemna;
   - Android Auto, jeśli używasz: w tym starcie podłącz też telefon z Androidem (kabel), uruchom trasę w Google Maps
     ([13-instrukcja-android-auto.md](13-instrukcja-android-auto.md)).
4. Wszystko działa → nic nie trzeba potwierdzać, gotowe. **„2. Status (read-only)”** pokazuje `CP: ... - OK`, paczki Java i `Problems: none`.
5. Coś nie działa albo ekran zostaje czarny → restart (pokrętło ~10 s). Jeśli nadal nie działa:
   **„3. Remove everything (back to factory files)”**, potem restart. Żeby znaleźć funkcję, która sprawia kłopot, włączaj je
   po jednej ([zaawansowane](#zaawansowane-funkcje-po-jednej)). Czarny ekran albo pętla restartów: karta ratunkowa (karta 2, zob. niżej).

**Jeśli na AID nie ma obrazu:**
1. W iPhonie: Ustawienia → Ogólne → CarPlay → to auto → **„Zapomnij to auto”**, podłącz ponownie.
2. Dalej nic: przyciski układu mapy usunięto z menu jako niepotrzebne (instaluje się tylko domyślny
   `map-square-kf10`). Zgłoś problem z „Diagnostics” i logami (układy: [mapa ramki AID](../aid-frame-map.pl.html)).

Najgorszy skutek nieudanej instalacji to brak obrazu CarPlay: zielone menu z „3. Remove everything (back to factory files)”
działa zawsze.

## Aktualizacja z wcześniejszej wersji

Z dowolnego wcześniejszego wydania (testowane z v1.9.0) wygląda to tak samo jak nowa instalacja:

1. Zrób **kartę 1 z tego wydania** i włóż ją.
2. **„1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”**
   → `PMCP_INSTALL_ALL_OK`. Najpierw usuwa wcześniejszą instalację (powrót do zweryfikowanych plików fabrycznych) i instaluje
   wersje z tego wydania, więc nic więcej nie trzeba naciskać.
3. Restart (pokrętło ~10 s). Sprawdź, czy CarPlay się łączy, potem strzałki (także od razu na starcie trasy),
   pasy, pasek odległości i nazwę ulicy. Z Android Auto: w tym starcie podłącz też telefon.
4. Nic nie trzeba potwierdzać.
5. Zrób **nową kartę 2** (pomocnik kopiowania, opcja 2) przy przejściu z v1.0-v1.3: karty ratunkowe sprzed v1.4 nie przywracają sterownika iAP2 z v1.4.

Paczka `sl` i jej tryb ograniczeń prędkości nie są zachowywane przez „Install all” (`sl` jest opcjonalna): żeby jej znów
używać, włącz ją w `pmcp_advanced` → `features` („On sl”, zob. niżej) i ustaw tryb ponownie.

Android Auto w aucie i jego usuwanie: [13-instrukcja-android-auto.md](13-instrukcja-android-auto.md).

---

# Awaria: karta 2 (ratunkowa)

Tylko gdy ekran zostaje czarny albo radio się ciągle restartuje, a pokrętło nie pomaga:

1. Włóż **kartę 2** do SD1 i czekaj (do ~60 s). Radio samo wchodzi w tryb aktualizacji, może się kilka razy zrestartować.
   Na pytanie w menu aktualizacji → **Continue** (Dalej). Nie wyjmuj karty podczas aktualizacji.
2. Gdy radio wróci do normalnego ekranu → wyjmij kartę 2. Część Java i system prowadzenia są cofnięte (fabryczny `lsd.sh`,
   nasze JAR-y usunięte, `/mnt/persist/pmcp/DISABLED`, fabryczny sterownik iAP2 i `iap2.cfg`); mapa zostaje.
3. Karta 1 → „3. Remove everything (back to factory files)”, jeśli ma zniknąć także mapa.
4. M.I.B. po użyciu rozbraja kartę 2 (`Swdlautorun.txt` → `_Swdlautorun.txt`), więc nie zapętli się. Ponowne uzbrojenie na
   komputerze: pomocnik kopiowania, opcja **3** (pokazuje też wynik: `PMCP_RESCUE_LOG.txt`, `RESULT=OK`, na końcu
   `=== PMCP RESCUE end ===`; karta sprzed v1.4 zapisuje `PMCP_RATUNEK_LOG.txt` z `WYNIK=OK`).

Opcjonalnie: kartę 2 można raz przetestować na sprawnym radiu przed krokiem 1. Na radiu bez naszych plików nie zmienia nic
naszego (po drodze ponownie instaluje się M.I.B. 3.6.0). Potem uzbrój ją opcją 3.

# Wycofanie i awarie

| Sytuacja | Co robić |
|---|---|
| Brak obrazu na AID | iPhone: „Zapomnij to auto”, podłącz ponownie; potem inny układ (krok 2) |
| Czarny ekran / logo w kółko po instalacji | pokrętło ~10 s; jeśli zostaje, **karta 2** (awaria wyżej) |
| Któraś funkcja źle działa | „3. Remove everything (back to factory files)”, restart, potem funkcje po jednej ([zaawansowane](#zaawansowane-funkcje-po-jednej)) |
| CarPlay nie łączy się po instalacji | `pmcp_advanced` → `features` → „Route guidance system off (factory iAP2 driver and iap2.cfg)”, restart |
| Czarny ekran, którego pokrętło nie naprawia | **karta 2** (awaria wyżej), potem karta 1 → „3. Remove everything (back to factory files)” |
| Wycofanie wszystkiego | „3. Remove everything (back to factory files)” → `PMCP_RESTORE_OK` → restart (radio fabryczne) |
| Zacząć od nowa z tą kartą (starsza albo nieznana instalacja, coś pomieszanego) | „1. Install all: ...” najpierw usuwa wszystko i instaluje od nowa → `PMCP_INSTALL_ALL_OK` → restart; `sl` i jej tryb ograniczenia prędkości włącz ponownie po nim, jeśli ich używasz |
| Każdy `PMCP_FAIL` albo coś niejasnego | nic więcej nie naciskaj, zdjęcie ekranu, „Diagnostics” (tylko odczyt) |

Jedyna dozwolona aktualizacja firmware to oficjalna K4525. Nigdy cross-flash z innego modelu.

---

# Zaawansowane: funkcje po jednej

Zamiast funkcji z „1. Install all” można je włączać po jednej w **`pmcp_advanced` → `features`**. Każde „On ...” tworzy
nowy zestaw, który zostaje zainstalowany od razu → restart → test. „Off ...” wraca do zestawu bez tej paczki. Po restarcie
„Status” pokazuje, który zestaw jest używany.

1. **„On nai: AID map stays while the iPhone navigates (NavActiveIgnore)”**. Sprawdź: prowadzenie w Apple Maps, mapa CarPlay
   zostaje na AID.
2. **„On np: CarPlay song title and artist on the AID”**.
3. Prowadzenie, dwie części:
   - **„Route guidance system on (iAP2 driver, iap2.cfg, reader)”** (nie Java) → restart → sprawdź **tylko,
     czy CarPlay się łączy**. Jeśli nie: **„Route guidance system off (factory iAP2 driver and iap2.cfg)”**, restart i pomiń
     następny punkt.
   - **„On rg: route guidance: arrows, lanes, distance bar, street, ETA (needs Route guidance system)”**.
   - Z wcześniejszej karty: osobnych przycisków nie ma; główne **„1. Install all: ...”** usuwa sterownik, reader i paczki Javy
     z wcześniejszej karty i instaluje te z tej karty (potem restart).
4. **„On zoom: CarPlay map zoom with the steering wheel arrows”**. Obserwuj, czy nie przeszkadza w menu licznika (te same strzałki).
5. **„On dn: CarPlay map day/night on the AID (sent again after start)”**. Kluczowy przypadek (zgłoszony przez innego
   właściciela 791, omonob #51): auto na zewnątrz w dzień, światła zgaszone (nie AUTO) → start → mapa musi być jasna. Bez tej
   paczki mapa zostaje ciemna, aż włączysz światła.
6. Opcjonalnie, tylko tutaj („1. Install all” jej nie instaluje): **„On sl: native VW map speed limit in the AID road text
   (optional, output off until enabled)”**, zob. [16-native-speed-limits.md](../en/16-native-speed-limits.md).

W `diagnostics` jest przycisk logów do wsparcia: **„CP save log: copy this start's CarPlay log to the unit (for
the log card)”**. Gdy karta logów (karta 3) już je skopiowała, usuń je na głównym ekranie przyciskiem **„4. Delete saved logs:
CarPlay and Android Auto (after the log card copied them)”**.

Jeśli mapa na AID wraca na kilka sekund do mapy VW około 46 s po starcie, naciśnij „CP save log” chwilę po jej powrocie:
log zawiera wtedy kopię supervisora z mostu, który się zakończył (`last-bridge.log`). Linia
`MOST write failed: Not enough memory` oznacza, że w czasie startu fabryczny enkoder wideo zajął kanał wideo AID
(przyczyna, którą tomasz-twardzicki znalazł na MU1367).

## Ściąga

```
INSTALACJA:  karta 1 → 1. Install all (PMCP_INSTALL_ALL_OK) → restart → test → gotowe
AKTUALIZACJA: nowa karta 1 → 1. Install all → restart
             → nowa karta 2 (z v1.0-v1.3)
AWARIA:      coś nie działa → 3. Remove everything → restart;   czarny ekran albo pętla restartów → karta 2
RATUNEK:     po użyciu karty 2: pomocnik kopiowania opcja 3 na komputerze ponownie ją uzbraja
```
