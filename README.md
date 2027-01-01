# TinyASR for Hex

Локальная диктовка для [Hex](https://github.com/anomalyco/hex) на Windows: быстрый сервер
распознавания речи, карточка живого текста в стиле Hex и отобранный словарь технических
терминов. Всё работает на вашем компьютере, аудио никуда не отправляется.

[![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D4?logo=windows&logoColor=white)](#требования)
[![Hex](https://img.shields.io/badge/Hex-remote%20dictation-111111)](https://github.com/anomalyco/hex)
[![TinyASR](https://img.shields.io/badge/TinyASR-RU%20%2F%20EN%20%2F%20UK-6b8cff)](https://github.com/dkaraush/tinyasr)
[![License](https://img.shields.io/github/license/nerpum/tinyasr-hex?color=green)](LICENSE)

[![Демо-видео](assets/preview.jpg)](https://github.com/nerpum/tinyasr-hex/releases/download/v1.0.0/preview.mp4)

<sub><a href="https://github.com/nerpum/tinyasr-hex/releases/download/v1.0.0/preview.mp4">▶ Смотреть демо-видео</a> · 20 секунд, со звуком</sub>

## Что это

- **Быстро.** Модель на 32 МБ отвечает за десятки–сотни миллисекунд на CPU, без видеокарты.
- **Приватно.** Сервер слушает только `127.0.0.1`, логи не содержат текста и аудио.
- **Понятно.** Одна команда установки, ярлык в меню Пуск, переключение Hex на локальную модель.
- **С заботой о словах.** 85 отобранных технических терминов уже в словаре: `OpenCode`, `Docker`,
  `TypeScript`, `Kubernetes`, `TinyASR`, `PyTorch`, `WSL` и другие.

## Установка

### Вариант 1: одна команда

Откройте PowerShell и выполните:

```powershell
irm https://raw.githubusercontent.com/nerpum/tinyasr-hex/main/install.ps1 | iex
```

Скрипт сам скачает проект в `%LOCALAPPDATA%\TinyASR-Hex` и сделает всё остальное:

1. проверит, есть ли Hex, и при отсутствии поставит его официальным установщиком;
2. найдёт Python 3.10+ (при необходимости поставит Python 3.12 через `winget`) и распакует
   готовое окружение оверлея из релиза — без pip и без доступа к PyPI;
3. скачает `tinyasr-server.exe`, модель TinyASR (32 МБ) и детектор речи Silero VAD (2 МБ),
   сверив контрольные суммы;
4. добавит 85 терминов в словарь Hex;
5. включит Hex → Remote dictation → Custom API `http://127.0.0.1:8765/v1` с моделью
   `tinyasr-ru-it-32m`;
6. создаст ярлыки в меню Пуск, автозапуск при входе в Windows и сразу запустит сервер с оверлеем.

Обновить только карточку (без переустановки сервера и настроек Hex):

```powershell
# из папки установки
powershell -ExecutionPolicy Bypass -File .\install.ps1 -OverlayOnly

# или из исходников
git clone https://github.com/nerpum/tinyasr-hex
cd tinyasr-hex
powershell -ExecutionPolicy Bypass -File .\install.ps1 -OverlayOnly
```

### Вариант 2: из исходников

```powershell
git clone https://github.com/nerpum/tinyasr-hex
cd tinyasr-hex
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Можно также скачать ZIP-архив репозитория, распаковать и запустить `install.ps1` из папки.

### Требования

- Windows 10 или 11, x64;
- около 250 МБ свободного места;
- интернет нужен только на время установки;
- [Hex](https://github.com/anomalyco/hex/releases/latest) — установится автоматически вместе с последней сборкой для разработчиков (Remote dictation есть только в ней);
- Python 3.10+ — установщик попробует поставить его через `winget`; готовая версия окружения собрана на Python 3.14;
- процессор с AVX2 (Intel Haswell 2013 года и новее, AMD Excavator/Zen и новее).

Если корпоративная сеть не пускает `huggingface.co`, задайте зеркало перед установкой:

```powershell
$env:HF_ENDPOINT = "https://hf-mirror.com"
```

## Что внутри

| Файл | Назначение |
| :--- | :--- |
| [`install.ps1`](install.ps1) | Установка за одну команду: файлы, сервер, модели, готовое окружение оверлея, настройки Hex, ярлыки и автозапуск. Ключ `-OverlayOnly` обновляет только карточку. |
| [`live-overlay.py`](live-overlay.py) | Карточка живого текста под экраном в стилистике Hex. Следит за состоянием диктовки через локальный API Hex. |
| [`launch-server.ps1`](launch-server.ps1) | Скрытый запуск сервера с высоким приоритетом (иначе Windows замедляет декодирование в ~7 раз) и оверлея. |
| [`start-server.cmd`](start-server.cmd) · [`stop-server.cmd`](stop-server.cmd) | Запуск и остановка сервера с оверлеем. |
| [`vocabulary/lexicon.txt`](vocabulary/lexicon.txt) | 85 терминов для словаря Hex. Подробности и источники — в [`vocabulary/README.md`](vocabulary/README.md). |
| [`tests/texts.md`](tests/texts.md) | 11 текстов для проверки распознавания: Пушкин, скороговорки, технический микс, английский, цифры, длинный монолог. |
| [`uninstall.ps1`](uninstall.ps1) | Удаление автозапуска, ярлыков и по желанию папки установки. |
| [`tools/make-venv-zip.ps1`](tools/make-venv-zip.ps1) | Сборка `overlay-venv.zip` для релиза (для сопровождающих). |

Сервер и модель используют готовые открытые проекты:
[alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server) (Apache-2.0) и
[alesha-pro/TinyASR-RU-IT](https://huggingface.co/alesha-pro/TinyASR-RU-IT) (Apache-2.0).

## Структура репозитория

```text
install.ps1            одна команда: скачать, проверить, настроить, запустить
uninstall.ps1          убрать автозапуск, ярлыки и (по желанию) папку
launch-server.ps1      скрытый запуск сервера + оверлея
launch-hidden.vbs      ярлык без окна консоли для launch-server.ps1
start-server.cmd       ручной запуск
stop-server.cmd        ручная остановка
live-overlay.py        карточка живого текста (Win32 + Pillow)
requirements.txt       зависимости оверлея для pip
vocabulary/            lexicon.txt (85 терминов) и описание словаря
tests/texts.md         11 текстов для проверки распознавания
fonts/                 Inter + лицензия OFL
licenses/              Apache-2.0 и NOTICE для tinyasr-server
assets/preview.mp4     демо-видео (то же, что в релизе)
assets/preview.jpg     кадр-постер для видео
tools/                 сборка overlay-venv.zip для релиза
.github/               CI-проверка, шаблоны issue и pull request
```

## Как пользоваться

1. Зажмите клавишу диктовки Hex (по умолчанию — та, что настроена в Hex → Shortcut) и говорите.
   Под экраном появится карточка **TinyASR** с живым текстом.
2. Отпустите клавишу — Hex вставит распознанный текст в активное окно.
3. Карточка исчезнет сама через пару секунд.

Сервер и оверлей запускаются автоматически при входе в Windows. Вручную:

```powershell
.\start-server.cmd    # запустить
.\stop-server.cmd     # остановить
```

Ярлыки **TinyASR for Hex** и **TinyASR for Hex - Stop** появляются в меню Пуск.

### Проверка установки

```powershell
# Сервер отвечает?
curl.exe -s http://127.0.0.1:8765/health
# {"status":"ok","model":"tinyasr-ru-it-32m"}

# Какие термины ушли в последнем запросе?
Select-String -Path "$env:LOCALAPPDATA\TinyASR-Hex\server.log" -Pattern 'hotwords=' | Select-Object -Last 1
```

Полная диагностика — в `server.log` и `overlay.log` в папке установки.

## Как это устроено

```text
Hex (микрофон, клавиша диктовки, вставка текста)
   │  HTTP POST /v1/audio/transcriptions   + hotwords из словаря Hex
   ▼
tinyasr-server  ← 127.0.0.1:8765 →  модель TinyASR-RU-IT (RU / EN / UK)
   ▲
   │  WebSocket /v1/audio/stream   (только для карточки)
live-overlay.py  ← читает состояние Hex через local-api.json и рисует текст
```

- **Hex** шлёт аудио на локальный OpenAI-совместимый API и вставляет ответ в активное поле.
- **tinyasr-server** декодирует речь и отдаёт текст; горячие слова из словаря Hex повышают
  шанс, что `OpenCode` не превратится в `Open code`, а `WSL` — в `VSL`.
- **Оверлей** не вмешивается в диктовку: он замечает, что Hex начал запись, открывает свой
  WebSocket-поток и показывает тот же текст в карточке. Поэтому карточка работает и при
  удержании клавиши, и при двойном нажатии, и при запуске диктовки из CLI.

### Почему словарь такой короткий

Hex передаёт удалённому серверу не больше 128 терминов и 4 КБ текста за запрос, а большие
списки подсказок ухудшают распознавание: декодер начинает слышать слова из списка там, где
их нет. Мы проверили это на реальных записях: например, 500 частых русских слов превращали
`TinyASR` в «тени asser», а 2 000 английских терминов — `TypeScript` в «Peach». Поэтому в
словаре только 85 терминов с высоким риском ошибки. Подробности, цифры и источники —
в [`vocabulary/README.md`](vocabulary/README.md).

Добавить свой термин можно одной командой (Hex подхватывает изменение сразу, перезапуск не нужен):

```powershell
& "$env:APPDATA\hex\bin\hex.com" vocabulary add "Мой Термин"
```

## Проверка качества распознавания

В [`tests/texts.md`](tests/texts.md) собраны 11 текстов: классика, скороговорки, короткие
термины, два технических микса, английский абзац, числа и даты, имена и бренды, пунктуация,
длинный монолог и самоисправления. Читайте вслух и сравнивайте с оригиналом — на всё уходит
около пяти минут.

Быстрый чек-лист после установки:

- [ ] `Открой Docker и Kubernetes.` — оба термина на месте;
- [ ] `Проверь Grafana и Prometheus.` — без «графану» и «Прометеус»;
- [ ] `Проверь TinyASR и PyTorch.` — `TinyASR` целиком;
- [ ] `Открой WSL и PowerShell.` — `WSL`, а не `VSL`;
- [ ] `Включи live-режим.` — `live`, а не `life`;
- [ ] длинный монолог не теряет слова к концу.

## Частые вопросы

**Нужно ли запускать сервер вручную после перезагрузки?**
Нет, установщик добавляет автозапуск при входе в Windows. Если отключали автозапуск, запустите
`start-server.cmd` или ярлык из меню Пуск.

**Почему сервер запускается с высоким приоритетом?**
Windows замедляет фоновые процессы через EcoQoS: без высокого приоритета декодирование
становится примерно в 7 раз медленнее. `launch-server.ps1` поднимает приоритет после старта.

**Можно использовать без Hex?**
Да: сервер даёт обычный OpenAI-совместимый API на `http://127.0.0.1:8765/v1` и потоковый
WebSocket `/v1/audio/stream`. Оверлей привязан к локальному API Hex.

**Как изменить порт или число потоков?**
Порт `8765` указан в `launch-server.ps1` и в настройке Hex `remote_transcription.custom.base_url`.
Число потоков выбирается автоматически: `min(8, число ядер)`. Модель и VAD можно заменить,
положив другие файлы в `models/`.

**Как обновить только карточку живого текста?**
Запустите из папки установки `install.ps1 -OverlayOnly` — он перезапустит только оверлей
и не тронет сервер и настройки Hex:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\TinyASR-Hex\install.ps1" -OverlayOnly
```

**Где посмотреть, что распознала карточка?**
Текст последней диктовки лежит в `last.txt` рядом с `overlay.log` в папке установки.

**Как удалить?**
```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```
Скрипт остановит процессы, уберёт автозапуск и ярлыки; папка установки останется. Чтобы удалить
и её, добавьте `-RemoveFiles`. Настройки Hex не сбрасываются: вернуть локальную модель можно в
Hex → Settings → Labs → Remote dictation.

**Безопасно ли это?**
Сервер слушает только `127.0.0.1` и никуда не отправляет аудио. Установщик скачивает файлы
только с GitHub, Hugging Face и `anoma.ly` (официальный установщик Hex), проверяя SHA-256 для
сервера, модели и VAD. Скрипты можно прочитать целиком в этом репозитории.

## Благодарности

- [alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server) — лёгкий сервер с OpenAI-совместимым API.
- [TinyASR](https://github.com/dkaraush/tinyasr) и [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) — движок и модели.
- [anomalyco/hex](https://github.com/anomalyco/hex) — приложение для диктовки.
- [Inter](https://rsms.me/inter/) — шрифт карточки.
- [latent-spaces/brag](https://github.com/latent-spaces/brag) — демо-видео собрано через этот скилл (Hyperframes, музыка Sascha Ende, CC BY 4.0, и звуки Kenney, CC0).

## Лицензия

Код этого репозитория распространяется по лицензии [MIT](LICENSE). Сторонние компоненты и их
лицензии перечислены в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
