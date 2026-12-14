# On-Device Model Benchmark & Hardware-Adaptive Tiering

This document records the reproducible extraction benchmark and finalized `LocalModelCatalog` tiering for **OpenHealth** (`T6.5`).

## 1. Reproducible Benchmark Corpus

The benchmark corpus lives in [`tool/benchmark/corpus/public_anonymized_lab_reports.json`](../tool/benchmark/corpus/public_anonymized_lab_reports.json) and contains **5 anonymized clinical lab report cases (35 ground-truth observations)** across five layout categories:

1. `us_cmp_cbc_lipid_tabular` (`clean_tabular`, 13 obs): Public anonymized US CBC + CMP + Lipid Panel tabular layout.
2. `labcorp_thyroid_glycemic_flags` (`flagged_tabular`, 6 obs): Anonymized LabCorp-style panel with abnormal `H`/`HIGH` flags and upper-bound ranges.
3. `eu_synlab_si_multipage` (`pipe_multipage_si`, 6 obs): Multi-page pipe-delimited European SI-unit report (`g/L`, `umol/L`, `mmol/L`, `mmol/mol`, `pmol/L`) plus qualitative urine ketones.
4. `indian_lab_method_annotated` (`method_wrapped`, 5 obs): Method-annotated analytes (`FBS (Hexokinase)`, `HbA1c = 5.9 %`, wrapped multi-line `Thyroid Stimulating Hormone (Chemiluminescence)`).
5. `ocr_noisy_scanned_report` (`ocr_noisy_narrative`, 5 obs): OCR-degraded scanned discharge summary with narrative prose (`WBC count measured at ...`, `ALT was 31 U/L ... and AST was 28 U/L`).

## 2. Measured Heuristic Baseline Results

Command executed:

```bash
dart run tool/benchmark/run_benchmark.dart
```

### Aggregate Baseline Metrics

| Extractor / Model | Cases | JSON Valid | Precision | Recall | F1 | Value Match | Unit Acc | Range Acc | Mean ms | P95 ms | RSS MB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `heuristic_baseline` | 5 | 100.0% | 84.4% | 77.1% | 80.6% | 100.0% | 96.2% | 96.2% | 4.67 | 17.28 | 216.0 |

### Per-Case Breakdown (`heuristic_baseline`)

| Case ID | Matched / Expected | Extracted | Value Exact | Unit Acc | Range Acc | Latency (ms) | Primary Bottleneck |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `us_cmp_cbc_lipid_tabular` | 13 / 13 | 13 | 13 / 13 | 12 / 13 | 12 / 13 | 17.28 | Single-space `mL/min/1.73m2 >= 60` |
| `labcorp_thyroid_glycemic_flags` | 6 / 6 | 6 | 6 / 6 | 6 / 6 | 6 / 6 | 1.53 | Clean |
| `eu_synlab_si_multipage` | 6 / 6 | 6 | 6 / 6 | 5 / 5 | 5 / 5 | 2.54 | Clean |
| `indian_lab_method_annotated` | 0 / 5 | 4 | 0 / 0 | 0 / 0 | 0 / 0 | 1.11 | Method parentheses & wrapped lines break regex label matching |
| `ocr_noisy_scanned_report` | 2 / 5 | 3 | 2 / 2 | 2 / 2 | 2 / 2 | 0.87 | Multi-analyte prose & inline connectors (`and`) |

**Key Takeaway**: The deterministic baseline is sub-5 ms and achieves 100% recall on structured tabular and pipe-delimited reports, while losing recall on wrapped/method-annotated layouts and noisy OCR prose—precisely the gap addressed by schema-constrained local LLMs and learned layout templates (`T8`).

## 3. Finalized `LocalModelCatalog` & Hardware-Adaptive Tiering

`ModelCompatibilityEvaluator` classifies every catalog model as `recommended`, `supported`, or `unsupported(reason)` against live `DeviceCapability` (`totalRamMb`, `availableRamMb`, `freeStorageMb`, `isLowRamDevice`, `socModel`).

