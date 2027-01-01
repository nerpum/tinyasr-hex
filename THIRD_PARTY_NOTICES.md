# Сторонние компоненты

В репозитории и в установленной копии используются или скачиваются следующие сторонние
компоненты. Каждый распространяется по своей лицензии.

| Компонент | Откуда | Лицензия | Где находится |
|---|---|---|---|
| `tinyasr-server.exe` | [alesha-pro/tinyasr-server](https://github.com/alesha-pro/tinyasr-server), коммит `e6d20a9` | Apache-2.0 | Скачивается установщиком из релиза этого репозитория; лицензия и NOTICE — в [`licenses/`](licenses). |
| TinyASR (движок и патчи) | [dkaraush/tinyasr](https://github.com/dkaraush/tinyasr) | Apache-2.0 | Входит в состав `tinyasr-server`. |
| Модель TinyASR-RU-IT (`en-ru-uk.tzf.gz`) | [alesha-pro/TinyASR-RU-IT](https://huggingface.co/alesha-pro/TinyASR-RU-IT) | Apache-2.0 | Скачивается установщиком с Hugging Face, не входит в репозиторий. |
| Silero VAD (`silero_vad.onnx`) | [snakers4/silero-vad](https://github.com/snakers4/silero-vad), файл через [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) | MIT | Скачивается установщиком с Hugging Face, не входит в репозиторий. |
| Шрифт Inter (`fonts/Inter-*.ttf`) | [rsms/inter](https://github.com/rsms/inter) | SIL Open Font License 1.1 | Лежит в репозитории; текст лицензии — [`fonts/OFL.txt`](fonts/OFL.txt). |
| Hex | [anomalyco/hex](https://github.com/anomalyco/hex) | MIT | Отдельное приложение, не входит в репозиторий; при отсутствии ставится официальным установщиком. |
| Словари `hingston/russian`, `anzy-renlab-ai/pronounce`, `dwyl/technical-glossary` | GitHub | CC BY 2.5, MIT, GPL-2.0 соответственно | В репозиторий не входят; использованы как справочники при ручном отборе 85 терминов. |

`tinyasr-server.exe` в релизе собран из исходников `alesha-pro/tinyasr-server` с набором команд
`x86-64-v3` (AVX2/FMA), чтобы работать на большинстве процессоров Intel и AMD. Лицензия
Apache-2.0 и файл NOTICE upstream приложены в папке [`licenses/`](licenses).

Демо-видео собрано с помощью скилла
[latent-spaces/brag](https://github.com/latent-spaces/brag) (Hyperframes); музыка — Sascha Ende,
CC BY 4.0; звуки — Kenney, CC0.
