#!/usr/bin/env python3
"""acestep_gen.py SPEC.json OUT_DIR — ACE-Step 1.5 batch generation wrapper.

Interface contract (skill adapters/local-music.md):
  SPEC keys: caption, duration, bpm, keyscale, timesignature, seeds[], thinking,
             steps, shift, offload, dit, lm (optional: lm_backend, quantization)
  fixed:     lyrics="[Instrumental]", instrumental=True, guidance_scale=1.0, WAV
  outputs:   OUT_DIR/seed<N>.wav per requested seed (skipped when already present)
             OUT_DIR/generation.json with spec, hashes and wall-clock seconds
  env:       ACE_MAX_NEW caps the number of NEW generations in one run

Use a fresh OUT_DIR whenever the caption changes, otherwise existing seed
outputs are reused.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import traceback
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]  # <install>/ace-step
CHECKPOINTS = Path(os.environ.get("ACESTEP_CHECKPOINTS_DIR", str(ROOT / "checkpoints")))
sys.path.insert(0, str(ROOT))
os.environ.setdefault("ACESTEP_CHECKPOINTS_DIR", str(CHECKPOINTS))
os.environ.setdefault("ACESTEP_PROJECT_ROOT", str(ROOT))
for _k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
    os.environ.pop(_k, None)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def as_list(value):
    if value is None:
        return []
    if isinstance(value, (list, tuple)):
        return list(value)
    return [value]


def main() -> int:
    ap = argparse.ArgumentParser(description="ACE-Step 1.5 SPEC.json -> OUT_DIR generator")
    ap.add_argument("spec", help="JSON file with the generation spec")
    ap.add_argument("out_dir", help="output directory for seedN.wav + generation.json")
    args = ap.parse_args()

    spec_path = Path(args.spec).resolve()
    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    spec = json.loads(spec_path.read_text(encoding="utf-8-sig"))
    spec_raw = spec_path.read_bytes()

    seeds = as_list(spec.get("seeds")) or [-1]
    dit_name = spec.get("dit") or "acestep-v15-turbo"
    lm_name = spec.get("lm") or "acestep-5Hz-lm-1.7B"
    lm_backend = spec.get("lm_backend") or "pt"
    offload = bool(spec.get("offload", False))
    want_thinking = bool(spec.get("thinking", True))
    steps = int(spec.get("steps", 8) or 8)
    shift = float(spec.get("shift", 3.0) or 1.0)
    duration = float(spec.get("duration", 32) or -1.0)
    bpm = spec.get("bpm")
    keyscale = spec.get("keyscale") or ""
    timesignature = str(spec.get("timesignature") or "4")
    caption = spec.get("caption") or ""
    max_new = os.environ.get("ACE_MAX_NEW")
    max_new = int(max_new) if max_new and max_new.strip().isdigit() else None

    record = {
        "spec_file": str(spec_path),
        "spec": spec,
        "spec_sha256": hashlib.sha256(spec_raw).hexdigest(),
        "out_dir": str(out_dir),
        "started_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "checkpoints_dir": str(CHECKPOINTS),
        "params": {
            "dit": dit_name,
            "lm": lm_name if want_thinking else None,
            "lm_backend": lm_backend,
            "steps": steps,
            "shift": shift,
            "duration": duration,
            "offload": offload,
            "guidance_scale": 1.0,
            "lyrics": "[Instrumental]",
        },
        "thinking_requested": want_thinking,
        "thinking_used": False,
        "outputs": [],
        "errors": [],
    }

    from loguru import logger
    from acestep.handler import AceStepHandler
    from acestep.inference import GenerationConfig, GenerationParams, generate_music

    t_init = time.time()
    dit = AceStepHandler()
    status, ok = dit.initialize_service(
        project_root=str(ROOT),
        config_path=dit_name,
        device="auto",
        offload_to_cpu=offload,
        offload_dit_to_cpu=offload,
        quantization=spec.get("quantization") or None,
        prefer_source=spec.get("download_source") or "modelscope",
    )
    record["dit_init"] = {"ok": bool(ok), "status": str(status), "seconds": round(time.time() - t_init, 2)}
    logger.info(f"[acestep_gen] DiT init ok={ok} in {time.time() - t_init:.1f}s: {status}")
    if not ok:
        record["errors"].append({"stage": "dit_init", "message": str(status)})
        write_record(out_dir, record)
        return 2

    llm = None
    if want_thinking:
        try:
            from acestep.llm_inference import LLMHandler

            t_lm = time.time()
            llm = LLMHandler()
            lm_status, lm_ok = llm.initialize(
                checkpoint_dir=str(CHECKPOINTS),
                lm_model_path=lm_name,
                backend=lm_backend,
                device="auto",
                offload_to_cpu=offload,
            )
            record["lm_init"] = {"ok": bool(lm_ok), "status": str(lm_status), "seconds": round(time.time() - t_lm, 2)}
            logger.info(f"[acestep_gen] LM init ok={lm_ok} in {time.time() - t_lm:.1f}s: {lm_status}")
            if not lm_ok:
                llm = None
                record["errors"].append({"stage": "lm_init", "message": str(lm_status)})
        except Exception as exc:  # LM failure must degrade, not abort
            llm = None
            record["errors"].append({"stage": "lm_init", "message": repr(exc)})
            logger.warning(f"[acestep_gen] LM init failed, degrading to DiT-only: {exc!r}")
    record["thinking_used"] = bool(llm is not None)

    new_count = 0
    for idx, seed in enumerate(seeds):
        seed = int(seed)
        target = out_dir / f"seed{seed}.wav"
        entry = {"seed": seed, "file": target.name}
        if target.exists() and target.stat().st_size > 44:
            entry.update({"ok": True, "skipped": "existing", "sha256": sha256_file(target)})
            record["outputs"].append(entry)
            logger.info(f"[acestep_gen] seed {seed}: reuse existing {target.name}")
            continue
        if max_new is not None and new_count >= max_new:
            entry.update({"ok": False, "skipped": "ACE_MAX_NEW"})
            record["outputs"].append(entry)
            logger.warning(f"[acestep_gen] seed {seed}: skipped, ACE_MAX_NEW={max_new} reached")
            continue

        params = GenerationParams(
            task_type="text2music",
            caption=caption,
            lyrics="[Instrumental]",
            instrumental=True,
            bpm=int(bpm) if bpm not in (None, "") else None,
            keyscale=keyscale,
            timesignature=timesignature,
            duration=duration,
            inference_steps=steps,
            guidance_scale=1.0,
            shift=shift,
            seed=seed,
            thinking=llm is not None,
        )
        config = GenerationConfig(batch_size=1, audio_format="wav")
        t0 = time.time()
        new_count += 1
        before = {p for p in out_dir.glob("*.wav")}
        try:
            result = generate_music(dit, llm, params=params, config=config, save_dir=str(out_dir))
            elapsed = time.time() - t0
            if not getattr(result, "success", False):
                entry.update({"ok": False, "error": str(getattr(result, "status_message", "unknown")), "seconds": round(elapsed, 2)})
                record["outputs"].append(entry)
                logger.error(f"[acestep_gen] seed {seed} failed: {getattr(result, 'status_message', '')}")
                continue
            produced = None
            for audio in getattr(result, "audios", []) or []:
                path = audio.get("path") if isinstance(audio, dict) else None
                if path and Path(path).exists():
                    produced = Path(path)
                    break
            if produced is None:
                created = [p for p in out_dir.glob("*.wav") if p not in before and p != target]
                produced = max(created, key=lambda p: p.stat().st_mtime) if created else None
            if produced is not None and produced != target:
                if target.exists():
                    target.unlink()
                produced.replace(target)
            if not target.exists():
                entry.update({"ok": False, "error": "no wav produced", "seconds": round(elapsed, 2)})
                record["outputs"].append(entry)
                continue
            entry.update({
                "ok": True,
                "seconds": round(elapsed, 2),
                "sha256": sha256_file(target),
                "bytes": target.stat().st_size,
            })
            logger.info(f"[acestep_gen] seed {seed}: ok in {elapsed:.1f}s -> {target.name}")
        except Exception as exc:
            elapsed = time.time() - t0
            entry.update({"ok": False, "error": repr(exc), "seconds": round(elapsed, 2)})
            record["errors"].append({"stage": "generate", "seed": seed, "trace": traceback.format_exc()})
            logger.error(f"[acestep_gen] seed {seed} crashed: {exc!r}")
        record["outputs"].append(entry)

    record["finished_at"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
    write_record(out_dir, record)
    ok_all = all(o.get("ok") for o in record["outputs"]) if record["outputs"] else False
    return 0 if ok_all else 1


def write_record(out_dir: Path, record: dict) -> None:
    path = out_dir / "generation.json"
    path.write_text(json.dumps(record, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"generation_json": str(path), "outputs": record["outputs"]}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    sys.exit(main())
