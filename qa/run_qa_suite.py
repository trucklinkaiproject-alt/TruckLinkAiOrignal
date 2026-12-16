"""
Master Automated QA & Thesis Report Orchestrator for TruckLink AI.
Executes Flutter analyze + full Flutter suite, Admin Panel lint/build/unit QA,
Python ML/FastAPI full pytest suite, and live Firebase Firestore Emulator + E2E QA,
then generates all 11 thesis-ready reports under `testing_reports/`.
"""

from __future__ import annotations

import glob
import json
import os
import platform
import re
import socket
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from qa.report_generator import CATALOG_35, generate_all_reports


def _pick_free_port(preferred: int = 8080) -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        try:
            s.bind(("127.0.0.1", preferred))
            return preferred
        except OSError:
            s.bind(("127.0.0.1", 0))
            return s.getsockname()[1]


def _probe_version(cmd: list[str], cwd: Path | None = None) -> str:
    try:
        res = subprocess.run(
            cmd,
            cwd=str(cwd or REPO_ROOT),
            capture_output=True,
            text=True,
            timeout=20,
            shell=(os.name == "nt"),
        )
        out = (res.stdout or res.stderr or "").strip()
        first = out.splitlines()[0] if out else "N/A"
        return first[:140]
    except Exception as exc:
        return f"Unavailable ({exc})"


def _find_java_exe() -> str:
    candidates = [
        Path(os.environ.get("JAVA_HOME", "")) / "bin" / "java.exe",
        Path(r"C:\Program Files\Android\Android Studio\jbr\bin\java.exe"),
        Path(r"C:\Program Files\Java\jdk-21\bin\java.exe"),
    ]
    for c in candidates:
        if c.is_file():
            return str(c)
    return "java"


def _find_firestore_emulator_jar() -> Path | None:
    cache_dir = Path.home() / ".cache" / "firebase" / "emulators"
    jars = sorted(cache_dir.glob("cloud-firestore-emulator-v*.jar"))
    if not jars:
        return None
    # Prefer v1.22+ if cached, otherwise latest cached jar (e.g., v1.19.8)
    return jars[-1]


def _run_logged(
    cmd: list[str] | str,
    *,
    cwd: Path,
    env: dict[str, str],
    log_fh,
    label: str,
    shell: bool = False,
) -> tuple[int, str]:
    header = f"\n==================== {label} ====================\nCMD: {cmd}\nCWD: {cwd}\n"
    print(header, flush=True)
    log_fh.write(header)
    t0 = time.perf_counter()
    proc = subprocess.run(
        cmd,
        cwd=str(cwd),
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        shell=shell,
    )
    elapsed = time.perf_counter() - t0
    combined = (proc.stdout or "") + ("\n" + proc.stderr if proc.stderr else "")
    log_fh.write(combined + f"\n[EXIT CODE: {proc.returncode} | ELAPSED: {elapsed:.2f}s]\n")
    log_fh.flush()
    print(f"[{label}] exit={proc.returncode} elapsed={elapsed:.1f}s", flush=True)
    return proc.returncode, combined


