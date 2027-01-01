# TinyASR для Hex

Локальная диктовка для [Hex](https://github.com/anomalyco/hex) на Windows. Быстрый сервер
распознавания речи, карточка живого текста в стиле Hex и отобранный словарь технических
терминов. Всё работает на вашем компьютере, аудио никуда не отправляется.

[![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D4?logo=windows&logoColor=white)](#требования)
[![Hex](https://img.shields.io/badge/Hex-remote%20dictation-111111)](https://github.com/anomalyco/hex)
[![TinyASR](https://img.shields.io/badge/TinyASR-RU%20%2F%20EN%20%2F%20UK-6b8cff)](https://github.com/dkaraush/tinyasr)
[![License](https://img.shields.io/github/license/nerpum/tinyasr-hex?color=green)](LICENSE)

![Демо](assets/demo.gif)

<sub><a href="assets/demo.mp4">Смотреть демо-ролик</a> · 20 секунд, со звуком</sub>

## Что это

- **Быстро.** Модель на 32 МБ отвечает за десятки и сотни миллисекунд на CPU, без видеокарты.
- **Приватно.** Сервер слушает только `127.0.0.1`, логи не содержат текста и аудио.
- **Понятно.** Одна команда ставит всё, создаёт ярлыки и автозапуск, переключает Hex.
- **С заботой о словах.** 85 отобранных терминов уже в словаре. Среди них `OpenCode`, `Docker`,
  `TypeScript`, `Kubernetes`, `TinyASR`, `PyTorch` и `WSL`.

## Установка

Откройте PowerShell и выполните одну команду.

```powershell
irm https://raw.githubusercontent.com/nerpum/tinyasr-hex/main/install.ps1 | iex
```

Скрипт скачает проект в `%LOCALAPPDATA%\TinyASR-Hex` и сделает остальное.

1. Проверит, есть ли Hex, и при отсутствии поставит официальным установщиком.
2. Найдёт Python 3.10 и новее (при необходимости поставит Python 3.12 через `winget`) и распакует
   готовое окружение оверлея из релиза. Pip и PyPI при этом не нужны.
3. Скачает `tinyasr-server.exe`, модель TinyASR (32 МБ) и детектор речи Silero VAD (2 МБ),
   сверив контрольные суммы.
4. Добавит 85 терминов в словарь Hex.
5. Включит в Hex режим Remote dictation и Custom API `http://127.0.0.1:8765/v1` с моделью
   `tinyasr-ru-it-32m`.
6. Создаст ярлыки в меню Пуск и автозапуск при входе в Windows, затем сразу запустит сервер
   с оверлеем.

Обновить только карточку живого текста, без переустановки сервера и без изменений в Hex.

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
- Около 250 МБ свободного места.
- Интернет нужен только на время установки.
- [Hex](https://github.com/anomalyco/hex/releases/latest). Установится автоматически вместе с
  последней сборкой для разработчиков, потому что Remote dictation есть только в ней.
- Python 3.10 и новее. Установщик попробует поставить его через `winget`. Готовое окружение
  собрано на Python 3.14.
- Процессор с AVX2. Подойдут Intel Haswell 2013 года и новее, AMD Excavator или Zen и новее.

Если корпоративная сеть не пускает `huggingface.co`, задайте зеркало перед установкой.

```powershell
$env:HF_ENDPOINT = "https://hf-mirror.com"
```

## Что внутри

| Файл | Назначение |
| :--- | :--- |
| [`install.ps1`](install.ps1) | Установка за одну команду. Сервер, модели, окружение оверлея, настройки Hex, ярлыки и автозапуск. С ключом `-OverlayOnly` обновляет только карточку. |
| [`live-overlay.py`](live-overlay.py) | Карточка живого текста под экраном в стилистике Hex. Следит за состоянием диктовки через локальный API Hex. |
| [`launch-server.ps1`](launch-server.ps1) | Скрытый запуск сервера с высоким приоритетом и оверлея. Без высокого приоритета Windows замедляет распознавание примерно в 7 раз. |
| [`start-server.cmd`](start-server.cmd) · [`stop-server.cmd`](stop-server.cmd) | Запуск и остановка сервера с оверлеем. |
| [`vocabulary/lexicon.txt`](vocabulary/lexicon.txt) | 85 терминов для словаря Hex. Подробности и источники в [`vocabulary/README.md`](vocabulary/README.md). |
| [`tests/texts.md`](tests/texts.md) | 11 текстов для проверки распознавания. Пушкин, скороговорки, технический микс, английский, цифры, длинный монолог. |
| [`uninstall.ps1`](uninstall.ps1) | Удаление автозапуска, ярлыков и по желанию папки установки. |
| [`tools/make-venv-zip.ps1`](tools/make-venv-zip.ps1) | Сборка `overlay-venv.zip` для релиза. Нужен только сопровождающим. |

Сервер и модель построены на готовых открытых проектах
[alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server) (Apache-2.0) и
[alesha-pro/TinyASR-RU-IT](https://huggingface.co/alesha-pro/TinyASR-RU-IT) (Apache-2.0).

## Структура репозитория

```text
install.ps1            одна команда. Скачать, проверить, настроить, запустить
uninstall.ps1          убрать автозапуск, ярлыки и по желанию папку
launch-server.ps1      скрытый запуск сервера и оверлея
launch-hidden.vbs      ярлык без окна консоли для launch-server.ps1
start-server.cmd       ручной запуск
stop-server.cmd        ручная остановка
live-overlay.py        карточка живого текста (Win32 и Pillow)
requirements.txt       зависимости оверлея для pip
vocabulary/            lexicon.txt (85 терминов) и описание словаря
tests/texts.md         11 текстов для проверки распознавания
fonts/                 Inter и лицензия OFL
licenses/              Apache-2.0 и NOTICE для tinyasr-server
assets/demo.gif        демонстрация интерфейса
assets/demo.mp4        демо-ролик, 20 секунд
tools/                 сборка overlay-venv.zip для релиза
.github/               проверка, шаблоны issue и pull request
```

## Как пользоваться

1. Зажмите клавишу диктовки Hex и говорите. Под экраном появится карточка **TinyASR**
   с живым текстом.
2. Отпустите клавишу. Hex вставит распознанный текст в активное окно.
3. Карточка исчезнет сама через пару секунд.

Сервер и оверлей запускаются автоматически при входе в Windows. Вручную можно так.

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

Ответ `/health` должен содержать `ok` и имя модели `tinyasr-ru-it-32m`. Полная диагностика
лежит в `server.log` и `overlay.log` в папке установки.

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

- **Hex** шлёт аудио на локальный OpenAI-совместимый API и вставляет ответ в активное поле.
- **tinyasr-server** декодирует речь и отдаёт текст. Горячие слова из словаря Hex повышают
  шанс, что `OpenCode` не превратится в `Open code`, а `WSL` в `VSL`.
- **Оверлей** не вмешивается в диктовку. Он замечает, что Hex начал запись, открывает свой
  WebSocket-поток и показывает тот же текст в карточке. Поэтому карточка работает и при
  удержании клавиши, и при двойном нажатии, и при запуске диктовки из CLI. Текст последней
  диктовки сохраняется в `last.txt` для отладки.

### Почему словарь такой короткий

Hex передаёт удалённому серверу не больше 128 терминов и 4 КБ текста за запрос. Большие
списки подсказок ухудшают распознавание. Декодер начинает слышать слова из списка там, где
их нет. Мы проверили это на реальных записях. Например, 500 частых русских слов превращали
`TinyASR` в «тени asser», а 2 000 английских терминов превращали `TypeScript` в «Peach».
Поэтому в словаре только 85 терминов с высоким риском ошибки. Подробности, цифры и
источники в [`vocabulary/README.md`](vocabulary/README.md).

Добавить свой термин можно одной командой. Hex подхватывает изменение сразу, перезапуск
не нужен.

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
Нет. Установщик добавляет автозапуск при входе в Windows. Если отключали автозапуск,
запустите `start-server.cmd` или ярлык из меню Пуск.

**Почему сервер запускается с высоким приоритетом?**
Windows замедляет фоновые процессы через EcoQoS. Без высокого приоритета декодирование
становится примерно в 7 раз медленнее. `launch-server.ps1` поднимает приоритет после старта.

**Можно использовать без Hex?**
Да. Сервер даёт обычный OpenAI-совместимый API на `http://127.0.0.1:8765/v1` и потоковый
WebSocket `/v1/audio/stream`. Оверлей привязан к локальному API Hex.

**Как изменить порт или число потоков?**
Порт `8765` указан в `launch-server.ps1` и в настройке Hex
`remote_transcription.custom.base_url`. Число потоков выбирается автоматически. Оно равно
`min(8, число ядер)`. Модель и VAD можно заменить, положив другие файлы в `models/`.

**Как обновить только карточку живого текста?**
Запустите из папки установки `install.ps1 -OverlayOnly`. Он перезапустит только оверлей и не
тронет сервер и настройки Hex.

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\TinyASR-Hex\install.ps1" -OverlayOnly
```

**Где посмотреть, что распознала карточка?**
Текст последней диктовки лежит в `last.txt` рядом с `overlay.log` в папке установки.

**Как удалить?**
Запустите `uninstall.ps1`. Скрипт остановит процессы, уберёт автозапуск и ярлыки. Папка
установки останется. Добавьте `-RemoveFiles`, чтобы удалить и её. Настройки Hex не
сбрасываются. Вернуть локальную модель можно в Hex в разделе Settings, Labs, Remote dictation.

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

**Безопасно ли это?**
Сервер слушает только `127.0.0.1` и никуда не отправляет аудио. Установщик скачивает файлы
только с GitHub, Hugging Face и anoma.ly (официальный установщик Hex). Для сервера, модели
и VAD проверяется SHA-256. Скрипты можно прочитать целиком в этом репозитории.

## Благодарности

- [alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server): лёгкий сервер с OpenAI-совместимым API.
- [TinyASR](https://github.com/dkaraush/tinyasr) и [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR): движок и модели.
- [anomalyco/hex](https://github.com/anomalyco/hex): приложение для диктовки.
- [OpenCode](https://github.com/anomalyco/opencode): терминальный интерфейс, показанный в демо.
- [Inter](https://rsms.me/inter/): шрифт карточки.
- [Leonxlnx/cinetic](https://github.com/Leonxlnx/cinetic): движок, которым собран демо-ролик.

## Лицензия

Код этого репозитория распространяется по лицензии [MIT](LICENSE). Сторонние компоненты и их
лицензии перечислены в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
