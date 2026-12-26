# R03 · SOUNDER и следующий этап R04

[Игра](../projects/Sounder) · [Запись ввода](../projects/Sounder/Replays/Survey.akreplay) · [Проверка выпуска](../tools/publishprobe/r03.py)

После сборки с --qa запустите в PowerShell

```powershell
python tools/publishprobe/r03.py --bin build/cmake/Win64 --lib "$env:DLM_HOME\lib" --out build/R03
```

Сверьте UI.akgame, CLI.akgame, report.json и Sounder_Win64.zip. В отдельном задании Windows проверяются запуск без DLM, прохождение и продолжение из автосохранения.

**Дальше** · [R04](../ENGINE_ROADMAP.md#r04) — постоянные ID исходников, вложенных мешей и клипов. Проверить перенос каталога с 1000 ссылок, дубликаты, откат прерванной миграции и повторную сборку после очистки кеша.

## R01–R02 · Сборка и обязательные проверки AKENGINE для Windows x64

[План](../ENGINE_ROADMAP.md#r01) · [Состояние](../ENGINE_STATE.md) · [Аудит SDK](../docs/roadmap/EDITOR_8.md#s01) · [Приёмка игры](ACCEPTANCE.md)

**R02** · [Команды сборки и запуска](../README.md#проверки-r02) · [Проверки](../scripts/qa_dlm.py) · [Windows CI](../.github/workflows/ak-win64.yml)

В быстром профиле четыре группы, в полном двадцать. В аппаратном профиле сначала открываем устройство через Vulkan в редакторе. Если выбран CPU, тест возвращает код 2 и перечисляет невыполненные проверки. На дискретной или встроенной GPU нужен отдельный успешный отчёт. Для прогона MapMagic требуются внешние графы из проекта Unity.

**Windows** · [Результаты R01–R02](https://github.com/AntonKryzhan/AKENGINE/actions/runs/51960569940)

## Задача

Из чистой копии репозитория получить `ak_editor.exe`, `ak_player.exe` и рабочий игровой модуль с манифестом `.akdlm` и DLL. Другой разработчик должен суметь повторить сборку по сохранённому отчёту. EDITOR 8 уже реализовал миниатюры и проверку источников в Project.

### Что воспроизвести до изменений

В контрольном архиве DLM 0.152.1 для Windows x64 с SHA-256 `f176e2239256fc89b6b70d540394aeaf0be16dc6927a0a68ba56ef674f12acff` нет трёх импортируемых файлов.

| Файл относительно `lib` | Пример потребителя |
|---|---|
| `std/native_os.dlm` | [Editor](../editor/dlm/editor.dlm) |
| `std/native_library.dlm` | [Загрузчик скриптов](../engine/dlm/ak/script_library.dlm) |
| `std/native_font.dlm` | [Отрисовка текста](../engine/dlm/ak/painter.dlm) |

До R01 с таким `--lib` [build_win64.py](../scripts/build_win64.py) завершается с кодом 2 и сообщением `Pass --lib pointing to DLM's lib directory`. В [дереве DLM 05cbce9](https://github.com/AntonKryzhan/DLM/tree/05cbce93a07e51b3e14c44b30079874cdb83ebb0/lib/std) эти файлы есть. Для контрольного теста используйте временную копию библиотеки с исключёнными модулями. Установленный SDK должен остаться неизменным.

## Границы первого патча

- [x] Согласовать [сборку Win64](../scripts/build_win64.py), [сборку модулей](../scripts/build_scripts.py) и [CMake](../cmake/AKNativeDLM.cmake). Зафиксировать ревизию компилятора, содержимое `lib`, целевую архитектуру, версии Python, MinGW-w64 UCRT, Vulkan SDK и кодеков. Сохранить проверку хешей [ufbx и stb_image](../scripts/asset_codecs.py).
- [x] До запуска компиляции проверить прямые и транзитивные импорты для выбранных целей, архитектуру, доступность GCC, windres и objdump. При неполном комплекте перечислить все отсутствующие пути и источники импортов за один запуск. Явно переданный `--lib` имеет приоритет.
- [x] Получить три артефакта одним воспроизводимым путём. Для DLL использовать [скрипты тестового проекта](../tools/scriptprobe/game/logic.dlm), сверить ABI и загрузку в обоих процессах через [интеграционную проверку](../tools/scriptprobe/test_scripts.py).
- [x] Выполнить минимальный запуск CI на Windows. Сохранить SHA, команды, версии, состав PE, хеши, коды возврата и журналы. Проверить, что неполный SDK останавливает сборку и сохраняет последний исправный результат.

### Проверка реализованного пути R01

[Windows x64, de144f7](https://github.com/AntonKryzhan/AKENGINE/actions/runs/51955163152) прошёл обе сборки R01 и запуск одной DLL в двух процессах. На шаге R02 упал тест сравнения короткого и полного пути к одному файлу. Отдельная аппаратная приёмка остаётся открытой.

```powershell
python scripts/test_sdk.py --lib "$env:DLM_HOME\lib"
python scripts/build_win64.py --locked --lib "$env:DLM_HOME\lib" --script-project tools/scriptprobe --script-probe --output build/Win64
python scripts/build_win64.py --locked --lib "$env:DLM_HOME\lib" --script-project tools/scriptprobe --script-probe --output "build/Повтор Win64" --compare build/Win64/build.json
python tools/scriptprobe/test_scripts.py --editor build/Win64/ak_editor.exe --player build/Win64/ak_player.exe --probe build/Win64/ak_scriptprobe.exe --prebuilt build/Win64/test.akdlm --dlm (Get-Command dlm.exe).Source --lib "$env:DLM_HOME\lib" --windows-cc (Get-Command gcc.exe).Source
```

[Проверки Windows](../.github/workflows/ak-win64.yml) сохраняют журналы и отчёты для SHA. Для повторной сборки укажите локальный кэш через `AK_CODEC_DIR`. При проверке существующего комплекта добавьте `--verify-only` к параметрам его сборки. Метка `--locked` требует исходного дерева DLM с закреплённой ревизией.

### Исходные команды для сравнения

В PowerShell из корня репозитория при настроенном PATH, `DLM_HOME` и совместимом наборе инструментов выполните существующие команды.

```powershell
python scripts/build_win64.py --lib "$env:DLM_HOME\lib"
python scripts/build_win64.py --verify-only
python scripts/build_scripts.py tools/scriptprobe --lib "$env:DLM_HOME\lib" -o build/Win64/test.akdlm
```

Без `--script-project` режим `--verify-only` сохраняет проверку двух EXE. С проектом он дополнительно проверяет манифест, хеш DLL, архитектуру, импорты и экспортируемые функции.

## Условия приёмки

| Прогон | Что проверить |
|---|---|
| Чистая Windows x64 | В каталоге с пробелами и кириллицей собираются оба EXE и скриптовый модуль. Оба процесса загружают одну версию модуля. |
| Повтор без сети | Использовать заполненный кэш кодеков через `AK_CODEC_DIR` и новый каталог результата. Сверить манифесты, ABI и состав зависимостей. Для расхождений хешей установить причину. |
| Неполная библиотека | Отдельно исключить каждый файл и затем все три. Проверить полный список пропусков, ненулевой код и отсутствие перезаписи рабочей сборки. |
| Ошибка инструментов | Проверить неподходящий целевой CRT, отсутствие windres или objdump и несовместимую версию ABI. Диагностика называет конкретную причину. |
| CI | По SHA можно найти отчёт двух чистых сборок, проверку PE и журнал загрузки DLL. Указать пропущенные сценарии и причину каждого пропуска. |

## Совместимость и следующий шаг

До правки прочитать [AGENTS.md](../AGENTS.md), [ENGINE_STATE.md](../ENGINE_STATE.md), [план](../ENGINE_ROADMAP.md), [QUALITY_GATE.md](../QUALITY_GATE.md) и документы затронутых модулей. Сохранить действующие параметры запуска, API, ABI, форматы и ID. Исключить посторонние изменения, новые внешние зависимости, кэши и сгенерированные файлы. Не выполнять автоматическую публикацию без указания пользователя.

Пройти применимые проверки [QUALITY_GATE.md](../QUALITY_GATE.md), включая конфигурацию и сборку `windows-vs-debug` на Windows, общие пробы и запуск редактора при наличии рабочего стола. Зафиксировать отдельно результаты DLM и C++. Указать изменённые файлы, команды, результаты, причины пропусков, совместимость и следующий шаг в [ENGINE_STATE.md](../ENGINE_STATE.md).

Проверки окна Vulkan для EDITOR 9 идут параллельно в [R08](../ENGINE_ROADMAP.md#r08) и [R14](../ENGINE_ROADMAP.md#r14).
