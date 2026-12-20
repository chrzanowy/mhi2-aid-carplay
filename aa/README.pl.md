# Android Auto na AID (Android Auto 1.0 od v1.6.0; w v1.5.x otwarta alfa 0.1)

[English version: README.md](README.md)

Stan (2026-11-07, testy w Passacie B8, MU1161 / AID 791, Samsung Galaxy A16 z Androidem 16):

- **Działa:** obraz Google Maps na AID przez własną ścieżkę MOST radia; przełączenie z CarPlay na Android Auto bez
  restartu; natywne strzałki VW z dystansem z manewrów Google Maps (94 z 94 rozpoznane w jeździe testowej).
- **Znane ograniczenia:** strumień rusza około 5 s po podłączeniu telefonu; czasem obraz startuje ciemny aż do następnej
  klatki kluczowej z telefonu (synchronizacja startu, bez cyklu fokusu); brak
  strzałki VW na pierwszym kroku trasy (krok „wyjazd” nie jest jeszcze mapowany).

Android Auto instaluje przycisk ekranu głównego „1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)”; szczegóły (potwierdzenie AA, status, logi, usuwanie) są na ekranie `pmcp_advanced` → `aa_advanced`.
CarPlay działa dokładnie tak jak bez niego.

## Jak to działa

Do AA 1.0 obraz szedł tą samą drogą co nasza mapa CarPlay (plik ringu i bridge CarPlay); od feedera v24 (2.2.x) feeder
sam pisze do MOST i nie ma już żadnego wyjścia zapasowego przez bridge CarPlay: obraz AA zawsze idzie własnym writerem
MOST pmcp. Przycisk 3 usuwa linię `PMCP_AA_OUTPUT` zostawioną przez wcześniejszą kartę w
`/mnt/persist/pmcp/aa-extra.conf` (feeder też ignoruje taką linię). Radio niczego nie dekoduje ani nie koduje:

```
telefon AA -> gal (odbiornik AA radia) + hook -> aa-most-feeder (ts_mux + most_writer)
           -> /dev/mlb/isoTX2 -> MOST -> AID dekoduje H.264
```

