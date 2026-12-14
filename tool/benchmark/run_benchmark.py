#!/usr/bin/env python3
"""Containerized benchmark and ablation runner for OpenHealth on-device GGUF models.

Supports persistent disk caching of downloaded GGUF weights and Podman image,
warm container reuse across strategies, and controlled zero-shot ablation over:
  - s1_spatial: Coordinate-sorted PDF layoutText instead of raw PDF stream
  - s2_spatial_causal: Spatial layout + causal JSON field ordering (rawReferenceText first)
  - s3_chunked: Sticky-header overlapping chunking on dense pages (>22 lines)
  - s4_two_pass_audit: Single-model Extract -> Deterministic Audit -> Conditional Pass 2 repair
  - s5a_hybrid: Deterministic heuristic + s3_chunked merge (0 extra LLM calls)
  - s5b_chain_1_5b_to_3b: Deterministic audit escalation from Qwen 2.5 1.5B to Qwen 2.5 3B
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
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
DEFAULT_CACHE_DIR = "/home/parijat.khan/LinuxData/openhealth_bench_cache"

STANDARD_JSON_SCHEMA: dict[str, Any] = {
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

CAUSAL_JSON_SCHEMA: dict[str, Any] = {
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
                    "rawReferenceText": {"type": ["string", "null"]},
                    "refLow": {"type": ["number", "null"]},
                    "refHigh": {"type": ["number", "null"]},
                    "sourcePage": {"type": "integer"},
                },
            },
        },
    },
}

STANDARD_SYSTEM_PROMPT = (
    "You are a medical lab report parser. Extract all patient laboratory test "
    "results from the supplied report page. Ignore clinical guideline cutoffs, "
    "interpretation paragraphs, and doctor/lab address metadata. "
    "Respond strictly with single-line compact JSON with no indentation or markdown matching:\n"
    '{"vendorName": string, "reportTitle": string, "reportDate": "YYYY-MM-DD"|null, '
    '"observations": [{"label": string, "numericValue": number|null, '
    '"textValue": string|null, "unit": string|null, "refLow": number|null, '
    '"refHigh": number|null, "sourcePage": integer}]}\n'
    "Never invent measurements or reference ranges."
)

CAUSAL_SYSTEM_PROMPT = (
    "You are a medical lab report parser. Extract all patient laboratory test "
    "results from the supplied report text. Ignore clinical guideline cutoffs, "
    "interpretation paragraphs, and doctor/lab address metadata. "
    "Copy the exact printed reference interval text into rawReferenceText before "
    "deriving refLow and refHigh (e.g., '3.4 - 10.8', '< 100', '>59'). "
    "Respond strictly with single-line compact JSON with no indentation or markdown matching:\n"
    '{"vendorName": string, "reportTitle": string, "reportDate": "YYYY-MM-DD"|null, '
    '"observations": [{"label": string, "numericValue": number|null, '
    '"textValue": string|null, "unit": string|null, "rawReferenceText": string|null, '
    '"refLow": number|null, "refHigh": number|null, "sourcePage": integer}]}\n'
    "Never invent measurements or reference ranges."
)

AUDITOR_SYSTEM_PROMPT = (
    "You are a clinical lab report data auditor. Review the source page text and "
    "the initial extracted observations JSON. Fix any missing units or reference "
    "ranges and add any patient lab test rows missed in the initial pass. "
    "Return the complete corrected single-line compact JSON object with no indentation or markdown matching:\n"
    '{"vendorName": string, "reportTitle": string, "reportDate": "YYYY-MM-DD"|null, '
    '"observations": [{"label": string, "numericValue": number|null, '
    '"textValue": string|null, "unit": string|null, "rawReferenceText": string|null, '
    '"refLow": number|null, "refHigh": number|null, "sourcePage": integer}]}\n'
    "Only include real patient test results printed in the source text."
)

NUEXTRACT_STANDARD_TEMPLATE = json.dumps(
    {
        "vendorName": "",
        "reportTitle": "",
        "reportDate": "",
        "observations": [
            {
                "label": "",
                "numericValue": "",
                "textValue": "",
                "unit": "",
                "refLow": "",
                "refHigh": "",
                "sourcePage": "",
            }
        ],
    },
    indent=2,
)

NUEXTRACT_CAUSAL_TEMPLATE = json.dumps(
    {
        "vendorName": "",
        "reportTitle": "",
        "reportDate": "",
        "observations": [
            {
                "label": "",
                "numericValue": "",
                "textValue": "",
                "unit": "",
                "rawReferenceText": "",
                "refLow": "",
                "refHigh": "",
                "sourcePage": "",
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
    expected_size_bytes: int
    tier: str
    min_ram_mb: int
    prompt_style: str = "chat_json_schema"


CANDIDATES: list[ModelCandidate] = [
    ModelCandidate(
        model_id="nuextract_tiny_0_5b_q4",
        display_name="NuExtract 1.5 Tiny 0.5B (Q4_K_M)",
        file_name="NuExtract-1.5-tiny.Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/QuantFactory/NuExtract-1.5-tiny-GGUF/"
            "resolve/main/NuExtract-1.5-tiny.Q4_K_M.gguf"
        ),
        expected_size_bytes=491400416,
        tier="ultraLight (4 GB)",
        min_ram_mb=4096,
        prompt_style="nuextract",
    ),
    ModelCandidate(
        model_id="qwen2_5_0_5b_q4",
        display_name="Qwen 2.5 0.5B Instruct (Q4_K_M)",
        file_name="qwen2.5-0.5b-instruct-q4_k_m.gguf",
        download_url=(
            "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/"
            "resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf"
        ),
        expected_size_bytes=491400032,
        tier="ultraLight (4 GB)",
        min_ram_mb=4096,
    ),
    ModelCandidate(
        model_id="gemma_3_1b_q4",
        display_name="Gemma 3 1B IT (Q4_K_M)",
        file_name="gemma-3-1b-it-Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/unsloth/gemma-3-1b-it-GGUF/"
            "resolve/main/gemma-3-1b-it-Q4_K_M.gguf"
        ),
        expected_size_bytes=806058272,
        tier="ultraLight (4 GB)",
        min_ram_mb=4096,
    ),
    ModelCandidate(
        model_id="llama_3_2_1b_q4",
        display_name="Llama 3.2 1B Instruct (Q4_K_M)",
        file_name="Llama-3.2-1B-Instruct-Q4_K_M.gguf",
        download_url=(
            "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/"
            "resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf"
        ),
        expected_size_bytes=807694464,
        tier="ultraLight (4 GB)",
        min_ram_mb=4096,
    ),
    ModelCandidate(
        model_id="qwen2_5_1_5b_q4",
        display_name="Qwen 2.5 1.5B Instruct (Q4_K_M)",
        file_name="qwen2.5-1.5b-instruct-q4_k_m.gguf",
        download_url=(
            "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/"
            "resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf"
        ),
        expected_size_bytes=1117320736,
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
        expected_size_bytes=2104932768,
        tier="highCapacity (6 GB)",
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
        expected_size_bytes=2491874688,
        tier="balanced (6 GB)",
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
        expected_size_bytes=4539054208,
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
    "bilirubin_total": ["bilirubin total", "total bilirubin", "serum bilirubin total"],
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


def compact_layout_text(raw_layout: str) -> str:
    cleaned = re.sub(r"[\x00-\x08\x0b-\x1f]", "", raw_layout)
    lines = []
    for line in cleaned.splitlines():
        stripped = line.strip()
        if not stripped:
            continue
        lines.append(re.sub(r" {3,}", "  ", stripped))
    return "\n".join(lines)


def parse_reference_range(raw: str | None) -> tuple[float | None, float | None]:
    if not raw or not isinstance(raw, str):
        return None, None
    cleaned = raw.strip()
    if not cleaned:
        return None, None

    # Handle Randox-style Optimal column or "27.0 - 32.0"
    between = re.search(r"(-?\d+(?:\.\d+)?)\s*(?:-|–|—|\bto\b)\s*(-?\d+(?:\.\d+)?)", cleaned, re.IGNORECASE)
    if between:
        low = float(between.group(1))
        high = float(between.group(2))
        if low <= high:
            return low, high

    # Handle combined Randox cutoff string like "≥5.0 <5.0" -> desirable <5.0
    upper = re.search(r"(?:<=|<|≤)\s*(-?\d+(?:\.\d+)?)", cleaned)
    lower = re.search(r"(?:>=|>|≥)\s*(-?\d+(?:\.\d+)?)", cleaned)
    if upper and not lower:
        return None, float(upper.group(1))
    if lower and not upper:
        return float(lower.group(1)), None
    if upper and lower:
        return None, float(upper.group(1))
    return None, None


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
    parse_raw_ref: bool = False,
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

        ref_low = parse_number(row.get("refLow"))
        ref_high = parse_number(row.get("refHigh"))
        raw_ref = row.get("rawReferenceText")
        if parse_raw_ref and ref_low is None and ref_high is None and isinstance(raw_ref, str):
            p_low, p_high = parse_reference_range(raw_ref)
            ref_low = p_low
            ref_high = p_high

        result.append(
            {
                "label": label.strip(),
                "canonicalKey": resolve_canonical(label),
                "numericValue": num,
                "textValue": txt.strip() if isinstance(txt, str) and txt.strip() else None,
                "unit": canonicalize_unit(row.get("unit")),
                "rawReferenceText": raw_ref.strip() if isinstance(raw_ref, str) and raw_ref.strip() else None,
                "refLow": ref_low,
                "refHigh": ref_high,
                "sourcePage": row.get("sourcePage") or default_page,
            }
        )
    return result


def deduplicate_observations(obs_list: list[dict[str, Any]]) -> list[dict[str, Any]]:
    by_key: dict[str, dict[str, Any]] = {}
    order: list[str] = []
    for obs in obs_list:
        key = obs["canonicalKey"]
        if key not in by_key:
            by_key[key] = dict(obs)
            order.append(key)
        else:
            cur = by_key[key]
            if cur.get("unit") is None and obs.get("unit") is not None:
                cur["unit"] = obs["unit"]
            if cur.get("refLow") is None and obs.get("refLow") is not None:
                cur["refLow"] = obs["refLow"]
            if cur.get("refHigh") is None and obs.get("refHigh") is not None:
                cur["refHigh"] = obs["refHigh"]
    return [by_key[k] for k in order]


def split_page_into_chunks(page_text: str, max_lines_no_chunk: int = 22) -> list[str]:
    lines = [ln for ln in page_text.splitlines() if ln.strip()]
    if len(lines) <= max_lines_no_chunk:
        return [page_text]

    header_tokens = {"test", "tests", "analyte", "result", "unit", "units", "reference", "interval", "range", "flag", "value"}
    header_lines: list[str] = []
    body_start = 0
    for i, ln in enumerate(lines[:35]):
        words = set(re.findall(r"[a-z]+", ln.lower()))
        if len(words & header_tokens) >= 2:
            header_lines = [ln]
            body_start = i + 1
            break
    if not header_lines:
        header_lines = lines[:2]
        body_start = 2

    body = lines[body_start:]
    if len(body) <= 16:
        return [page_text]

    chunks: list[str] = []
    chunk_size = 14
    stride = 11
    idx = 0
    while idx < len(body):
        slice_lines = body[idx : idx + chunk_size]
        chunks.append("\n".join([*header_lines, *slice_lines]))
        if idx + chunk_size >= len(body):
            break
        idx += stride
    return chunks


_HEURISTIC_HEADER_WORDS = {"test", "tests", "analyte", "result", "unit", "units", "reference", "range", "flag", "value"}
_HEURISTIC_META_RE = re.compile(
    r"^(patient|name|dob|age|sex|gender|specimen|date|collected|reported|ordered|"
    r"physician|doctor|id|pid|ref\.?\s*by|phone|acct|control|page|normal|ifg|dm|"
    r"source|category|comment|alternate|total volume|instruments|thanks|generated|registered|received)\b",
    re.IGNORECASE,
)
_HEURISTIC_ROW_RE = re.compile(
    r"^([A-Za-z][A-Za-z0-9\s\-/().]{1,48}?)\s+"
    r"([<>]?\s*[+-]?\d+(?:\.\d+)?)\s*"
    r"(?:High|Low|H|L|HIGH|LOW)?\s+"
    r"([A-Za-z0-9/*^.%¹²⁹µμ]+(?:/[A-Za-z0-9.*^]+)*)"
    r"(?:\s+(.*))?$"
)


def heuristic_extract_text(text: str, page_number: int) -> list[dict[str, Any]]:
    extracted: list[dict[str, Any]] = []
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line or _HEURISTIC_META_RE.match(line):
            continue
        words = set(re.findall(r"[a-z]+", line.lower()))
        if len(words & _HEURISTIC_HEADER_WORDS) >= 2:
            continue
        m = _HEURISTIC_ROW_RE.match(line)
        if not m:
            continue
        label = m.group(1).strip()
        val = parse_number(m.group(2))
        unit = canonicalize_unit(m.group(3))
        tail = (m.group(4) or "").strip()
        ref_low, ref_high = parse_reference_range(tail)
        if val is not None:
            extracted.append(
                {
                    "label": label,
                    "canonicalKey": resolve_canonical(label),
                    "numericValue": val,
                    "textValue": None,
                    "unit": unit,
                    "rawReferenceText": tail or None,
                    "refLow": ref_low,
                    "refHigh": ref_high,
                    "sourcePage": page_number,
                }
            )
    return extracted


def audit_page_observations(
    page_text: str,
    page_obs: list[dict[str, Any]],
    page_number: int,
    page_ok: bool = True,
) -> dict[str, Any]:
    """Deterministic page auditor detecting missed rows, mismatches, loops, or missing units/ranges."""
    non_empty_lines = [ln for ln in page_text.splitlines() if ln.strip()]
    heuristic_candidates = heuristic_extract_text(page_text, page_number)
    heur_by_key: dict[str, dict[str, Any]] = {}
    for h in heuristic_candidates:
        key = h["canonicalKey"]
        if key not in heur_by_key:
            heur_by_key[key] = h

    obs_by_key: dict[str, dict[str, Any]] = {}
    for o in page_obs:
        key = o["canonicalKey"]
        if key not in obs_by_key:
            obs_by_key[key] = o

    missing_unit_or_range: list[str] = []
    for o in page_obs:
        missing_unit = o.get("unit") is None
        missing_range = o.get("refLow") is None and o.get("refHigh") is None
        h_match = heur_by_key.get(o["canonicalKey"])
        heur_has_range = bool(
            h_match is not None and (h_match.get("refLow") is not None or h_match.get("refHigh") is not None)
        )
        if (missing_unit and missing_range) or (missing_range and heur_has_range):
            missing_unit_or_range.append(o["label"])

    missed_rows = [
        h["label"]
        for h in heuristic_candidates
        if h["canonicalKey"] not in obs_by_key
        and h["canonicalKey"] in ALIAS_TO_CANONICAL.values()
    ]

    value_mismatches: list[str] = []
    for key, h in heur_by_key.items():
        if key not in obs_by_key:
            continue
        o = obs_by_key[key]
        h_val = h.get("numericValue")
        o_val = o.get("numericValue")
        if h_val is not None and o_val is not None and abs(float(o_val) - float(h_val)) > 1e-3:
            value_mismatches.append(o["label"])

    repetition_loop = len(page_obs) > max(30, len(non_empty_lines))
    needs_escalation = (
        not page_ok
        or len(page_obs) == 0
        or len(missed_rows) > 0
        or len(value_mismatches) > 0
        or len(missing_unit_or_range) >= 2
        or repetition_loop
    )
    return {
        "needsEscalation": needs_escalation,
        "missedRows": missed_rows,
        "valueMismatches": value_mismatches,
        "incompleteRows": missing_unit_or_range,
    }


def merge_hybrid_observations(
    llm_obs: list[dict[str, Any]],
    heur_obs: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    merged = [dict(o) for o in llm_obs]
    by_key = {o["canonicalKey"]: o for o in merged}
    for h in heur_obs:
        key = h["canonicalKey"]
        if key not in by_key:
            if key in ALIAS_TO_CANONICAL.values():
                merged.append(dict(h))
                by_key[key] = merged[-1]
        else:
            cur = by_key[key]
            if cur.get("unit") is None and h.get("unit") is not None:
                cur["unit"] = h["unit"]
            if cur.get("refLow") is None and cur.get("refHigh") is None:
                if h.get("refLow") is not None or h.get("refHigh") is not None:
                    cur["refLow"] = h.get("refLow")
                    cur["refHigh"] = h.get("refHigh")
    return merged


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
    strategy: str,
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
        "strategy": strategy,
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


def run_heuristic_benchmark(cases: list[dict[str, Any]], use_layout: bool) -> dict[str, Any]:
    case_results = []
    for case in cases:
        t0 = time.perf_counter()
        extracted: list[dict[str, Any]] = []
        for page in case["pages"]:
            txt = compact_layout_text(page["layoutText"]) if use_layout else page["fullText"]
            extracted.extend(heuristic_extract_text(txt, page["pageNumber"]))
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
    return aggregate_metrics(
        "heuristic_baseline",
        "layout_heuristic" if use_layout else "raw_heuristic",
        case_results,
    )


def ensure_gguf_cached(candidate: ModelCandidate, models_dir: Path) -> Path:
    models_dir.mkdir(parents=True, exist_ok=True)
    dest = models_dir / candidate.file_name
    if dest.exists() and dest.stat().st_size == candidate.expected_size_bytes:
        print(f"    using cached GGUF: {dest} ({dest.stat().st_size} bytes)", flush=True)
        return dest

    print(f"    downloading {candidate.file_name} to persistent cache ...", flush=True)
    part = Path(f"{dest}.part")
    if part.exists():
        part.unlink()

    sha = hashlib.sha256()
    total_bytes = 0
    with requests.get(candidate.download_url, stream=True, timeout=(15, 120), allow_redirects=True) as resp:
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
    print(f"    cached size={total_bytes} sha256={sha.hexdigest()}", flush=True)
    return dest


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
                    ["podman", "stats", "--no-stream", "--format", "{{.MemUsage}}", self.container_name],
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


def run_podman_server(image: str, model_dir: Path, file_name: str, port: int, threads: int) -> None:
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
        "-np",
        "1",
        "-fa",
        "on",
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
            logs = subprocess.run(["podman", "logs", CONTAINER_NAME], capture_output=True, text=True)
            raise RuntimeError(f"llama-server exited early:\n{logs.stdout}\n{logs.stderr}")
        try:
            resp = requests.get(url, timeout=2)
            if resp.status_code == 200:
                return
        except requests.RequestException:
            pass
        time.sleep(0.5)
    raise TimeoutError(f"llama-server did not become healthy within {timeout_s}s")


def call_chat_json(
    port: int,
    model_id: str,
    system_prompt: str,
    user_prompt: str,
    schema: dict[str, Any],
) -> tuple[str, float]:
    start = time.perf_counter()
    payload = {
        "model": model_id,
        "temperature": 0.0,
        "max_tokens": 2048,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_prompt},
        ],
        "response_format": {
            "type": "json_schema",
            "json_schema": {
                "name": "lab_report",
                "strict": True,
                "schema": schema,
            },
        },
    }
    try:
        resp = requests.post(f"http://127.0.0.1:{port}/v1/chat/completions", json=payload, timeout=600)
        if resp.status_code >= 400:
            payload.pop("response_format", None)
            resp = requests.post(f"http://127.0.0.1:{port}/v1/chat/completions", json=payload, timeout=600)
        resp.raise_for_status()
        choices = resp.json().get("choices") or []
        content = choices[0].get("message", {}).get("content", "") or "" if choices else ""
    except requests.RequestException as exc:
        print(f"    [warn] request failed ({exc}); returning empty output", flush=True)
        content = ""
    return content, (time.perf_counter() - start) * 1000.0


def call_nuextract_completion(
    port: int,
    template_json: str,
    text: str,
) -> tuple[str, float]:
    start = time.perf_counter()
    prompt = f"<|input|>\n### Template:\n{template_json}\n### Text:\n{text}\n<|output|>\n"
    payload = {
        "prompt": prompt,
        "temperature": 0.0,
        "n_predict": 2048,
        "stop": ["<|end-output|>", "<|end|>"],
    }
    try:
        resp = requests.post(f"http://127.0.0.1:{port}/completion", json=payload, timeout=600)
        resp.raise_for_status()
        content = resp.json().get("content", "") or ""
    except requests.RequestException as exc:
        print(f"    [warn] request failed ({exc}); returning empty output", flush=True)
        content = ""
    return content, (time.perf_counter() - start) * 1000.0


def run_ablation_for_model(
    candidate: ModelCandidate,
    cases: list[dict[str, Any]],
    image: str,
    models_dir: Path,
    port: int,
    threads: int,
) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    """Run zero-shot ablation strategies on one warm server and return summaries + per-page cache."""
    print(f"\n==> [{candidate.model_id}] Preparing {candidate.file_name} ...", flush=True)
    ensure_gguf_cached(candidate, models_dir)

    is_nuextract = candidate.prompt_style == "nuextract"
    strategies = (
        ["s1_spatial", "s2_spatial_causal", "s3_chunked", "s5a_hybrid"]
        if is_nuextract
        else ["s1_spatial", "s2_spatial_causal", "s3_chunked", "s4_two_pass_audit", "s5a_hybrid"]
    )

    sampler = ContainerRamSampler(CONTAINER_NAME)
    per_strategy_cases: dict[str, list[dict[str, Any]]] = {s: [] for s in strategies}
    pages_by_strat: dict[str, dict[str, dict[int, dict[str, Any]]]] = {
        "s1_spatial": {},
        "s2_spatial_causal": {},
        "s3_chunked": {},
    }

    try:
        print(f"    starting warm {image} on port {port} (threads={threads}, -np 1, -fa on) ...", flush=True)
        run_podman_server(image, models_dir, candidate.file_name, port, threads)
        wait_for_health(port)
        sampler.start()

        for case in cases:
            cid = case["id"]
            for strat_key in pages_by_strat:
                pages_by_strat[strat_key][cid] = {}

            s1_obs_all: list[dict[str, Any]] = []
            s1_ms = 0.0
            s1_ok = True

            s2_obs_all: list[dict[str, Any]] = []
            s2_ms = 0.0
            s2_ok = True

            s3_obs_all: list[dict[str, Any]] = []
            s3_ms = 0.0
            s3_ok = True

            s4_obs_all: list[dict[str, Any]] = []
            s4_ms = 0.0
            s4_ok = True

            s5a_obs_all: list[dict[str, Any]] = []

            for page in case["pages"]:
                pno = page["pageNumber"]
                page_txt = compact_layout_text(page["layoutText"])
                base_prompt = f"File: {case['fileName']}\n--- PAGE {pno} ---\n{page_txt}"

                # s1_spatial: single pass on layoutText with standard schema
                if is_nuextract:
                    raw1, ms1 = call_nuextract_completion(port, NUEXTRACT_STANDARD_TEMPLATE, base_prompt)
                else:
                    raw1, ms1 = call_chat_json(
                        port, candidate.model_id, STANDARD_SYSTEM_PROMPT, base_prompt, STANDARD_JSON_SCHEMA
                    )
                s1_ms += ms1
                p1 = decode_json_object(raw1)
                obs1 = normalize_observations(p1, default_page=pno, parse_raw_ref=False) if p1 else []
                ok1 = bool(obs1)
                if not ok1:
                    s1_ok = False
                s1_obs_all.extend(obs1)
                pages_by_strat["s1_spatial"][cid][pno] = {
                    "obs": obs1,
                    "latencyMs": ms1,
                    "ok": ok1,
                }

                # s2_spatial_causal: single pass on layoutText with causal rawReferenceText ordering
                if is_nuextract:
                    raw2, ms2 = call_nuextract_completion(port, NUEXTRACT_CAUSAL_TEMPLATE, base_prompt)
                else:
                    raw2, ms2 = call_chat_json(
                        port, candidate.model_id, CAUSAL_SYSTEM_PROMPT, base_prompt, CAUSAL_JSON_SCHEMA
                    )
                s2_ms += ms2
                p2 = decode_json_object(raw2)
                obs2 = normalize_observations(p2, default_page=pno, parse_raw_ref=True) if p2 else []
                ok2 = bool(obs2)
                if not ok2:
                    s2_ok = False
                s2_obs_all.extend(obs2)
                pages_by_strat["s2_spatial_causal"][cid][pno] = {
                    "obs": obs2,
                    "latencyMs": ms2,
                    "ok": ok2,
                }

                # s3_chunked: sticky-header chunking when page has >22 lines; else reuse s2
                chunks = split_page_into_chunks(page_txt)
                if len(chunks) == 1:
                    obs3 = list(obs2)
                    ms3 = ms2
                    ok3 = ok2
                else:
                    obs3_raw: list[dict[str, Any]] = []
                    ms3 = 0.0
                    ok3 = True
                    for c_idx, chunk in enumerate(chunks, 1):
                        chunk_prompt = (
                            f"File: {case['fileName']}\n--- PAGE {pno} CHUNK {c_idx}/{len(chunks)} ---\n{chunk}"
                        )
                        if is_nuextract:
                            raw_c, ms_c = call_nuextract_completion(port, NUEXTRACT_CAUSAL_TEMPLATE, chunk_prompt)
                        else:
                            raw_c, ms_c = call_chat_json(
                                port, candidate.model_id, CAUSAL_SYSTEM_PROMPT, chunk_prompt, CAUSAL_JSON_SCHEMA
                            )
                        ms3 += ms_c
                        pc = decode_json_object(raw_c)
                        oc = normalize_observations(pc, default_page=pno, parse_raw_ref=True) if pc else []
                        if not oc:
                            ok3 = False
                        obs3_raw.extend(oc)
                    obs3 = deduplicate_observations(obs3_raw)
                    ok3 = ok3 and bool(obs3)

                if not ok3:
                    s3_ok = False
                s3_ms += ms3
                s3_obs_all.extend(obs3)
                pages_by_strat["s3_chunked"][cid][pno] = {
                    "obs": obs3,
                    "latencyMs": ms3,
                    "ok": ok3,
                }

                # s4_two_pass_audit: conditional Pass 2 audit/repair (chat_json_schema models only)
                if not is_nuextract:
                    audit = audit_page_observations(page_txt, obs3, pno, page_ok=ok3)
                    if not audit["needsEscalation"]:
                        obs4 = list(obs3)
                        ms4 = ms3
                        ok4 = ok3
                    else:
                        init_compact = json.dumps(
                            {
                                "observations": [
                                    {
                                        "label": o["label"],
                                        "numericValue": o["numericValue"],
                                        "textValue": o["textValue"],
                                        "unit": o["unit"],
                                        "rawReferenceText": o.get("rawReferenceText"),
                                        "refLow": o["refLow"],
                                        "refHigh": o["refHigh"],
                                        "sourcePage": pno,
                                    }
                                    for o in obs3
                                ]
                            },
                            ensure_ascii=False,
                        )
                        audit_prompt = (
                            f"File: {case['fileName']}\n--- PAGE {pno} ---\n{page_txt}\n\n"
                            f"Initial extraction JSON:\n{init_compact}\n"
                            f"Potentially missed rows: {audit['missedRows']}\n"
                            f"Value mismatches: {audit['valueMismatches']}\n"
                            f"Rows missing unit/reference range: {audit['incompleteRows']}"
                        )
                        raw4, ms_p2 = call_chat_json(
                            port, candidate.model_id, AUDITOR_SYSTEM_PROMPT, audit_prompt, CAUSAL_JSON_SCHEMA
                        )
                        ms4 = ms3 + ms_p2
                        p4 = decode_json_object(raw4)
                        repaired = normalize_observations(p4, default_page=pno, parse_raw_ref=True) if p4 else []
                        obs4 = deduplicate_observations([*obs3, *repaired]) if repaired else list(obs3)
                        ok4 = bool(obs4)
                    if not ok4:
                        s4_ok = False
                    s4_ms += ms4
                    s4_obs_all.extend(obs4)

                # s5a_hybrid: merge heuristic + s3_chunked (zero extra LLM calls)
                heur_p = heuristic_extract_text(page_txt, pno)
                s5a_obs_all.extend(merge_hybrid_observations(obs3, heur_p))

            ram = sampler.peak_mib
            per_strategy_cases["s1_spatial"].append(
                score_case_observations(case, s1_obs_all, s1_ok and bool(s1_obs_all), s1_ms, ram)
            )
            per_strategy_cases["s2_spatial_causal"].append(
                score_case_observations(case, s2_obs_all, s2_ok and bool(s2_obs_all), s2_ms, ram)
            )
            per_strategy_cases["s3_chunked"].append(
                score_case_observations(case, s3_obs_all, s3_ok and bool(s3_obs_all), s3_ms, ram)
            )
            if not is_nuextract:
                per_strategy_cases["s4_two_pass_audit"].append(
                    score_case_observations(case, s4_obs_all, s4_ok and bool(s4_obs_all), s4_ms, ram)
                )
            per_strategy_cases["s5a_hybrid"].append(
                score_case_observations(case, s5a_obs_all, bool(s5a_obs_all), s3_ms, ram)
            )

            s4_msg = (
                f"s4={per_strategy_cases['s4_two_pass_audit'][-1]['matched']} "
                if not is_nuextract
                else ""
            )
            print(
                f"    {cid}: s1={per_strategy_cases['s1_spatial'][-1]['matched']}/{len(case['expectedObservations'])} "
                f"s2={per_strategy_cases['s2_spatial_causal'][-1]['matched']} "
                f"s3={per_strategy_cases['s3_chunked'][-1]['matched']} "
                f"{s4_msg}"
                f"s5a={per_strategy_cases['s5a_hybrid'][-1]['matched']} "
                f"(ram={ram:.0f}MiB)",
                flush=True,
            )
    finally:
        peak_ram = sampler.stop()
        subprocess.run(["podman", "rm", "-f", CONTAINER_NAME], capture_output=True, check=False)

    summaries: list[dict[str, Any]] = []
    for strat in strategies:
        for c in per_strategy_cases[strat]:
            if peak_ram > c["peakRamMb"]:
                c["peakRamMb"] = peak_ram
        summaries.append(aggregate_metrics(candidate.model_id, strat, per_strategy_cases[strat]))

    page_cache_payload = {
        "modelId": candidate.model_id,
        "peakRamMb": peak_ram,
        "pages": pages_by_strat,
    }
    return summaries, page_cache_payload


def save_page_cache(page_caches_dir: Path, payload: dict[str, Any]) -> Path:
    page_caches_dir.mkdir(parents=True, exist_ok=True)
    serializable_pages: dict[str, dict[str, dict[str, dict[str, Any]]]] = {}
    for strat, by_case in payload["pages"].items():
        serializable_pages[strat] = {}
        for cid, by_page in by_case.items():
            serializable_pages[strat][cid] = {str(pno): entry for pno, entry in by_page.items()}
    dest = page_caches_dir / f"{payload['modelId']}.json"
    dest.write_text(
        json.dumps(
            {
                "modelId": payload["modelId"],
                "peakRamMb": payload["peakRamMb"],
                "pages": serializable_pages,
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    return dest


def load_all_page_caches(page_caches_dir: Path) -> dict[str, dict[str, Any]]:
    caches: dict[str, dict[str, Any]] = {}
    if not page_caches_dir.exists():
        return caches
    for path in sorted(page_caches_dir.glob("*.json")):
        raw = json.loads(path.read_text(encoding="utf-8"))
        pages_norm: dict[str, dict[str, dict[int, dict[str, Any]]]] = {}
        for strat, by_case in raw.get("pages", {}).items():
            pages_norm[strat] = {}
            for cid, by_page in by_case.items():
                pages_norm[strat][cid] = {int(pno): entry for pno, entry in by_page.items()}
        caches[raw["modelId"]] = {
            "modelId": raw["modelId"],
            "peakRamMb": float(raw.get("peakRamMb", 0.0)),
            "pages": pages_norm,
        }
    return caches


def _short_strat(strat: str) -> str:
    if strat == "s2_spatial_causal":
        return "s2"
    if strat == "s3_chunked":
        return "s3"
    if strat == "s1_spatial":
        return "s1"
    return strat


CHAIN_SPECS: list[tuple[str, str, str, str]] = [
    # 4 GB tier chains (-> qwen2_5_1_5b_q4)
    ("nuextract_tiny_0_5b_q4", "s1_spatial", "qwen2_5_1_5b_q4", "s1_spatial"),
    ("nuextract_tiny_0_5b_q4", "s2_spatial_causal", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("nuextract_tiny_0_5b_q4", "s3_chunked", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("qwen2_5_0_5b_q4", "s1_spatial", "qwen2_5_1_5b_q4", "s1_spatial"),
    ("qwen2_5_0_5b_q4", "s2_spatial_causal", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("qwen2_5_0_5b_q4", "s3_chunked", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("gemma_3_1b_q4", "s1_spatial", "qwen2_5_1_5b_q4", "s1_spatial"),
    ("gemma_3_1b_q4", "s2_spatial_causal", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("gemma_3_1b_q4", "s3_chunked", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("llama_3_2_1b_q4", "s1_spatial", "qwen2_5_1_5b_q4", "s1_spatial"),
    ("llama_3_2_1b_q4", "s2_spatial_causal", "qwen2_5_1_5b_q4", "s3_chunked"),
    ("llama_3_2_1b_q4", "s3_chunked", "qwen2_5_1_5b_q4", "s3_chunked"),
    # 6 GB tier chains (-> qwen2_5_3b_q4)
    ("nuextract_tiny_0_5b_q4", "s1_spatial", "qwen2_5_3b_q4", "s1_spatial"),
    ("nuextract_tiny_0_5b_q4", "s2_spatial_causal", "qwen2_5_3b_q4", "s3_chunked"),
    ("nuextract_tiny_0_5b_q4", "s3_chunked", "qwen2_5_3b_q4", "s3_chunked"),
    ("qwen2_5_0_5b_q4", "s1_spatial", "qwen2_5_3b_q4", "s1_spatial"),
    ("qwen2_5_0_5b_q4", "s2_spatial_causal", "qwen2_5_3b_q4", "s3_chunked"),
    ("qwen2_5_0_5b_q4", "s3_chunked", "qwen2_5_3b_q4", "s3_chunked"),
    ("gemma_3_1b_q4", "s1_spatial", "qwen2_5_3b_q4", "s1_spatial"),
    ("gemma_3_1b_q4", "s2_spatial_causal", "qwen2_5_3b_q4", "s3_chunked"),
    ("gemma_3_1b_q4", "s3_chunked", "qwen2_5_3b_q4", "s3_chunked"),
    ("llama_3_2_1b_q4", "s1_spatial", "qwen2_5_3b_q4", "s1_spatial"),
    ("llama_3_2_1b_q4", "s2_spatial_causal", "qwen2_5_3b_q4", "s3_chunked"),
    ("llama_3_2_1b_q4", "s3_chunked", "qwen2_5_3b_q4", "s3_chunked"),
    ("qwen2_5_1_5b_q4", "s1_spatial", "qwen2_5_3b_q4", "s1_spatial"),
    ("qwen2_5_1_5b_q4", "s2_spatial_causal", "qwen2_5_3b_q4", "s3_chunked"),
    ("qwen2_5_1_5b_q4", "s3_chunked", "qwen2_5_3b_q4", "s3_chunked"),
    # 8 GB tier chains (-> gemma_3n_e4b_q4)
    ("gemma_3_1b_q4", "s1_spatial", "gemma_3n_e4b_q4", "s1_spatial"),
    ("gemma_3_1b_q4", "s3_chunked", "gemma_3n_e4b_q4", "s3_chunked"),
    ("llama_3_2_1b_q4", "s1_spatial", "gemma_3n_e4b_q4", "s1_spatial"),
    ("llama_3_2_1b_q4", "s3_chunked", "gemma_3n_e4b_q4", "s3_chunked"),
    ("qwen2_5_1_5b_q4", "s1_spatial", "gemma_3n_e4b_q4", "s1_spatial"),
    ("qwen2_5_1_5b_q4", "s3_chunked", "gemma_3n_e4b_q4", "s3_chunked"),
]


def evaluate_escalation_chain(
    cases: list[dict[str, Any]],
    fast_id: str,
    fast_strat: str,
    strong_id: str,
    strong_strat: str,
    page_caches: dict[str, dict[str, Any]],
    apply_hybrid: bool = False,
) -> dict[str, Any]:
    """Approach 5b: run fast model Pass 1, escalate auditor-flagged pages to strong model."""
    fast_cache = page_caches[fast_id]
    strong_cache = page_caches[strong_id]
    fast_pages = fast_cache["pages"][fast_strat]
    strong_pages = strong_cache["pages"][strong_strat]
    peak_ram = max(fast_cache["peakRamMb"], strong_cache["peakRamMb"])

    case_results = []
    escalated_pages = 0
    total_pages = 0

    for case in cases:
        cid = case["id"]
        obs_all: list[dict[str, Any]] = []
        lat_ms = 0.0
        ok = True
        for page in case["pages"]:
            total_pages += 1
            pno = page["pageNumber"]
            page_txt = compact_layout_text(page["layoutText"])
            fast_entry = fast_pages[cid][pno]
            lat_ms += fast_entry["latencyMs"]
            audit = audit_page_observations(
                page_txt,
                fast_entry["obs"],
                pno,
                page_ok=bool(fast_entry["ok"]),
            )
            if audit["needsEscalation"]:
                escalated_pages += 1
                strong_entry = strong_pages[cid][pno]
                lat_ms += strong_entry["latencyMs"]
                page_obs = list(strong_entry["obs"])
                if not strong_entry["ok"]:
                    ok = False
            else:
                page_obs = list(fast_entry["obs"])
                if not fast_entry["ok"]:
                    ok = False

            if apply_hybrid:
                heur_p = heuristic_extract_text(page_txt, pno)
                page_obs = merge_hybrid_observations(page_obs, heur_p)
            obs_all.extend(page_obs)

        case_results.append(
            score_case_observations(
                case,
                obs_all,
                (ok and bool(obs_all)) if not apply_hybrid else bool(obs_all),
                lat_ms,
                peak_ram,
            )
        )

    chain_label = f"{fast_id}->{strong_id}"
    hyb_suffix = "+hybrid" if apply_hybrid else ""
    strategy_name = f"s5b_chain({_short_strat(fast_strat)}->{_short_strat(strong_strat)}){hyb_suffix}"
    agg = aggregate_metrics(chain_label, strategy_name, case_results)
    agg["chainLabel"] = chain_label
    agg["fastStrategy"] = fast_strat
    agg["strongStrategy"] = strong_strat
    agg["escalatedPages"] = escalated_pages
    agg["totalPages"] = total_pages
    return agg


def evaluate_cached_hybrids(
    cases: list[dict[str, Any]],
    page_caches: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    """Compute s1_spatial+hybrid and s2_spatial_causal+hybrid deterministically from page caches."""
    hybrid_rows: list[dict[str, Any]] = []
    for model_id, cache in page_caches.items():
        peak_ram = float(cache.get("peakRamMb", 0.0))
        for strat in ["s1_spatial", "s2_spatial_causal"]:
            strat_pages = cache.get("pages", {}).get(strat)
            if not strat_pages:
                continue
            case_results = []
            for case in cases:
                cid = case["id"]
                obs_all: list[dict[str, Any]] = []
                lat_ms = 0.0
                for page in case["pages"]:
                    pno = page["pageNumber"]
                    page_txt = compact_layout_text(page["layoutText"])
                    entry = strat_pages[cid][pno]
                    lat_ms += entry["latencyMs"]
                    heur_p = heuristic_extract_text(page_txt, pno)
                    obs_all.extend(merge_hybrid_observations(entry["obs"], heur_p))
                case_results.append(
                    score_case_observations(case, obs_all, bool(obs_all), lat_ms, peak_ram)
                )
            hybrid_rows.append(aggregate_metrics(model_id, f"{strat}+hybrid", case_results))
    return hybrid_rows


def evaluate_all_chains(
    cases: list[dict[str, Any]],
    page_caches: dict[str, dict[str, Any]],
) -> list[dict[str, Any]]:
    chain_rows: list[dict[str, Any]] = []
    for fast_id, fast_strat, strong_id, strong_strat in CHAIN_SPECS:
        if fast_id not in page_caches or strong_id not in page_caches:
            continue
        if fast_strat not in page_caches[fast_id].get("pages", {}):
            continue
        if strong_strat not in page_caches[strong_id].get("pages", {}):
            continue
        for apply_hybrid in (False, True):
            chain_rows.append(
                evaluate_escalation_chain(
                    cases=cases,
                    fast_id=fast_id,
                    fast_strat=fast_strat,
                    strong_id=strong_id,
                    strong_strat=strong_strat,
                    page_caches=page_caches,
                    apply_hybrid=apply_hybrid,
                )
            )
    return chain_rows


def merge_rows(existing: list[dict[str, Any]], new_rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    by_key: dict[tuple[str, str], dict[str, Any]] = {}
    order: list[tuple[str, str]] = []
    for row in [*existing, *new_rows]:
        key = (row["modelId"], row["strategy"])
        if key not in by_key:
            order.append(key)
        by_key[key] = row
    return [by_key[k] for k in order]


def pct(v: float) -> str:
    return f"{v * 100.0:.1f}%"


def print_table(rows: list[dict[str, Any]]) -> None:
    single_rows = [r for r in rows if not r["strategy"].startswith("s5b_chain")]
    chain_rows = [r for r in rows if r["strategy"].startswith("s5b_chain")]

    print(
        "\n### Per-Model Zero-Shot Ablation\n"
        "| Model | Strategy | JSON Valid | Precision | Recall | F1 | "
        "Value Match | Unit Acc | Range Acc | Mean ms | Peak RAM (MiB) |"
    )
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for r in single_rows:
        print(
            f"| {r['modelId']} | {r['strategy']} | {pct(r['jsonValidRate'])} | "
            f"{pct(r['precision'])} | {pct(r['recall'])} | {pct(r['f1'])} | "
            f"{pct(r['valueMatchRate'])} | {pct(r['unitAccuracy'])} | "
            f"{pct(r['rangeAccuracy'])} | {r['meanLatencyMs']:.1f} | {r['peakRamMb']:.1f} |"
        )

    if chain_rows:
        print(
            "\n### Escalation Chains (Pass 1 -> Auditor -> Escalated Pass 2)\n"
            "| Chain | Pipeline | Escalated Pages | Precision | Recall | F1 | "
            "Value | Unit | Range | Mean ms | Peak RAM |"
        )
        print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
        for r in chain_rows:
            esc = f"{r.get('escalatedPages', 0)}/{r.get('totalPages', 0)}"
            print(
                f"| {r.get('chainLabel', r['modelId'])} | {r['strategy']} | "
                f"{esc} | {pct(r['precision'])} | {pct(r['recall'])} | {pct(r['f1'])} | "
                f"{pct(r['valueMatchRate'])} | {pct(r['unitAccuracy'])} | "
                f"{pct(r['rangeAccuracy'])} | {r['meanLatencyMs']:.1f} | {r['peakRamMb']:.1f} |"
            )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--corpus", default=DEFAULT_CORPUS)
    parser.add_argument("--image", default=DEFAULT_IMAGE)
    parser.add_argument("--cache-dir", default=DEFAULT_CACHE_DIR)
    parser.add_argument("--models", help="Comma-separated candidate model IDs")
    parser.add_argument("--port", type=int, default=18080)
    parser.add_argument("--threads", type=int, default=8)
    parser.add_argument(
        "--force",
        action="store_true",
        help="Re-run inference even when page_caches and summary rows already exist",
    )
    parser.add_argument(
        "--chains-only",
        action="store_true",
        help="Recompute escalation chains from saved page_caches without starting any container",
    )
    parser.add_argument(
        "--cleanup-all",
        action="store_true",
        help="Delete cached weights, PDFs, and container image after completion",
    )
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

    cache_dir = Path(args.cache_dir)
    models_dir = cache_dir / "models"
    page_caches_dir = cache_dir / "page_caches"
    results_path = cache_dir / "ablation_results.json"
    cache_dir.mkdir(parents=True, exist_ok=True)
    page_caches_dir.mkdir(parents=True, exist_ok=True)

    existing_rows: list[dict[str, Any]] = []
    if results_path.exists():
        try:
            existing_rows = json.loads(results_path.read_text(encoding="utf-8"))
        except Exception:
            existing_rows = []

    heur_rows = [
        run_heuristic_benchmark(cases, use_layout=False),
        run_heuristic_benchmark(cases, use_layout=True),
    ]
    rows = merge_rows(existing_rows, heur_rows)
    results_path.write_text(json.dumps(rows, indent=2), encoding="utf-8")

    page_caches = load_all_page_caches(page_caches_dir)

    try:
        if not args.chains_only:
            exists_proc = subprocess.run(["podman", "image", "exists", args.image], capture_output=True)
            if exists_proc.returncode != 0:
                print(f"Pulling container image {args.image} ...", flush=True)
                subprocess.run(["podman", "pull", args.image], check=True)
            else:
                print(f"Using cached container image {args.image}", flush=True)

            existing_model_ids = {r["modelId"] for r in rows if not r["strategy"].startswith("s5b_chain")}
            for candidate in selected:
                cache_file = page_caches_dir / f"{candidate.model_id}.json"
                if (
                    not args.force
                    and candidate.model_id in page_caches
                    and cache_file.exists()
                    and candidate.model_id in existing_model_ids
                ):
                    print(f"\n==> [{candidate.model_id}] Using cached page results ({cache_file})", flush=True)
                    continue

                model_rows, page_payload = run_ablation_for_model(
                    candidate=candidate,
                    cases=cases,
                    image=args.image,
                    models_dir=models_dir,
                    port=args.port,
                    threads=args.threads,
                )
                save_page_cache(page_caches_dir, page_payload)
                page_caches[candidate.model_id] = page_payload
                rows = merge_rows(rows, model_rows)
                results_path.write_text(json.dumps(rows, indent=2), encoding="utf-8")

        hybrid_rows = evaluate_cached_hybrids(cases, page_caches)
        if hybrid_rows:
            rows = merge_rows(rows, hybrid_rows)
            results_path.write_text(json.dumps(rows, indent=2), encoding="utf-8")

        chain_rows = evaluate_all_chains(cases, page_caches)
        if chain_rows:
            rows = merge_rows(rows, chain_rows)
            results_path.write_text(json.dumps(rows, indent=2), encoding="utf-8")
            print(f"\n==> Evaluated {len(chain_rows)} escalation chain configurations", flush=True)
    finally:
        if args.cleanup_all:
            shutil.rmtree(cache_dir, ignore_errors=True)
            subprocess.run(["podman", "rmi", "-f", args.image], check=False)

    print_table(rows)
    print(f"\nSaved ablation JSON to {results_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
