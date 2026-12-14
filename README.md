# TouchbarCats

Pikselowe zwierzaki chodzą po Touch Barze nad każdą aplikacją. Do wyboru w menu 🐾 są dwie pary:

1. **Rudy i Biało-rudy** (dwa koty)
2. **Haczi i Koralinka** (czarny labrador i trójkolorowa kotka)

## Budowanie

    ./build.sh

Waliduje sprite'y, uruchamia testy (`CatsCoreChecks`) i tworzy `build/TouchbarCats.app` (podpisana ad-hoc). Wymaga tylko Command Line Tools.

## Uruchomienie

    open build/TouchbarCats.app

Zwierzaki pojawiają się od razu. Łapka 🐾 w Control Strip na Touch Barze chowa je i pokazuje z powrotem.
Ikona 🐾 w górnym pasku otwiera menu (Pokaż/Ukryj, wybór pary: Rudy i Biało-rudy / Haczi i Koralinka, Uruchamiaj przy logowaniu, Zakończ).
Dotknięcie zwierzaka sprawia, że podskakuje i mówi „miau” (koty) lub „hau” (Haczi). Gdy zwierzaki na siebie wpadną, zamieniają się w chmurę bójki; dotknięcie chmury kończy bójkę.

## Instalacja w Programach

    ./build.sh --install

Kopiuje aplikację do `/Applications`. Opcję „Uruchamiaj przy logowaniu” (menu 🐾) najlepiej włączać z tej kopii. Uruchomienie: `open /Applications/TouchbarCats.app`.

## Podgląd w przeglądarce

    python3 -m http.server 8765

Następnie otwórz `http://localhost:8765/preview/`.

## Wyjście

Menu 🐾 w górnym pasku, pozycja „Zakończ” (⌘Q).
