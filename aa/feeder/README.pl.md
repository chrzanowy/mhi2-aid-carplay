# aa-most-feeder

[English version: README.md](README.md)

Obraz Android Auto dla licznika zapisywany do MOST własnym writerem pmcp: hook MacsInSpace w `gal` -> ten program ->
`aa/most/ts_mux.c` + `aa/most/most_writer.c` -> `/dev/mlb/isoTX2` -> MOST -> AID 791. Bez pliku ringu i bez procesu
bridge. Tło: `docs/11-ring-altscreen.md` (droga CarPlay, którą to kiedyś kopiowało), `docs/06-audyt.md` A63-A68.

## Jak działa

- Hook uruchamia go zamiast swojego playera (`GAL_PLAYER_PATH`), z adresem strumienia w `argv[1]`
  (`tcp://127.0.0.1:12346`). Strumień to surowe Annex B bez ramek; granice klatek wyznacza parser NAL (AUD/SPS/PPS/SEI
  albo slice z `first_mb_in_slice == 0`) oraz przerwa `PMCP_AA_IDLE_MS` (domyślnie 8 ms) po ostatnich bajtach.
- `aa/most/ts_mux.c` składa klatki w MPEG-TS bajt w bajt tak jak dawny bridge (PID-y, PAT/PMT/PCR co 327 pakietów, PCR z
  licznika pakietów, układ PES, AUD oraz SPS/PPS przed IDR, bloki 12032 B). Celowe różnice, jak w poprawionym bridge'u
  harman-f: tylko całe AU, pierwsze AU ma flagę discontinuity, PTS ustawiany przy budowie pierwszego pakietu AU
  (wyprzedzenie nad PCR ok. 100 ms, nigdy ujemne).
- `aa/most/most_writer.c` otwiera `/dev/mlb/isoTX2` z sekwencją devctl bridge'a i zapisuje całe bloki z osobnego wątku
  (EAGAIN: poll z przejściem na sen 1 ms, albo sterownik blokujący).
- Nic nie jest gubione, nikt nie czeka na IDR ani o niego nie prosi. Hamowanie idzie do telefonu przez ACK
  (`/tmp/gal_ack.sock`, 1 bajt na klatkę): ACK są wstrzymane, gdy w kolejce jest więcej niż `PMCP_AA_ACK_HIGH_PKTS`
  (1024) pakietów TS, i puszczane poniżej `PMCP_AA_ACK_LOW_PKTS` (512).
- Przejęcie MOST (tylko `PMCP_AA_MODE=most`, przy pierwszym IDR): gdy MOST trzyma bridge CarPlay
  (`carplay-bridge.ready` i żywy `altscreen-most-bridge`), feeder czeka (do `PMCP_AA_CP_WAIT_MS`) i nigdy go nie
  przejmuje; `dmdt dc 72`, `dmdt sc 4 72`, 500 ms. Strażnik, uruchamiany przed pierwszym dmdt, czeka na rurkę od feedera:
  gdy feeder skończy się w dowolny sposób (także SIGKILL od hooka po 300 ms), strażnik oddaje mapę VW (`dmdt dc 70 33`,
  `dmdt sc 4 70`; feeder najpierw zamyka isoTX2). Błąd zapisu, krótki zapis albo zawieszony zapis oddaje MOST od razu;
  sesja trwa dalej jako analiza.
- Tryb `analyze` (domyślny) niczego nie przejmuje: czyta, potwierdza i co sekundę zapisuje podsumowanie do
  `PMCP_AA_STATUS` (`/ramdisk/pmcp-aa-feeder.txt`): SPS (profil, poziom, rozdzielczość), PPS (CABAC/CAVLC), odstępy IDR,
  rozmiary klatek, bitrate, ACK, a w trybie `most` linię `MOST <stan> AU=<n> SPS/PPS=<n> guardian=<pid> dmdt=a/b`.
  Plik jest nadpisywany, nic nie rośnie.