- Hook (MacsInSpace [mib-cluster-map](https://github.com/MacsInSpace/mib-cluster-map) @ `07361db`, zbudowany bez żadnej
  ścieżki do karty SD) zgłasza telefonowi drugi ekran 800x480 („licznik”) w protokole 1.7 i zamiast go dekodować oddaje
  strumień H.264 naszemu feederowi.
- Feeder (`feeder/`) przejmuje kanał wideo MOST do AID, czeka aż AID będzie gotowy, składa klatki w MPEG-TS i zapisuje je do
  `/dev/mlb/isoTX2` własnym writerem MOST pmcp. Wstrzymuje ACK telefonu, gdy kolejka rośnie, i zbiera statystyki do
  `AA status`.
- Hook czyta też komunikaty nawigacji Google Maps (0x8006 następny krok, 0x8007 dystans) i zapisuje ten sam format
  skrzynki, który pisze czytnik prowadzenia CarPlay, do `/ramdisk/pmcp-aa-rg` (`hook/pmcp_rg.c`). Pakiet prowadzenia
  **rg** (od v1.5.0 z `rg/lanes/aa.py`; karty eksperymentalne miały go jako osobny pakiet `rg-aa`) czyta ją przy
  podłączonym telefonie z Android Auto i pokazuje strzałki VW. Z CarPlay albo bez telefonu nigdy jej nie czyta. Dystans do celu
  i czas przyjazdu zostają w obrazie Android Auto.

## Pliki w radiu

| W radiu | Skąd | Uwagi |
|---|---|---|
| `/mnt/app/eso/bin/apps/gal` | `unit/gal.wrapper.sh` | wrapper: start próbny, potem Confirm (jak pakiety Java) |
| `carplaymaps/aa/gal.real` | fabryczny `gal` radia (`3b422d47…`) | kopia robiona przez `aa-on`; droga powrotu |
| `carplaymaps/aa/libgal_hook.so`, `libdmdt_flush.so` | `hook/build.sh <katalog> gamma` | hook g2 |
| `carplaymaps/aa/aa-most-feeder` | `feeder/build.sh` | feeder v24 |
| `carplaymaps/aa/gal-hook.conf` | `unit/gal-hook-gamma.conf` | protokół 1.7, `GAL_PMCP_RG=1` |
| `carplaymaps/aa/feeder.conf` | `unit/feeder-gamma.conf` | MOST (direct), 5 s czekania, synchronizacja startu 1,5 s |
| `carplaymaps/aa/AA_BOOT` | `pmcp.sh` | id zestawu: `gamma-` + 8 znaków hasha hooka, feedera i ustawień hooka |

W `/mnt/system` nic się nie zmienia. Zapisane logi trafiają do `carplaymaps/logs/` (`AA save log`; dla
CarPlay `CP save log`).

## Bezpieczeństwo

- **Start próbny:** nowy zestaw AA działa z hookiem tylko przez jeden start radia. Po restarcie bez „2. Confirm” (albo
  `aa_advanced` → „AA Confirm”) `gal` jest znowu fabryczny. `DISABLED` z karty ratunkowej też wyłącza hook.
- **Nic na karcie SD nie wpływa na `gal`:** `hook/patch_no_sd.py` usuwa przed buildem ścieżki hooka do kart SD i `/tmp`.
- Feeder czyta z `feeder.conf` tylko swoje klucze ustawień, nigdy ścieżek.
- `AA remove` i „5. Remove everything” przywracają fabryczny `gal`, tylko z kopii z fabrycznym hashem.
- Zestawy AA z wcześniejszych kart są rozpoznawane w dowolnej wersji (nasz wrapper, sprawdzona kopia fabrycznego `gal`
  i poprawny `AA_BOOT`; od A188 bez listy hashy): status `old`, przycisk 3 ekranu głównego je aktualizuje bez wcześniejszego usuwania. Nieznany zestaw (status `unknown`) najpierw jest usuwany, tylko z kopii fabrycznego `gal`
  z fabrycznym hashem; inaczej zatrzymuje się i niczego nie zmienia.

## Czego się dowiedzieliśmy (szczegóły: audyt A-AA1..A-AA30 w notatkach projektu)

- Pierwsza IDR strumienia ma ok. 1 KB i jest czarna; mapa przychodzi w klatkach P po niej. AID musi być gotowy, zanim
  telefon zacznie: feeder przejmuje MOST, czeka 5 s i przez 3 s powtarza pierwszą IDR, wstrzymując jej ACK.
- Prośba do telefonu o nową klatkę kluczową nie działa: ponowne wysłanie konfiguracji wideo zrywa połączenie ok. 9 s później,
  cykl fokusu daje ~3 fps i reset po ~130 s.
- (Wyjście ring, historia) Producent CarPlay trzymał 16 MB plik ringu zmapowany, więc jego usunięcie zapychało `/ramdisk`.
- Pełne komunikaty nawigacji Google Maps wymagają protokołu 1.7.

## Pakiet AA dla instalatora

AA dostarcza instalatorowi CP jeden pakiet (umowa `per-package-install.md`, instalator i karty należą do CP):
`aa/package.json` wymienia każdy plik zestawu AA z kluczem payloadu, źródłem, ścieżką na karcie, sha256, rozmiarem
i prawami, a do tego wersję (`YYYYMMDDHHMM`), składniki (tag hooka, wersja feedera) i identyfikator zestawu, który
policzy instalator. `aa/unit/FLAGS` (z `aa/unit/aa_flags.py`, zgodność z kodem sprawdza `aa/unit/test_aa_flags.py`) to
opis flag czytany na radiu przez przycisk CP „Flags and settings (read-only)” na karcie eksperymentalnej
(`carplaymaps/aa/FLAGS`).

```
python3 -I aa/make_package.py YYYYMMDDHHMM   # po każdej zmianie pliku AA: FLAGS + package.json z plików
python3 -I aa/make_package.py --check        # package.json i FLAGS nadal zgodne z plikami
```

CP przypina klucze z `package.json` w `installer/build_sd.py` i buduje kartę.

## Testy na komputerze i build

```
python3 -I aa/feeder/test/run_direct_test.py <feeder zbudowany na komputer z -DMOST_HOST_SIM + aa/most/test/host_mlb.c>   # patrz aa/feeder/README.pl.md
aa/hook/test/run_keyframe_test.sh ; aa/hook/test/run_rg_test.sh
aa/hook/build.sh   build/aa-g2 gamma     # obraz Dockera qnx65-armv7-toolchain:8.5; dwa buildy, muszą być identyczne
aa/feeder/build.sh build/aa-v24/feeder
rg/build.sh MU1161 <skonwertowany lsd.jar> build/rg-mu1161-lanes-uturn-asf-m-aa lanes-uturn-asf-m-aa   # pakiet rg
python3 -I installer/build_sd.py build/sd
python3 -I installer/build_logcard.py build/karta3-logi   # karta 3 (logi), osobna karta SD
```

`build_sd.py` przyjmuje pliki tylko z przypiętymi hashami.

Kroki w aucie: [docs/pl/13-instrukcja-android-auto.md](../docs/pl/13-instrukcja-android-auto.md).
