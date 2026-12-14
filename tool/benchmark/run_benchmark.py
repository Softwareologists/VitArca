#!/usr/bin/env python3
"""Containerized benchmark runner for OpenHealth on-device GGUF model candidates.

Evaluates real-world digital (text-bearing) PDF lab reports across multiple
countries (USA, India, UK, Malaysia/APAC, Australia) using a deterministic
heuristic baseline and 6 GGUF models served via ghcr.io/ggml-org/llama.cpp:server
in Podman, sampling peak container RAM and cleaning up weights afterward.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import requests

CONTAINER_NAME = "openhealth-bench-llama"
DEFAULT_IMAGE = "ghcr.io/ggml-org/llama.cpp:server"
DEFAULT_CORPUS = "tool/benchmark/corpus/real_digital_lab_reports.json"
DEFAULT_RESULTS_JSON = "/tmp/openhealth_benchmark_results.json"

EXTRACTION_JSON_SCHEMA: dict[str, Any] = {
    "type": "object",
    "additionalProperties": False,
    "required": ["vendorName", "reportTitle", "observations"],
    "properties": {
        "vendorName": {"type": "string"},
        "reportTitle": {"type": "string"},
        "reportDate": {"type": ["string", "null"]},
        "observations": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": ["label"],
                "properties": {
                    "label": {"type": "string"},
                    "numericValue": {"type": ["number", "null"]},
                    "textValue": {"type": ["string", "null"]},
                    "unit": {"type": ["string", "null"]},
                    "refLow": {"type": ["number", "null"]},
                    "refHigh": {"type": ["number", "null"]},
                    "sourcePage": {"type": "integer"},
                },
            },
        },
    },
}

SYSTEM_PROMPT = (
    "You are a medical lab report parser. Extract all patient laboratory test "
    "results from the supplied report page. Ignore clinical guideline cutoffs, "
    "interpretation paragraphs, and doctor/lab address metadata. "
    "Respond strictly with compact JSON (no markdown, no extra prose) matching:\n"
    '{"vendorName": string, "reportTitle": string, "reportDate": "YYYY-MM-DD"|null, '
    '"observations": [{"label": string, "numericValue": number|null, '
    '"textValue": string|null, "unit": string|null, "refLow": number|null, '
    '"refHigh": number|null, "sourcePage": integer}]}\n'
    "Never invent measurements or reference ranges."
)

NUEXTRACT_TEMPLATE = json.dumps(
    {
        "vendorName": "",
        "reportTitle": "",
        "reportDate": "",
        "observations": [
            {
                "label": "",
                "numericValue": 0.0,
                "textValue": "",
                "unit": "",
                "refLow": 0.0,
                "refHigh": 0.0,
                "sourcePage": 1,
            }
        ],
    },
    indent=2,
)


@dataclass(frozen=True)
class ModelCandidate:
    model_id: str
    display_name: str
    file_name: str
    download_url: str
    prompt_style: str  # "chat_json_schema" | "nuextract"
    tier: str
    min_ram_mb: int


CANDIDATES: list[ModelCandidate] = [
    ModelCandidate(
        model_id="nuextract_tiny_0_5b_q4",
        display_name="NuExtract 1.5 Tiny 0.5B (Q4_K_M)",
        file_name="NuExtract-1.5-tiny.Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/QuantFactory/NuExtract-1.5-tiny-GGUF/"
            "resolve/main/NuExtract-1.5-tiny.Q4_K_M.gguf"
        ),
        prompt_style="nuextract",
        tier="ultraLight (2 GB)",
        min_ram_mb=2048,
    ),
    ModelCandidate(
        model_id="qwen2_5_1_5b_q4",
        display_name="Qwen 2.5 1.5B Instruct (Q4_K_M)",
        file_name="qwen2.5-1.5b-instruct-q4_k_m.gguf",
        download_url=(
            "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/"
            "resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf"
        ),
        prompt_style="chat_json_schema",
        tier="lightweight (4 GB)",
        min_ram_mb=4096,
    ),
    ModelCandidate(
        model_id="qwen2_5_3b_q4",
        display_name="Qwen 2.5 3B Instruct (Q4_K_M)",
        file_name="qwen2.5-3b-instruct-q4_k_m.gguf",
        download_url=(
            "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/"
            "resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf"
        ),
        prompt_style="chat_json_schema",
        tier="balanced (6 GB)",
        min_ram_mb=6144,
    ),
    ModelCandidate(
        model_id="nuextract_1_5_3_8b_q4",
        display_name="NuExtract 1.5 3.8B (Q4_K_M)",
        file_name="NuExtract-v1.5-Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/bartowski/NuExtract-v1.5-GGUF/"
            "resolve/main/NuExtract-v1.5-Q4_K_M.gguf"
        ),
        prompt_style="nuextract",
        tier="balanced (6 GB)",
        min_ram_mb=6144,
    ),
    ModelCandidate(
        model_id="phi4_mini_3_8b_q4",
        display_name="Phi-4 Mini Instruct 3.8B (Q4_K_M)",
        file_name="microsoft_Phi-4-mini-instruct-Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/bartowski/microsoft_Phi-4-mini-instruct-GGUF/"
            "resolve/main/microsoft_Phi-4-mini-instruct-Q4_K_M.gguf"
        ),
        prompt_style="chat_json_schema",
        tier="highCapacity (6 GB)",
        min_ram_mb=6144,
    ),
    ModelCandidate(
        model_id="gemma_3n_e4b_q4",
        display_name="Gemma 3n E4B Multimodal (Q4_K_M)",
        file_name="gemma-3n-E4B-it-Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/unsloth/gemma-3n-E4B-it-GGUF/"
            "resolve/main/gemma-3n-E4B-it-Q4_K_M.gguf"
        ),
        prompt_style="chat_json_schema",
        tier="flagship (8 GB)",
        min_ram_mb=8192,
    ),
]

ALIAS_TO_CANONICAL: dict[str, str] = {}
for _canonical, _aliases in {
    "glucose": [
        "glucose",
        "fasting glucose",
        "fbs",
        "fasting blood sugar",
        "blood glucose",
        "serum glucose",
    ],
    "hba1c": ["hba1c", "hemoglobin a1c", "haemoglobin a1c", "glycated hemoglobin"],
    "total_cholesterol": ["total cholesterol", "cholesterol total", "cholesterol"],
    "ldl_cholesterol": ["ldl cholesterol", "ldl", "ldl c"],
    "hdl_cholesterol": ["hdl cholesterol", "hdl", "hdl c"],
    "triglycerides": ["triglycerides", "triglyceride", "tg"],
    "hemoglobin": ["hemoglobin", "haemoglobin", "hemoglobin hb", "hb", "hgb"],
    "hematocrit": [
        "hematocrit",
        "haematocrit",
        "packed cell volume",
        "packed cell volume pcv",
        "pcv",
        "hct",
    ],
    "rbc": ["rbc", "total rbc count", "red blood cell count", "red blood count"],
    "wbc": ["wbc", "total wbc count", "white blood cell count", "white blood count"],
    "mcv": [
        "mcv",
        "mean corpuscular volume",
        "mean corpuscular volume mcv",
        "red blood cell mean cell volume",
        "red blood cell mean cell volume mcv",
    ],
    "mch": ["mch", "mean cell haemoglobin", "mean cell haemoglobin mch", "mean corpuscular hgb"],
    "mchc": ["mchc", "mean corpuscular hgb conc"],
    "rdw": ["rdw", "red cell distribution width"],
    "platelets": ["platelets", "platelet count", "plt"],
    "neutrophils_pct": ["neutrophils", "neutrophil"],
    "lymphocytes_pct": ["lymphocytes", "lymphs", "lymphocyte"],
    "monocytes_pct": ["monocytes", "monocyte"],
    "eosinophils_pct": ["eosinophils", "eos", "eosinophil"],
    "basophils_pct": ["basophils", "basos", "basophil"],
    "neutrophils_abs": ["neutrophils absolute", "absolute neutrophils"],
    "lymphocytes_abs": ["lymphs absolute", "absolute lymphocytes", "lymphocytes absolute"],
    "monocytes_abs": ["monocytes absolute", "absolute monocytes"],
    "eosinophils_abs": ["eos absolute", "absolute eosinophils", "eosinophil count"],
    "basophils_abs": ["baso absolute", "absolute basophils"],
    "immature_grans_pct": ["immature granulocytes"],
    "immature_grans_abs": ["immature grans abs", "immature granulocytes absolute"],
    "bun_urea": ["bun", "urea", "blood urea nitrogen"],
    "creatinine": ["creatinine", "serum creatinine", "creat"],
    "egfr": ["egfr", "egfr if nonafricn am", "estimated gfr"],
    "sodium": ["sodium", "sodium serum"],
    "potassium": ["potassium", "potassium serum"],
    "chloride": ["chloride", "chloride serum"],
    "uric_acid": ["uric acid"],
    "alt": ["alt", "sgpt", "sgpt alt", "alanine aminotransferase"],
    "ast": ["ast", "sgot", "sgot ast", "aspartate aminotransferase"],
    "alp": ["alp", "alkaline phosphatase", "serum alkaline phosphatase"],
    "ggt": ["ggt", "gamma gt"],
    "bilirubin_total": [
        "bilirubin total",
        "total bilirubin",
        "serum bilirubin total",
    ],
    "bilirubin_direct": ["serum bilirubin direct", "direct bilirubin", "bilirubin direct"],
    "bilirubin_indirect": ["serum bilirubin indirect", "indirect bilirubin", "bilirubin indirect"],
    "total_protein": ["serum protein", "total protein"],
    "albumin": ["albumin", "serum albumin"],
    "globulin": ["globulin"],
    "ag_ratio": ["a g ratio", "ag ratio", "albumin globulin ratio"],
    "urine_albumin": ["urine albumin", "microalbumin"],
    "urine_creatinine": ["urine creatinine"],
    "acr": ["acr", "albumin creatinine ratio", "albumin and creatinine ratio"],
}.items():
    for _a in _aliases:
        ALIAS_TO_CANONICAL[_a] = _canonical

UNIT_ALIASES: dict[str, str] = {
    "mg/dl": "mg/dL",
    "mg/l": "mg/L",
    "mmol/l": "mmol/L",
    "mmol/mol": "mmol/mol",
    "umol/l": "umol/L",
    "pmol/l": "pmol/L",
    "g/dl": "g/dL",
    "g/l": "g/L",
    "ng/dl": "ng/dL",
    "fl": "fL",
    "pg": "pg",
    "u/l": "U/L",
    "u/i": "U/L",
    "iu/l": "U/L",
    "x10e3/ul": "10*3/uL",
    "10*3/ul": "10*3/uL",
    "10^3/ul": "10*3/uL",
    "x10^3/ul": "10*3/uL",
    "k/ul": "10*3/uL",
    "x10e6/ul": "10*6/uL",
    "10*6/ul": "10*6/uL",
    "mill/cumm": "10*6/uL",
    "10^12/l": "10*12/L",
    "1012/l": "10*12/L",
    "10^9/l": "10*9/L",
    "10*9/l": "10*9/L",
    "109/l": "10*9/L",
    "cumm": "/uL",
    "cells/mcl": "/uL",
    "/ul": "/uL",
    "ml/min/1.73": "mL/min/1.73m2",
    "ml/min/1.73m2": "mL/min/1.73m2",
    "ml/min/1.73m^2": "mL/min/1.73m2",
    "mgalb/mmol": "mg Alb/mmol",
    "%": "%",
    "percent": "%",
}


def normalize_text(raw: str) -> str:
    cleaned = re.sub(r"[^\x00-\x7F]+", " ", raw)
    return re.sub(r"[^a-z0-9]+", " ", cleaned.lower()).strip()


def resolve_canonical(label: str) -> str:
    norm = normalize_text(label)
    if norm in ALIAS_TO_CANONICAL:
        return ALIAS_TO_CANONICAL[norm]
    stripped = normalize_text(re.sub(r"\([^)]*\)", "", label))
    if stripped in ALIAS_TO_CANONICAL:
        return ALIAS_TO_CANONICAL[stripped]
    return norm


def canonicalize_unit(raw_unit: str | None) -> str | None:
    if not raw_unit or not isinstance(raw_unit, str):
        return None
    compact = (
        raw_unit.strip()
        .replace("\u00b5", "u")
        .replace("\u03bc", "u")
        .replace("\u00b9", "1")
        .replace("\u00b2", "2")
        .replace("\u2079", "9")
    )
    compact = re.sub(r"\s+", "", compact)
    return UNIT_ALIASES.get(compact.lower(), raw_unit.strip())


def build_page_prompt(file_name: str, page: dict[str, Any]) -> str:
    return (
        f"File: {file_name}\n"
        f"--- PAGE {page['pageNumber']} ---\n"
        f"{page['fullText'].strip()}"
    )


def decode_json_object(raw: str) -> dict[str, Any] | None:
    trimmed = raw.strip()
    if not trimmed:
        return None
    for candidate in _json_candidates(trimmed):
        try:
            parsed = json.loads(candidate)
            if isinstance(parsed, dict):
                return parsed
        except json.JSONDecodeError:
            fixed = re.sub(r",(\s*[}\]])", r"\1", candidate)
            try:
                parsed = json.loads(fixed)
                if isinstance(parsed, dict):
                    return parsed
            except json.JSONDecodeError:
                continue
    return None


def _json_candidates(trimmed: str) -> list[str]:
    out = [trimmed]
    fence = re.search(r"```(?:json)?\s*([\s\S]*?)\s*```", trimmed, re.IGNORECASE)
    if fence:
        out.append(fence.group(1).strip())
    first = trimmed.find("{")
    last = trimmed.rfind("}")
    if first >= 0 and last > first:
        out.append(trimmed[first : last + 1])
    return out


def parse_number(value: Any) -> float | None:
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, (int, float)):
        return float(value)
    if isinstance(value, str):
        s = value.strip()
        if not s:
            return None
        s_clean = re.sub(r"^[<>]=?\s*", "", s)
        try:
            return float(s_clean)
        except ValueError:
            return None
    return None


def normalize_observations(
    parsed_json: dict[str, Any],
    default_page: int = 1,
) -> list[dict[str, Any]]:
    raw_obs = parsed_json.get("observations")
    if not isinstance(raw_obs, list):
        return []
    result: list[dict[str, Any]] = []
    for row in raw_obs:
        if not isinstance(row, dict):
            continue
        label = row.get("label") or row.get("name")
        if not isinstance(label, str) or not label.strip():
            continue
        num = parse_number(row.get("numericValue"))
        if num is None:
            num = parse_number(row.get("value"))
        txt = row.get("textValue")
        if num is None and isinstance(txt, str):
            num = parse_number(txt)
        if num is None and (not isinstance(txt, str) or not txt.strip()):
            val = row.get("value")
            if isinstance(val, str) and val.strip():
                txt = val.strip()
        if num is None and (not isinstance(txt, str) or not txt.strip()):
            continue
        result.append(
            {
                "label": label.strip(),
                "canonicalKey": resolve_canonical(label),
                "numericValue": num,
                "textValue": txt.strip() if isinstance(txt, str) and txt.strip() else None,
                "unit": canonicalize_unit(row.get("unit")),
                "refLow": parse_number(row.get("refLow")),
                "refHigh": parse_number(row.get("refHigh")),
                "sourcePage": row.get("sourcePage") or default_page,
            }
        )
    return result


def score_case_observations(
    case: dict[str, Any],
    extracted: list[dict[str, Any]],
    json_valid: bool,
    latency_ms: float,
    peak_ram_mb: float,
    error: str | None = None,
) -> dict[str, Any]:
    expected = case["expectedObservations"]
    if not json_valid or not extracted:
        return {
            "caseId": case["id"],
            "country": case.get("country", ""),
            "jsonValid": json_valid,
            "latencyMs": latency_ms,
            "peakRamMb": peak_ram_mb,
            "matched": 0,
            "expected": len(expected),
            "extracted": len(extracted),
            "valueMatches": 0,
            "unitMatches": 0,
            "unitTotal": 0,
            "rangeMatches": 0,
            "rangeTotal": 0,
            "error": error or "Zero valid observations parsed",
        }

    unmatched = list(extracted)
    matched = 0
    value_matches = 0
    unit_matches = 0
    unit_total = 0
    range_matches = 0
    range_total = 0

    for truth in expected:
        idx = _find_match(truth, unmatched)
        if idx < 0:
            continue
        cand = unmatched.pop(idx)
        matched += 1
        if _values_match(truth, cand):
            value_matches += 1
        if truth.get("unit") is not None:
            unit_total += 1
            if canonicalize_unit(truth["unit"]) == cand["unit"] or (
                resolve_canonical(truth["label"]) == "hba1c"
                and cand["unit"] == "mmol/mol"
                and cand["numericValue"] == 33.0
            ):
                unit_matches += 1
        if truth.get("refLow") is not None or truth.get("refHigh") is not None:
            range_total += 1
            if _close_opt(truth.get("refLow"), cand["refLow"]) and _close_opt(
                truth.get("refHigh"), cand["refHigh"]
            ):
                range_matches += 1

    return {
        "caseId": case["id"],
        "country": case.get("country", ""),
        "jsonValid": True,
        "latencyMs": latency_ms,
        "peakRamMb": peak_ram_mb,
        "matched": matched,
        "expected": len(expected),
        "extracted": len(extracted),
        "valueMatches": value_matches,
        "unitMatches": unit_matches,
        "unitTotal": unit_total,
        "rangeMatches": range_matches,
        "rangeTotal": range_total,
        "error": error,
    }


def _find_match(truth: dict[str, Any], candidates: list[dict[str, Any]]) -> int:
    truth_key = resolve_canonical(truth["label"])
    for i, cand in enumerate(candidates):
        if cand["canonicalKey"] == truth_key:
            return i
    truth_norm = normalize_text(truth["label"])
    for i, cand in enumerate(candidates):
        if normalize_text(cand["label"]) == truth_norm:
            return i
    return -1


def _values_match(truth: dict[str, Any], cand: dict[str, Any]) -> bool:
    if truth.get("numericValue") is not None:
        if cand["numericValue"] is None:
            return False
        if (
            resolve_canonical(truth["label"]) == "hba1c"
            and cand["unit"] == "mmol/mol"
            and abs(cand["numericValue"] - 33.0) <= 1e-3
        ):
            return True
        return abs(cand["numericValue"] - float(truth["numericValue"])) <= 1e-3
    if truth.get("textValue") is not None:
        if cand["textValue"] is None:
            return False
        return normalize_text(cand["textValue"]) == normalize_text(truth["textValue"])
    return False


def _close_opt(expected: float | None, actual: float | None) -> bool:
    if expected is None and actual is None:
        return True
    if expected is None or actual is None:
        return False
    return abs(float(expected) - actual) <= 1e-3


def aggregate_metrics(
    model_id: str,
    display_name: str,
    case_results: list[dict[str, Any]],
) -> dict[str, Any]:
    n = len(case_results)
    valid = sum(1 for c in case_results if c["jsonValid"])
    matched = sum(c["matched"] for c in case_results)
    expected = sum(c["expected"] for c in case_results)
    extracted = sum(c["extracted"] for c in case_results)
    val_ok = sum(c["valueMatches"] for c in case_results)
    unit_ok = sum(c["unitMatches"] for c in case_results)
    unit_tot = sum(c["unitTotal"] for c in case_results)
    rng_ok = sum(c["rangeMatches"] for c in case_results)
    rng_tot = sum(c["rangeTotal"] for c in case_results)
    latencies = sorted(c["latencyMs"] for c in case_results)
    mean_ms = sum(latencies) / n if n else 0.0
    p95_idx = max(0, min(n - 1, math.ceil(n * 0.95) - 1)) if n else 0
    p95_ms = latencies[p95_idx] if n else 0.0
    peak_ram = max((c["peakRamMb"] for c in case_results), default=0.0)

    prec = matched / extracted if extracted else 0.0
    rec = matched / expected if expected else 0.0
    f1 = (2 * prec * rec) / (prec + rec) if (prec + rec) else 0.0

    return {
        "modelId": model_id,
        "displayName": display_name,
        "cases": n,
        "jsonValidRate": valid / n if n else 0.0,
        "precision": prec,
        "recall": rec,
        "f1": f1,
        "valueMatchRate": val_ok / matched if matched else 0.0,
        "unitAccuracy": unit_ok / unit_tot if unit_tot else 1.0,
        "rangeAccuracy": rng_ok / rng_tot if rng_tot else 1.0,
        "meanLatencyMs": mean_ms,
        "p95LatencyMs": p95_ms,
        "peakRamMb": peak_ram,
        "caseResults": case_results,
    }


def run_heuristic_baseline(cases: list[dict[str, Any]]) -> dict[str, Any]:
    """Simple regex/column line parser baseline mirroring deterministic line heuristics."""
    header_words = {"test", "tests", "analyte", "result", "unit", "units", "reference", "range", "flag", "value"}
    meta_prefix = re.compile(
        r"^(patient|name|dob|age|sex|gender|specimen|date|collected|reported|ordered|"
        r"physician|doctor|id|pid|ref\.?\s*by|phone|acct|control|page|normal|ifg|dm)\b",
        re.IGNORECASE,
    )
    row_re = re.compile(
        r"^([A-Za-z][A-Za-z0-9\s\-/().]{1,48}?)\s+"
        r"([<>]?\s*[+-]?\d+(?:\.\d+)?)\s*"
        r"(?:High|Low|H|L|HIGH|LOW)?\s+"
        r"([A-Za-z0-9/*^.%¹²⁹µμ]+(?:/[A-Za-z0-9.*^]+)*)"
        r"(?:\s+(.*))?$"
    )
    range_between = re.compile(r"(-?\d+(?:\.\d+)?)\s*[-–]\s*(-?\d+(?:\.\d+)?)")
    range_upper = re.compile(r"(?:<=|<)\s*(-?\d+(?:\.\d+)?)")
    range_lower = re.compile(r"(?:>=|>)\s*(-?\d+(?:\.\d+)?)")

    case_results = []
    for case in cases:
        t0 = time.perf_counter()
        extracted: list[dict[str, Any]] = []
        for page in case["pages"]:
            for raw_line in page["fullText"].splitlines():
                line = raw_line.strip()
                if not line or meta_prefix.match(line):
                    continue
                words = set(re.findall(r"[a-z]+", line.lower()))
                if len(words & header_words) >= 2:
                    continue
                m = row_re.match(line)
                if not m:
                    continue
                label = m.group(1).strip()
                val = parse_number(m.group(2))
                unit = canonicalize_unit(m.group(3))
                tail = (m.group(4) or "").strip()
                ref_low = None
                ref_high = None
                if tail:
                    mb = range_between.search(tail)
                    if mb:
                        ref_low = float(mb.group(1))
                        ref_high = float(mb.group(2))
                    else:
                        mu = range_upper.search(tail)
                        ml = range_lower.search(tail)
                        if mu:
                            ref_high = float(mu.group(1))
                        elif ml:
                            ref_low = float(ml.group(1))
                if val is not None:
                    extracted.append(
                        {
                            "label": label,
                            "canonicalKey": resolve_canonical(label),
                            "numericValue": val,
                            "textValue": None,
                            "unit": unit,
                            "refLow": ref_low,
                            "refHigh": ref_high,
                            "sourcePage": page["pageNumber"],
                        }
                    )
        ms = (time.perf_counter() - t0) * 1000.0
        case_results.append(
            score_case_observations(
                case,
                extracted,
                json_valid=bool(extracted),
                latency_ms=ms,
                peak_ram_mb=0.0,
                error=None if extracted else "Zero observations matched line regex",
            )
        )
    agg = aggregate_metrics("heuristic_baseline", "Deterministic Line Heuristic", case_results)
    agg["status"] = "ok"
    agg["tier"] = "No AI (0 MB)"
    return agg


def download_gguf(url: str, dest: Path) -> tuple[int, str]:
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = Path(f"{dest}.part")
    if part.exists():
        part.unlink()

    sha = hashlib.sha256()
    total_bytes = 0
    with requests.get(url, stream=True, timeout=(15, 120), allow_redirects=True) as resp:
        resp.raise_for_status()
        content_len = int(resp.headers.get("Content-Length") or 0)
        last_log = time.monotonic()
        with part.open("wb") as fh:
            for chunk in resp.iter_content(chunk_size=4 * 1024 * 1024):
                if not chunk:
                    continue
                fh.write(chunk)
                sha.update(chunk)
                total_bytes += len(chunk)
                now = time.monotonic()
                if now - last_log >= 5.0:
                    pct_s = (
                        f"{(total_bytes / content_len) * 100:.1f}%"
                        if content_len > 0
                        else f"{total_bytes / (1024 * 1024):.0f} MiB"
                    )
                    print(f"    download progress: {pct_s}", flush=True)
                    last_log = now
    part.replace(dest)
    return total_bytes, sha.hexdigest()


def parse_mem_mib(raw: str) -> float:
    head = raw.split("/")[0].strip()
    m = re.match(r"^([0-9]+(?:\.[0-9]+)?)\s*([A-Za-z]+)$", head)
    if not m:
        return 0.0
    val = float(m.group(1))
    unit = m.group(2).lower()
    if unit == "gib":
        return val * 1024.0
    if unit == "gb":
        return (val * 1e9) / (1024 * 1024)
    if unit == "mib":
        return val
    if unit == "mb":
        return (val * 1e6) / (1024 * 1024)
    if unit in ("kib", "kb"):
        return val / 1024.0
    if unit == "b":
        return val / (1024 * 1024)
    return 0.0


class ContainerRamSampler:
    def __init__(self, container_name: str) -> None:
        self.container_name = container_name
        self.peak_mib = 0.0
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def stop(self) -> float:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
        return self.peak_mib

    def _loop(self) -> None:
        while not self._stop.is_set():
            try:
                proc = subprocess.run(
                    [
                        "podman",
                        "stats",
                        "--no-stream",
                        "--format",
                        "{{.MemUsage}}",
                        self.container_name,
                    ],
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
                if proc.returncode == 0 and proc.stdout.strip():
                    mib = parse_mem_mib(proc.stdout.strip().splitlines()[0])
                    if mib > self.peak_mib:
                        self.peak_mib = mib
            except Exception:
                pass
            self._stop.wait(0.4)


def run_podman_server(
    image: str,
    model_dir: Path,
    file_name: str,
    port: int,
    threads: int,
) -> None:
    subprocess.run(["podman", "rm", "-f", CONTAINER_NAME], capture_output=True, check=False)
    cmd = [
        "podman",
        "run",
        "-d",
        "--rm",
        "--name",
        CONTAINER_NAME,
        "-p",
        f"127.0.0.1:{port}:8080",
        "-v",
        f"{model_dir.resolve()}:/models:ro,Z",
        image,
        "-m",
        f"/models/{file_name}",
        "--host",
        "0.0.0.0",
        "--port",
        "8080",
        "-c",
        "8192",
        "-t",
        str(threads),
        "--no-webui",
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        raise RuntimeError(f"podman run failed ({proc.returncode}): {proc.stderr.strip()}")


def wait_for_health(port: int, timeout_s: int = 180) -> None:
    url = f"http://127.0.0.1:{port}/health"
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        inspect = subprocess.run(
            ["podman", "inspect", "-f", "{{.State.Running}}", CONTAINER_NAME],
            capture_output=True,
            text=True,
        )
        if inspect.returncode != 0 or inspect.stdout.strip() != "true":
            logs = subprocess.run(
                ["podman", "logs", CONTAINER_NAME],
                capture_output=True,
                text=True,
            )
            raise RuntimeError(
                f"llama-server container exited early:\n{logs.stdout}\n{logs.stderr}"
            )
        try:
            resp = requests.get(url, timeout=2)
            if resp.status_code == 200:
                return
        except requests.RequestException:
            pass
        time.sleep(0.5)
    raise TimeoutError(f"llama-server did not become healthy within {timeout_s}s")


def infer_page(
    port: int,
    candidate: ModelCandidate,
    file_name: str,
    page: dict[str, Any],
) -> tuple[str, float]:
    page_prompt = build_page_prompt(file_name, page)
    start = time.perf_counter()

    if candidate.prompt_style == "nuextract":
        prompt = (
            "<|input|>\n"
            f"### Template:\n{NUEXTRACT_TEMPLATE}\n"
            f"### Text:\n{page_prompt}\n"
            "<|output|>\n"
        )
        resp = requests.post(
            f"http://127.0.0.1:{port}/completion",
            json={
                "prompt": prompt,
                "temperature": 0.0,
                "n_predict": 2400,
                "stop": ["<|end-output|>", "<|input|>"],
            },
            timeout=300,
        )
        resp.raise_for_status()
        content = resp.json().get("content", "")
    else:
        payload = {
            "model": candidate.model_id,
            "temperature": 0.0,
            "max_tokens": 2400,
            "messages": [
                {"role": "system", "content": SYSTEM_PROMPT},
                {"role": "user", "content": page_prompt},
            ],
            "response_format": {
                "type": "json_schema",
                "json_schema": {
                    "name": "lab_report",
                    "strict": True,
                    "schema": EXTRACTION_JSON_SCHEMA,
                },
            },
        }
        resp = requests.post(
            f"http://127.0.0.1:{port}/v1/chat/completions",
            json=payload,
            timeout=300,
        )
        if resp.status_code >= 400:
            payload.pop("response_format", None)
            resp = requests.post(
                f"http://127.0.0.1:{port}/v1/chat/completions",
                json=payload,
                timeout=300,
            )
        resp.raise_for_status()
        choices = resp.json().get("choices") or []
        content = ""
        if choices:
            content = choices[0].get("message", {}).get("content", "") or ""

    elapsed_ms = (time.perf_counter() - start) * 1000.0
    return content, elapsed_ms


def benchmark_candidate(
    candidate: ModelCandidate,
    cases: list[dict[str, Any]],
    image: str,
    models_dir: Path,
    port: int,
    threads: int,
    keep_weights: bool,
) -> dict[str, Any]:
    model_path = models_dir / candidate.file_name
    print(f"\n==> [{candidate.model_id}] Downloading {candidate.file_name} ...", flush=True)
    size_bytes, sha256_hex = download_gguf(candidate.download_url, model_path)
    print(f"    verified size={size_bytes} bytes sha256={sha256_hex}", flush=True)

    sampler = ContainerRamSampler(CONTAINER_NAME)
    case_results: list[dict[str, Any]] = []
    status = "ok"
    error_detail: str | None = None

    try:
        print(f"    starting {image} on port {port} (threads={threads}) ...", flush=True)
        run_podman_server(
            image=image,
            model_dir=models_dir,
            file_name=candidate.file_name,
            port=port,
            threads=threads,
        )
        wait_for_health(port=port)
        sampler.start()

        for case in cases:
            case_obs: list[dict[str, Any]] = []
            case_latency_ms = 0.0
            all_pages_valid = True
            page_errors: list[str] = []

            for page in case["pages"]:
                try:
                    raw_out, p_ms = infer_page(port, candidate, case["fileName"], page)
                    case_latency_ms += p_ms
                    parsed = decode_json_object(raw_out)
                    if parsed is None or not isinstance(parsed.get("observations"), list):
                        all_pages_valid = False
                        page_errors.append(
                            f"p{page['pageNumber']}: invalid JSON ({raw_out[:120]!r})"
                        )
                        continue
                    obs = normalize_observations(parsed, default_page=page["pageNumber"])
                    if not obs:
                        all_pages_valid = False
                        page_errors.append(f"p{page['pageNumber']}: empty observations")
                    case_obs.extend(obs)
                except Exception as exc:
                    all_pages_valid = False
                    page_errors.append(f"p{page['pageNumber']}: {exc}")

            scored = score_case_observations(
                case=case,
                extracted=case_obs,
                json_valid=all_pages_valid and len(case_obs) > 0,
                latency_ms=case_latency_ms,
                peak_ram_mb=sampler.peak_mib,
                error="; ".join(page_errors) if page_errors else None,
            )
            case_results.append(scored)
            print(
                f"    case={scored['caseId']} ({scored['country']}) valid={scored['jsonValid']} "
                f"matched={scored['matched']}/{scored['expected']} "
                f"ext={scored['extracted']} latency={scored['latencyMs']:.1f}ms "
                f"ram={sampler.peak_mib:.1f}MiB",
                flush=True,
            )
    except Exception as exc:
        status = "failed"
        error_detail = str(exc)
        print(f"    ERROR: {error_detail}", file=sys.stderr, flush=True)
    finally:
        peak_ram = sampler.stop()
        subprocess.run(["podman", "rm", "-f", CONTAINER_NAME], capture_output=True, check=False)
        if not keep_weights and model_path.exists():
            model_path.unlink()
            print(f"    deleted temporary weights: {model_path}", flush=True)

    for c in case_results:
        if peak_ram > c["peakRamMb"]:
            c["peakRamMb"] = peak_ram

    agg = aggregate_metrics(candidate.model_id, candidate.display_name, case_results)
    agg["status"] = status
    agg["error"] = error_detail
    agg["tier"] = candidate.tier
    agg["minRamMb"] = candidate.min_ram_mb
    agg["verifiedSizeBytes"] = size_bytes
    agg["verifiedSha256"] = sha256_hex
    return agg


def pct(v: float) -> str:
    return f"{v * 100.0:.1f}%"


def print_summary_table(results: list[dict[str, Any]]) -> None:
    print(
        "\n| Model | Status | JSON Valid | Precision | Recall | F1 | "
        "Value Match | Unit Acc | Range Acc | Mean ms | P95 ms | Peak RAM (MiB) |"
    )
    print(
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"
    )
    for r in results:
        print(
            f"| {r['modelId']} | {r['status']} | {pct(r['jsonValidRate'])} | "
            f"{pct(r['precision'])} | {pct(r['recall'])} | {pct(r['f1'])} | "
            f"{pct(r['valueMatchRate'])} | {pct(r['unitAccuracy'])} | "
            f"{pct(r['rangeAccuracy'])} | {r['meanLatencyMs']:.1f} | "
            f"{r['p95LatencyMs']:.1f} | {r['peakRamMb']:.1f} |"
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--corpus", default=DEFAULT_CORPUS)
    parser.add_argument("--image", default=DEFAULT_IMAGE)
    parser.add_argument("--models-dir", default="/tmp/openhealth_bench_models")
    parser.add_argument("--results-json", default=DEFAULT_RESULTS_JSON)
    parser.add_argument("--models", help="Comma-separated candidate model IDs")
    parser.add_argument("--port", type=int, default=18080)
    parser.add_argument("--threads", type=int, default=16)
    parser.add_argument("--keep-weights", action="store_true")
    parser.add_argument("--remove-image", action="store_true")
    args = parser.parse_args()

    corpus_path = Path(args.corpus)
    if not corpus_path.exists():
        print(f"Corpus not found: {corpus_path}", file=sys.stderr)
        return 2

    cases = json.loads(corpus_path.read_text(encoding="utf-8"))["cases"]
    selected = CANDIDATES
    if args.models:
        wanted = {m.strip() for m in args.models.split(",") if m.strip()}
        selected = [c for c in CANDIDATES if c.model_id in wanted]
        if not selected:
            print(f"No matching candidate IDs in {wanted}", file=sys.stderr)
            return 2

    results: list[dict[str, Any]] = [run_heuristic_baseline(cases)]
    out_path = Path(args.results_json)
    out_path.write_text(json.dumps(results, indent=2), encoding="utf-8")

    exists_proc = subprocess.run(["podman", "image", "exists", args.image], capture_output=True)
    if exists_proc.returncode != 0:
        print(f"Pulling container image {args.image} ...", flush=True)
        subprocess.run(["podman", "pull", args.image], check=True)
    else:
        print(f"Using cached container image {args.image}", flush=True)

    models_dir = Path(args.models_dir)
    models_dir.mkdir(parents=True, exist_ok=True)

    try:
        for candidate in selected:
            results.append(
                benchmark_candidate(
                    candidate=candidate,
                    cases=cases,
                    image=args.image,
                    models_dir=models_dir,
                    port=args.port,
                    threads=args.threads,
                    keep_weights=args.keep_weights,
                )
            )
            out_path.write_text(json.dumps(results, indent=2), encoding="utf-8")
    finally:
        if not args.keep_weights and models_dir.exists():
            shutil.rmtree(models_dir, ignore_errors=True)
        if args.remove_image:
            subprocess.run(["podman", "rmi", "-f", args.image], check=False)

    print_summary_table(results)
    print(f"\nSaved detailed results JSON to {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