- Ustawienia: hook uruchamia odtwarzacz ze stałym środowiskiem (tylko `IPL_CONFIG_DIR`, `LD_LIBRARY_PATH`, `PATH`), więc w
  radiu ustawienia idą z `PMCP_AA_CONF` (domyślnie `/mnt/app/carplaymaps/aa/feeder.conf`, wgrywa `pmcp.sh aa-on`), tylko
  klucze trybu i czasów, nigdy ścieżek: `PMCP_AA_MODE`, `PMCP_AA_IDLE_MS`, `PMCP_AA_SETTLE_MS`, `PMCP_AA_SYNC_HOLD_MS`
  (przytrzymanie na starcie, 1500 w `feeder-gamma.conf`), `PMCP_AA_ACK_HIGH_PKTS`, `PMCP_AA_ACK_LOW_PKTS`,
  `PMCP_AA_QUEUE_KB` (8192), `PMCP_AA_MOST_WAIT` (`auto`|`poll`|`sleep`|`block`), `PMCP_AA_MOST_STALL_MS` (5000),
  `PMCP_AA_LEAD_MS` / `_MIN_MS` / `_MAX_MS` (100/50/130), `PMCP_AA_DISC_FIRST` (1) i klucze późniejszych wersji niżej.
  Zmienne środowiska mają pierwszeństwo (testy hosta). Tylko ze środowiska: `PMCP_AA_MOST_DEV` (`/dev/mlb/isoTX2`).
  Stara linia `PMCP_AA_OUTPUT` jest ignorowana i liczona.
- Historia: v2-v10 wysyłały klatki przez plik ringu i `altscreen-most-bridge` CarPlay (z budżetem bajtów, dawkowaniem i
  prośbami o IDR); v11 dodało wyjście direct jako opcję, v14 zrobiło je domyślnym, v24 usunęło wyjście ring.

## Historia wersji

- v11: opisane wyżej wyjście direct (opcja obok ringu, `PMCP_AA_OUTPUT=direct`).
- v12 (po teście w aucie A147): w trybie direct nie ma dawkowania v10 (trzymało klatki do 405 ms bez potrzeby;
  w v24 dawkowania nie ma wcale) i jest `PMCP_AA_MOST_SLEEP_US` (6500, 0 = kroki 1 ms jak w v11): pierwszy sen po przyjętym
  bloku przeczekuje większość ~7,9 ms, których sterownik potrzebuje na blok 12032 B (v11 budził się ~4 razy na blok).
- v13 (po teście w aucie A152): zapas PTS jest zbijany powyżej 130 ms (`PMCP_AA_LEAD_MAX_MS`, było 200: zapas stał
  na ~150 ms); przytrzymanie na starcie w trybie direct to było `PMCP_AA_DIRECT_SYNC_HOLD_MS` (1500; od v24 to przytrzymanie to
  `PMCP_AA_SYNC_HOLD_MS`, `feeder-gamma.conf` ustawia 1500); zdarzenia MOST notują też przerwy telefonu od 1,5 s i 3 s ciszy ze stanem ACK i
  kolejki w tej chwili oraz każde wstrzymanie/puszczenie ACK; pełny status 3 ostatnich sesji zostaje jako
  `<status>-prev1..3` (GEM „AA save log” je kopiuje); linia sesji ma przerwy i liczbę ACK.
- v15 (A165, za MU1367 v1.5.1-e tomasz-twardzicki): przy starcie radia fabryczny enkoder sam zabiera isoTX2 i następny
  zapis się nie udaje (na MU1367 ENOMEM). Direct oddawał wtedy MOST do końca sesji. Teraz błąd zapisu albo blok
  odrzucany 5 s w pierwszych `PMCP_AA_RECLAIM_S` od startu radia (180, 0 = wyłączone) przejmuje MOST ponownie, najwyżej
  `PMCP_AA_RECLAIM_MAX` razy (3): znowu dmdt, ta sama sekwencja open i devctl, znacznik nieciągłości na następnym AU,
  potem SPS/PPS i ostatnie IDR jeszcze raz. Liczy to linia statusu `ponowne przejecie MOST:`.
