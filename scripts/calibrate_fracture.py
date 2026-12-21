"""Fit an AKENGINE fracture profile from instrumented, unsaturated near-ambient coupon tests.

CSV columns: profile, area_m2, absorbed_j, heat_j. Optional weight and split (fit/test).
Calorimetry: mass_kg, delta_k. Steady conduction: power_w, length_m, section_m2, drop_k.
Area is the projected damage area before clipping to the specimen edges. Absorbed energy
excludes projectile heating. Use a separate series for each material and orientation.
"""
import argparse
import csv
import json
import math
from pathlib import Path
import subprocess
import tempfile


def number(row, key, low=0., high=1.e15):
    value = float(row[key])
    if not math.isfinite(value) or not low <= value <= high:
        raise ValueError(f"invalid {key}")
    return value


def read_rows(path):
    rows = []
    with path.open(encoding="utf-8-sig", newline="") as stream:
        for line, row in enumerate(csv.DictReader(stream), 2):
            try:
                profile = int(row["profile"])
                split = (row.get("split") or "fit").strip().lower()
                if not 1 <= profile <= 40 or split not in ("fit", "test") or None in row:
                    raise ValueError("invalid profile, split or extra columns")
                total = number(row, "absorbed_j", 1.e-12)
                heat = number(row, "heat_j", 0., total)
                area = number(row, "area_m2", 1.e-14)
                weight = number(row, "weight", 1.e-12) if row.get("weight") else 1.
                data = dict(profile=profile, split=split, x=area*1000./0.9, y=total-heat,
                            heat=heat, total=total, w=weight)
                if row.get("mass_kg") or row.get("delta_k"):
                    data["capacity"] = number(row, "mass_kg", 1.e-12)*number(row, "delta_k", 1.e-8, 10.)
                if any(row.get(k) for k in ("power_w", "length_m", "section_m2", "drop_k")):
                    data["power"] = number(row, "power_w", 1.e-12)
                    data["gradient"] = (number(row, "section_m2", 1.e-12)*number(row, "drop_k", 1.e-12)
                                        / number(row, "length_m", 1.e-12))
                rows.append(data)
            except (ValueError, KeyError, TypeError) as exc:
                raise ValueError(f"{path} line {line} — {exc}") from exc
    if len({r["profile"] for r in rows}) != 1:
        raise ValueError("supply one material per CSV")
    return rows


def fit(rows):
    train = [r for r in rows if r["split"] == "fit"]
    test = [r for r in rows if r["split"] == "test"]
    if len(train) < 3:
        raise ValueError("need at least three training measurements")
    weight = math.fsum(r["w"] for r in train)
    x, y = (math.fsum(r["w"]*r[k] for r in train)/weight for k in ("x", "y"))
    xx = math.fsum(r["w"]*(r["x"]-x)**2 for r in train)
    if xx <= 1.e-12*weight*x*x:
        raise ValueError("insufficient variation in fracture area")
    slope = math.fsum(r["w"]*(r["x"]-x)*(r["y"]-y) for r in train)/xx
    threshold = y-slope*x
    if abs(threshold) < 1.e-12*y:
        threshold = 0.
    params = {"threshold": threshold, "toughness": slope}
    for key, u, v in (("heat", "total", "heat"), ("specific", "capacity", "heat"),
                      ("conductivity", "gradient", "power")):
        selected = [r for r in train if u in r]
        if selected:
            params[key] = (math.fsum(r["w"]*r[u]*r[v] for r in selected) /
                           math.fsum(r["w"]*r[u]**2 for r in selected))
    limits = dict(threshold=(0., 1.e8), toughness=(.001, 1.e5), heat=(0., 1.),
                  specific=(10., 1.e4), conductivity=(.001, 1.e3))
    for key, value in params.items():
        low, high = limits[key]
        if not low <= value <= high:
            raise ValueError(f"{key} outside the engine range, check units and samples")
    if params["heat"] >= 1.:
        raise ValueError("no measurable fracture work")

    def score(samples):
        if not samples:
            return None
        residuals = [r["total"]-(threshold+slope*r["x"])/(1.-params["heat"]) for r in samples]
        rms = math.sqrt(math.fsum(r["w"]*e*e for r, e in zip(samples, residuals)) /
                        math.fsum(r["w"] for r in samples))
        return dict(count=len(samples), rmse_j=rms, max_abs_j=max(map(abs, residuals)))

    return dict(profile=train[0]["profile"], fields=params, fit=score(train), test=score(test))


def apply(result, editor, scene, entity, output):
    if output.exists() or output.suffix.lower() != ".akscene":
        raise ValueError("choose an unused .akscene output path")
    rows = [s.split() for s in scene.read_text(encoding="utf-8-sig").splitlines()]
    matches = [r for r in rows if r[:2] == ["barrier", str(entity)]]
    if len(matches) != 1 or int(matches[0][3]) != result["profile"]:
        raise ValueError("select one collider with the measured material")
    if sum(r[:2] == ["collider", str(entity)] for r in rows) != 1:
        raise ValueError("choose a single-collider primitive")
    cmd = [editor.resolve(), scene.resolve(), "--headless", "--edit", f"select.id {entity}"]
    if not any(r[:2] == ["fracture", str(entity)] for r in rows):
        cmd += ["--edit", "barrier.break 1"]
    for field, value in result["fields"].items():
        cmd += ["--edit", f"barrier.{field} {value:.12f}"]
    with tempfile.TemporaryDirectory(dir=output.parent) as td:
        target = Path(td).resolve() / "fit.akscene"
        subprocess.run([*cmd, "--save", target], check=True, stdout=subprocess.DEVNULL)
        rows = [s.split() for s in target.read_text(encoding="utf-8-sig").splitlines()]
        fitted = [r for r in rows if r[:2] == ["fracture", str(entity)]]
        cols = dict(threshold=9, toughness=10, specific=13, conductivity=14, heat=16)
        if len(fitted) != 1 or not all(math.isclose(float(fitted[0][cols[k]]), v, rel_tol=2.e-6, abs_tol=1.e-10)
                                        for k, v in result["fields"].items()):
            raise ValueError("editor round-trip mismatch")
        with output.open("xb") as dest:
            dest.write(target.read_bytes())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    parser.add_argument("--editor", type=Path)
    parser.add_argument("--scene", type=Path)
    parser.add_argument("--entity", type=int)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        result = fit(read_rows(args.csv))
        opts = args.editor, args.scene, args.entity, args.output
        if any(v is not None for v in opts):
            if not all(opts):
                parser.error("--editor, --scene, --entity and --output are required together")
            apply(result, *opts)
        print(json.dumps(result, ensure_ascii=False, allow_nan=False, indent=2))
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
