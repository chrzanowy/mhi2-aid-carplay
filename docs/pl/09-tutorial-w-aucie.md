# Tutorial w aucie: instalacja krok po kroku (Passat B8, MHI2 MU1161, AID 791)

Wersja instalatora: **`pmcp-2.0.0-mu1161-791-…`** (końcówka to czas buildu, RRRRMMDDGGMM, np. `pmcp-2.0.0-mu1161-791-202611291244`; jest w pierwszej linii
`BUILD-MANIFEST.txt`, w `PMCP_INSTRUKCJA.txt` na karcie 1 i na górze ekranu zielonego menu).
Wszystkie napisy zielonego menu są po angielsku (od v1.4); niżej cytowane dokładnie tak, jak na ekranie.

Wszystko robisz **podczas jednej wizyty w aucie**:

```
karta 1:  1. Install all  →  restart (start próbny)  →  test  →  2. Confirm (ten sam start)  →  restart  →  działa od teraz
          (Android Auto jest częścią 1; zob. 13-instrukcja-android-auto.md)
```

Główny ekran karty wydania (GEM → `=>M.I.B.<=`):

1. „1. Install all: CarPlay map, route guidance, extras, Android Auto (factory first, then everything fresh; reboot after)”
2. „2. Confirm: everything works (in the first start after 1)”
3. „3. Try again: the next start is a new trial”
4. „4. Status (read-only)”
5. „5. Remove everything (back to factory files)”
6. „6. Delete saved logs: CarPlay and Android Auto (after the log card copied them)”

Niżej jest `pmcp_advanced` (diagnostyka z „Check card and unit (read-only)”, zapis logów, pojedyncze funkcje włącz/wyłącz
z opcjonalną paczką `sl`, zapasowy most mathsls, szczegóły Android Auto).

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
  wersję twojego buildu (`pmcp-2.0.0-mu1161-791-…`); inna wersja = stop.
- „Restart” = **przytrzymaj pokrętło głośności ~10 s** (radio się wyłącza i startuje). Wyłączenie i włączenie auta od razu
  to nie restart (radio jeszcze nie zasnęło).

---

## Krok 1. Install all

1. Włóż **kartę 1**. Zielone menu → `=>M.I.B.<=` (od razu nasze główne przyciski).
2. **„1. Install all: CarPlay map, route guidance, extras, Android Auto (factory first, then everything fresh; reboot after)”**.
   Najpierw usuwa każdą wcześniejszą instalację (powrót do zweryfikowanych plików fabrycznych; na fabrycznym radiu nie ma
   czego usuwać), potem instaluje od nowa: mapę (`map-square-kf10`, 30 klatek na sekundę z IDR (klatką kluczową) co 10
   klatek, z własnym mostem MOST pmcp-most), system prowadzenia po trasie, paczki Java nai, np, rg, zoom, dn, ui oraz
   Android Auto. Kończy się linią **`PMCP_INSTALL_ALL_OK`**. Przy innym firmware instalator się zatrzyma i niczego nie zmieni.
3. Restart (pokrętło ~10 s). Ten pierwszy start jest próbny.

(`map-square-kf10` to układ domyślny: układ forka mathsls, sama mapa, bliżej kwadratu; tak jak wybrano w testach w aucie
2026-11-29. Po instalacji manewr, ETA i dystans pokazuje natywnie VW.)

Gdy coś jest niejasne, w `pmcp_advanced` → `diagnostics` są przyciski tylko do odczytu, które niczego nie zmieniają:
**„Check card and unit (read-only)”** (kilka sekund, hashe liczy fabryczny `sha1sum` radia), **„Diagnostics (read-only,
photograph the screen)”** (stan radia), „Start timeline” (sekundy od startu radia do CarPlay, MOST, nawigacji),
„RG last maneuver” (co iPhone ostatnio wysłał i jaką strzałkę VW daje ścisłe mapowanie; gdzie jest main 0, paczka prowadzenia
może jeszcze pokazać strzałkę zastępczą, np. na starcie trasy albo na rondzie) i „Navigation diagnostics” (dlaczego nawigacja
VW nie startuje).

## Krok 2. Start próbny, test, potwierdzenie