- v16 (A203-AA): zgłoszenie użytkownika „AA się wywala, jak wrzucę wsteczny”. Za MU1367 v1.5.3
  tomasz-twardzicki główny wątek dostaje na starcie priorytet `PMCP_AA_PRIO` (14, 0 = wyłączone), nigdy niższy: kamera
  cofania obciąża procesor prawie w 100%, a wątki nawigacji VW mają 10, czyli tyle, ile feeder dziedziczył po gal. Wątek
  zapisu MOST i strażnik dziedziczą 14 (bridge wyjścia ring też dziedziczył); wątek nagrywania wraca do starego priorytetu. Linia statusu
  `priorytet:`. Do tego plik właściciela MOST (docs/23, arbitraż isoTX2, krok b): `/ramdisk/most-src/isotx2`
  (`PMCP_AA_OWNER`, tylko ze środowiska, `off` = bez pliku) zakładany przez O_EXCL przed dmdt, potem z pid strażnika
  (to on oddaje MOST), usuwany po przywróceniu. Na żywego właściciela (most CarPlay) czeka i nigdy go nie przejmuje;
  martwego usuwa. Linia statusu `wlasciciel isoTX2:`. Uwaga: logi z 9-14.11 pokazują, że to telefon zwalnia obraz
  na zegary, gdy ekran główny wychodzi z AA (feeder bezczynny, kolejka 0, ACK nie wstrzymany); priorytet pokrywa tylko
  stronę procesora.
- v17 (A215-AA, auto 2026-11-20): AID tracił mapę AA i wracała dopiero po ponownym podłączeniu telefonu. Na
  postoju telefon wysyła obraz na zegary tylko przy zmianie (przerwy 5 s, czasem 18 s); za każdym razem, gdy milczał
  ~18 s, zegary porzucały mapę i ponawiały co 5 s (datapool 1110045 miga), aż klatki znów popłynęły, a IDR nie było przez
  minuty. Direct wstawia teraz klatkę „bez zmian” co `PMCP_AA_KEEPALIVE_MS` (1000, 0 = wyłączone; także w aa-extra.conf,
  GEM „AA map keep-alive”, karty eksperymentalne), gdy telefon milczy, po IDR tej sesji (`h264_ka.c`): wycinek P z samych
  makrobloków P_Skip, bez deblockingu, obraz odniesienia z kolejnym frame_num i POC; późniejsze obrazy telefonu dostają
  frame_num += k i POC lsb += 2k do jego następnego IDR (pola stałej szerokości, NAL ponownie z bajtami 03). Wymaga jednej
  ramki odniesienia, CAVLC, ramek, POC typu 0 lub 2 (telefon: 0, refs 1); inaczej nic. Bez ACK. Linia statusu
  `keepalive:`, zdarzenie przerwy dostaje `keepalive=N`. Testy: `test/run_ka_test.py` (nagranie z telefonu, ffmpeg: zero
  błędów dekodowania, każdy obraz telefonu identyczny co do piksela, każdy keep-alive = obraz przed nim) i sekcja 17
  `run_direct_test.py` (strumień libx264 przez feeder i symulowany isoTX2).

