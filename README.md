# AK Engine

**DLM · Vulkan · Windows x64**  /  [Русский](#русский)  /  [English](#english)

**Windows x64 · FPS7**  [Редактор / Editor](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_FPS7_Editor_Win64.zip)  ·  [Плеер / Player](https://github.com/AntonKryzhan/AKENGINE/raw/refs/heads/main/downloads/AKENGINE_FPS7_Player_Win64.zip)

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

### Обновления FPS2–FPS7

- DDGI и AKARI повторно используют неподвижную геометрию. При локальном изменении освещения и геометрии движок проверяет, какие данные можно сохранить.
- Для жёстких импортированных мешей доступны дополнительные уровни детализации. Солнечные тени используют разрешение страницы карты теней при выборе геометрии.
- Встроенная сосна на дальней дистанции использует три ракурса из 81. Vulkan запекает атлас в блоки BC3 и BC5 и сохраняет его в `.akcache/oct`.
- Лес разбивается на группы по 64 экземпляра для проверки видимости. Встроенная растительность и статические модели из папок `Vegetation` подгружаются по расстоянию.
- Для плотных групп встроенной растительности добавлены экспериментальные процедурные пересечения лучей. Их работу на аппаратной трассировке ещё предстоит проверить.

### Быстрый старт

Готовые сборки для Windows x64 доступны по ссылкам над роликом. Распакуйте оба архива в одну папку. Для обновления установленной ASTER выберите папку движка, в которой уже лежат `ak_editor.exe` и каталог `Aster`. Обновятся обе копии плеера. Проект ASTER и его ресурсы в обновление не входят.

Для пролёта в установленной ASTER запустите `Aster\Play-FPS7.cmd`. Профилировщик запускается через `Aster\Profile-FPS7.cmd` и записывает замер в `Aster\User\Aster-FPS7.json`. Оба сценария задают допуск LOD в 2 пикселя для текущего запуска.

Для сборки нужны DLM 0.152.1 с библиотекой языка, Python 3, MinGW-w64 UCRT x64 с windres и objdump. Добавьте инструменты в PATH и задайте DLM_HOME. При первой сборке скрипт получает ufbx и stb_image с проверкой контрольных сумм. Для автономной сборки задайте AK_CODEC_DIR с исходниками этих библиотек.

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

### FPS2–FPS7 updates

- DDGI and AKARI reuse static surfaces and schedule local probe updates.
- Rigid imports can use additional mesh LODs. Sun shadows select geometry based on the resolution of each page.
- Distant built-in pines blend three of 81 views. Vulkan bakes the atlas into BC3 and BC5 blocks and caches it in `.akcache/oct`.
- Visibility runs in groups of 64 instances. Built-in foliage and static assets under `Vegetation` directories stream by distance.
- Dense built-in stands have experimental procedural ray intersections. Hardware ray tracing validation is pending.

### Build and run

Download the two Windows x64 archives above the video and extract them to the same directory. For an existing ASTER installation, use the folder containing `ak_editor.exe` and the `Aster` directory. The update replaces both player copies. ASTER project assets are distributed separately.

Use `Aster\Play-FPS7.cmd` to run the installed demo or `Aster\Profile-FPS7.cmd` to record `Aster\User\Aster-FPS7.json`. Both launchers use a two-pixel LOD error budget for the current run.

Use the PowerShell commands above from the repository root with DLM 0.152.1 and its standard library, Python 3 and MinGW-w64 UCRT x64 including windres and objdump. Put the tools on PATH and set DLM_HOME. The build downloads pinned, checksum-verified ufbx and stb_image sources. For offline builds, point AK_CODEC_DIR at those sources.

The commands open the included Sandbox project. Install a Vulkan driver for the GPU viewport. Hardware ray tracing is optional and requires a compatible device. In the player, use **F10** to change profiler views, **F11** to freeze the graph, **F3** to export a sample and **F12** to hide the panel. Keep camera, scene, resolution and quality fixed for comparisons.

### Исходники / Source map

[Core](engine/dlm/ak) · [Editor](editor/dlm/editor.dlm) · [Player](runtime/dlm/player.dlm) · [Shaders](assets/shaders) · [Build](scripts/build_win64.py) · [Tests](tools) · [Development notes](ENGINE_STATE.md)
