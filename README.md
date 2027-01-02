# AKEngine

**DLM · Vulkan · Windows x64**  /  [Русский](#русский)  /  [English](#english)  /  [План разработки · Roadmap](ENGINE_ROADMAP.md)

**FX30–FX37 · Windows x64 · 2027-01-02**  [Исходники / Source ZIP](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/FX37/AKENGINE_FX30-FX37_Source.zip)  ·  [Скачать сборку / Get Win64](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/FX37/Get_FX37.cmd)  ·  [Шесть частей / All parts](downloads/FX37)  ·  [SHA-256](downloads/FX37/AKENGINE_FX30-FX37_Win64.sha256)

Запустите `Get_FX37.cmd` в папке с правом записи. Он скачает недостающие части, соберёт ZIP и проверит SHA-256. Распакуйте ZIP в корень AKENGINE поверх FX29–FX36. В нём есть исходники, Editor, Player, Granular и Black Tide со всеми ресурсами. Для проверки разрушений запустите `projects/Faultline_BlackTide/CheckEdge.cmd`, для проверки движка — `projects/Granular/Test.cmd`. Отдельный архив исходников не включает EXE и графику Black Tide.

Run `Get_FX37.cmd` in a writable folder. It downloads any missing parts, joins the ZIP and verifies SHA-256. Extract it at the AKENGINE root over FX29–FX36. It includes the sources, editor, player, Granular and Black Tide with art. Run `projects/Faultline_BlackTide/Play.cmd` to play, `CheckEdge.cmd` in that folder to test the ruins, or `projects/Granular/Test.cmd` to test the engine. The source-only ZIP excludes executables and Black Tide art. [GPU coverage and limits](ENGINE_STATE.md)

**Windows x64 · 2027-01-01 · FX29**  [Редактор / Editor](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Editor_Win64_2027-01-01.zip)  ·  [Плеер / Player](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Player_Win64_2027-01-01.zip)  ·  [SHA-256](downloads/AKENGINE_Win64_2027-01-01.sha256)

Распакуйте редактор и плеер в корень AKENGINE с сохранением пути `build/Win64`. Для ZIP редактора используйте 7-Zip (LZMA). Проекты и дополнительные библиотеки устанавливаются отдельно.

Extract both archives to the AKENGINE root, keeping the `build/Win64` paths. Use 7-Zip for the LZMA-compressed editor ZIP. Projects and optional libraries are separate.

**Утилиты / Optional tools**  [Play, Script, World](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Tests_Win64_2027-01-01.zip)  ·  [Workspace](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Workspace_Win64_2027-01-01.zip)  ·  [Workflows](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Workflows_Win64_2027-01-01.zip)

**Windows x64 · GAME5 + GAME6 · EDITOR 1–8**  [Редактор / Editor](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_GAME6_Editor_Win64.zip)  ·  [Плеер / Player](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_GAME6_Player_Win64.zip)

[![ASTER — The Last Light. Lighthouse, harbour and forest rendered by AK Engine](docs/media/ASTER.webp)](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/docs/media/ASTER.mp4)

**[▶ Смотреть пролёт ASTER · Watch the flythrough · MP4](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/docs/media/ASTER.mp4)** · [Кадр / Still](docs/media/ASTER.jpg) · [Видео в репозитории / Video file](docs/media/ASTER.mp4)

## Русский

AK Engine — игровой движок Антона Крыжана с визуальным редактором и отдельным плеером. Ядро, редактор и игровой цикл написаны на [DLM](https://github.com/AntonKryzhan/DLM). Рендерер работает через Vulkan. В этом репозитории можно пройти весь путь от импорта меша до записи команд GPU.

В **ASTER — The Last Light** камера проходит над водой, приближается к причалу и поднимается к фонарю маяка. В одной сцене видны процедурные материалы, растительность, отражения, пена у берега, дым и меняющееся освещение. Видео записано на движке. Время кадра зависит от видеокарты, разрешения и выбранного профиля.

| Область | Возможности |
| --- | --- |
| Редактор | Иерархия, инспектор, Scene и Game, редактирование рельефа, материалы TEXGEN, запуск проекта |
| Отрисовка | PBR, непрямые команды отрисовки, отсечение геометрии, уровни детализации, тени, виртуальные текстуры |
| Свет и камера | DDGI, AKARI, отражения, объёмные эффекты, экспозиция, TAA, bloom и глубина резкости |
| Игровой цикл | Сцены, анимация, скрипты, звук, временная шкала и отдельный исполняемый файл игры |

### План разработки

[25 этапов](ENGINE_ROADMAP.md) · [Проверки R01–R03](tasks/NEXT_PATCH.md) · [12 сценариев приёмки](tasks/ACCEPTANCE.md) · [Аудит EDITOR 8](docs/roadmap/EDITOR_8.md)

Сначала проверяем комплект DLM и воспроизводимость сборки, подключаем обязательные тесты и выпускаем игру через Publish. Цель R01–R19 — AKENGINE 1.0 для Windows x64. R20–R25 охватывают расширения, большие миры, 2D, сетевые игры, новые платформы и сравнение с Unity.

### SOUNDER · Подводная экспедиция

[Игра для Windows x64](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/Sounder_Win64.zip) · [Проект](projects/Sounder) · [Прохождение](projects/Sounder/Replays/Survey.akreplay)

Распакуйте все пять файлов вместе и запустите `Sounder.exe`. Управляйте лодкой клавишами **WASD**. Подойдите к узлам 01, 02 и 03 по порядку, нажимая **F** у каждого, затем нажмите **F** у шлюза LOCK. Красные мины повреждают корпус. Чтобы вернуться к последней точке, запустите `.\Sounder.exe --resume-slot 0`. Для продолжения разработки откройте `projects\Sounder\Edit.cmd` в комплекте редактора.

### EDITOR 8 · Проверка ассетов

В Project нажмите **Check all**, затем выберите **Issues** или **Changed** через фильтр **All states**. **Info** показывает превью, GUID, путь и причину ошибки. После сборки редактор сверяет исходники и настройки импорта с индексом AKPAK. Поиск принимает путь или полный GUID.

### FAULTLINE · Villa 07

[Скачать игру для Windows x64](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Faultline_Win64.zip). Распакуйте архив и запустите `projects/Faultline/Play.cmd`. Зайдите в дом через центральную дверь. Слева есть лестница. Разбейте стекло очередью, затем выстрелите из RPG по двум соседним колоннам под одним пролётом. Клавиша T замедляет обрушение, F5 восстанавливает дом.

WASD — движение, Shift — бег, пробел — прыжок. Мышь управляет обзором. ЛКМ — огонь, ПКМ — прицел. 1, 2 или колесо меняют оружие. R — перезарядка, F1 — интерфейс, M — звук, Esc — пауза и управление.

Для редактирования распакуйте архив в корень GAME6 и запустите `Edit.cmd`. Сохраните сцену и перезапустите `Play.cmd`. Игровую логику выполняет отдельный `Faultline.exe`.

### GAME6 · Разрушение примитивов

В архиве Player запустите `projects/FractureLab/Play.cmd`. ЛКМ пробивает бетон, дерево и сталь, ПКМ оставляет вмятину в стали. Для настройки панелей откройте `Edit.cmd` после установки редактора.

Для куба, сферы, цилиндра или капсулы задайте **Physics → Static** и один коллайдер по размеру объекта. Выберите профиль в **Weapon → Solid**, затем **Break → Enable fracture**. Кнопка с названием типа меняет характер скола. **Axis** задаёт ось волокон, **Bodies / hit** ограничивает число крупных обломков за удар. При нуле остаётся визуальная крошка. На оружии с полётом снаряда откройте **Flight → Spin and heat → Enable rotor**.

В **Play → Break** поле **Solid %** показывает долю материала, оставшуюся в выбранной детали. После сквозного разреза крупнейший связный участок остаётся на месте, остальные отделяются. Взрыв может подбросить осевшие обломки, а после потери опоры они снова падают.

Команда `python scripts/calibrate_fracture.py measurements.csv` подбирает параметры одного профиля по испытаниям. Для записи в новую сцену добавьте `--editor ak_editor.exe --scene input.akscene --entity 2 --output fitted.akscene`. Формат столбцов указан в скрипте. Готовые профили рассчитаны на игровую симуляцию.

### GAME5 · Оружие и материалы

В **Scene → Weapon** добавьте оружие на объект. Выберите управление через скрипт, **Primary** или **Secondary**. Оружие стреляет вдоль локальной оси **+Z**. Действие **Action 1** перезаряжает магазин. Во вкладке **Flight** настраиваются полёт и трассер.

На цели с физическим телом откройте **Weapon → Solid** и нажмите **Solid stop** для выбора профиля. При **Depth mm = 0** толщина берётся из геометрии коллайдера. Добавьте **Health**, чтобы цель получала урон. В **Matrix** сравните 40 материалов. Задайте толщину, угол, путь снаряда **Range m** и износ **Wear %**. Панель показывает скорость при попадании и долю энергии после удара. Эти настройки действуют только в окне сравнения. В режиме **Play** выберите оружие и откройте **Test**, чтобы увидеть расход энергии и результат попадания.

### GAME4 · Здоровье и разрушение

В **Scene → Health** выберите объект и добавьте здоровье, броню или профиль разрушаемого объекта. В **Play** проверьте урон по цели или по радиусу. Панель показывает, сколько урона погасило сопротивление, сколько приняла броня и сколько здоровья потерял объект. Для физических обломков создайте отдельный шаблон с телом **Dynamic** в **Pools** и выберите его в **Fragments**.

### GAME3 · Физика и контакты

Выберите объект и откройте **Scene → Physics**. Задайте тип тела и форму коллайдера. **Layer** задаёт слои объекта, **Collides** определяет, с какими слоями он сталкивается, а **Events** выбирает, от каких слоёв получать события. В **Play** выберите направление или радиус и нажмите **Apply once**. На панели появятся скорость сближения и импульс последнего контакта. **Copy DLM** копирует действие в буфер обмена для скрипта объекта.

### GAME2 · Пулы объектов

В **Scene → Pools** выберите отдельный объект, задайте вместимость, число активных экземпляров и время жизни в секундах. Нажмите **Create pool**, затем **Play**. В панели можно создавать экземпляры, ставить их на паузу и возвращать в пул. При времени жизни 0 возврат ручной. Поиск `t:Pool` в Hierarchy показывает шаблоны.

### GAME1 · Запросы к сцене

В **Scene** выберите объект и нажмите **Queries** рядом с **Scripts**. Выберите луч, проход сферы или пересечение. Меняйте дальность и радиус вводом или перетаскиванием. Бирюзовая линия показывает попадание, красная — нормаль. **Select** выбирает объект, **Bind target** назначает его активному скрипту с поддержкой отмены. **Copy DLM** копирует запрос для обработчика с дополнительным аргументом `world: &AkScriptWorld`.

### FPS12 · Скрипты и ракетные следы

В редакторе Windows нажмите **F5**. Если сцена использует активные DLM-компоненты, а модуль ещё не выбран, укажите файл `.akdlm` и подтвердите запуск. Модуль загружает нативную DLL. Выбирайте только файлы из доверенных источников. Параметр `--scripts` по-прежнему работает.

При движении объектов под управлением DLM движок обновляет данные DDGI и AKARI с учётом движения. Следы используют отдельную область буфера кадра, поэтому при запуске ракеты модели могут остаться в памяти GPU.

### FPS11 · Бесконечный ландшафт в Scene и Game

Обе вкладки используют одни и те же девять участков с рельефом, деревьями и травой. Выберите террейн в **Scene** и откройте **Landscape → Tiles**. Когда включён **Infinite Scene + Game**, нажмите **Match Game camera**, чтобы увидеть участок с игровой камеры. Игровая камера останется на месте, когда вы продолжите осмотр в Scene.

Во время Play участки следуют за игровой камерой. В режиме редактирования точку старта игрока можно поставить и на соседнем сгенерированном участке.

### FPS9–FPS10 · Тени, трассировка и автофокус

Растровые тени с виртуальными текстурами сохраняют исходный цвет материалов. Для трассировки движок повторно использует геометрию и обновляет анимированные вершины на GPU. DDGI и AKARI сохраняют данные неподвижных поверхностей при движении камеры и персонажей.

В **Post FX → Lens** или **Optics** нажмите **AF Off** рядом с Focus. Камера измеряет глубину в 25 точках. В FPS10 она продолжает следить за объектом и дальше 14 м. При съёмке с 1 м диафрагма равна f/32, на 14 м — f/2, а к 40 м плавно меняется до f/4 и сохраняет это значение на более дальних планах. **AF On** возвращает ручные значения при повторном нажатии. Сцены с включённым автофокусом открывайте в FPS9 или новее.

### Обновления FPS2–FPS7

- DDGI и AKARI повторно используют неподвижную геометрию. При локальном изменении освещения и геометрии движок проверяет, какие данные можно сохранить.
- Для жёстких импортированных мешей доступны дополнительные уровни детализации. Солнечные тени используют разрешение страницы карты теней при выборе геометрии.
- Встроенная сосна на дальней дистанции использует три ракурса из 81. Vulkan запекает атлас в блоки BC3 и BC5 и сохраняет его в `.akcache/oct`.
- Лес разбивается на группы по 64 экземпляра для проверки видимости. Встроенная растительность и статические модели из папок `Vegetation` подгружаются по расстоянию.
- Для плотных групп встроенной растительности добавлены экспериментальные процедурные пересечения лучей. Их работу на аппаратной трассировке ещё предстоит проверить.

### Проверка сборки R01

Для повторяемой сборки возьмите [закреплённую ревизию DLM](https://github.com/AntonKryzhan/DLM/tree/be230c602408f495570664b6cfadb76261329243). Укажите её корень в `DLM_HOME`, добавьте MinGW-w64 UCRT в PATH. В каталоге DLM выполните `.\tools\build_windows.ps1 -SkipTests` и добавьте `target\x86_64-pc-windows-gnu\release` в PATH. Нужны Python 3.9+ и Git. Первый запуск проверяет зависимости, второй собирает оба приложения, DLL и тест совместимости. Для автономной сборки задайте `AK_CODEC_DIR` с исходниками ufbx и stb_image.

```powershell
python scripts/build_win64.py --lib "$env:DLM_HOME\lib" --locked --script-project tools/scriptprobe --script-probe --check-only
python scripts/build_win64.py --lib "$env:DLM_HOME\lib" --locked --script-project tools/scriptprobe --script-probe
```

Сверить новую сборку с предыдущей можно с помощью `--output build/Repeat --compare build/Win64/build.json`. В CMake тот же комплект собирает цель `ak_win64_bundle`. Скриптовый модуль из tools/scriptprobe предназначен только для проверки.

### Проверки R02

В Windows выполните из корня репозитория после настройки DLM. Первые две команды собирают обязательные программы проверок. Профиль `full` включает все проверки `quick`.

```powershell
cmake -S . -B build/cmake -G Ninja "-DAK_DLM_EXECUTABLE=$env:DLM_HOME/target/x86_64-pc-windows-gnu/release/dlm.exe" "-DAK_DLM_LIBRARY=$env:DLM_HOME/lib" -DAK_DLM_SDK_LOCKED=ON -DAK_WIN64_QA=ON
cmake --build build/cmake --target ak_win64_bundle
python scripts/qa_dlm.py --profile quick --bin build/cmake/Win64 --lib "$env:DLM_HOME\lib"
python scripts/qa_dlm.py --profile full --bin build/cmake/Win64 --lib "$env:DLM_HOME\lib"
python scripts/qa_dlm.py --profile hardware --bin build/cmake/Win64
```

Для полного прогона TEXGEN нужен Vulkan. Для этого теста подходит программное устройство. Отчёты и кадры хранятся в `build/qa/<SHA>`. Код 1 означает ошибку, код 2 в аппаратном профиле означает, что проверка GPU остаётся открытой. На машине без SDK запустите `Check-Win64.cmd` из тестового комплекта для проверки игровой DLL и смены проекта.

### Быстрый старт

Закройте редактор и плеер. Распакуйте оба архива GAME6 с заменой в папку движка, где лежат `ak_editor.exe` и каталог `Aster`. Обновление содержит редактор и обе копии плеера. Файлы запуска остаются от FPS8. Для ASTER нужен установленный проект с ресурсами. Обновление сохраняет ваши сцены и настройки.

Откройте остров через `Aster\Editor.cmd`. В редакторе нажмите **Ctrl+O** и выберите `Aster.akscene` или `Dawn.akscene`. Редактор найдёт папку ресурсов по файлу `project.akproject` и покажет остров с позиции первой камеры. Для сохранения нажмите **Ctrl+S**.

Для пролёта с трассировкой запустите `Aster\Play-RTX.cmd`. Плеер пишет журнал `Aster\User\AKPlayer-*.log` и при штатном выходе сохраняет профиль `Aster\User\Aster-RTX.json`. При необработанном исключении рядом с журналом может появиться минидамп. Он может содержать фрагменты памяти процесса.

Для сборки нужны DLM 0.154.0 с библиотекой языка, Python 3, MinGW-w64 UCRT x64 с windres и objdump. Добавьте инструменты в PATH и задайте DLM_HOME. Проверьте [три модуля стандартной библиотеки](tasks/NEXT_PATCH.md) в выбранном комплекте SDK. При первой сборке скрипт получает ufbx и stb_image с проверкой контрольных сумм. Для автономной сборки задайте AK_CODEC_DIR с исходниками этих библиотек.

Выполните команды из корня репозитория в PowerShell. В комплект входит пример Sandbox. Для Vulkan нужен совместимый драйвер. Аппаратная трассировка включается отдельно на поддерживаемом оборудовании.

```powershell
python scripts/build_win64.py --lib "$env:DLM_HOME\lib"
.\build\Win64\ak_editor.exe --project .\projects\Sandbox --viewport vulkan
.\build\Win64\ak_player.exe --project .\projects\Sandbox --renderer vulkan-hybrid
```

В плеере **F10** переключает показатели профилировщика, **F11** останавливает обновление графика, **F3** экспортирует замер, **F12** скрывает панель. Для сравнения сборок используйте одну сцену, камеру, разрешение и настройки.

## English

AK Engine is a game engine by Anton Kryzhan with a visual editor and a standalone player. The core, editor and game loop are written in [DLM](https://github.com/AntonKryzhan/DLM). The Vulkan renderer lives alongside the asset pipeline, so you can trace a mesh from import to GPU submission.

**ASTER — The Last Light** follows a flight over the water, past the jetty and up to the lighthouse lantern. The in-engine recording shows procedural materials, foliage, shoreline foam, reflections, smoke and lighting in the same shot. Performance depends on hardware, resolution and quality settings.

| Area | Features |
| --- | --- |
| Editor | Hierarchy, inspector, Scene and Game views, terrain tools, TEXGEN materials and project playback |
| Renderer | PBR, indirect draws, visibility culling, geometry LOD, shadows and virtual textures |
| Lighting and camera | DDGI, AKARI, reflections, volumetric effects, exposure, TAA, bloom and depth of field |
| Runtime | Scene loading, animation, scripting, audio, timeline playback and standalone games |

### Development roadmap

[25 milestones](ENGINE_ROADMAP.md) · [R01–R03 verification](tasks/NEXT_PATCH.md) · [12 acceptance scenarios](tasks/ACCEPTANCE.md) · [EDITOR 8 audit](docs/roadmap/EDITOR_8.md)

The first milestones cover a reproducible DLM build, mandatory tests and a playable game built through Publish. R01–R19 target AKENGINE 1.0 for Windows x64. R20–R25 cover extensions, large worlds, 2D, multiplayer, additional platforms and workflow comparisons with Unity.

### SOUNDER · Underwater survey

[Windows x64 game](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/Sounder_Win64.zip) · [Project](projects/Sounder) · [Release check](tools/publishprobe/r03.py)

Extract all five files together and run `Sounder.exe`. Steer with **WASD**, press **F** at each relay in numerical order, then at the lock. Avoid red mines. Run `.\Sounder.exe --resume-slot 0` to continue at the last checkpoint. The editor kit includes `projects\Sounder\Edit.cmd` and the matching behaviour module.

### EDITOR 8 · Asset checks

In Project, choose **Check all**, then cycle **All states** to **Issues** or **Changed**. **Info** shows the preview, GUID, path and error details. After a build, the editor compares source files and import settings with the AKPAK index. Search by path or full GUID.

### FAULTLINE · Villa 07

[Download the Win64 game](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_Faultline_Win64.zip). Extract and run `projects/Faultline/Play.cmd`. Enter through the central doorway and take the stairs on the left. Try a burst through the glass, then hit two adjacent columns under one span with the RPG. Press T to slow the collapse and F5 to rebuild.

Use WASD to move, Shift to sprint, Space to jump and the mouse to look. Left click fires, right click aims. Press 1 or 2 or use the wheel to switch weapons. R reloads, F1 toggles the HUD, M toggles sound and Esc opens the pause menu.

To edit the villa, extract into the GAME6 engine root and run `Edit.cmd`. Save and restart `Play.cmd` to play your changes. The standalone `Faultline.exe` runs the game logic.

### GAME6 · Primitive fracture

Run `projects/FractureLab/Play.cmd` from the extracted Player package. Left-click to punch through concrete, wood and steel. Right-click to dent the steel plate. Install the editor and run `Edit.cmd` to tune the panels.

Set **Physics → Static** on a cube, sphere, cylinder or capsule with one fitted collider. Pick a **Weapon → Solid** profile and enable **Break → Enable fracture**. Click the fracture type to cycle patterns. **Axis** sets the grain direction. **Bodies / hit** limits colliding chips per impact. Zero keeps visual chips. On a projectile weapon, use **Flight → Spin and heat → Enable rotor**.

In **Play → Break**, **Solid %** reports how much of the selected part remains. A complete cut leaves the largest connected region in place and releases the others. Resting debris can move again after a blast or loss of support.

Run `python scripts/calibrate_fracture.py measurements.csv` to fit a single profile from coupon tests. Add `--editor ak_editor.exe --scene input.akscene --entity 2 --output fitted.akscene` to write a new scene. The script lists the CSV columns. The included profiles are gameplay estimates.

### GAME5 · Weapons and materials

Select an object and add a weapon in **Scene → Weapon**. Choose script control, **Primary** or **Secondary**. Weapons fire along local **+Z**. **Action 1** reloads a bound weapon. Open **Flight** to tune travel and tracers.

On a target with a physics body, open **Weapon → Solid** and click **Solid stop** to choose a profile. **Depth mm = 0** measures the path through the collider. Add **Health** to receive damage. **Matrix** compares 40 materials by thickness, angle, distance travelled (**Range m**) and surface wear (**Wear %**). It shows impact speed and the percentage of incoming energy retained. These controls affect only the comparison. In **Play**, select the weapon and open **Test** to see energy transfer and the last impact.

### GAME4 · Health and destruction

Select an object in **Scene → Health** and add health, armor or a breakable preset. In **Play**, test single-target or radial damage. The panel shows damage resisted, armor spent and health lost. For physical debris, create a separate **Dynamic** body template in **Pools** and select it under **Fragments**.

### GAME3 · Physics and contacts

Select an object and open **Scene → Physics**. Pick a body type and collider shape. **Layer** sets membership, **Collides** selects physical interactions and **Events** selects notifications independently for each side. In **Play**, choose a direction or radius and apply a test action. The panel reports closing speed and normal impulse for the last contact. **Copy DLM** copies the action for use in the object's script.

### GAME2 · Object pools

In **Scene → Pools**, select a standalone object, set capacity, initial count and lifetime in seconds, then click **Create pool** and **Play**. Spawn, pause, resume and release instances in the panel. Zero lifetime means manual release. Search Hierarchy for `t:Pool` to list templates.

### GAME1 · Scene queries

Select an object in **Scene** and open **Queries** beside **Scripts**. Choose raycast, sphere cast or overlap. Type or drag distances in metres. Teal marks a hit and red shows the normal. **Select** picks the result. **Bind target** assigns it to the active script and supports Undo. **Copy DLM** copies the query for a hook with the extra argument `world: &AkScriptWorld`.

### FPS12 · Scripted motion and trails

Press **F5** in the Windows editor. When the scene has active DLM components and no module is selected, choose an `.akdlm` file and confirm it for this session. Modules load native DLLs. Only select files you trust. Launchers can still use `--scripts`.

DDGI and AKARI track motion from DLM components. Trails use a separate range in the frame buffer, so firing a rocket can leave the scene meshes resident on the GPU.

### FPS11 · Infinite terrain in Scene and Game

Both tabs share the same nine terrain tiles, trees and grass. Select the terrain in **Scene** and open **Landscape → Tiles**. With **Infinite Scene + Game** enabled, click **Match Game camera** to see the terrain from the game camera. Moving around in Scene leaves the game camera in place.

During Play the tiles follow the game camera. In edit mode you can also place the player start on a neighbouring generated tile.

### FPS9–FPS10 · Shadows, ray tracing and autofocus

Raster shadows preserve material colors when virtual textures are active. Ray tracing reuses geometry and updates skinned vertices on the GPU. DDGI and AKARI reuse static surfaces as the camera and actors move.

In **Post FX → Lens** or **Optics**, click **AF Off** next to Focus. The camera samples depth at 25 points. FPS10 keeps tracking subjects beyond 14 m. Aperture moves from f/32 at 1 m to f/2 at 14 m, then gradually reaches f/4 at 40 m and stays there for longer shots. Click **AF On** to restore the manual values. Use FPS9 or later to open scenes saved with autofocus enabled.

### FPS2–FPS7 updates

- DDGI and AKARI reuse static surfaces and schedule local probe updates.
- Rigid imports can use additional mesh LODs. Sun shadows select geometry based on the resolution of each page.
- Distant built-in pines blend three of 81 views. Vulkan bakes the atlas into BC3 and BC5 blocks and caches it in `.akcache/oct`.
- Visibility runs in groups of 64 instances. Built-in foliage and static assets under `Vegetation` directories stream by distance.
- Dense built-in stands have experimental procedural ray intersections. Hardware ray tracing validation is pending.

### R01 build verification

Use Python 3.9+, Git and the [pinned DLM checkout](scripts/dlm_sdk.json). Build `dlm` using `.\tools\build_windows.ps1 -SkipTests` there. Set `DLM_HOME` to that checkout and put its `target/x86_64-pc-windows-gnu/release` and MinGW-w64 UCRT on PATH. The R01 commands above check dependencies and build both hosts and the test module. CMake exposes the same bundle as `ak_win64_bundle`. See the [Windows CI steps](.github/workflows/ak-win64.yml) for the offline rebuild and DLL loading checks.

### R02 test profiles

Use the [commands above](#проверки-r02) to build the QA bundle and run the quick, full or hardware profile. TEXGEN in the full profile accepts a software Vulkan implementation. Each invocation saves its own logs, images and report under `build/qa/<SHA>`. Missing required tests fail the run. A CPU Vulkan device leaves hardware acceptance open (exit 2).

### Build and run

Close the editor and player. Extract both GAME6 archives into the engine directory containing `ak_editor.exe` and the `Aster` folder. Replace the editor and both copies of the player. Keep the FPS8 launchers. ASTER requires an existing copy of the demo and its assets. Scene files and settings are preserved.

Run `Aster\Editor.cmd` to edit the island, or press **Ctrl+O** in the editor to open `Aster.akscene` or `Dawn.akscene`. The editor locates the asset directory through `project.akproject` and frames the island using the opening shot. Press **Ctrl+S** to save.

Run `Aster\Play-RTX.cmd` for the ray-traced flythrough. The player writes `Aster\User\AKPlayer-*.log` on launch and `Aster\User\Aster-RTX.json` on clean exit. An unhandled exception may also produce a local minidump containing process memory.

Use the PowerShell commands above from the repository root with DLM 0.154.0 and its standard library, Python 3 and MinGW-w64 UCRT x64 including windres and objdump. Put the tools on PATH and set DLM_HOME. Check the [three required standard library modules](tasks/NEXT_PATCH.md) in your SDK. The build downloads pinned, checksum-verified ufbx and stb_image sources. For offline builds, point AK_CODEC_DIR at those sources.

The commands open the included Sandbox project. Install a Vulkan driver for the GPU viewport. Hardware ray tracing is optional and requires a compatible device. In the player, use **F10** to change profiler views, **F11** to freeze the graph, **F3** to export a sample and **F12** to hide the panel. Keep camera, scene, resolution and quality fixed for comparisons.

### Исходники / Source map

[Core](engine/dlm/ak) · [Editor](editor/dlm/editor.dlm) · [Player](runtime/dlm/player.dlm) · [Shaders](assets/shaders) · [Build](scripts/build_win64.py) · [Tests](tools) · [Development notes](ENGINE_STATE.md)