- v18 (A235-AA, symulator auta CP, chaos seed 5, powtarzalne): feeder zabity w pierwszej sekundzie sesji (po dmdt dc 72
  + sc 4 72, przed otwarciem urządzenia) zostawiał MOST zwolniony bez nikogo, kto by go oddał: AID czarny, mapa VW
  wracała dopiero z następną sesją. Strażnik powstawał dopiero po zwolnieniu i 500 ms. Teraz powstaje zaraz po
  założeniu pliku właściciela, przed pierwszym dmdt, i od razu wpisuje tam swój pid, więc CarPlay widzi żywego
  właściciela. (Wyjście ring uruchamiało wtedy bridge dopiero po bajcie `G` wysłanym po 500 ms.) Nieudane zwolnienie też kończy się przez strażnika. Test hosta: `early-kill-direct`
  (SIGKILL zaraz po `sc 4 72`: jedno przywrócenie, plik właściciela i znacznik usunięte, bez urządzenia; v17 go nie
  przechodzi; wariant ring zniknął w v24).
- v19 (A236-AA, A234-AA znalezione w symulatorze auta CP): po ponownym przejęciu MOST (v15) AU już w kolejce w chwili
  kradzieży szły przed SPS/PPS i powtórzonym ostatnim IDR, a późniejsze obrazy telefonu odnoszą się do nowszego obrazu
  niż ten IDR: AID mógł pokazywać artefakty do następnego IDR telefonu (minutę i dłużej). Teraz direct trzyma każdą AU
  wstawioną do kolejki TS od ostatniego IDR, tak jak wyszła (z klatkami keep-alive i przesuniętymi obrazami; najwyżej
  `PMCP_AA_RECLAIM_GOP_KB`, domyślnie 4096, 0 = po staremu jak v15). Przy ponownym przejęciu kolejka jest czyszczona
  (`ts_mux_flush`), potem idą SPS/PPS, IDR i cały łańcuch po nim, najwyżej `PMCP_AA_REPLAY_FPS` (domyślnie 60) obrazów
  na sekundę i tylko gdy kolejka jest poniżej progu puszczania ACK; nowe klatki telefonu dołączają do zapisu i idą
  za nim po kolei, IDR z telefonu zaczyna go od nowa, zaległość powtórki liczy się do wstrzymania ACK. AID kończy
  dokładnie na obrazach telefonu. Pełny zapis (albo brak IDR) = po staremu jak v15, liczone. Linia statusu
  `powtorka GOP:`. Test hosta sekcja 19 (libx264, IDR co 90 obrazów, wolne urządzenie, ENOMEM w trakcie; także z
  klatkami keep-alive w zapisie): obraz po ponownym otwarciu zaczyna się od SPS/PPS + IDR, dekoduje się sam bez
  jednego błędu i daje dokładnie oryginalne obrazy od tego IDR; z wyłączonym zapisem 82 ze 148 obrazów różni się od
  obrazów telefonu (v18 nie przechodzi tej sekcji).
- v20 (A246-AA, A249-AA): każdy PTS jest co najmniej `PMCP_AA_PTS_MIN_STEP_MS` (domyślnie 2, 0 = jeden tick jak dotąd)
  po poprzednim, a przesunięcie opóźnienia w dół zatrzymuje się na tej granicy (`ts_mux_cfg_t.min_step_90k`, dodane,
  dla pmcp-most domyślnie 0). Stary skok dawał kolejnym AU PTS jeden tick od siebie (auto 27.11: 31 przesunięć w dół,
  14 wymuszonych kroków w 191 s); AID odrzuca takie AU i obraz jest zepsuty do następnego IDR (CP A249). Łagodne
  przesuwanie CP (`PMCP_AA_SLEW_DOWN_MS`, tu domyślnie 0) nie jest używane: przy MOST wolniejszym od telefonu 2 ms na
  AU nie nadąża i w teście hosta opóźnienie uciekło do 4,2 s. Zapis do powtórki ma domyślnie 8192 KB (auto 27.11:
  4096 KB zapełnione po ~105 s bez IDR) i istnieje tylko, dopóki ponowne przejęcie jest możliwe: nie jest brany, gdy
  sesja zaczyna się po `PMCP_AA_RECLAIM_S` od startu radia albo przejęcie jest wyłączone; jest zwalniany po końcu okna
  albo po ostatniej próbie (nigdy w trakcie powtórki). Test hosta sekcja 20.
