# Dell Latitude 9420 built-in camera on Linux (OV01A1S + IVSC + IPU6)

[English](#english) | [Polski](#polski)

---

## English

The built-in camera of the Dell Latitude 9420 does not work with stock
Linux. This project makes it work in ordinary applications (GNOME Snapshot,
Firefox, Chrome, video calls through PipeWire) with correct colours.

> Created with the help of the **Claude Opus 5.5** model (Anthropic). The
> code was tested on real hardware, but see [Status](#status) before you use it.

### Hardware

| Part | Details |
|---|---|
| Laptop | Dell Latitude 9420 2-in-1 (the clamshell model is untested) |
| Image processing | Intel IPU6, Tiger Lake (PCI 8086:9a19), no ISP in the sensor |
| Sensor | OmniVision OV01A1S, ACPI `OVTI01AS`, 1296x816, **RGB-IR** 4x4 colour filter |
| Between sensor and IPU6 | Intel Visual Sensing Controller (IVSC, ACPI `INTC1058`/`INTC1059`), on an LJCA USB bridge |

Tested on Fedora 44 with kernel `7.3.9-200.fc44` and libcamera 0.7.2.

### What was wrong and what this project changes

| # | Problem | Fix | Where |
|---|---|---|---|
| 1 | The IVSC driver (`vsc-tp`) does not find its GPIOs: this Tiger Lake firmware lists them in a different order | Fallback GPIO mapping for that layout | `kernel/mei-vsc-hw` |
| 2 | The ACPI tables do not say that the sensor sits behind the IVSC (`_DEP` lists only the INT3472 power device), so the IVSC is left out of the camera graph and the sensor gets no power or CSI-2 link | DMI quirk in `ipu-bridge` for the Latitude 9420 that adds the IVSC | `kernel/ipu-bridge` |
| 3 | The `ov01a10` driver does not know the OV01A1S variant (`OVTI01AS`) | New variant with its register differences, and a wait until the IVSC has powered the sensor | `kernel/ov01a10` |
| 4 | libcamera's software ISP does not know the RGB-IR 4x4 pattern: the picture is green and noisy | RGB-IR debayer with IR subtraction, statistics, temporal noise reduction and a tuning file; runs on the integrated GPU, with a CPU fallback | `libcamera/` |

The RGB-IR pattern of the sensor (2 of every 8 pixels see only infrared,
and the colour pixels see infrared too, since there is no IR-cut filter):

```
G R G B
I G I G
G B G R
I G I G
```

### Repository layout

```
kernel/ipu-bridge/      patched ipu-bridge.c (from Linux 7.3.9) + Kbuild
kernel/mei-vsc-hw/      patched vsc-tp.c, unchanged vsc-fw-loader.c/vsc-tp.h + Kbuild
kernel/ov01a10/         patched ov01a10.c + Kbuild
kernel/patches/         the same changes as patches against Linux 7.3.9
kernel/dkms.conf        DKMS configuration (with kernel/Kbuild)
libcamera/              patch against libcamera 0.7.2
scripts/                build, install, uninstall and check scripts
tools/                  developer tools (raw frame preview, IR and flicker statistics,
                        lens shading calibration)
LICENSES/               license texts
.github/                bug report form and build check workflow
```

### Installation (Fedora)

All commands are run from the repository folder. Scripts that change the
system ask for `sudo`; the build scripts must run **without** `sudo`.

1. Build tools (once):
   ```bash
   sudo dnf install gcc make kernel-devel-$(uname -r) dkms rpm-build dnf-plugins-core libcamera-tools
   ```
   ```bash
   sudo dnf builddep libcamera
   ```
2. Kernel modules, with DKMS (recommended: rebuilt automatically for every
   new kernel):
   ```bash
   sudo bash scripts/install-dkms.sh
   ```
   Without DKMS (built for the running kernel only, repeat after every
   kernel update):
   ```bash
   bash scripts/build-modules.sh
   ```
   ```bash
   sudo bash scripts/install-modules.sh
   ```
3. libcamera (takes a few minutes, downloads the Fedora source package):
   ```bash
   bash scripts/build-libcamera-rpm.sh
   ```
   ```bash
   sudo bash scripts/install-libcamera-rpm.sh
   ```
4. Reboot, then check:
   ```bash
   bash scripts/check-camera.sh --capture
   ```
   Every line should say `[ok]`. Then open Snapshot or any video call app.

**Secure Boot:** a kernel with Secure Boot enabled loads only signed
modules.

- With DKMS the modules are signed with DKMS's own key. If
  `install-dkms.sh` says the key is not enrolled yet, run
  `sudo mokutil --import /var/lib/dkms/mok.pub`, reboot and confirm the key
  in the blue MOK manager.
- Without DKMS `install-modules.sh` stops when Secure Boot is enabled.
  Create a key, enroll it, and pass it to the script:

```bash
openssl req -new -x509 -newkey rsa:2048 -nodes -days 36500 -subj "/CN=local module signing" -outform DER -keyout mok.priv -out mok.der
```
```bash
sudo mokutil --import mok.der
```

Reboot and confirm the key in the blue MOK manager, then:

```bash
sudo SIGN_KEY=$PWD/mok.priv SIGN_CERT=$PWD/mok.der bash scripts/install-modules.sh
```

Keep `mok.priv` private (`chmod 600 mok.priv`). If you already use akmods
(e.g. for NVIDIA), its enrolled key is used automatically.

**After a kernel update** DKMS rebuilds the modules by itself. Without DKMS
run `build-modules.sh` and `install-modules.sh` again; until then the camera
does not work with the new kernel (nothing else breaks). If a new kernel
changes the functions these modules use, the build fails in both cases and
the sources need an update (the weekly build check reports it).

**After a Fedora update of libcamera** run step 3 again: the update replaces
the patched package and colours are wrong until then.

### Uninstall

```bash
sudo bash scripts/uninstall-dkms.sh
```

(While installed, DKMS keeps the kernel's own modules of the same name
aside; this puts them back.)

or, for an install without DKMS:

```bash
sudo bash scripts/uninstall-modules.sh
```

and libcamera:

```bash
sudo bash scripts/uninstall-libcamera-rpm.sh
```

Then reboot.

### Settings (environment variables)

Set them for PipeWire or for a single program, e.g.
`LIBCAMERA_SOFTISP_TNR=0 cam -c1 ...`.

| Variable | Default | Meaning |
|---|---|---|
| `LIBCAMERA_SOFTISP_RGBIR` | on for `ov01a1s` | `0` turns RGB-IR processing off, `1` forces it on |
| `LIBCAMERA_SOFTISP_IR_COEF` | `0.28,0.32,0.24` | how much infrared the R, G, B pixels see (one value or `r,g,b`, 0 to 4) |
| `LIBCAMERA_SOFTISP_TNR` | on | `0` turns the temporal noise filter off |
| `LIBCAMERA_SOFTISP_TNR_MOTION` | `12` | motion threshold of the noise filter; lower reacts faster to motion, higher removes more flicker |
| `LIBCAMERA_SOFTISP_GPU` | on | `0` does the image processing on the CPU instead of the GPU (simpler processing, see below, and much higher CPU load) |
| `LIBCAMERA_SOFTISP_AWB_GREY` | `12` | white balance uses only areas whose colour is within this many percent of grey (1 to 100); higher is closer to "grey world" |

These apply to the GPU path only:

| Variable | Default | Meaning |
|---|---|---|
| `LIBCAMERA_SOFTISP_LUMA_NR` | `1.0` | strength of the spatial noise filter of the brightness; `0` turns it off |
| `LIBCAMERA_SOFTISP_CHROMA_NR` | `2.0` | strength of the colour noise filter; `0` turns it off |
| `LIBCAMERA_SOFTISP_SHARPEN` | `1.2` | sharpening amount (0 to 4); `0` turns it off |
| `LIBCAMERA_SOFTISP_SHARPEN_CORING` | `2.0` | details smaller than this part of the noise are not sharpened; higher gives a smoother, softer picture |
| `LIBCAMERA_SOFTISP_CHROMA_FADE` | `32` | below this brightness (10-bit units above black) the colour fades to grey, which hides colour noise in the dark |
| `LIBCAMERA_SOFTISP_DPC` | on | `0` turns off the correction of single bright or dark (defective) pixels |
| `LIBCAMERA_SOFTISP_EDGE_GREEN` | on | `0` turns off edge-directed interpolation of green |
| `LIBCAMERA_SOFTISP_TNR_DILATE` | on | `0`: motion in a neighbouring area does not stop the temporal noise filter |

The tuning file `/usr/share/libcamera/ipa/simple/ov01a1s.yaml` sets the
contrast (1.25), the saturation (1.25), the white balance smoothing and
the lens shading (vignetting) correction. The correction was measured on
one Latitude 9420; to measure your own camera, see `tools/calibrate_lsc.py`.

### Status

Works:
- colour picture at 1288x808, 30 fps, in PipeWire applications;
- camera LED lights while the camera is in use (it is controlled by the
  hardware, not by these drivers);
- the camera starts by itself after boot, no scripts needed;
- image processing runs on the integrated GPU (Iris Xe, OpenGL ES 3.0): a
  300-frame capture with `cam` used 0.8 s of CPU time, against 8.1 s with
  `LIBCAMERA_SOFTISP_GPU=0` (about 7 % instead of 70 % of one core at
  30 fps);
- on the GPU the picture also gets defective pixel correction, lens
  shading correction, spatial noise filters for brightness and colour, and
  sharpening without halos.
  The CPU path does only the debayer, IR subtraction and temporal noise
  filter, so its picture is noisier and softer;
- tested with Microsoft Teams and Google Meet in Firefox.

Known issues:
- after suspend the camera may deliver no frames for a few minutes
  (kernel log: `stream stop time out`); it recovers by itself, a reboot
  fixes it at once;
- the GPU path gives only 32-bit formats (`XRGB8888`, `XBGR8888` and their
  alpha variants); a program that insists on 24-bit `BGR888`/`RGB888` needs
  `LIBCAMERA_SOFTISP_GPU=0`;
- in dim light the sensor runs at its maximum gain, so the picture is
  grainy and darker than on Windows;
- the lens corners get only about a quarter of the light of the centre;
  the correction brightens them, so in a dark room the edges of the
  picture are grainier than the centre;
- only one stream at a time; asking for a processed and a raw stream
  together can leave the camera stuck for about a minute;
- the raw format (`SGRBG10_CSI2P`) runs at 10 fps; applications use the
  processed formats and are not affected;
- `csi2-1 error: Transfer FIFO overflow` messages when a stream stops are
  harmless;
- the infrared pixels are used only to clean up the colours; there is no
  IR camera, so Windows Hello style face login is not possible.

### Reporting problems

Open an issue with the "Camera problem" form. It asks for the output of
`bash scripts/check-camera.sh --capture`, which contains no serial numbers
or other personal data. Please do not paste the full `dmesg` output.

### Automatic build check

A GitHub Actions workflow (`.github/workflows/build.yml`) runs every
Monday, and on every push: it builds the kernel modules against the newest
Fedora kernel (stable and rawhide) and rebuilds Fedora's current libcamera
with the patch. A failed run means a new kernel or libcamera needs the
sources updated. GitHub pauses scheduled runs after 60 days without
activity in the repository; they can be restarted in the Actions tab.

### Credits

- OV01A1S register values from Intel's out-of-tree driver
  ([intel/ipu6-drivers](https://github.com/intel/ipu6-drivers)).
- Built on the Linux kernel (`ipu-bridge`, `vsc-tp`, `ov01a10`) and on
  [libcamera](https://libcamera.org/) and its software ISP.
- Fedora bug about this sensor:
  [Bug 2337595](https://bugzilla.redhat.com/show_bug.cgi?id=2337595).
- Created with the help of the **Claude Opus 5.5** model (Anthropic).

### License

This project is licensed under the **GNU General Public License v2.0**
([`LICENSE`](LICENSE)). Anyone may use, change and share it, also
commercially, but whoever distributes it, changed or not, must publish the
full source under the same license.

One exception: the libcamera patch (`libcamera/`) stays
LGPL-2.1-or-later, the license of libcamera itself, so that it can be
merged into libcamera. All license texts: [`LICENSES/`](LICENSES/).

---

## Polski

Wbudowana kamera laptopa Dell Latitude 9420 nie działa na standardowym
Linuksie. Ten projekt uruchamia ją w zwykłych aplikacjach (GNOME Snapshot,
Firefox, Chrome, wideorozmowy przez PipeWire) z poprawnymi kolorami.

> Powstał z użyciem modelu **Claude Opus 5.5** (Anthropic). Kod był
> testowany na prawdziwym sprzęcie, ale przed użyciem przeczytaj
> [Stan](#stan).

### Sprzęt

| Element | Szczegóły |
|---|---|
| Laptop | Dell Latitude 9420 2-in-1 (wersja zwykła, bez obrotowego ekranu, nie była testowana) |
| Przetwarzanie obrazu | Intel IPU6, Tiger Lake (PCI 8086:9a19), sensor nie ma własnego ISP |
| Sensor | OmniVision OV01A1S, ACPI `OVTI01AS`, 1296x816, filtr **RGB-IR** 4x4 |
| Między sensorem a IPU6 | Intel Visual Sensing Controller (IVSC, ACPI `INTC1058`/`INTC1059`), na mostku USB LJCA |

Testowane na Fedorze 44 z jądrem `7.3.9-200.fc44` i libcamera 0.7.2.

### Co nie działało i co zmienia ten projekt

| # | Problem | Poprawka | Gdzie |
|---|---|---|---|
| 1 | Sterownik IVSC (`vsc-tp`) nie znajduje swoich pinów GPIO, bo firmware Tiger Lake podaje je w innej kolejności | Zapasowe przypisanie GPIO dla tego układu | `kernel/mei-vsc-hw` |
| 2 | Tabele ACPI nie mówią, że sensor jest podłączony przez IVSC (`_DEP` wymienia tylko układ zasilania INT3472), więc IVSC nie trafia do grafu kamery, a sensor nie dostaje zasilania ani łącza CSI-2 | Wyjątek DMI w `ipu-bridge` dla Latitude 9420, który dodaje IVSC | `kernel/ipu-bridge` |
| 3 | Sterownik `ov01a10` nie zna wariantu OV01A1S (`OVTI01AS`) | Nowy wariant z różnicami w rejestrach i czekanie, aż IVSC włączy zasilanie sensora | `kernel/ov01a10` |
| 4 | Programowy ISP w libcamera nie zna wzoru RGB-IR 4x4: obraz jest zielony i zaszumiony | Dekoder RGB-IR z odejmowaniem podczerwieni, statystyki, filtr czasowy szumu i plik strojenia; działa na zintegrowanej karcie graficznej, z zapasową ścieżką na procesorze | `libcamera/` |

Wzór filtrów sensora (2 na 8 pikseli widzą tylko podczerwień, a piksele
kolorowe też ją widzą, bo nie ma filtra IR):

```
G R G B
I G I G
G B G R
I G I G
```

### Zawartość repozytorium

```
kernel/ipu-bridge/      poprawiony ipu-bridge.c (z Linuksa 7.3.9) + Kbuild
kernel/mei-vsc-hw/      poprawiony vsc-tp.c, niezmienione vsc-fw-loader.c/vsc-tp.h + Kbuild
kernel/ov01a10/         poprawiony ov01a10.c + Kbuild
kernel/patches/         te same zmiany jako łatki do Linuksa 7.3.9
kernel/dkms.conf        konfiguracja DKMS (razem z kernel/Kbuild)
libcamera/              łatka do libcamera 0.7.2
scripts/                skrypty budowania, instalacji, odinstalowania i sprawdzania
tools/                  narzędzia dla programistów (podgląd surowej klatki, statystyki IR
                        i migotania, pomiar winietowania)
LICENSES/               teksty licencji
.github/                formularz zgłoszenia błędu i workflow sprawdzania kompilacji
```

### Instalacja (Fedora)

Wszystkie polecenia uruchamiaj w katalogu repozytorium. Skrypty, które
zmieniają system, wymagają `sudo`; skrypty budujące uruchamiaj **bez**
`sudo`.

1. Narzędzia do budowania (jednorazowo):
   ```bash
   sudo dnf install gcc make kernel-devel-$(uname -r) dkms rpm-build dnf-plugins-core libcamera-tools
   ```
   ```bash
   sudo dnf builddep libcamera
   ```
2. Moduły jądra przez DKMS (zalecane: przebudowują się same dla każdego
   nowego jądra):
   ```bash
   sudo bash scripts/install-dkms.sh
   ```
   Bez DKMS (tylko dla bieżącego jądra, trzeba powtarzać po każdej
   aktualizacji jądra):
   ```bash
   bash scripts/build-modules.sh
   ```
   ```bash
   sudo bash scripts/install-modules.sh
   ```
3. libcamera (trwa kilka minut, pobiera pakiet źródłowy Fedory):
   ```bash
   bash scripts/build-libcamera-rpm.sh
   ```
   ```bash
   sudo bash scripts/install-libcamera-rpm.sh
   ```
4. Restart, potem sprawdzenie:
   ```bash
   bash scripts/check-camera.sh --capture
   ```
   Każda linia powinna mieć `[ok]`. Potem otwórz Snapshot albo dowolny
   komunikator wideo.

**Secure Boot:** jądro z włączonym Secure Boot ładuje tylko podpisane
moduły.

- Przy DKMS moduły podpisuje własny klucz DKMS. Jeśli `install-dkms.sh`
  napisze, że klucz nie jest jeszcze zarejestrowany, uruchom
  `sudo mokutil --import /var/lib/dkms/mok.pub`, zrestartuj komputer i
  potwierdź klucz w niebieskim menedżerze MOK.
- Bez DKMS `install-modules.sh` zatrzyma się, gdy Secure Boot jest
  włączony. Utwórz klucz, zarejestruj go i podaj skryptowi:

```bash
openssl req -new -x509 -newkey rsa:2048 -nodes -days 36500 -subj "/CN=local module signing" -outform DER -keyout mok.priv -out mok.der
```
```bash
sudo mokutil --import mok.der
```

Zrestartuj komputer i potwierdź klucz w niebieskim menedżerze MOK, potem:

```bash
sudo SIGN_KEY=$PWD/mok.priv SIGN_CERT=$PWD/mok.der bash scripts/install-modules.sh
```

Chroń plik `mok.priv` (`chmod 600 mok.priv`). Jeśli używasz już akmods (np.
dla NVIDII), jego zarejestrowany klucz zostanie użyty automatycznie.

**Po aktualizacji jądra** DKMS sam przebuduje moduły. Bez DKMS uruchom
ponownie `build-modules.sh` i `install-modules.sh`; do tego czasu kamera
nie działa z nowym jądrem (nic innego się nie psuje). Jeśli nowe jądro
zmieni funkcje, z których korzystają te moduły, budowanie nie uda się w
obu przypadkach i trzeba zaktualizować źródła (wykryje to cotygodniowe
sprawdzanie kompilacji).

**Po aktualizacji libcamera z Fedory** powtórz krok 3: aktualizacja
zastępuje poprawiony pakiet i do tego czasu kolory są złe.

### Odinstalowanie

```bash
sudo bash scripts/uninstall-dkms.sh
```

(Na czas instalacji DKMS odkłada na bok oryginalne moduły jądra o tych
samych nazwach; to polecenie przywraca je na miejsce.)

albo, dla instalacji bez DKMS:

```bash
sudo bash scripts/uninstall-modules.sh
```

oraz libcamera:

```bash
sudo bash scripts/uninstall-libcamera-rpm.sh
```

Potem restart.

### Ustawienia (zmienne środowiskowe)

Ustawia się je dla PipeWire albo dla jednego programu, np.
`LIBCAMERA_SOFTISP_TNR=0 cam -c1 ...`.

| Zmienna | Domyślnie | Znaczenie |
|---|---|---|
| `LIBCAMERA_SOFTISP_RGBIR` | włączone dla `ov01a1s` | `0` wyłącza obróbkę RGB-IR, `1` wymusza ją |
| `LIBCAMERA_SOFTISP_IR_COEF` | `0.28,0.32,0.24` | ile podczerwieni widzą piksele R, G, B (jedna wartość albo `r,g,b`, od 0 do 4) |
| `LIBCAMERA_SOFTISP_TNR` | włączone | `0` wyłącza filtr czasowy szumu |
| `LIBCAMERA_SOFTISP_TNR_MOTION` | `12` | próg ruchu filtra szumu: niższy szybciej reaguje na ruch, wyższy mocniej usuwa migotanie |
| `LIBCAMERA_SOFTISP_GPU` | włączone | `0` przenosi obróbkę obrazu z karty graficznej na procesor (prostsza obróbka, patrz niżej, i dużo większe obciążenie procesora) |
| `LIBCAMERA_SOFTISP_AWB_GREY` | `12` | balans bieli bierze pod uwagę tylko miejsca, których kolor różni się od szarego o najwyżej tyle procent (od 1 do 100); więcej to bliżej metody „szarego świata” |

Te działają tylko na karcie graficznej:

| Zmienna | Domyślnie | Znaczenie |
|---|---|---|
| `LIBCAMERA_SOFTISP_LUMA_NR` | `1.0` | siła przestrzennego filtra szumu jasności; `0` go wyłącza |
| `LIBCAMERA_SOFTISP_CHROMA_NR` | `2.0` | siła filtra szumu kolorów; `0` go wyłącza |
| `LIBCAMERA_SOFTISP_SHARPEN` | `1.2` | siła wyostrzania (od 0 do 4); `0` je wyłącza |
| `LIBCAMERA_SOFTISP_SHARPEN_CORING` | `2.0` | szczegóły mniejsze niż ta część szumu nie są wyostrzane; więcej daje gładszy, mniej ostry obraz |
| `LIBCAMERA_SOFTISP_CHROMA_FADE` | `32` | poniżej tej jasności (jednostki 10-bitowe ponad czernią) kolor przechodzi w szarość, co ukrywa kolorowy szum w ciemnych miejscach |
| `LIBCAMERA_SOFTISP_DPC` | włączone | `0` wyłącza poprawianie pojedynczych jasnych lub ciemnych (wadliwych) pikseli |
| `LIBCAMERA_SOFTISP_EDGE_GREEN` | włączone | `0` wyłącza interpolację zieleni wzdłuż krawędzi |
| `LIBCAMERA_SOFTISP_TNR_DILATE` | włączone | `0`: ruch w sąsiednim obszarze nie wyłącza filtra czasowego szumu |

Plik strojenia `/usr/share/libcamera/ipa/simple/ov01a1s.yaml` ustawia
kontrast (1,25), nasycenie (1,25), wygładzanie balansu bieli oraz
korekcję winietowania. Korekcja została zmierzona na jednym egzemplarzu
Latitude 9420; jak zmierzyć własną kamerę: `tools/calibrate_lsc.py`.

### Stan

Działa:
- kolorowy obraz 1288x808, 30 fps, w aplikacjach używających PipeWire;
- dioda kamery świeci, gdy kamera pracuje (steruje nią sprzęt, nie te
  sterowniki);
- kamera startuje sama po uruchomieniu systemu, bez żadnych skryptów;
- obróbka obrazu działa na zintegrowanej karcie graficznej (Iris Xe,
  OpenGL ES 3.0): nagranie 300 klatek przez `cam` zajęło 0,8 s czasu
  procesora, a z `LIBCAMERA_SOFTISP_GPU=0` 8,1 s (około 7 % zamiast 70 %
  jednego rdzenia przy 30 fps);
- na karcie graficznej obraz dostaje też poprawianie wadliwych pikseli,
  korekcję winietowania, przestrzenne filtry szumu jasności i kolorów oraz
  wyostrzanie bez obwódek. Ścieżka na procesorze robi tylko debayer, odejmowanie
  podczerwieni i filtr czasowy szumu, więc jej obraz jest bardziej
  zaszumiony i mniej ostry;
- sprawdzone z Microsoft Teams i Google Meet w Firefoksie.

Znane problemy:
- po uśpieniu laptopa kamera może przez kilka minut nie podawać obrazu (w
  logu jądra: `stream stop time out`); wraca sama, restart naprawia od razu;
- ścieżka GPU daje tylko formaty 32-bitowe (`XRGB8888`, `XBGR8888` i ich
  odmiany z kanałem alfa); program, który wymaga 24-bitowego
  `BGR888`/`RGB888`, potrzebuje `LIBCAMERA_SOFTISP_GPU=0`;
- przy słabym świetle sensor pracuje na maksymalnym wzmocnieniu, więc obraz
  jest ziarnisty i ciemniejszy niż w Windows;
- do rogów obiektywu dociera tylko około jednej czwartej światła ze
  środka; korekcja je rozjaśnia, więc w ciemnym pokoju brzegi obrazu są
  bardziej ziarniste niż środek;
- tylko jeden strumień naraz; zażądanie jednocześnie obrazu przetworzonego i
  surowego może zablokować kamerę na około minutę;
- format surowy (`SGRBG10_CSI2P`) działa w 10 fps; aplikacje używają
  formatów przetworzonych, więc ich to nie dotyczy;
- komunikaty `csi2-1 error: Transfer FIFO overflow` przy zatrzymaniu obrazu
  są nieszkodliwe;
- piksele podczerwieni służą tylko do poprawy kolorów; to nie jest kamera
  IR, więc logowanie twarzą w stylu Windows Hello nie zadziała.

### Zgłaszanie problemów

Otwórz zgłoszenie (issue) z formularzem „Camera problem”. Prosi on o wynik
`bash scripts/check-camera.sh --capture`, który nie zawiera numerów
seryjnych ani innych danych osobowych. Nie wklejaj całego wyniku `dmesg`.

### Automatyczne sprawdzanie kompilacji

Workflow GitHub Actions (`.github/workflows/build.yml`) uruchamia się w
każdy poniedziałek i przy każdym wysłaniu zmian: buduje moduły jądra dla
najnowszego jądra Fedory (stabilnego i rawhide) oraz przebudowuje aktualną
libcamera z Fedory z łatką. Nieudane uruchomienie oznacza, że nowe jądro
albo nowa libcamera wymaga aktualizacji źródeł. GitHub wstrzymuje
zaplanowane uruchomienia po 60 dniach bez aktywności w repozytorium; można
je wznowić w zakładce Actions.

### Twórcy

- Wartości rejestrów OV01A1S pochodzą z zewnętrznego sterownika Intela
  ([intel/ipu6-drivers](https://github.com/intel/ipu6-drivers)).
- Projekt opiera się na jądrze Linux (`ipu-bridge`, `vsc-tp`, `ov01a10`) i
  na [libcamera](https://libcamera.org/) z jej programowym ISP.
- Zgłoszenie w Fedorze dotyczące tego sensora:
  [Bug 2337595](https://bugzilla.redhat.com/show_bug.cgi?id=2337595).
- Powstał z użyciem modelu **Claude Opus 5.5** (Anthropic).

### Licencja

Projekt jest na licencji **GNU General Public License v2.0**
([`LICENSE`](LICENSE)). Każdy może go używać, zmieniać i udostępniać, także
komercyjnie, ale kto go rozpowszechnia, ze zmianami lub bez, musi
udostępnić pełne źródła na tej samej licencji.

Jeden wyjątek: łatka do libcamera (`libcamera/`) pozostaje na licencji
LGPL-2.1-or-later, czyli licencji samej libcamera, żeby mogła zostać
przyjęta do libcamera. Wszystkie teksty licencji: [`LICENSES/`](LICENSES/).