| Model ID | Display Name | Modality | Quant | File Size | Min Total RAM | Min Avail RAM | Min Free Storage | Est. Peak RSS | Tier |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| `nuextract_tiny_0_5b_q4` | NuExtract 1.5 Tiny 0.5B | Text | `Q4_K_M` | 398 MB | 2 GB (2048 MB) | 768 MB | 1 GB (1024 MB) | ~680 MB | `ultraLight` |
| `smoldocling_256m_q4` | SmolDocling 256M Vision | VLM | `i1-Q4_K_S` | 128 MB | 3 GB (3072 MB) | 1024 MB | 1 GB (1024 MB) | ~900 MB | `lightweight` |
| `qwen2_5_1_5b_q4` | Qwen 2.5 1.5B Instruct | Text | `Q4_K_M` | 1.04 GiB | 4 GB (4096 MB) | 1600 MB | 2 GB (2048 MB) | ~1550 MB | `lightweight` |
| `qwen2_5_3b_q4` | Qwen 2.5 3B Instruct | Text | `Q4_K_M` | 1.96 GiB | 6 GB (6144 MB) | 2800 MB | 3.5 GB (3584 MB) | ~2650 MB | `balanced` |
| `nuextract_1_5_3_8b_q4` | NuExtract 1.5 3.8B | Text | `Q4_K_M` | 2.23 GiB | 6 GB (6144 MB) | 3000 MB | 4 GB (4096 MB) | ~2950 MB | `balanced` |
| `phi4_mini_3_8b_q4` | Phi-4 Mini Instruct 3.8B | Text | `Q4_K_M` | 2.32 GiB | 6 GB (6144 MB) | 3200 MB | 4 GB (4096 MB) | ~3100 MB | `highCapacity` |
| `gemma_3n_e4b_q4` | Gemma 3n E4B Multimodal | VLM | `Q4_K_M` | 4.23 GiB | 8 GB (8192 MB) | 4600 MB | 6 GB (6144 MB) | ~4500 MB | `flagship` |

### Device Profile Selection Matrix

- **< 2 GB RAM** (or `< 768 MB` available RAM / `< 1 GB` free storage): All local LLMs marked `unsupported`; pipeline routes deterministically to `HeuristicReportExtractor` (and optional BYOK if opted in).
- **2 GB RAM (`isLowRamDevice: true`)**: Recommends `nuextract_tiny_0_5b_q4`; disables all `>= 3 GB` / non-`ultraLight` models.
- **4 GB RAM**: Recommends `qwen2_5_1_5b_q4`; marks `nuextract_tiny_0_5b_q4` and `smoldocling_256m_q4` as `supported`; disables 6 GB+ and 8 GB+ models.
- **6 GB RAM (healthy memory)**: Recommends `phi4_mini_3_8b_q4`; marks `qwen2_5_3b_q4` and `nuextract_1_5_3_8b_q4` as `supported`; disables `gemma_3n_e4b_q4`. Under memory pressure (`availableRamMb` between 2800 and 2999 MB), automatically downgrades recommendation to `qwen2_5_3b_q4` and gates higher-RAM models.
- **8 GB+ Flagship RAM**: Recommends `gemma_3n_e4b_q4` when `availableRamMb >= 4600` and `freeStorageMb >= 6144`.

## 4. Live Local LLM Benchmark Execution

`llama-server` / `ollama` was not installed on the current CI/dev host, so live GGUF inference metrics were not recorded here. To reproduce live model comparisons on any workstation with `llama.cpp` (`llama-server`) and append results directly through `ExtractionBenchmarkEvaluator`:

```bash
# Example: benchmark NuExtract 1.5 Tiny Q4_K_M served locally by llama.cpp
llama-server -m NuExtract-1.5-tiny.Q4_K_M.gguf --port 8080 -c 4096
dart run tool/benchmark/run_benchmark.dart \
  --endpoint http://127.0.0.1:8080/v1/chat/completions \
  --model nuextract_tiny_0_5b_q4
```