Paczki Java zmieniają start ekranu radia, więc nowy zestaw przechodzi **start próbny**:

```
1. Install all  →  restart  →  START PRÓBNY (zestaw ładuje się raz)
                                │
          wszystko działa? ─────┤
              TAK                │ NIE / czarny ekran
  w TYM SAMYM starcie, menu GEM: │ pokrętło ~10 s → następny start fabryczny
  „2. Confirm: everything works” │ (nic nie potwierdzone, nic do naprawy)
  → zestaw ładuje się przy każdym starcie
```

1. Restart (pokrętło ~10 s). Ten start jest próbny.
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
     tarczy; strzałka manewru i dystans do manewru (strzałka pojawia się po ruszeniu). Google Maps i Waze: sprawdź, czy też
     działa (nie wiadomo, czy wysyłają te dane);
   - muzyka z CarPlay (Spotify/Apple Music): tytuł i wykonawca w widoku mediów AID;
   - widok mapy na AID: **krótkie** naciśnięcie strzałki góra/dół na kierownicy przybliża/oddala (przytrzymanie nic nie robi);
   - dzień/noc: po starcie w dzień ze zgaszonymi światłami (nie AUTO) mapa na AID jest jasna; przy włączonych światłach ciemna;
   - Android Auto, jeśli używasz: w tym starcie podłącz też telefon z Androidem (kabel), uruchom trasę w Google Maps
     ([13-instrukcja-android-auto.md](13-instrukcja-android-auto.md)).
4. Wszystko działa → **„2. Confirm: everything works (in the first start after 1)”** → `PMCP_CONFIRM_OK`.
   Tylko w starcie próbnym (instalator to sprawdza): nie wyłączaj auta między restartem a potwierdzeniem.
   Własną próbą Android Auto jest jego pierwsze połączenie, więc naciśnij 2 także w tym starcie, z podłączonym telefonem.
   Ten sam przycisk potwierdza oba; gdy w próbie jest tylko jedno z dwóch, potwierdza to jedno i pisze, dlaczego nie drugie.
   Bez karty to samo robi radio: App-Connect → Settings → **AID navigation configuration** → wiersz **Changes** → „Save: everything
   works” (paczka `ui`, instaluje ją „1. Install all”).
