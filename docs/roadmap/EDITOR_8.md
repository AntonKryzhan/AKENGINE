# AKENGINE · Аудит EDITOR 8

[План работ](../../ENGINE_ROADMAP.md) · [Сценарии приёмки](../../tasks/ACCEPTANCE.md) · [Исходники на 3b095ea](https://github.com/AntonKryzhan/AKENGINE/tree/3b095ead9b972da2fba35acd4a633e61d6cbe962)

Срез на 26 декабря 2026 года. Ориентиром служат рабочие сценарии Unity. В каждой записи разделены ожидаемый результат, состояние кода в этой ревизии и пробел, который предстоит закрыть. Ссылки на строки закреплены за ревизией EDITOR 8. Новые результаты фиксируются в [истории движка](../../ENGINE_STATE.md).

| Вывод аудита | Направлений | Как читать |
|---|---:|---|
| Риск выпуска | 3 | Проблема может помешать собрать игру или подтвердить её работоспособность. |
| Частично | 26 | Реализована часть пути, остались ограничения. |
| Есть в коде | 15 | В исходниках найдена реализация. Для выпуска нужна сквозная проверка. |
| Не подтверждено | 4 | Проверка исходников не установила наличие полного сценария. |
| **Всего** | **48** | У направлений разный объём, поэтому подсчёт не даёт процента готовности. |

## Навигация

| Область | Направления |
|---|---|
| Сборка | [Комплект DLM](#s01) · [Приёмка и CI](#s02) · [Доказательство выпуска игры](#s03) · [Профайлер и разбор кадра](#s04) · [Профили, AOT и оптимизация](#s05) · [Публикация и запуск](#s06) |
| Редактор | [Проект и настройки](#s07) · [Окна и раскладки](#s08) · [Команды, меню и клавиши](#s09) · [Scene, Game и манипуляторы](#s10) · [Hierarchy и выбор](#s11) · [Inspector и компоненты](#s12) · [Undo, Copy и Paste](#s13) · [Play, Pause, Step, Stop](#s14) · [Форматы и аварийное восстановление](#s15) · [Префабы, вложенность и варианты](#s16) |
| Контент | [Постоянные ссылки](#s17) · [Импорт и окно Project](#s18) · [Геометрия, текстуры и материалы](#s19) · [Подготовка контента и AKPAK](#s20) · [Потоковая загрузка](#s21) · [Сцены и переходы](#s22) |
| Код и игра | [Скрипты DLM и горячая замена](#s23) · [Поля игровых компонентов](#s24) · [Граница Editor и Player](#s25) · [Фиксированный шаг и жизненный цикл](#s26) · [ECS и параллельные задачи](#s27) · [Физика и разрушения](#s28) · [Навигация и поведение](#s29) · [Анимация и Animator](#s30) · [Timeline и постановка](#s31) · [Игровой интерфейс](#s32) · [Клавиатура, мышь и геймпад](#s33) · [Звук и микшер](#s34) · [Сохранения и обновление игры](#s35) |
| Графика | [Vulkan и подготовка кадра](#s36) · [Видимость, LOD, инстансы и виртуальные текстуры](#s37) · [Свет, тени, DDGI, AKARI и RT](#s38) · [TEXGEN и предпросмотр](#s39) · [Shader Graph и сборка шейдеров](#s40) · [Ландшафт и большой мир](#s41) · [Камеры, эффекты и VFX](#s42) · [Запекание света и диагностика UV](#s43) |
| Платформа | [Расширения и пакеты](#s44) · [Полноценная разработка 2D](#s45) · [Сетевые игры](#s46) · [Целевые ОС и устройства](#s47) · [Стабильный SDK и экосистема](#s48) |

## Что проверить первым

- В [проверенном комплекте SDK](#s01) из архива DLM 0.152.1 отсутствуют `lib/std/native_os.dlm`, `lib/std/native_library.dlm` и `lib/std/native_font.dlm`. В [дереве DLM 05cbce9](https://github.com/AntonKryzhan/DLM/tree/05cbce93a07e51b3e14c44b30079874cdb83ebb0/lib/std) все три файла есть. Номер версии сам по себе недостаточен для выбора комплекта.
- При запуске [обязательных проб](#s02) через [quality-gate.ps1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/quality-gate.ps1#L44) отсутствующая программа может привести к пропуску и итоговому сообщению об успехе. В R02 это отдельный отрицательный тест.
- Для [проверки публикации](#s03) собрать и пройти игру через стандартный Publish. У демонстрационного проекта Faultline собственный сценарий сборки.
- [Выборка команд](#s09) включает 95 основных команд и 37 дополнительных ID. Цикл [Ctrl+K](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L3041) перебирает 0–94 и исключает саму палитру. Проверить отдельно кнопки, клавиши и поиск при разном фокусе.

<a name="player"></a>

## Что импортирует Player

Статический обход от [Editor](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/editor/dlm/editor.dlm) достигает 243 модулей из `engine/dlm`, от [Player](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/runtime/dlm/player.dlm) — 179. Из них 17 лежат в пространстве `ak.editor`. Ниже показан один путь к каждому из них через ближайший импортирующий модуль. В [R09](../../ENGINE_ROADMAP.md#r09) нужны повторный обход и карта линковки, чтобы измерить влияние зависимостей на EXE.

| Родитель в пути из Player | Импорт |
|---|---|
| `Player` | [`ak.editor.land_stream`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_stream.dlm) |
| `Player` | [`ak.editor.text_input`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/text_input.dlm) |
| `ak.editor.land_stream` | [`ak.editor.land`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land.dlm) |
| `ak.editor.land` | [`ak.editor.land_recipes`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_recipes.dlm) |
| `ak.editor.land_recipes` | [`ak.editor.land_graph`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_graph.dlm) |
| `ak.editor.land_graph` | [`ak.editor.land_preview`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_preview.dlm) |
| `ak.editor.land_preview` | [`ak.editor.land_tree`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_tree.dlm) |
| `ak.editor.land_tree` | [`ak.editor.land_layout`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_layout.dlm) |
| `ak.editor.land_layout` | [`ak.editor.land_rules`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_rules.dlm) |
| `ak.editor.land_rules` | [`ak.editor.land_biomes`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_biomes.dlm) |
| `ak.editor.land_rules` | [`ak.editor.land_paths`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_paths.dlm) |
| `ak.editor.land_paths` | [`ak.editor.graph`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/graph.dlm) |
| `ak.editor.land_biomes` | [`ak.editor.land_import`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_import.dlm) |
| `ak.editor.graph` | [`ak.editor.dynamics`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/dynamics.dlm) |
| `ak.editor.dynamics` | [`ak.editor.view`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/view.dlm) |
| `ak.editor.view` | [`ak.editor.properties`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/properties.dlm) |
| `ak.editor.properties` | [`ak.editor.document`](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/document.dlm) |

## Сборка

<a name="s01"></a>

### Комплект DLM

**Риск выпуска** · [R01](../../ENGINE_ROADMAP.md#r01)

Совместимая версия редактора, платформенный модуль и SDK, проверенные вместе.

- **В EDITOR 8** — Win64 строит Editor и Player из двух точек входа DLM. Скрипт проверяет UCRT и импорт DLL. Версии кодеков зафиксированы по хешам.
- **Дальше** — Для контрольного архива 0.152.1 не хватает трёх модулей стандартной библиотеки. Нужна воспроизводимая пара компилятора и lib с проверкой ABI.

[build_win64.py#L46](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_win64.py#L46) · [build_win64.py#L100](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_win64.py#L100) · [asset_codecs.py#L9](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/asset_codecs.py#L9) · [AKNativeDLM.cmake#L6](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/cmake/AKNativeDLM.cmake#L6)

<a name="s02"></a>

### Приёмка и CI

**Риск выпуска** · [R02](../../ENGINE_ROADMAP.md#r02)

Одна сборка воспроизводится в чистой среде, результаты проверок относятся к этому коммиту.

- **В EDITOR 8** — Есть DLM-пробы, Python-наборы для Editor и Player и отдельные проверки GPU. В корне также сохранён старый путь C++.
- **Дальше** — В этой ревизии нет .github/workflows. Скрипт quality-gate.ps1 ищет пробы по фиксированному пути и может пропустить их без ошибки. Нужен отчёт с привязкой к SHA.

[quality-gate.ps1#L33](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/quality-gate.ps1#L33) · [test_editor_patch.py#L49](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/test_editor_patch.py#L49) · [QUALITY_GATE.md#L35](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/QUALITY_GATE.md#L35) · [CMakeLists.txt#L25](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/CMakeLists.txt#L25)

<a name="s03"></a>

### Доказательство выпуска игры

**Риск выпуска** · [R03](../../ENGINE_ROADMAP.md#r03) · [R18](../../ENGINE_ROADMAP.md#r18)

Обычный проект, созданный в редакторе, можно передать второму автору и собрать штатным способом.

- **В EDITOR 8** — Sandbox имеет project.akproject. Для Faultline есть игровая сцена и отдельная точка входа Faultline.dlm. FractureLab содержит сцену. В дереве ASTER представлены запускатели и медиа.
- **Дальше** — У Faultline отдельный build.py. Проверить обычный путь Project → Publish на полноценной игре без специального EXE.

[build.py#L23](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/projects/Faultline/src/build.py#L23) · [Faultline.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/projects/Faultline/src/Faultline.dlm#L1) · [project.akproject](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/projects/Sandbox/project.akproject) · [Profile-FPS7.cmd#L11](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/downloads/Aster/Profile-FPS7.cmd#L11)

<a name="s04"></a>

### Профайлер и разбор кадра

**Частично** · [R02](../../ENGINE_ROADMAP.md#r02) · [R13](../../ENGINE_ROADMAP.md#r13) · [R14](../../ENGINE_ROADMAP.md#r14)

Время CPU, GPU и выделения памяти можно связать с конкретной причиной и сравнением с прошлой сборкой.

- **В EDITOR 8** — Есть GPU timestamps, CPU/GPU P50, P95 и P99, статистика памяти, отдельная подготовка сцены, JSON traceEvents. Массив отсчётов кольцевой на 240.
- **Дальше** — Нужны непрерывный экспорт длительного прогона и сравнение сборок. Добавить снимки памяти с владельцами, просмотр промежуточных буферов и событий отрисовки.

[profile.dlm#L380](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/profile.dlm#L380) · [profile_export.dlm#L267](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/profile_export.dlm#L267) · [vk_profile.dlm#L13](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_profile.dlm#L13) · [test_profile.py#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/profileprobe/test_profile.py#L1)

<a name="s05"></a>

### Профили, AOT и оптимизация

**Частично** · [R01](../../ENGINE_ROADMAP.md#r01) · [R12](../../ENGINE_ROADMAP.md#r12) · [R13](../../ENGINE_ROADMAP.md#r13)

Выбранный профиль определяет фактические флаги, данные и символы. Результат можно воспроизвести.

- **В EDITOR 8** — Есть названия Debug, Development, Release, Shipping. Прямой Win64-путь использует --c-only, GCC -O2 и удаление неиспользуемых секций линкером. В CMake предусмотрены CPU и LTO.
- **Дальше** — Путь build_win64.py не читает buildProfile. Общая спецификация должна управлять Editor, CLI, DLL и подготовкой данных. Снять карту линковки и сравнить варианты до смены флагов.

[settings.dlm#L178](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/settings.dlm#L178) · [projects.dlm#L96](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/projects.dlm#L96) · [build_win64.py#L46](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_win64.py#L46) · [build_win64.py#L70](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_win64.py#L70) · [AKNativeDLM.cmake#L12](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/cmake/AKNativeDLM.cmake#L12)

<a name="s06"></a>

### Публикация и запуск

**Есть в коде** · [R12](../../ENGINE_ROADMAP.md#r12) · [R18](../../ENGINE_ROADMAP.md#r18) · [R19](../../ENGINE_ROADMAP.md#r19)

Есть установленный результат, проверка зависимостей и откат при неудаче.

- **В EDITOR 8** — Проверяется формат PE, создаётся временная сборка, предыдущая сохраняется на случай сбоя. Player читает game.akgame и AKPAK. ZIP строится из сверенного списка.
- **Дальше** — Нужны одинаковые правила выбора стартовой сцены, DLL, символов и профиля при запуске из UI и CI. Проверять на машине без SDK и исходных каталогов с путями на кириллице.

[publish.dlm#L108](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/publish.dlm#L108) · [publish.dlm#L222](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/publish.dlm#L222) · [player.dlm#L54](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/runtime/dlm/player.dlm#L54) · [build_game.py#L82](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_game.py#L82) · [test_publish.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/publishprobe/test_publish.py)

## Редактор

<a name="s07"></a>

### Проект и настройки

**Есть в коде** · [R03](../../ENGINE_ROADMAP.md#r03) · [R12](../../ENGINE_ROADMAP.md#r12)

Стартовая сцена и уровни задаются на уровне проекта. У пользователя есть собственные настройки.

- **В EDITOR 8** — Создание 2D или 3D проекта, Assets/Prefabs, Scenes/Main, game, список уровней, выбор старта, частота тика и профили. Контроль изменения манифеста на диске.
- **Дальше** — Довести обновление старого проекта с отчётом и откатом. Добавить окно итоговых настроек с источником каждого значения и переносимые шаблоны проектов.

[projects.dlm#L35](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/projects.dlm#L35) · [projects.dlm#L96](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/projects.dlm#L96) · [project.dlm#L58](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/project.dlm#L58) · [graphics.dlm#L11](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/graphics.dlm#L11)

<a name="s08"></a>

### Окна и раскладки

**Частично** · [R08](../../ENGINE_ROADMAP.md#r08) · [R20](../../ENGINE_ROADMAP.md#r20)

Разделение, вкладки, несколько экземпляров Inspector, закрепление объекта и сохранение рабочих мест.

- **В EDITOR 8** — AkDock хранит левую, правую, нижнюю области и вкладку. Есть сворачивание, широкий вид, сохранение и восстановление. Подсистемы собраны в AkEditor.
- **Дальше** — Для свободных раскладок нужны дерево разделителей, стабильные ID вкладок и привязка Inspector к объекту. Сначала исправить фокус, восстановление состояния и выход из модальных панелей.

[workbench.dlm#L6](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/workbench.dlm#L6) · [commands.dlm#L61](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L61) · [workspace.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/workspace.dlm#L1)

<a name="s09"></a>

### Команды, меню и клавиши

**Частично** · [R08](../../ENGINE_ROADMAP.md#r08)

Команда имеет контекст, проверку доступности, привязку и видимый конфликт клавиш.

- **В EDITOR 8** — Есть палитра, ID, таблицы названий, меню, горячие клавиши и текстовый --edit. Палитра Ctrl+K перебирает ID 0–94 и исключает саму себя.
- **Дальше** — Пункты Shader Graph (186), TEXGEN (187), создания варианта (201) и синхронизации (202) вне диапазона поиска. Нужен общий каталог с контекстом, причинами отказа и привязками.

[shell.dlm#L5](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/shell.dlm#L5) · [workbench.dlm#L56](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/workbench.dlm#L56) · [workbench.dlm#L100](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/workbench.dlm#L100) · [commands.dlm#L3041](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L3041) · [commands.dlm#L3097](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L3097)

<a name="s10"></a>

### Scene, Game и манипуляторы

**Есть в коде** · [R06](../../ENGINE_ROADMAP.md#r06) · [R08](../../ENGINE_ROADMAP.md#r08)

Навигация, выбор объекта, оси, плоскости, привязка, локальные и мировые координаты.

- **В EDITOR 8** — Есть 2D/3D, выделение, плоские рукоятки, изменение привязки, переключение Gizmos и отдельная камера игрового вида. В коде присутствуют GPU picking и обработка перетаскивания.
- **Дальше** — Проверить XY/XZ/YZ при поворотах родителя, масштабе DPI, пересечении с панелями и потере фокуса. Один жест должен отменяться одним Undo.

[view.dlm#L365](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/view.dlm#L365) · [view.dlm#L432](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/view.dlm#L432) · [gpu_view.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/gpu_view.dlm#L1) · [interaction.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/interaction.dlm#L1)

<a name="s11"></a>

### Hierarchy и выбор

**Есть в коде** · [R05](../../ENGINE_ROADMAP.md#r05) · [R08](../../ENGINE_ROADMAP.md#r08)

Иерархия, диапазоны, активная цель и история выбора согласованы между окнами.

- **В EDITOR 8** — AkEntityId содержит поколение. Множественное выделение хранит якорь и поколения. Есть группировка веток и перетаскивание к новому родителю.
- **Дальше** — Расширить общий контекст выбора на ассеты и подресурсы. Для разнородной группы показывать общие поля, разные значения и причину недоступной операции.

[selection.dlm#L9](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/selection.dlm#L9) · [selection.dlm#L76](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/selection.dlm#L76) · [studio.dlm#L88](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/studio.dlm#L88) · [ecs.dlm#L220](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L220)

<a name="s12"></a>

### Inspector и компоненты

**Частично** · [R05](../../ENGINE_ROADMAP.md#r05)

Единые данные свойства обслуживают редактирование, сериализацию, отмену и локальные переопределения.

- **В EDITOR 8** — Видимость, ключи и запись свойств уже вынесены в функции. Есть проверки ссылок, компонентов и данных анимации. Add Component управляет системами объекта.
- **Дальше** — Свойства ветвятся по числам, правила удаления и отключения заданы отдельно. Ввести стабильные ID типа и поля, версию, ограничения, зависимости и признак «только представление».

[properties.dlm#L35](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/properties.dlm#L35) · [properties.dlm#L124](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/properties.dlm#L124) · [properties.dlm#L643](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/properties.dlm#L643) · [commands.dlm#L130](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L130)

<a name="s13"></a>

### Undo, Copy и Paste

**Частично** · [R06](../../ENGINE_ROADMAP.md#r06)

Изменение оплачивается по затронутым данным. Историю можно группировать, отменять и повторять.

- **В EDITOR 8** — У документа 64 позиции истории. Буфер копирует ветку. Вставка имеет быстрый путь повторного использования привязок ресурсов.
- **Дальше** — Даже при попадании в кэш вставка вызывает ak_edit_branch и ak_edit_physics. Копируются контейнеры мира, сущности и данные рельефа. Замерить стоимость, перейти к обратимым изменениям и совместному владению неизменными блоками.

[selection.dlm#L222](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/selection.dlm#L222) · [selection.dlm#L238](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/selection.dlm#L238) · [document.dlm#L166](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/document.dlm#L166) · [document.dlm#L292](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/document.dlm#L292) · [ecs.dlm#L199](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L199)

<a name="s14"></a>

### Play, Pause, Step, Stop

**Есть в коде** · [R03](../../ENGINE_ROADMAP.md#r03) · [R08](../../ENGINE_ROADMAP.md#r08) · [R09](../../ENGINE_ROADMAP.md#r09)

Игра запускается из текущего состояния. Остановка возвращает документ, перенос изменений выполняется явно.

- **В EDITOR 8** — Play выбирает текущий уровень проекта, скрывает панель проекта, сохраняет оригинал и запускает общее ядро. Stop восстанавливает его. Apply запрещён после перехода на другой уровень.
- **Дальше** — Нужны автоматические проверки кнопки и клавиш из каждого окна, несохранённых правок, невалидного модуля и отмены загрузки. Явно различить Play Scene и Run Project.

[commands.dlm#L2490](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L2490) · [commands.dlm#L2549](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L2549) · [dynamics.dlm#L307](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/dynamics.dlm#L307) · [dynamics.dlm#L405](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/dynamics.dlm#L405)

<a name="s15"></a>

### Форматы и аварийное восстановление

**Есть в коде** · [R02](../../ENGINE_ROADMAP.md#r02) · [R04](../../ENGINE_ROADMAP.md#r04) · [R19](../../ENGINE_ROADMAP.md#r19)

Существующие сцены читаются после обновления. Восстановление не теряет пользовательский оригинал.

- **В EDITOR 8** — Считыватель допускает версии AKSCENE 1–37. В проекте есть примеры 6 и 35. Есть индекс восстановления на восемь записей и проверка ревизий.
- **Дальше** — Диапазон версий заголовка не доказывает корректное чтение всех полей. Собрать корпус файлов, включая вариант 37, тестировать прерывание записи, переполнение диска и конфликт внешней правки.

[scene.dlm#L239](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/scene.dlm#L239) · [scene.dlm#L1918](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/scene.dlm#L1918) · [recovery.dlm#L5](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/recovery.dlm#L5) · [recovery.dlm#L109](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/recovery.dlm#L109) · [scene.akscene#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/projects/Sandbox/scene.akscene#L1)

<a name="s16"></a>

### Префабы, вложенность и варианты

**Частично** · [R07](../../ENGINE_ROADMAP.md#r07)

Изменения базы, варианта и экземпляра доступны по свойствам и узлам, с выборочным применением и возвратом.

- **В EDITOR 8** — Есть редактирование префаба, связанные экземпляры, вариант, рекурсивное раскрытие, защита от циклов, сверка с сохранённой базой, Apply и Revert. Есть восстановление отдельного свойства.
- **Дальше** — ak_link_merge сопоставляет строки и токены. При правке одного токена обеими сторонами может победить локальное значение без отдельного выбора. Нужны ID узлов и список конфликтов с просмотром трёх значений.

[prefab.dlm#L227](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/prefab.dlm#L227) · [prefab.dlm#L290](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/prefab.dlm#L290) · [prefab.dlm#L374](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/prefab.dlm#L374) · [prefab.dlm#L475](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/prefab.dlm#L475) · [workspaceprobe.dlm#L3205](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/workspaceprobe/dlm/workspaceprobe.dlm#L3205)

## Контент

<a name="s17"></a>

### Постоянные ссылки

**Частично** · [R04](../../ENGINE_ROADMAP.md#r04)

В Unity ссылка сочетает GUID и локальный идентификатор объекта внутри ассета. Перенос вместе с метаданными сохраняет связь.

- **В EDITOR 8** — Манифест хранит источник, GUID, размер, время и хеш. Есть индекс по путям и ключам, проверка дубликатов.
- **Дальше** — ak_asset_guid вычисляется по байтам пути с приведением регистра. Новое имя обычно означает другой ключ. Нужен постоянный ID источника, ID подресурсов и миграция старых ссылок через таблицу соответствий.

[asset_path.dlm#L96](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/asset_path.dlm#L96) · [assets.dlm#L173](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/assets.dlm#L173) · [assets.dlm#L254](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/assets.dlm#L254) · [export_game.dlm#L9](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/export_game.dlm#L9)

<a name="s18"></a>

### Импорт и окно Project

**Частично** · [R04](../../ENGINE_ROADMAP.md#r04) · [R11](../../ENGINE_ROADMAP.md#r11)

Импорт обновляет только зависимые результаты. Статус и причины переимпорта доступны до сборки.

- **В EDITOR 8** — Есть поиск по пути и GUID, Check all, фильтры Issues и Changed, Info и фоновая обработка с контролем поколения. Кэш вмещает 192 миниатюры. Автопревью ограничено 8 МиБ, выделение и явная проверка — 64 МиБ на исходник.
- **Дальше** — Дополнить проверку хешей источника и .akimport обратным индексом зависимостей, проверкой фактических байтов AKPAK и понятной обработкой крупных ресурсов. Проверить смену проекта при активных фоновых заданиях.

[asset_cards.dlm#L169](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/asset_cards.dlm#L169) · [asset_jobs.dlm#L82](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/asset_jobs.dlm#L82) · [workbench.dlm#L36](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/workbench.dlm#L36) · [shelf.dlm#L112](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/shelf.dlm#L112) · [commands.dlm#L910](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L910) · [test_workspace.py#L150](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/workspaceprobe/test_workspace.py#L150)

<a name="s19"></a>

### Геометрия, текстуры и материалы

**Есть в коде** · [R11](../../ENGINE_ROADMAP.md#r11) · [R14](../../ENGINE_ROADMAP.md#r14)

Модель разбирается на подресурсы. Параметры импорта и карты видны и повторяемы в игре.

- **В EDITOR 8** — Имеются OBJ/MTL, glTF/GLB, FBX через ufbx, импорт текстур, .akimport, mip-уровни, BC, миниатюры карт в материале и путь потоковой загрузки.
- **Дальше** — Составить матрицу возможностей по форматам. Проверять кости, несколько клипов, UV, нормали, цветовые пространства и сжатие на GPU. Не обещать одинаковое покрытие форматов по одному расширению.

[fbx.dlm#L39](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/fbx.dlm#L39) · [gltf_rig.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/gltf_rig.dlm#L1) · [texture.dlm#L61](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/texture.dlm#L61) · [material.dlm#L203](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/material.dlm#L203) · [stream_io.dlm#L12](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/stream_io.dlm#L12)

<a name="s20"></a>

### Подготовка контента и AKPAK

**Частично** · [R11](../../ENGINE_ROADMAP.md#r11) · [R12](../../ENGINE_ROADMAP.md#r12)

На этапе выпуска строятся платформенные представления нужных ресурсов, общий контент учитывается один раз.

- **В EDITOR 8** — Экспорт собирает зависимости уровней, аудио и .akimport, вычисляет контрольные суммы и пишет оглавление. Для рядовых зависимостей копирует байты источника.
- **Дальше** — Запись поля cooked не доказывает конвертацию. По этому пути ограничены размер файла в 256 МиБ и добавление зависимостей при 8192 записях. Нужны готовые меши, mip-цепочки и разбивка крупных ресурсов.

[export_game.dlm#L18](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/export_game.dlm#L18) · [export_game.dlm#L50](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/export_game.dlm#L50) · [export_game.dlm#L134](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/export_game.dlm#L134) · [asset_package.dlm#L78](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/asset_package.dlm#L78)

<a name="s21"></a>

### Потоковая загрузка

**Частично** · [R11](../../ENGINE_ROADMAP.md#r11) · [R13](../../ENGINE_ROADMAP.md#r13) · [R21](../../ENGINE_ROADMAP.md#r21)

Потребители получают ресурс асинхронно и освобождают его. Понятно, кто держит память и что произойдёт при ошибке.

- **В EDITOR 8** — Есть очереди задач, фоновое чтение, бюджет, состояние загруженных объектов, поколения, разбиение мира, виртуальные страницы и адаптация качества.
- **Дальше** — Добавить публичный API загрузки по ID, приоритеты, отмену и отчёт о владельцах. Локальный каталог и тест выгрузки важнее сетевой доставки обновлений.

[streaming.dlm#L226](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/streaming.dlm#L226) · [streaming.dlm#L312](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/streaming.dlm#L312) · [residency.dlm#L182](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/residency.dlm#L182) · [world_partition.dlm#L230](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/world_partition.dlm#L230) · [vk_tiles.dlm#L104](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_tiles.dlm#L104)

<a name="s22"></a>

### Сцены и переходы

**Частично** · [R09](../../ENGINE_ROADMAP.md#r09) · [R21](../../ENGINE_ROADMAP.md#r21)

Список стартовых сцен, асинхронное переключение, при необходимости одновременная работа с несколькими сценами.

- **В EDITOR 8** — В проекте есть список до 1024 уровней, промежуточное состояние загрузки и обмен мира, игры, звука и ресурсов при активации.
- **Дальше** — Обмен текущего мира не равен одновременному редактированию и загрузке нескольких сцен. Сначала обеспечить отмену, очистку и перенос постоянных объектов, затем вводить добавочные сцены.

[project.dlm#L58](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/project.dlm#L58) · [level_runtime.dlm#L32](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/level_runtime.dlm#L32) · [level_runtime.dlm#L48](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/level_runtime.dlm#L48) · [flow.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/flow.dlm#L1)

## Код и игра

<a name="s23"></a>

### Скрипты DLM и горячая замена

**Есть в коде** · [R10](../../ENGINE_ROADMAP.md#r10)

Автор меняет логику, видит диагностику и возвращается к работе без потери исправного состояния.

- **В EDITOR 8** — Сборщик находит start, fixed, after, event, reload и stop. Есть .akdlm, ABI v1/v2, исходные позиции, проверка кандидата и смена библиотеки после валидации.
- **Дальше** — Поиск обработчиков опирается на регулярные выражения. Перенести описание типов в вывод компилятора, добавить интеграцию сборки и ошибок в Inspector. Сохранить подтверждение доверия нативному модулю.

[build_scripts.py#L13](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_scripts.py#L13) · [build_scripts.py#L114](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_scripts.py#L114) · [script_host.dlm#L323](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/script_host.dlm#L323) · [commands.dlm#L2502](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L2502)

<a name="s24"></a>

### Поля игровых компонентов

**Частично** · [R05](../../ENGINE_ROADMAP.md#r05) · [R10](../../ENGINE_ROADMAP.md#r10)

Автор скрипта задаёт именованные поля и ссылки с типами и значениями по умолчанию.

- **В EDITOR 8** — AkBehaviour поддерживает тип, включённость, канал, цель и восемь числовых параметров. На объекте можно разместить до 32 разных типов поведения.
- **Дальше** — Фиксированный набор чисел неудобен для списков, ссылок и вложенных данных. Добавить схему и сохранение неизвестных полей, старые параметры обслуживать адаптером.

[ecs.dlm#L19](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L19) · [ecs.dlm#L58](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L58) · [script_api.dlm#L14](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/script_api.dlm#L14) · [scripts.dlm#L125](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/scripts.dlm#L125)

<a name="s25"></a>

### Граница Editor и Player

**Частично** · [R09](../../ENGINE_ROADMAP.md#r09)

Код игры запускается без UI редактора и редактируемых исходников. Общие библиотеки независимы от окон.

- **В EDITOR 8** — Отдельные точки входа используют один ak_simulation_jobs. Player напрямую импортирует ak.editor.land_stream и ak.editor.text_input.
- **Дальше** — По статическому обходу достижимы 17 модулей `ak.editor.*`. Выделить библиотеку исполнения рельефа и общий текстовый ввод. Размер реально попавшего в EXE кода проверять картой линковки.

[player.dlm#L2](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/runtime/dlm/player.dlm#L2) · [player.dlm#L447](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/runtime/dlm/player.dlm#L447) · [land_stream.dlm#L2](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_stream.dlm#L2) · [graph.dlm#L2](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/graph.dlm#L2) · [dynamics.dlm#L503](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/dynamics.dlm#L503)

<a name="s26"></a>

### Фиксированный шаг и жизненный цикл

**Есть в коде** · [R03](../../ENGINE_ROADMAP.md#r03) · [R09](../../ENGINE_ROADMAP.md#r09) · [R15](../../ENGINE_ROADMAP.md#r15)

Создание, обновление, столкновения, события и уничтожение имеют устойчивый порядок.

- **В EDITOR 8** — В коде выделены команды перед шагом физики, AI, игровая симуляция, синхронизация иерархии, события, работа пулов. Дескрипторы включают поколение.
- **Дальше** — Закрепить порядок тестом с записью ввода, различными частотами вывода и сменой уровня. Отдельно проверять вызов Stop, просроченные ссылки и повторное использование объекта.

[simulation.dlm#L102](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/simulation.dlm#L102) · [ecs.dlm#L220](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L220) · [pool.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/pool.dlm#L1) · [script_runtime.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/script_runtime.dlm#L1)

<a name="s27"></a>

### ECS и параллельные задачи

**Частично** · [R13](../../ENGINE_ROADMAP.md#r13)

Группы однотипных данных обрабатываются пакетно, зависимости чтения и записи объявлены, выигрыш измерен.

- **В EDITOR 8** — Поколения, слоты, буфер AkEntity, маски, план параллельных волн, последовательное применение результатов и тесты равенства уже есть.
- **Дальше** — AkEntity объединяет данные множества подсистем. Профилировать доступ к трансформам, границам и видимости. Выносить только измеренные горячие массивы, сохраняя стабильные ID.

[ecs.dlm#L131](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L131) · [ecs.dlm#L163](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L163) · [jobs.dlm#L53](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/jobs.dlm#L53) · [simulation.dlm#L78](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/simulation.dlm#L78) · [test_jobs.py#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/jobsprobe/test_jobs.py#L1)

<a name="s28"></a>

### Физика и разрушения

**Есть в коде** · [R15](../../ENGINE_ROADMAP.md#r15)

Объекты, контакты, запросы и отладка доступны игровому коду и редактору.

- **В EDITOR 8** — Есть тела, коллайдеры, маски, триггеры, CCD, контроллер, запросы, разрушаемые примитивы, повреждения, вывод статистики. Система разрушений представляет самостоятельную ценность.
- **Дальше** — Проверить масштаб, стеки тел, быстрые объекты, границы контактов, сохранение и нагрузочные лимиты. Полноценные сложные суставы и инструменты сочленений оценивать отдельным набором сцен.

[physics.dlm#L606](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/physics.dlm#L606) · [physics.dlm#L819](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/physics.dlm#L819) · [character.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/character.dlm#L1) · [queries.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/queries.dlm#L1) · [fracture.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/fracture.dlm#L1)

<a name="s29"></a>

### Навигация и поведение

**Частично** · [R15](../../ENGINE_ROADMAP.md#r15)

Построение навигации, просмотр недоступных маршрутов и диагностика активного узла.

- **В EDITOR 8** — Есть построение сетки перемещения, поиск пути, агенты, редактор навигации и дерево поведения. Проверка дерева ограничивает его 128 задачами.
- **Дальше** — Довести обновление отдельных участков после изменения препятствий, связи разных высот и визуальную причину отказа. Измерять пики при одновременном перестроении путей.

[navmesh.dlm#L386](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/navmesh.dlm#L386) · [pathfinding.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/pathfinding.dlm#L1) · [ai_types.dlm#L83](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ai_types.dlm#L83) · [ai_canvas.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/ai_canvas.dlm#L1) · [test_ai.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/aiprobe/test_ai.py)

<a name="s30"></a>

### Анимация и Animator

**Частично** · [R16](../../ENGINE_ROADMAP.md#r16)

Произвольные состояния, параметры, смешивание, слои и видимый ход переходов.

- **В EDITOR 8** — Есть ключи и интерполяция, поза, скелет, смешивание, IK и морфы. В AkMotion определены пять слотов и логика переходов локомоции.
- **Дальше** — Сделать граф контроллера как отдельный ресурс. Условия, прерывания, маски, события, корневое движение и просмотр текущей позы. Старое поведение оставить готовым пресетом.

[motion.dlm#L5](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/motion.dlm#L5) · [motion.dlm#L46](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/motion.dlm#L46) · [animation.dlm#L100](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/animation.dlm#L100) · [animation.dlm#L151](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/animation.dlm#L151) · [properties.dlm#L664](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/properties.dlm#L664)

<a name="s31"></a>

### Timeline и постановка

**Частично** · [R16](../../ENGINE_ROADMAP.md#r16)

Автор синхронизирует анимацию, звук, камеру, события и может просматривать любой момент.

- **В EDITOR 8** — Есть последовательность, ключи по времени, дорожки для свойств UI, управления аудио и событий, несколько типов кривых.
- **Дальше** — Расширить модель на клипы, камеры и контроллер анимации. Перемотка обязана восстанавливать позы без повторной выдачи игровых наград и сигналов.

[media.dlm#L76](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/media.dlm#L76) · [timeline.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/timeline.dlm#L1) · [media_canvas.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/media_canvas.dlm#L1)

<a name="s32"></a>

### Игровой интерфейс

**Частично** · [R08](../../ENGINE_ROADMAP.md#r08) · [R17](../../ENGINE_ROADMAP.md#r17)

Стили, адаптивная раскладка, переиспользование, фокус и работа в разных разрешениях.

- **В EDITOR 8** — Визуальный UI Designer, Canvas, Panel, Text, Button, Toggle, Slider, Progress, Input, Image. Есть якоря, компоновка, попадание указателя и доставка событий.
- **Дальше** — Нужны общие стили, шаблоны, список с виртуализацией, локализация и отладчик маршрута события. Воспроизвести отдельно зависание при смене панелей и перетаскивании.

[designer.dlm#L77](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/designer.dlm#L77) · [widget.dlm#L16](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/widget.dlm#L16) · [ui_layout.dlm#L96](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ui_layout.dlm#L96) · [ui_events.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ui_events.dlm#L1) · [test_ui.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/uiprobe/test_ui.py)

<a name="s33"></a>

### Клавиатура, мышь и геймпад

**Частично** · [R17](../../ENGINE_ROADMAP.md#r17)

Действия описывает игра. Профили устройств и смена контекста не требуют правки ядра.

- **В EDITOR 8** — AkPreferences содержит 66 привязок для 22 исходных действий. Есть пользовательские настройки, контроллер и подавление ввода.
- **Дальше** — Произвольные карты действий, составные оси, разрешение конфликтов, горячее подключение и переключение UI/игры. Запись ввода должна хранить уже разрешённое действие.

[controls.dlm#L10](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/controls.dlm#L10) · [controls.dlm#L24](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/controls.dlm#L24) · [gamepad.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/gamepad.dlm#L1) · [input.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/input.dlm#L1)

<a name="s34"></a>

### Звук и микшер

**Частично** · [R11](../../ENGINE_ROADMAP.md#r11) · [R17](../../ENGINE_ROADMAP.md#r17)

Источники, группы, эффекты, приоритеты, импорт и потоковое воспроизведение длинных треков.

- **В EDITOR 8** — Есть шесть стандартных шин, 3D-параметры, фильтры, микшер и звуковое устройство. Путь ak_wave_decode читает RIFF/WAVE PCM и float.
- **Дальше** — Классификатор знает также OGG, MP3 и FLAC. Это не доказывает воспроизведение. Показывать реальные возможности до импорта. Добавить потоковое декодирование и счётчик срывов буфера.

[assets.dlm#L58](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/assets.dlm#L58) · [wave.dlm#L16](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/wave.dlm#L16) · [wave.dlm#L49](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/wave.dlm#L49) · [media.dlm#L18](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/media.dlm#L18) · [mixer.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/mixer.dlm#L1)

<a name="s35"></a>

### Сохранения и обновление игры

**Частично** · [R09](../../ENGINE_ROADMAP.md#r09) · [R19](../../ENGINE_ROADMAP.md#r19)

Пользователь продолжает прохождение после поддерживаемого обновления, повреждённый слот восстанавливается предсказуемо.

- **В EDITOR 8** — Есть AKSAVE01, резервный путь чтения и проверка ключа. Ключ профиля при смене уровня учитывает хеш уровня и шаг dt.
- **Дальше** — Обновление данных сцены может изменить ключ. Разделить ID кампании, версию схемы и совместимость состояния. Проверить перенос из релиза N в N+1, сохранить резервную копию.

[level_runtime.dlm#L69](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/level_runtime.dlm#L69) · [player.dlm#L1115](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/runtime/dlm/player.dlm#L1115) · [archive.dlm#L67](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/archive.dlm#L67) · [savegame.dlm#L615](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/savegame.dlm#L615)

## Графика

<a name="s36"></a>

### Vulkan и подготовка кадра

**Есть в коде** · [R13](../../ENGINE_ROADMAP.md#r13) · [R14](../../ENGINE_ROADMAP.md#r14)

Видимость, проходы и ресурсы имеют явные зависимости, команды можно проверить под нагрузкой.

- **В EDITOR 8** — Есть план графа ресурсов с проверками доступа и барьерами, отложенная отрисовка, выбор ID, прозрачность, тени и постобработка.
- **Дальше** — Нужна привязка затрат к проходу, ресурсу и объекту. На реальных GPU проверить смену размера, сворачивание, пересоздание swapchain и потерю устройства.

[vk_graph.dlm#L61](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_graph.dlm#L61) · [vk_graph.dlm#L126](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_graph.dlm#L126) · [vk_deferred.dlm#L707](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_deferred.dlm#L707) · [vk_deferred.dlm#L919](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_deferred.dlm#L919) · [vk_swapchain.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_swapchain.dlm#L1)

<a name="s37"></a>

### Видимость, LOD, инстансы и виртуальные текстуры

**Есть в коде** · [R13](../../ENGINE_ROADMAP.md#r13) · [R14](../../ENGINE_ROADMAP.md#r14)

Большие сцены удерживают целевое время кадра при движении камеры и ограниченной памяти.

- **В EDITOR 8** — Есть кластеризация мешей, уровни детализации, инстансы, вычислительные проходы, бюджет страниц виртуальных текстур и адаптивное качество.
- **Дальше** — Проверить исчезновение объектов и скачки при резком повороте камеры. Показывать причину отсечения, реальный LOD, пропуски страниц и изменение качества. Не скрывать падение качества за FPS.

[vk_clusters.dlm#L95](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_clusters.dlm#L95) · [vk_instances.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_instances.dlm#L1) · [vk_tiles.dlm#L27](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_tiles.dlm#L27) · [vk_tiles.dlm#L104](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_tiles.dlm#L104) · [test_vt.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/vtprobe/test_vt.py)

<a name="s38"></a>

### Свет, тени, DDGI, AKARI и RT

**Есть в коде** · [R13](../../ENGINE_ROADMAP.md#r13) · [R14](../../ENGINE_ROADMAP.md#r14)

Для каждого уровня качества известны цена, требования к GPU и режим при отсутствии функции.

- **В EDITOR 8** — Есть отбор источников, солнечные тени, обновление проб, AKARI, трассировка и состояние истории RTGI. Есть автоматизированные сценарии теней.
- **Дальше** — Проверить каждую опцию по отдельности и сочетания. Доказать корректность при движении, смене сцены, отключённом RT и нехватке памяти. Не объявлять режимы равноценными без замеров.

[vk_lights.dlm#L82](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_lights.dlm#L82) · [vk_sun.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_sun.dlm#L1) · [vk_probes.dlm#L261](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_probes.dlm#L261) · [vk_akari.dlm#L72](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_akari.dlm#L72) · [vk_rtgi.dlm#L111](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_rtgi.dlm#L111) · [test_shadows.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/shadowprobe/test_shadows.py)

<a name="s39"></a>

### TEXGEN и предпросмотр

**Есть в коде** · [R08](../../ENGINE_ROADMAP.md#r08) · [R14](../../ENGINE_ROADMAP.md#r14)

Материал можно изучить в библиотеке, открыть для правки и сравнить с финальным результатом.

- **В EDITOR 8** — Есть автономная навигация по карточкам, просмотр материала, поворот формы и света, управление яркостью, переход в граф по Enter, асинхронный расчёт превью.
- **Дальше** — Оставить этот сценарий и проверить быстрый выбор, отмену, устаревшие задания и совпадение карты с Player. Сравнить стоимость первой и повторной загрузки.

[texgen_browser.dlm#L259](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/texgen_browser.dlm#L259) · [texgen_browser.dlm#L341](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/texgen_browser.dlm#L341) · [texgen_browser.dlm#L402](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/texgen_browser.dlm#L402) · [texgen_preview.dlm#L7](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/texgen_preview.dlm#L7) · [test_texgen.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/workspaceprobe/test_texgen.py)

<a name="s40"></a>

### Shader Graph и сборка шейдеров

**Частично** · [R12](../../ENGINE_ROADMAP.md#r12) · [R14](../../ENGINE_ROADMAP.md#r14)

Граф допускает повторно используемые функции и показывает ошибки компиляции и варианты платформ.

- **В EDITOR 8** — Граф поверхности знает 50 кодов операций с Surface, связи и циклы проверяются. Отдельный скрипт собирает GLSL в SPIR-V, запускает spirv-val и генерирует DLM-таблицы.
- **Дальше** — Граф поверхности ограничен 33 узлами с выходом. Добавить типы портов, подграфы и карту ошибок. Разделять интерпретацию графа материала, TEXGEN и сборку встроенных шейдеров.

[shader_graph.dlm#L10](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/shader_graph.dlm#L10) · [shader_graph.dlm#L37](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/shader_graph.dlm#L37) · [graph.dlm#L19](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/graph.dlm#L19) · [mesh.dlm#L690](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/mesh.dlm#L690) · [compile_akari.py#L23](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/compile_akari.py#L23)

<a name="s41"></a>

### Ландшафт и большой мир

**Есть в коде** · [R09](../../ENGINE_ROADMAP.md#r09) · [R13](../../ENGINE_ROADMAP.md#r13) · [R14](../../ENGINE_ROADMAP.md#r14)

Правки высот, биомов и растительности переходят в игру с предсказуемым уровнем детализации.

- **В EDITOR 8** — Есть генератор графов рельефа, кисти, биомы, пути, кэш соседних тайлов, загрузка вокруг наблюдателя и поддержка персонажей.
- **Дальше** — Отделить вычисление рельефа от редакторского состояния, проверять совпадение границ, коллизий и смену ячеек в Editor и Player. Ограничить пиковую память пересборки.

[land_graph.dlm#L8](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_graph.dlm#L8) · [land_stream.dlm#L7](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_stream.dlm#L7) · [land_stream.dlm#L252](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/land_stream.dlm#L252) · [world_partition.dlm#L230](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/world_partition.dlm#L230) · [player.dlm#L831](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/runtime/dlm/player.dlm#L831)

<a name="s42"></a>

### Камеры, эффекты и VFX

**Частично** · [R14](../../ENGINE_ROADMAP.md#r14) · [R16](../../ENGINE_ROADMAP.md#r16)

Автор видит эффект, управляет качеством по сценам и понимает бюджет частиц, света и прозрачности.

- **В EDITOR 8** — Есть оптика и автофокус, цветокоррекция и измерители, постобработка, частицы, декали и следы. Доступны графический редактор эффекта и тесты рендера.
- **Дальше** — Расширить переиспользуемые профили камеры и VFX, учитывать историю при смене ракурса. Дать оценку перекрытия прозрачных пикселей и ограничения числа частиц с видимой диагностикой.

[optics.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/optics.dlm#L1) · [sky_canvas.dlm#L38](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/sky_canvas.dlm#L38) · [vk_deferred.dlm#L905](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_deferred.dlm#L905) · [vfx.dlm#L6](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vfx.dlm#L6) · [vfx.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/vfx.dlm#L1) · [test_vfx.py](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tools/vfxprobe/test_vfx.py)

<a name="s43"></a>

### Запекание света и диагностика UV

**Не подтверждено** · [R14](../../ENGINE_ROADMAP.md#r14) · [R21](../../ENGINE_ROADMAP.md#r21)

Для статичных декораций свет можно подготовить заранее, проверить развёртку и цену карт на целевом устройстве.

- **В EDITOR 8** — Имеются динамические пробы, материалы и бюджет текстур. Они полезны для сравнения со статическим режимом.
- **Дальше** — В изученной DLM-ветке не подтвердился полный путь от второго UV-набора до атласа карт освещения и его просмотра. Вводить по результатам сравнения статичной сцены с динамическим вариантом.

[vk_probes.dlm#L60](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_probes.dlm#L60) · [vk_lights.dlm#L82](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_lights.dlm#L82) · [texture.dlm#L61](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/texture.dlm#L61)

## Платформа

<a name="s44"></a>

### Расширения и пакеты

**Не подтверждено** · [R20](../../ENGINE_ROADMAP.md#r20)

Внешняя команда может подключить инспектор, импортёр или инструмент с зависимостями и версией.

- **В EDITOR 8** — Есть модульная структура исходников, игровой ABI и встроенные панели. Это полезные точки расширения.
- **Дальше** — Требуется подтвердить публичный SDK редактора с регистрацией окон и импортёров, управлением версиями пакетов и lock-файлом. Первый тест — внешний компонент без правки исходников ядра.

[commands.dlm#L61](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/commands.dlm#L61) · [script_host.dlm#L323](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/script_host.dlm#L323) · [build_scripts.py#L22](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_scripts.py#L22)

<a name="s45"></a>

### Полноценная разработка 2D

**Частично** · [R22](../../ENGINE_ROADMAP.md#r22)

Отдельная игра делается на спрайтах с атласами, тайлами, анимацией и профильной физикой.

- **В EDITOR 8** — Есть 2D-вид, создание Canvas, спрайты, отрисовка, частицы и движение спрайтов.
- **Дальше** — Не подтверждена цельная цепочка Tilemap, Sprite Editor, атласов, импорта 2D-анимаций и специализированной физики. Проверять отдельной игрой.

[simulation.dlm#L22](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/simulation.dlm#L22) · [projects.dlm#L35](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/projects.dlm#L35) · [vk_deferred.dlm#L754](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/vk_deferred.dlm#L754) · [workbench.dlm#L73](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/workbench.dlm#L73)

<a name="s46"></a>

### Сетевые игры

**Не подтверждено** · [R23](../../ENGINE_ROADMAP.md#r23)

Проект может добавить согласованное состояние нескольких клиентов, диагностику задержки и повторное соединение.

- **В EDITOR 8** — Фиксированный шаг, дескрипторы поколений и сериализация дают базу для разработки.
- **Дальше** — В текущей выборке не найден игровой сетевой стек, сопоставимый с официальными пакетами Unity. Нужны авторитетная симуляция, репликация, предсказание и нагрузочные тесты.

[simulation.dlm#L102](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/simulation.dlm#L102) · [ecs.dlm#L18](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/ecs.dlm#L18) · [savegame.dlm#L564](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/savegame.dlm#L564)

<a name="s47"></a>

### Целевые ОС и устройства

**Частично** · [R24](../../ENGINE_ROADMAP.md#r24)

У поддерживаемой платформы есть плеер, ввод, звук, сборочный профиль и матрица реальных устройств.

- **В EDITOR 8** — Есть путь Win64, ветви публикации Linux, межплатформенные части DLM и проверки без окна.
- **Дальше** — Не подтверждена общая готовность настольных ОС, мобильных устройств, браузера и XR. Вводить платформы последовательно, определять статус только после теста на устройстве.

[build_win64.py#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_win64.py#L1) · [build_game.py#L44](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/scripts/build_game.py#L44) · [publish.dlm#L12](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/editor/publish.dlm#L12) · [sound_device.dlm#L1](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/engine/dlm/ak/sound_device.dlm#L1)

<a name="s48"></a>

### Стабильный SDK и экосистема

**Не подтверждено** · [R19](../../ENGINE_ROADMAP.md#r19) · [R25](../../ENGINE_ROADMAP.md#r25)

Внешний автор создаёт, обновляет и сопровождает продукт по публичным контрактам.

- **В EDITOR 8** — Есть README, история версий, демонстрации и тесты. Часть инструкций относится к прежнему редактору и не описывает текущий DLM-путь.
- **Дальше** — Нужны версионируемые API, справочник возможностей, образцы миграции, матрица совместимости и программа поддержки пакетов. Готовность подтверждают независимые проекты и повторные релизы.

[ENGINE_ROADMAP.md#L6](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/ENGINE_ROADMAP.md#L6) · [NEXT_PATCH.md#L17](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/tasks/NEXT_PATCH.md#L17) · [ENGINE_STATE.md#L15](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/ENGINE_STATE.md#L15) · [README.md#L102](https://github.com/AntonKryzhan/AKENGINE/blob/3b095ead9b972da2fba35acd4a633e61d6cbe962/README.md#L102)