def _parse_flutter_json_report(json_path: Path) -> tuple[dict[str, dict[str, Any]], dict[str, int]]:
    tc_results: dict[str, dict[str, Any]] = {}
    totals = {"passed": 0, "failed": 0, "skipped": 0}
    if not json_path.exists():
        return tc_results, totals

    test_names: dict[int, str] = {}
    start_times: dict[int, int] = {}
    tc_re = re.compile(r"\b(TC-(?:USR|BRK|DRV)-\d+)\s*:")

    with json_path.open("r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                continue
            etype = ev.get("type")
            if etype == "testStart":
                t = ev.get("test", {})
                tid = t.get("id")
                if isinstance(tid, int):
                    test_names[tid] = t.get("name", "")
                    start_times[tid] = ev.get("time", 0)
            elif etype == "testDone":
                if ev.get("hidden"):
                    continue
                tid = ev.get("testID")
                name = test_names.get(tid, "")
                if "loading " in name:
                    continue
                result = ev.get("result")
                skipped = bool(ev.get("skipped"))
                dur = max(0, (ev.get("time", 0) or 0) - (start_times.get(tid, 0) or 0))
                if skipped:
                    totals["skipped"] += 1
                    status = "BLOCKED"
                elif result == "success":
                    totals["passed"] += 1
                    status = "PASSED"
                else:
                    totals["failed"] += 1
                    status = "FAILED"

                matches = tc_re.findall(name)
                if matches:
                    tc_id = matches[-1]
                    tc_results[tc_id] = {
                        "status": status,
                        "duration_ms": float(dur),
                        "actual": f"Observed Flutter test `{status}` in {dur} ms (`{name}`).",
                    }
    return tc_results, totals


def _parse_tap_admin(output: str) -> dict[str, dict[str, Any]]:
    results: dict[str, dict[str, Any]] = {}
    # Match TAP lines: ok 1 - TC-ADM-01: ... OR not ok 1 - TC-ADM-01: ...
    lines = output.splitlines()
    for idx, line in enumerate(lines):
        m = re.match(r"^(ok|not ok)\s+\d+\s+-\s+(TC-ADM-\d+):\s*(.+)$", line.strip())
        if not m:
            continue
        ok_flag, tc_id, desc = m.groups()
        dur_ms = None
        for lookahead in lines[idx + 1 : idx + 8]:
            dm = re.search(r"duration_ms:\s*([0-9.]+)", lookahead)
            if dm:
                dur_ms = float(dm.group(1))
                break
        status = "PASSED" if ok_flag == "ok" else "FAILED"
        results[tc_id] = {
            "status": status,
            "duration_ms": dur_ms,
            "actual": f"Observed Node test `{status}`"
            + (f" in {dur_ms:.1f} ms" if dur_ms is not None else "")
            + f" ({desc.strip()}).",
        }
    return results


def _parse_pytest_junit(xml_path: Path) -> tuple[dict[str, dict[str, Any]], dict[str, int]]:
    tc_results: dict[str, dict[str, Any]] = {}
    totals = {"passed": 0, "failed": 0, "skipped": 0}
    if not xml_path.exists():
        return tc_results, totals
    tree = ET.parse(xml_path)
    root = tree.getroot()
    tc_re = re.compile(r"test_(tc_(?:ai|fb|e2e)_\d+)", re.IGNORECASE)
    for case in root.iter("testcase"):
        name = case.attrib.get("name", "")
        dur_ms = float(case.attrib.get("time", "0") or "0") * 1000.0
        has_fail = case.find("failure") is not None or case.find("error") is not None
        has_skip = case.find("skipped") is not None
        if has_skip:
            totals["skipped"] += 1
            status = "BLOCKED"
        elif has_fail:
            totals["failed"] += 1
            status = "FAILED"
        else:
            totals["passed"] += 1
            status = "PASSED"

        m = tc_re.search(name)
        if m:
            tc_id = m.group(1).upper().replace("_", "-")
            tc_results[tc_id] = {
                "status": status,
                "duration_ms": dur_ms,
                "actual": f"Observed pytest `{status}` in {dur_ms:.1f} ms (`{name}`).",
            }
    return tc_results, totals


def main() -> int:
    run_ts = datetime.now(timezone.utc).isoformat()
    reports_dir = REPO_ROOT / "testing_reports"
    reports_dir.mkdir(parents=True, exist_ok=True)
    log_path = reports_dir / "qa_execution.log"

    java_exe = _find_java_exe()
    emulator_jar = _find_firestore_emulator_jar()

    base_env = dict(os.environ)
    base_env["PYTHONIOENCODING"] = "utf-8"
    base_env["LOKY_MAX_CPU_COUNT"] = "4"
    base_env["PYTHONPATH"] = str(REPO_ROOT)

    env_info = {
        "Operating System": f"{platform.system()} {platform.release()} ({platform.version()})",
        "Python": _probe_version([sys.executable, "--version"]),
        "Flutter SDK": _probe_version(["flutter", "--version"]),
        "Node.js": _probe_version(["node", "--version"]),
        "npm": _probe_version(["npm", "--version"]),
        "Java Runtime (Emulator)": _probe_version([java_exe, "-version"]),
        "Firestore Emulator JAR": str(emulator_jar) if emulator_jar else "MISSING",
        "Firestore Project ID": "trucklink-ai-orignal",
        "Firestore Rules Path": str(REPO_ROOT / "TruckLinkAiOrignal" / "firestore.rules"),
    }

    live_results: dict[str, dict[str, Any]] = {}
    suite_summaries: dict[str, dict[str, Any]] = {}
    all_ok = True

    with (
        tempfile.TemporaryDirectory(prefix="trucklink_qa_") as tmp_dir,
        log_path.open("w", encoding="utf-8") as log_fh,
    ):
        tmp_path = Path(tmp_dir)
        log_fh.write(f"TRUCKLINK AI QA EXECUTION LOG — {run_ts}\n")

        # 1. Flutter Analyze
        rc_an, out_an = _run_logged(
            ["flutter", "analyze", "--no-pub"],
            cwd=REPO_ROOT / "TruckLinkAiOrignal",
            env=base_env,
            log_fh=log_fh,
            label="FLUTTER ANALYZE",
            shell=(os.name == "nt"),
        )
        suite_summaries["flutter_analyze"] = {
            "status": "PASSED" if rc_an == 0 else "FAILED",
            "summary": "No issues found (0 errors/warnings/info)" if rc_an == 0 else f"Failed (exit {rc_an})",
        }
        if rc_an != 0:
            all_ok = False

        # 2. Full Flutter Test Suite (includes all 20 Flutter QA cases + all existing tests)
        flutter_json = tmp_path / "flutter_results.json"
        rc_fl, _ = _run_logged(
            ["flutter", "test", "--no-pub", f"--file-reporter=json:{flutter_json}"],
            cwd=REPO_ROOT / "TruckLinkAiOrignal",
            env=base_env,
            log_fh=log_fh,
            label="FLUTTER FULL TEST SUITE",
            shell=(os.name == "nt"),
        )
        fl_tc, fl_totals = _parse_flutter_json_report(flutter_json)
        live_results.update(fl_tc)
        fl_ok = rc_fl == 0 and fl_totals["failed"] == 0 and fl_totals["passed"] > 0
        suite_summaries["flutter_full"] = {
            "status": "PASSED" if fl_ok else "FAILED",
            "summary": f"{fl_totals['passed']} passed, {fl_totals['failed']} failed, {fl_totals['skipped']} skipped",
        }
        if not fl_ok:
            all_ok = False

        # 3. Admin Panel QA + Lint + Vite Build
        rc_adm, out_adm = _run_logged(
            ["node", "--test", "tests/admin_qa.test.mjs"],
            cwd=REPO_ROOT / "admin_panel",
            env=base_env,
            log_fh=log_fh,
            label="ADMIN PANEL QA + LINT + BUILD",
            shell=False,
        )
        adm_tc = _parse_tap_admin(out_adm)
        live_results.update(adm_tc)
        adm_ok = rc_adm == 0 and len(adm_tc) == 4 and all(v["status"] == "PASSED" for v in adm_tc.values())
        suite_summaries["admin_build"] = {
            "status": "PASSED" if adm_ok else "FAILED",
            "summary": f"4/4 Admin QA passed (driverStatus.ts + oxlint + tsc -b + vite build)" if adm_ok else f"Failed (exit {rc_adm})",
        }
        if not adm_ok:
            all_ok = False

        # 4. Full Python ML & FastAPI Pytest Suite
        ml_xml = tmp_path / "ml_pytest.xml"
        rc_ml, _ = _run_logged(
            [sys.executable, "-m", "pytest", "tests", "-v", f"--junitxml={ml_xml}"],
            cwd=REPO_ROOT / "ml",
            env=base_env,
            log_fh=log_fh,
            label="PYTHON ML & FASTAPI FULL SUITE",
            shell=False,
        )
        ml_tc, ml_totals = _parse_pytest_junit(ml_xml)
        live_results.update(ml_tc)
        ml_ok = rc_ml == 0 and ml_totals["failed"] == 0 and ml_totals["passed"] > 0
        suite_summaries["python_ml_full"] = {
            "status": "PASSED" if ml_ok else "FAILED",
            "summary": f"{ml_totals['passed']} passed, {ml_totals['failed']} failed, {ml_totals['skipped']} skipped",
        }
        if not ml_ok:
            all_ok = False

        # 5. Live Firebase Firestore Emulator + E2E Integration
        fb_xml = tmp_path / "fb_e2e_pytest.xml"
        if emulator_jar is None:
            all_ok = False
            suite_summaries["firebase_e2e"] = {
                "status": "BLOCKED",
                "summary": "Firestore Emulator JAR missing from ~/.cache/firebase/emulators",
            }
        else:
            emu_port = _pick_free_port(8080)
            emu_log = tmp_path / "firestore_emulator.log"
            rules_path = REPO_ROOT / "TruckLinkAiOrignal" / "firestore.rules"
            with emu_log.open("w", encoding="utf-8") as emu_fh:
                emu_proc = subprocess.Popen(
                    [
                        java_exe,
                        "-jar",
                        str(emulator_jar),
                        "--host",
                        "127.0.0.1",
                        "--port",
                        str(emu_port),
                        "--project_id",
                        "trucklink-ai-orignal",
                        "--rules",
                        str(rules_path),
                    ],
                    stdout=emu_fh,
                    stderr=subprocess.STDOUT,
                )
                try:
                    ready = False
                    for _ in range(80):
                        try:
                            with socket.create_connection(("127.0.0.1", emu_port), timeout=0.5):
                                ready = True
                                break
                        except OSError:
                            time.sleep(0.5)
                    if not ready:
                        all_ok = False
                        suite_summaries["firebase_e2e"] = {
                            "status": "FAILED",
                            "summary": "Firestore Emulator failed to bind port within timeout",
                        }
                    else:
                        time.sleep(0.5)
                        emu_env = dict(
                            base_env,
                            FIRESTORE_EMULATOR_HOST=f"127.0.0.1:{emu_port}",
                            FIREBASE_PROJECT_ID="trucklink-ai-orignal",
                        )
                        rc_fb, _ = _run_logged(
                            [
                                sys.executable,
                                "-m",
                                "pytest",
                                "qa/test_firebase_emulator.py",
                                "qa/test_e2e_workflow.py",
                                "-v",
                                f"--junitxml={fb_xml}",
                            ],
                            cwd=REPO_ROOT,
                            env=emu_env,
                            log_fh=log_fh,
                            label="FIRESTORE EMULATOR + E2E SUITE",
                            shell=False,
                        )
                        fb_tc, fb_totals = _parse_pytest_junit(fb_xml)
                        live_results.update(fb_tc)
                        fb_ok = rc_fb == 0 and fb_totals["failed"] == 0 and fb_totals["passed"] == 8
                        suite_summaries["firebase_e2e"] = {
                            "status": "PASSED" if fb_ok else "FAILED",
                            "summary": f"{fb_totals['passed']} passed, {fb_totals['failed']} failed, {fb_totals['skipped']} skipped (Emulator 127.0.0.1:{emu_port})",
                        }
                        if not fb_ok:
                            all_ok = False
                finally:
                    emu_proc.terminate()
                    try:
                        emu_proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        emu_proc.kill()
                    if emu_log.exists():
                        log_fh.write("\n--- Firestore Emulator Output ---\n")
                        log_fh.write(emu_log.read_text(encoding="utf-8", errors="replace"))

    counts = generate_all_reports(
        repo_root=REPO_ROOT,
        reports_dir=reports_dir,
        live_results=live_results,
        suite_summaries=suite_summaries,
        env_info=env_info,
        run_timestamp_utc=run_ts,
    )

    overall_str = "PASS" if (all_ok and counts["overall_ok"] == 1) else "FAIL"
    print("")
    print("==================================================")
    print("TRUCKLINK AI \u2014 FULL AUTOMATED QA SUMMARY")
    print("==================================================")
    print(f"TOTAL TEST CASES: {counts['total']}")
    print(f"PASSED: {counts['passed']}")
    print(f"FAILED: {counts['failed']}")
    print(f"BLOCKED: {counts['blocked']}")
    print(f"OVERALL STATUS: {overall_str}")
    print("Testing Reports: testing_reports/")
    print("==================================================")

    return 0 if overall_str == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
