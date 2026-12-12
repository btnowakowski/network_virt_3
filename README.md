# network_virt_3

Sprawozdanie z ćwiczenia „Wdrożenie systemu Wazuh w środowisku Docker na Ubuntu Server”

## Zawartość

| Ścieżka | Co to jest |
| --- | --- |
| `sprawozdanie/sprawozdanie.md` | Treść sprawozdania (to edytujemy) |
| `sprawozdanie/sprawozdanie.pdf` | Gotowy PDF do wysłania na Moodle |
| `sprawozdanie/zrzuty/` | Zrzuty ekranu używane w sprawozdaniu |
| `sprawozdanie/logi/` | Pełne wyniki poleceń z obu maszyn |
| `sprawozdanie/styl.css` | Wygląd PDF-a |
| `sprawozdanie/generuj-pdf.sh` | Skrypt budujący PDF |

## Jak dopisać się jako autor

1. Otwórz `sprawozdanie/sprawozdanie.md`.
2. Na samej górze pliku znajdź listę `author:` i dopisz nową linię ze swoim imieniem i nazwiskiem (opcjonalnie z numerem albumu):

   ```yaml
   author:
     - "Bartosz Nowakowski 141961"
     - "Jan Kowalski"
     - "Anna Nowak 123456"
   ```

   Każdy autor to osobna linia zaczynająca się od dwóch spacji, myślnika i spacji. Imię i nazwisko musi być w cudzysłowie. Linie zaczynające się od `#` to nieaktywne przykłady, można je nadpisać albo usunąć.
3. Zapisz plik i wygeneruj PDF (niżej). Autorzy pojawią się pod tytułem, każdy w osobnej linii.

## Jak wygenerować PDF

Wymagany jest program `pandoc` oraz pakiet Pythona `weasyprint` (wersja jest w `requirements.txt`).

```bash
brew install pandoc            # macOS; na Ubuntu/Debianie: sudo apt install pandoc
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
./sprawozdanie/generuj-pdf.sh
```

Skrypt nadpisuje `sprawozdanie/sprawozdanie.pdf`. Po każdej zmianie w pliku `.md` trzeba go uruchomić ponownie.

## Automatyczne budowanie

Po każdym scaleniu zmian do gałęzi `main` GitHub Actions buduje PDF (plik `.github/workflows/sprawozdanie-pdf.yml`) i zapisuje go w repozytorium jako `sprawozdanie/sprawozdanie.pdf`, zastępując poprzednią wersję. Wystarczy więc zmienić plik `.md`, a po chwili zrobić `git pull`, żeby mieć aktualny PDF.

Nie commituj własnoręcznie zbudowanego PDF-a razem ze zmianami w `.md`, bo przy równoległej pracy kilku osób będzie powodował konflikty.
