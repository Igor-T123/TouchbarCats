# TouchbarCats

Dwa pikselowe koty (rudy i biało-rudy) chodzą po Touch Barze nad każdą aplikacją.

## Budowanie

    ./build.sh

Powstaje `build/TouchbarCats.app` (podpisana ad-hoc). Wymaga tylko Command Line Tools.

## Uruchomienie

    open build/TouchbarCats.app

Koty pojawiają się od razu. Łapka 🐾 w Control Strip na Touch Barze od razu chowa i pokazuje koty. Ikona 🐾 w górnym pasku
otwiera menu (Pokaż/Ukryj koty, Uruchamiaj przy logowaniu, Zakończ).
Dotknięcie kota sprawia, że podskakuje i mówi „miau”.

## Instalacja w Programach

    ./build.sh --install

Kopiuje aplikację do `/Applications`. Opcję „Uruchamiaj przy logowaniu” (menu 🐾) najlepiej włączać
z tej kopii.

## Wyjście

Menu 🐾 w górnym pasku, pozycja „Zakończ” (⌘Q).
