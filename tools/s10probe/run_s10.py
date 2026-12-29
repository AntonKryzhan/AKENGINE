"""Run and collect the portable Windows S10 validation suite."""
import argparse
import csv
import datetime
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import zipfile

# The embedded CPython distribution intentionally excludes the script folder.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import s10

QUANTILES = ("p50", "p95", "p99")
TIMES = ("frameNs", "scenePreparationNs", "gpuNs", "gpuCullNs", "gpuWaitNs", "fenceWaitNs")
BYTES = ("uploadBytes", "readbackBytes", "packetSavedBytes")
FX = ("waveVisibility", "countedCalls", "countedSlots")


def identify(adapter, output):
    # PCI device and vendor IDs select the actual rendering GPU on multi-GPU machines.
    for row in csv.reader(output.splitlines(), skipinitialspace=True):
        if len(row) != 4:
            continue
        try:
            pci = int(row[0], 16)
        except ValueError:
            continue
        if (pci & 65535, pci >> 16) == (adapter["vkVendorId"], adapter["vkDeviceId"]):
            return {"name": row[1], "driver": row[2], "memoryMiB": row[3]}
    return {}


def nvidia_info(adapter):
    if os.name != "nt" or adapter["vkVendorId"] != 0x10DE:
        return {}
    locations = [Path(os.environ["SystemRoot"]) / "System32",
                 Path(os.environ["ProgramFiles"]) / "NVIDIA Corporation" / "NVSMI"]
    for folder in locations:
        exe = folder / "nvidia-smi.exe"
        if not exe.is_file():
            continue
        try:
            output = subprocess.check_output(
                [str(exe), "--query-gpu=pci.device_id,name,driver_version,memory.total",
                 "--format=csv,noheader,nounits"], stderr=subprocess.DEVNULL, timeout=10,
                encoding="utf-8", errors="replace")
            return identify(adapter, output)
        except (OSError, subprocess.SubprocessError):
            continue
    return {}


def write_csv(result, path):
    with path.open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.writer(f, delimiter=";")
        names = [f"{k}.{q}" for k in TIMES + BYTES for q in QUANTILES]
        writer.writerow(["view", "repeat", "mode", "selectedPaths", "width", "height", *names,
                         "trackedDeviceLocalPeakBytes", "vkPeakAllocatedBytes", "workerLanes",
                         *FX, *s10.COUNTERS, "imageSha256"])
        for view, data in result["views"].items():
            repeats = dict.fromkeys(result["modes"], 0)
            for run in data["runs"]:
                mode = run["mode"]
                repeats[mode] += 1
                samples = [run["warm"].get(k, {}).get(q, "") for k in TIMES + BYTES for q in QUANTILES]
                writer.writerow([view, repeats[mode], mode, ",".join(map(str, run["measuredPaths"] or [])),
                                 *run["resolution"], *samples, run["trackedDeviceLocalPeakBytes"],
                                 run["vkPeakAllocatedBytes"], run["workerLanes"],
                                 *(run["fx"].get(k, "") for k in FX),
                                 *(run["counters"][k] for k in s10.COUNTERS), run["imageSha256"]])


def summary(result):
    rows = [f"Прогрев {result['warmup']} кадров, замер {result['measuredFrames']} кадров, "
            f"повторов на режим {result['repeat']}. Финальное чтение кадра исключено из замера.",
            "CPU выполняет упаковку экземпляров. Видимость и рендеринг остаются на Vulkan.",
            "Время кадра в мс. Отрицательное изменение P50 относительно stock означает ускорение.",
            "Память в МиБ учитывает выделения движка в локальной памяти устройства."]
    names = {v: k for k, v in s10.PATHS.items()}
    for view, data in result["views"].items():
        w, h = data["runs"][0]["resolution"]
        rows += ["", f"{view}  {w}×{h}", "Режим           P50      P95      P99    Δ P50    Пик МиБ"]
        for mode, comp in data["comparison"].items():
            ms = [comp["medianFrameNs"][q] / 1e6 for q in QUANTILES]
            runs = [r for r in data["runs"] if r["mode"] == mode]
            peak = max(r["trackedDeviceLocalPeakBytes"] for r in runs) / 1048576
            change = 100 * (comp["frameP50Ratio"] - 1)
            rows.append(f"{mode:<10} {ms[0]:8.2f} {ms[1]:8.2f} {ms[2]:8.2f} {change:+7.2f}% {peak:9.1f}")
            if mode == "auto":
                rows.append("Выбор auto по повторам — " + ", ".join(
                    "/".join(names[k] for k in r["measuredPaths"]) for r in runs))
        if result["completeMatrix"] and result["measuredHardware"]:
            wins = [name for name, c in data["comparison"].items() if c["consistentWin"]]
            rows.append("Стабильный выигрыш без ухудшения P95 и P99 — " + (", ".join(wins) or "не подтверждён"))
    return rows


