# TinyASR для Hex

Локальная диктовка для [Hex](https://github.com/anomalyco/hex) на Windows. Сервер распознавания
речи, карточка живого текста в стиле Hex и словарь технических терминов. Всё работает на вашем
компьютере, аудио никуда не отправляется.

[![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D4?logo=windows&logoColor=white)](#требования)
[![Hex](https://img.shields.io/badge/Hex-remote%20dictation-111111)](https://github.com/anomalyco/hex)
[![TinyASR](https://img.shields.io/badge/TinyASR-RU%20%2F%20EN%20%2F%20UK-6b8cff)](https://github.com/dkaraush/tinyasr)
[![License](https://img.shields.io/github/license/nerpum/tinyasr-hex?color=green)](LICENSE)

![Живое распознавание в карточке TinyASR](assets/preview.gif)

<sub><a href="assets/recording.mp4">Смотреть запись со звуком</a> · 28 секунд, 1428×324</sub>

## Что это

- **Быстро.** Модель на 32 МБ отвечает за десятки и сотни миллисекунд на процессоре, видеокарта
  не нужна.
- **Приватно.** Сервер слушает только `127.0.0.1`, в логи не попадают текст и аудио.
- **Просто.** Одна команда ставит сервер, карточку и ярлыки, а Hex переключает на локальную
  модель.
- **Слова под рукой.** В словаре 85 отобранных терминов. Среди них `OpenCode`, `Docker`,
  `TypeScript`, `Kubernetes`, `TinyASR`, `PyTorch` и `WSL`.

## Установка

Откройте PowerShell и выполните одну команду.

```powershell
irm https://raw.githubusercontent.com/nerpum/tinyasr-hex/main/install.ps1 | iex
```

Скрипт скачает проект в `%LOCALAPPDATA%\TinyASR-Hex` и сделает всё остальное.

1. Проверит, стоит ли Hex, и при отсутствии поставит его официальным установщиком.
2. Найдёт Python 3.10 или новее (при необходимости поставит Python 3.12 через `winget`) и
   распакует готовое окружение карточки из релиза. Без pip и без PyPI.
3. Скачает `tinyasr-server.exe`, модель TinyASR (32 МБ) и детектор речи Silero VAD (2 МБ). У
   каждого файла проверит контрольную сумму.
4. Добавит 85 терминов в словарь Hex.
5. Включит в Hex режим Remote dictation и Custom API `http://127.0.0.1:8765/v1` с моделью
   `tinyasr-ru-it-32m`.
6. Создаст ярлыки в меню Пуск и автозапуск при входе в Windows, потом сразу запустит сервер с
   карточкой.

Обновить только карточку живого текста, без переустановки сервера и без правок в Hex.

```powershell
# из папки установки
powershell -ExecutionPolicy Bypass -File .\install.ps1 -OverlayOnly
```

Установка из исходников.

```powershell
git clone https://github.com/nerpum/tinyasr-hex
cd tinyasr-hex
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Можно скачать ZIP-архив репозитория, распаковать и запустить `install.ps1` из папки.

### Требования

- Windows 10 или 11, x64.
- Около 250 МБ свободного места на диске.
- Интернет нужен только на время установки.
- [Hex](https://github.com/anomalyco/hex/releases/latest). Установщик поставит последнюю сборку
  для разработчиков, потому что режим Remote dictation есть только в ней.
- Python 3.10 или новее. Установщик попробует поставить его через `winget`. Готовое окружение
  собрано на Python 3.14.
- Процессор с AVX2. Подойдут Intel Haswell 2013 года и новее, AMD Excavator или Zen и новее.

Если корпоративная сеть не пускает `huggingface.co`, задайте зеркало перед установкой.

```powershell
$env:HF_ENDPOINT = "https://hf-mirror.com"
```

## Сколько занимает

Замеры на установленной копии в `%LOCALAPPDATA%\TinyASR-Hex`. Память это рабочий набор процесса
(Working Set), диск это папка установки.

| Что | Память в покое | Память во время диктовки | На диске |
| :--- | :--- | :--- | :--- |
| `tinyasr-server.exe` | 85 МБ | 90–135 МБ | 1,9 МБ |
| Карточка (`live-overlay.py`) | 45 МБ | 36–45 МБ | 96 МБ (окружение Python) |
| Модель, VAD и прочее | нет данных | нет данных | 34 МБ |
| **Папка установки всего** | | | **133 МБ** |

- Сервер в покое почти не нагружает процессор. Память под модель он держит выделенной, около
  85–100 МБ.
- Во время распознавания пик зависит от длины фразы. На записи в 14 секунд сервер поднялся до
  135 МБ, на короткой реплике держится около 90 МБ.
- Hex при этом занимает свои обычные 83–90 МБ, а сам сервер без карточки на диск ничего лишнего
  не ставит.
- Временные файлы установщик удаляет за собой. Логи (`server.log`, `overlay.log`, `last.txt`)
  лежат в папке установки и растут медленно.

## Что внутри

| Файл | Назначение |
| :--- | :--- |
| [`install.ps1`](install.ps1) | Установка за одну команду. Сервер, модели, окружение карточки, настройки Hex, ярлыки и автозапуск. С ключом `-OverlayOnly` обновляет только карточку. |
| [`live-overlay.py`](live-overlay.py) | Карточка живого текста под экраном в стиле Hex. Следит за состоянием диктовки через локальный API Hex. |
| [`launch-server.ps1`](launch-server.ps1) | Скрытый запуск сервера с высоким приоритетом и карточки. Без него Windows замедляет распознавание примерно в 7 раз. |
| [`start-server.cmd`](start-server.cmd) · [`stop-server.cmd`](stop-server.cmd) | Запуск и остановка сервера с карточкой. |
| [`vocabulary/lexicon.txt`](vocabulary/lexicon.txt) | 85 терминов для словаря Hex. Подробности и источники в [`vocabulary/README.md`](vocabulary/README.md). |
| [`tests/texts.md`](tests/texts.md) | 11 текстов для проверки распознавания. Пушкин, скороговорки, технический микс, английский, цифры, длинный монолог. |
| [`uninstall.ps1`](uninstall.ps1) | Удаляет автозапуск, ярлыки и по желанию папку установки. |
| [`tools/make-venv-zip.ps1`](tools/make-venv-zip.ps1) | Сборка `overlay-venv.zip` для релиза. Нужен только сопровождающим. |

Сервер и модель построены на открытых проектах
[alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server) (Apache-2.0) и
[alesha-pro/TinyASR-RU-IT](https://huggingface.co/alesha-pro/TinyASR-RU-IT) (Apache-2.0).

## Структура репозитория

```text
install.ps1            одна команда. Скачать, проверить, настроить, запустить
uninstall.ps1          убрать автозапуск, ярлыки и по желанию папку
launch-server.ps1      скрытый запуск сервера и карточки
launch-hidden.vbs      ярлык без окна консоли для launch-server.ps1
start-server.cmd       ручной запуск
stop-server.cmd        ручная остановка
live-overlay.py        карточка живого текста (Win32 и Pillow)
requirements.txt       зависимости карточки для pip
vocabulary/            lexicon.txt (85 терминов) и описание словаря
tests/texts.md         11 текстов для проверки распознавания
fonts/                 Inter и лицензия OFL
licenses/              Apache-2.0 и NOTICE для tinyasr-server
assets/preview.gif     живое распознавание в карточке
assets/recording.mp4   запись диктовки со звуком
tools/                 сборка overlay-venv.zip для релиза
.github/               проверка, шаблоны issue и pull request
```

## Как пользоваться

1. Зажмите клавишу диктовки Hex и говорите. Под экраном появится карточка **TinyASR** с живым
   текстом. Слова, которые уже распознаны, белые, а текущее слово серое.
2. Отпустите клавишу. Hex вставит распознанный текст в активное окно.
3. Карточка исчезнет сама через пару секунд.

Сервер и карточка запускаются автоматически при входе в Windows. Вручную можно так.

```powershell
.\start-server.cmd    # запустить
.\stop-server.cmd     # остановить
```

Ярлыки **TinyASR for Hex** и **TinyASR for Hex - Stop** появляются в меню Пуск.

### Проверка установки

```powershell
# Сервер отвечает?
curl.exe -s http://127.0.0.1:8765/health

# Какие термины ушли в последнем запросе?
Select-String -Path "$env:LOCALAPPDATA\TinyASR-Hex\server.log" -Pattern 'hotwords=' | Select-Object -Last 1
```

В ответе `/health` должны быть `ok` и имя модели `tinyasr-ru-it-32m`. Полная диагностика лежит
в `server.log` и `overlay.log` в папке установки.

## Как это устроено

```text
Hex (микрофон, клавиша диктовки, вставка текста)
   │  HTTP POST /v1/audio/transcriptions   и hotwords из словаря Hex
   ▼
tinyasr-server  ← 127.0.0.1:8765 →  модель TinyASR-RU-IT (RU / EN / UK)
   ▲
   │  WebSocket /v1/audio/stream   только для карточки
live-overlay.py  ← читает состояние Hex через local-api.json и рисует текст
```

- **Hex** отправляет аудио на локальный OpenAI-совместимый API и вставляет ответ в активное
  поле.
- **tinyasr-server** декодирует речь и отдаёт текст. Горячие слова из словаря Hex повышают
  шанс, что `OpenCode` не превратится в `Open code`, а `WSL` в `VSL`.
- **Карточка** не вмешивается в диктовку. Она замечает, что Hex начал запись, открывает свой
  WebSocket-поток и показывает тот же текст на экране. Поэтому карточка работает и при
  удержании клавиши, и при двойном нажатии, и при запуске диктовки из CLI. Текст последней
  диктовки сохраняется в `last.txt` для отладки.

### Почему словарь такой короткий

Hex передаёт удалённому серверу не больше 128 терминов и 4 КБ текста за запрос. Большие списки
подсказок ухудшают распознавание. Декодер начинает слышать слова из списка там, где их нет. Мы
проверили это на реальных записях. Например, 500 частых русских слов превращали `TinyASR` в
«тени asser», а 2 000 английских терминов превращали `TypeScript` в «Peach». Поэтому в словаре
только 85 терминов, где ошибки самые частые. Подробности, цифры и источники в
[`vocabulary/README.md`](vocabulary/README.md).

Добавить свой термин можно одной командой. Hex подхватывает изменение сразу, перезапуск не
нужен.

```powershell
& "$env:APPDATA\hex\bin\hex.com" vocabulary add "Мой Термин"
```

## Проверка качества распознавания

В [`tests/texts.md`](tests/texts.md) собраны 11 текстов. Классика, скороговорки, короткие
термины, два технических микса, английский абзац, числа и даты, имена и бренды, пунктуация,
длинный монолог и самоисправления. Читайте вслух и сравнивайте с оригиналом. На всё уходит
около пяти минут.

Быстрый чек-лист после установки.

- [ ] `Открой Docker и Kubernetes.` Оба термина на месте.
- [ ] `Проверь Grafana и Prometheus.` Без «графану» и «Прометеус».
- [ ] `Проверь TinyASR и PyTorch.` `TinyASR` целиком.
- [ ] `Открой WSL и PowerShell.` `WSL`, а не `VSL`.
- [ ] `Включи live-режим.` `live`, а не `life`.
- [ ] Длинный монолог не теряет слова к концу.

## Частые вопросы

**Нужно ли запускать сервер вручную после перезагрузки?**
Нет. Установщик добавляет автозапуск при входе в Windows. Если отключали автозапуск, запустите
`start-server.cmd` или ярлык из меню Пуск.

**Почему сервер запускается с высоким приоритетом?**
Windows замедляет фоновые процессы через EcoQoS. Без высокого приоритета декодирование идёт
примерно в 7 раз медленнее. `launch-server.ps1` поднимает приоритет после старта.

**Можно использовать без Hex?**
Да. Сервер даёт обычный OpenAI-совместимый API на `http://127.0.0.1:8765/v1` и потоковый
WebSocket `/v1/audio/stream`. Карточка привязана к локальному API Hex.

**Как изменить порт или число потоков?**
Порт `8765` указан в `launch-server.ps1` и в настройке Hex
`remote_transcription.custom.base_url`. Число потоков выбирается автоматически, оно равно
`min(8, число ядер)`. Модель и VAD можно заменить, положив другие файлы в `models/`.

**Как обновить только карточку живого текста?**
Запустите из папки установки `install.ps1 -OverlayOnly`. Он перезапустит только карточку и не
тронет сервер и настройки Hex.

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\TinyASR-Hex\install.ps1" -OverlayOnly
```

**Где посмотреть, что распознала карточка?**
Текст последней диктовки лежит в `last.txt` рядом с `overlay.log` в папке установки.

**Как удалить?**
Запустите `uninstall.ps1`. Скрипт остановит процессы, уберёт автозапуск и ярлыки. Папка
установки останется. Добавьте `-RemoveFiles`, чтобы удалить и её. Настройки Hex не сбрасываются.
Вернуть локальную модель можно в Hex в разделе Settings, Labs, Remote dictation.

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

**Безопасно ли это?**
Сервер слушает только `127.0.0.1` и никуда не отправляет аудио. Установщик скачивает файлы
только с GitHub, Hugging Face и `anoma.ly` (официальный установщик Hex). Для сервера, модели и
VAD проверяется SHA-256. Скрипты можно прочитать целиком в этом репозитории.

## Благодарности

- [alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server): лёгкий сервер с OpenAI-совместимым API.
- [TinyASR](https://github.com/dkaraush/tinyasr) и [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR): движок и модели.
- [anomalyco/hex](https://github.com/anomalyco/hex): приложение для диктовки.
- [OpenCode](https://github.com/anomalyco/opencode): интерфейс, показанный в демо.
- [Inter](https://rsms.me/inter/): шрифт карточки.
- [Leonxlnx/cinetic](https://github.com/Leonxlnx/cinetic): движок, которым собран демо-ролик.

## Лицензия

Код этого репозитория распространяется по лицензии [MIT](LICENSE). Сторонние компоненты и их
лицензии перечислены в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