- 202611282223 (v21, A253-AA): bez zmian w działaniu. Wszystkie linie statusu, zdarzenia i błędy feedera, keep-alive, zapisu
  MOST i hooka nawigacji AA (`pmcp_rg.c`) są teraz po angielsku (zasada projektu 2026-11-28), np. `gop replay:`,
  `most reclaim: attempts= IDR_again=`, `keepalive: sent= errors=`. Wersja to data (RRRRMMDDGGMM): nagłówek statusu
  `PMCP AA FEEDER 202611282223 (v21) mode=...`.
- 202611282307 (v22, A254-AA, użytkownik 2026-11-28: żadnych logów w /ramdisk): logi w `/mnt/ota/pmcp/logs/aa` (eMMC, tylko
  gdy istnieje `/mnt/ota/pmcp`): `feeder-1..3.txt` (status trzech ostatnich sesji, po ≤ 8 KB), `sessions.txt` (≤ 4 KB),
  log hooka `gal-hook.log` + `.1` (po 12 KB, zapisywany co sekundę z osobnego wątku), surowy zrzut rg `rg-raw.txt` +
  `.1` (po 6 KB). Przy wolnym < 1 MB nic nie jest pisane. Nagranie najwyżej 1 MB, tylko w całości i przy 1 MB zapasu.
- 202612091900 (v23, A255-AA, użytkownik 2026-12-09 przez CP, docs/32): przełącznik „Navigation map on AID” na stronie
  ustawień. Plik `/mnt/persist/pmcp/AID_MAP_OFF` istnieje = Off (`PMCP_AA_MAPOFF_FILE`, tylko ze środowiska). Sprawdzany
  na starcie i potem najwyżej co 500 ms z pętli głównej. Off na starcie: MOST nie jest brany. Off w trakcie: MOST oddany
  dokładnie jak na końcu sesji. On: bez prośby o IDR; MOST brany zwykłą drogą, gdy zapis ma łańcuch od
  IDR (zapis reclaim albo nowy `PMCP_AA_MAPON_GOP_KB`, domyślnie 8192, tylko do końca powtórki; czekanie do najbliższego
  IDR telefonu, 64 s do 5 min), potem powtórka po `PMCP_AA_SETTLE_MS`.
  Zdarzenia `aid-map-off` / `aid-map-on`, linia statusu `AID map switch:`. Test na hoście: sekcja 21.

- 202612172300 (v24, użytkownik 2026-12-17, następny RC): jedynym wyjściem jest direct. Usunięte: wyjście ring
  (`/ramdisk/carplay-alt-ring.bin`, `altscreen-most-bridge` uruchamiany przez strażnika, sloty avcC/klatek ringu),
  dawkowanie (`PMCP_AA_PACE_*`), budżet bajtów ACK (`PMCP_AA_RATE_KBPS`, `PMCP_AA_BURST_KB`), prośby o świeży IDR K/C
  (`PMCP_AA_KF_*`), `PMCP_AA_OUTPUT` oraz zmienne środowiska `PMCP_AA_RING`, `PMCP_AA_BRIDGE`, `PMCP_AA_KF_REQ`. Linia
  `PMCP_AA_OUTPUT` zostawiona w `aa-extra.conf` albo `feeder.conf` przez wcześniejszą kartę jest ignorowana i liczona:
  status pokazuje `output: direct (the only one; PMCP_AA_OUTPUT lines ignored=N)`, gdy N > 0. `PMCP_AA_DIRECT_SYNC_HOLD_MS`
  zniknęło: przytrzymanie na starcie to `PMCP_AA_SYNC_HOLD_MS` (`aa/unit/feeder-gamma.conf` ustawia 1500, więc czasy jak w
  v14-v23). Linia statusu to `MOST <stan> AU=<n> SPS/PPS=<n> guardian=<pid> dmdt=a/b` (było `ring=`/`avcC=`); nie ma linii
  `IDR requests`, `pacing` ani `ring file`. Czekanie na bridge CarPlay (`carplay-bridge.ready` i żywy
  `altscreen-most-bridge`, czyli pmcp-most CarPlay) zostaje. Testy: `run_host_test.py` i fałszywy bridge usunięte;
  testem feedera jest `run_direct_test.py` (292/0), jego sekcja 22 ma dawne przypadki hosta, które nie dotyczyły ringu.
  Stało się to razem z usunięciem bridge'a mathsls i wyboru wyjścia AA (przyciski GEM „AA output”, `pmcp.sh aa-output`,
  wiersz na stronie ustawień).