5. Coś nie działa albo ekran zostaje czarny → restart (pokrętło ~10 s): następny start jest fabryczny. Żeby spróbować
   ponownie: **„3. Try again: the next start is a new trial”**, restart. Żeby znaleźć funkcję, która sprawia kłopot, włączaj je
   po jednej ([zaawansowane](#zaawansowane-funkcje-po-jednej)).

**Jeśli na AID nie ma obrazu:**
1. W iPhonie: Ustawienia → Ogólne → CarPlay → to auto → **„Zapomnij to auto”**, podłącz ponownie.
2. Dalej nic: przyciski układu mapy usunięto z menu jako niepotrzebne (instaluje się tylko domyślny
   `map-square-kf10`). Zgłoś problem z „Diagnostics” i logami (układy: [mapa ramki AID](../aid-frame-map.pl.html)).

Najgorszy skutek nieudanej próby to brak obrazu CarPlay: zielone menu z „5. Remove everything (back to factory files)”
działa zawsze.

## Krok 3. Restart

Jeszcze jeden restart. Od teraz zestaw ładuje się przy każdym starcie. **„4. Status (read-only)”** pokazuje `state=JAVA`,
zestaw i `This boot: set=... use=yes`.

## Aktualizacja z wcześniejszej wersji

Z dowolnego wcześniejszego wydania (testowane z v1.9.0) wygląda to tak samo jak nowa instalacja:

1. Zrób **kartę 1 z tego wydania** i włóż ją.
2. **„1. Install all: CarPlay map, route guidance, extras, Android Auto (factory first, then everything fresh; reboot after)”**
   → `PMCP_INSTALL_ALL_OK`. Najpierw usuwa wcześniejszą instalację (powrót do zweryfikowanych plików fabrycznych) i instaluje
   wersje z tego wydania, więc nic więcej nie trzeba naciskać.
3. Restart (pokrętło ~10 s), ten start jest **próbny**. Sprawdź, czy CarPlay się łączy, potem strzałki (także od razu na starcie trasy),
   pasy, pasek odległości i nazwę ulicy. Z Android Auto: w tym starcie podłącz też telefon.
4. **„2. Confirm: everything works (in the first start after 1)”** w tym samym starcie albo w radiu App-Connect >
   Settings > AID navigation configuration > Changes > „Save: everything works”; potem restart.
5. Zrób **nową kartę 2** (pomocnik kopiowania, opcja 2) przy przejściu z v1.0-v1.3: karty ratunkowe sprzed v1.4 nie przywracają sterownika iAP2 z v1.4.

Paczka `sl` i jej tryb ograniczeń prędkości nie są zachowywane przez „Install all” (`sl` jest opcjonalna): żeby jej znów
używać, włącz ją w `pmcp_advanced` → `features` („On sl”, zob. niżej) i ustaw tryb ponownie.

Android Auto w aucie i jego usuwanie: [13-instrukcja-android-auto.md](13-instrukcja-android-auto.md).

---

# Awaria: karta 2 (ratunkowa)

Tylko gdy po potwierdzeniu ekran zostaje czarny albo radio się ciągle restartuje, a pokrętło nie pomaga:

1. Włóż **kartę 2** do SD1 i czekaj (do ~60 s). Radio samo wchodzi w tryb aktualizacji, może się kilka razy zrestartować.
   Na pytanie w menu aktualizacji → **Continue** (Dalej). Nie wyjmuj karty podczas aktualizacji.
2. Gdy radio wróci do normalnego ekranu → wyjmij kartę 2. Część Java i system prowadzenia są cofnięte (fabryczny `lsd.sh`,
   nasze JAR-y usunięte, `/mnt/persist/pmcp/DISABLED`, fabryczny sterownik iAP2 i `iap2.cfg`); mapa zostaje.
3. Karta 1 → „5. Remove everything (back to factory files)”, jeśli ma zniknąć także mapa.
4. M.I.B. po użyciu rozbraja kartę 2 (`Swdlautorun.txt` → `_Swdlautorun.txt`), więc nie zapętli się. Ponowne uzbrojenie na
   komputerze: pomocnik kopiowania, opcja **3** (pokazuje też wynik: `PMCP_RESCUE_LOG.txt`, `RESULT=OK`, na końcu
   `=== PMCP RESCUE end ===`; karta sprzed v1.4 zapisuje `PMCP_RATUNEK_LOG.txt` z `WYNIK=OK`).

Opcjonalnie: kartę 2 można raz przetestować na sprawnym radiu przed krokiem 1. Na radiu bez naszych plików nie zmienia nic
naszego (po drodze ponownie instaluje się M.I.B. 3.6.0). Potem uzbrój ją opcją 3.

# Wycofanie i awarie

| Sytuacja | Co robić |
|---|---|
| Brak obrazu na AID | iPhone: „Zapomnij to auto”, podłącz ponownie; potem inny układ (krok 2) |
| Czarny ekran / logo w kółko w starcie próbnym | pokrętło ~10 s; następny start jest fabryczny |
| Któraś funkcja źle działa | restart bez potwierdzenia (fabryczny), potem funkcje po jednej ([zaawansowane](#zaawansowane-funkcje-po-jednej)) |
| CarPlay nie łączy się po instalacji | `pmcp_advanced` → `features` → „Route guidance system off (factory iAP2 driver and iap2.cfg)”, restart |
| Czarny ekran po potwierdzeniu | **karta 2** (awaria wyżej), potem karta 1 → „5. Remove everything (back to factory files)” |
| Wycofanie wszystkiego | „5. Remove everything (back to factory files)” → `PMCP_RESTORE_OK` → restart (radio fabryczne) |
| Zacząć od nowa z tą kartą (starsza albo nieznana instalacja, coś pomieszanego) | „1. Install all: ...” najpierw usuwa wszystko i instaluje od nowa → `PMCP_INSTALL_ALL_OK` → restart, potem „2. Confirm” w tym starcie; `sl` i jej tryb ograniczenia prędkości włącz ponownie po nim, jeśli ich używasz |
| Każdy `PMCP_FAIL` albo coś niejasnego | nic więcej nie naciskaj, zdjęcie ekranu, „Diagnostics” (tylko odczyt) |

Jedyna dozwolona aktualizacja firmware to oficjalna K4525. Nigdy cross-flash z innego modelu.

---

# Zaawansowane: funkcje po jednej

Zamiast funkcji z „1. Install all” można je włączać po jednej w **`pmcp_advanced` → `features`**. Każde „On ...” tworzy
nowy zestaw → restart → start próbny → test → „2. Confirm”. „Off ...” wraca do zestawu bez tej paczki: jeśli ten zestaw był
wcześniej potwierdzony, ładuje się od razu; jeśli nie, też jest próbny. Po restarcie „Status” pokazuje
`This boot: set=... use=trial` (próbny, potrzebne Confirm) albo `use=yes` (potwierdzony).

1. **„On nai: AID map stays while the iPhone navigates (NavActiveIgnore)”**. Sprawdź: prowadzenie w Apple Maps, mapa CarPlay
   zostaje na AID.
2. **„On np: CarPlay song title and artist on the AID”**.
3. Prowadzenie, dwie części:
   - **„Route guidance system on (iAP2 driver, iap2.cfg, reader)”** (nie Java, bez Confirm) → restart → sprawdź **tylko,
     czy CarPlay się łączy**. Jeśli nie: **„Route guidance system off (factory iAP2 driver and iap2.cfg)”**, restart i pomiń
     następny punkt.
   - **„On rg: route guidance: arrows, lanes, distance bar, street, ETA (needs Route guidance system)”**.
   - Z wcześniejszej karty: osobnych przycisków nie ma; główne **„1. Install all: ...”** usuwa sterownik, reader i paczki Javy
     z wcześniejszej karty i instaluje te z tej karty (jeden start próbny, potem „2. Confirm”).
4. **„On zoom: CarPlay map zoom with the steering wheel arrows”**. Obserwuj, czy nie przeszkadza w menu licznika (te same strzałki).
5. **„On dn: CarPlay map day/night on the AID (sent again after start)”**. Kluczowy przypadek (zgłoszony przez innego
   właściciela 791, omonob #51): auto na zewnątrz w dzień, światła zgaszone (nie AUTO) → start → mapa musi być jasna. Bez tej
   paczki mapa zostaje ciemna, aż włączysz światła.
6. Opcjonalnie, tylko tutaj („1. Install all” jej nie instaluje): **„On sl: native VW map speed limit in the AID road text
   (optional, output off until enabled)”**, zob. [16-native-speed-limits.md](../en/16-native-speed-limits.md).

W `diagnostics` jest przycisk logów do wsparcia: **„CP save log: copy this start's CarPlay log to the unit (for
the log card)”**. Gdy karta logów (karta 3) już je skopiowała, usuń je na głównym ekranie przyciskiem **„6. Delete saved logs:
CarPlay and Android Auto (after the log card copied them)”**.

Jeśli mapa na AID wraca na kilka sekund do mapy VW około 46 s po starcie, naciśnij „CP save log” chwilę po jej powrocie:
log zawiera wtedy kopię supervisora z mostu, który się zakończył (`last-bridge.log`). Linia
`MOST write failed: Not enough memory` oznacza, że w czasie startu fabryczny enkoder wideo zajął kanał wideo AID
(przyczyna, którą tomasz-twardzicki znalazł na MU1367).

## Ściąga

```
INSTALACJA:  karta 1 → 1. Install all (PMCP_INSTALL_ALL_OK) → restart (próbny) → test → 2. Confirm → restart → gotowe
AKTUALIZACJA: nowa karta 1 → 1. Install all → restart (próbny) → test → 2. Confirm → restart
             → nowa karta 2 (z v1.0-v1.3)
AWARIA:      start próbny zepsuty → pokrętło 10 s → start fabryczny;   po Confirm zepsute → karta 2 → 5. Remove everything
RATUNEK:     po użyciu karty 2: pomocnik kopiowania opcja 3 na komputerze ponownie ją uzbraja
```