def archive(folder):
    # Include only our test outputs. Keep one copy of each distinct image for parity failures.
    target = folder.with_suffix(".zip")
    temp = folder.with_suffix(".tmp")
    seen = set()
    with zipfile.ZipFile(temp, "x", zipfile.ZIP_DEFLATED, compresslevel=3) as z:
        for pattern in ("*.txt", "*.json", "*/*.csv", "*/report.json", "*/*/*/log.txt",
                        "*/*/*/trace.json", "*/*/*/view.bmp"):
            for path in sorted(folder.glob(pattern)):
                if path.suffix == ".bmp":
                    key = s10.digest(path)
                    if key in seen:
                        continue
                    seen.add(key)
                z.write(path, path.relative_to(folder))
    with zipfile.ZipFile(temp) as z:
        if z.testzip() is not None:
            raise OSError("Ошибка проверки архива результатов")
    temp.replace(target)
    return target


def validate_device(adapter, info):
    s10.require(adapter["vkVendorId"] == 0x10DE and adapter["vkDeviceType"] == 2,
                "Для полной проверки выберите дискретную NVIDIA для обоих ak_player.exe в параметрах графики Windows.")
    if info:
        s10.require("RTX 4060" in info["name"].upper(), f"Ожидалась RTX 4060. Обнаружена {info['name']}.")


def run_pack(root, folder, smoke_only, game):
    notes = []
    status = 1
    with (folder / "progress.txt").open("w", encoding="utf-8-sig") as log:
        def note(message):
            print(message, flush=True)
            print(message, file=log, flush=True)

        binaries = [root / "ak_player.exe", root / "baseline/ak_player.exe"]
        try:
            for path in binaries:
                s10.require(path.is_file(), f"Файл не найден — {path}")
            adapter = None
            for smoke in ([True] if smoke_only else [True, False]):
                name = "Smoke" if smoke else "Full"
                params = ["--player", str(binaries[0]), "--baseline", str(binaries[1]), "--out", str(folder / name)]
                if not smoke:
                    for item in ("Assets", "project.aksettings", "Scenes/Alderwater.akscene",
                                 "Scenes/Field.akscene", "Scenes/Oak.akscene"):
                        s10.require((game / item).exists(), f"Нет данных Alderwater — {game / item}")
                args = s10.parse_args(params + (["--smoke"] if smoke else ["--game", str(game)]))
                total = (1 if smoke else len(args.views)) * args.repeat * (len(args.modes) + 1)
                n = 0
                start = time.monotonic()

                def progress(view, repeat, mode):
                    nonlocal n
                    eta = ""
                    if n:
                        seconds = round((time.monotonic() - start) / n * (total - n))
                        eta = f"  осталось примерно {seconds // 60}:{seconds % 60:02d}"
                    n += 1
                    note(f"[{name} {n}/{total}] {view}  {mode}  {repeat}/{args.repeat}{eta}")

                result = s10.run(args, progress=progress)
                write_csv(result, folder / name / "frames.csv")
                current = next(r["adapter"] for d in result["views"].values() for r in d["runs"]
                               if r["mode"] == "reference")
                if smoke:
                    adapter = current
                    info = nvidia_info(adapter)
                    (folder / "device.json").write_text(json.dumps({"vulkan": adapter, "nvidia": info},
                                                                   indent=2), encoding="utf-8")
                    label = (f"{info['name']}, драйвер {info['driver']}, {info['memoryMiB']} МиБ" if info else
                             f"Vulkan {adapter['vkVendorId']:04X}:{adapter['vkDeviceId']:04X}, модель не подтверждена")
                    notes.extend([label, "Smoke пройден. Для оценки скорости нужен полный прогон."])
                    note(label)
                    if not smoke_only:
                        validate_device(adapter, info)
                else:
                    s10.require(adapter == current, "Между проверками изменилось устройство Vulkan или драйвер.")
                    s10.require(result["completeMatrix"] and result["measuredHardware"], "Матрица измерений неполная.")
                    notes = [notes[0], "Изображения и счётчики совпали во всех режимах.", *summary(result)]
            status = 0
        except (ValueError, KeyError, TypeError, OSError, ImportError, subprocess.SubprocessError,
                KeyboardInterrupt) as error:
            notes.append(f"Тест прерван. {type(error).__name__} — {error}")
        for line in notes:
            note(line)
        (folder / "summary.txt").write_text("\n".join(notes) + "\n", encoding="utf-8-sig")
    print("Архив для проверки", archive(folder), flush=True)
    return status


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--smoke-only", action="store_true")
    parser.add_argument("--game", type=Path, help="Alternate cooked Alderwater folder")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    folder = root / "Results" / datetime.datetime.now().strftime("S10-%Y%m%d-%H%M%S-%f")
    try:
        folder.mkdir(parents=True)
        return run_pack(root, folder, args.smoke_only, args.game or root / "Alderwater")
    except OSError as error:
        print("Не удалось сохранить результаты. Проверьте права записи и свободное место.", error)
        return 1


if __name__ == "__main__":
    sys.exit(main())