Nagrywanie: `PMCP_AA_CAPTURE_S=N` (domyślnie 0) nagrywa jednostki dostępu z telefonu przez N s do `PMCP_AA_CAPTURE_PATH` (tylko ze
środowiska, domyślnie `/mnt/persist/pmcp/aa-stream.h264`, najwyżej 6 MB, Annex B z AUD w każdym AU, plus `.idx` z czasami).
v12/v13: na partycji zostaje 8 MB (v13: 4 MB) wolnego; gdy całe nagranie się nie mieści, jest przycinane na granicy AU (min. 256 KB),
a status pokazuje errno, wolne miejsce i ile zapisano.

## Budowa i test

```
aa/feeder/build.sh build/aa/feeder                                   # QNX 6.5 armv7, obraz qnx65-armv7-toolchain:8.5
S="aa/feeder/aa_most_feeder.c aa/feeder/h264_ka.c aa/most/ts_mux.c aa/most/most_writer.c"
cc -O2 -Wall -Wextra -Werror -std=gnu99 -pthread -o /tmp/pmcp-aa/feeder-host $S
cc -O2 -Wall -Wextra -Werror -std=gnu99 -pthread -DMOST_HOST_SIM -o /tmp/pmcp-aa/feeder-host-sim $S aa/most/test/host_mlb.c
python3 -I aa/feeder/test/run_direct_test.py /tmp/pmcp-aa/feeder-host-sim [bridge-stage0/golden]   # test feedera
python3 -I aa/most/test/run_mux_test.py bridge-stage0/golden /tmp/pmcp-aa/mux   # ts_mux wobec nagrań golden
```

`run_direct_test.py` to test feedera (atrapy hooka i dmdt, symulowany isoTX2). Symuluje isoTX2 plikiem `host_mlb.c` z bridge-stage0 (tempo, EAGAIN albo blokowanie, krótkie zapisy, przestoje,
EIO, statusy devctl) i dekoduje TS analizatorem `ts_analyse.py` z bridge-stage0 (oba skopiowane do `aa/most/test/`;
`host_mlb.c` od v15 przyjmuje też `HOST_MLB_FAIL_ERRNO` / `HOST_MLB_FAIL_REPEAT` i przy ponownym open dopisuje).

Sekcje obejmują pełną sesję `most` (kolejność dmdt, zdekodowany TS, ciągłe liczniki, rosnący czas, ACK na klatkę),
wstrzymanie ACK, ponowne przejęcie, powtórkę GOP, keep-alive, kroki PTS, przełącznik mapy AID oraz w sekcji 22 dawne
przypadki hosta, które nie dotyczyły ringu: tryb `analyze` (brak dmdt, poprawne podsumowanie), plik ustawień (klucze
ścieżek ignorowane), wartości domyślne, czekanie na poprzedniego strażnika, czekanie na bridge CarPlay i SIGKILL
feedera w trakcie strumienia (strażnik oddaje MOST). Wynik w v24: 292 zaliczone, 0 niezaliczonych.

Instalacja w radiu: `aa/README.md` (wrapper `gal`, start próbny, przyciski GEM). Nic z tego nie było jeszcze uruchamiane
w radiu.
