# On-Device Model Benchmark & Hardware-Adaptive Tiering

This document records the live containerized benchmark of **OpenHealth** (`T6.5`) across **6 real-world digital (text-bearing) PDF laboratory reports downloaded from public diagnostic providers across 5 countries** (81 ground-truth observations total; scanned/OCR documents excluded).

## 1. Real-World Multi-Country Digital PDF Corpus

Stored in [`tool/benchmark/corpus/real_digital_lab_reports.json`](../tool/benchmark/corpus/real_digital_lab_reports.json), extracted directly via `pypdf.PdfReader`:

| Case ID | Country | Provider | Layout & Unit Characteristics | Ground Truth Obs | Source URL |
| --- | --- | --- | --- | ---: | --- |
| `usa_labcorp_cbc_cmp` | USA | LabCorp | Fixed-width enterprise table, `x10E3/uL`, `Not Estab.`, trailing lab code `01`, `>59` cutoff | 25 | `https://sa1s3.patientpop.com/assets/docs/84400.pdf` |
| `india_drlogy_cbc` | India | Drlogy Pathology Lab | Reordered PDF text stream (indices at top, CBC below), `High`/`Low` flags, `mill/cumm`, `cumm`, `cells/mcL` | 19 | `https://images.drlogy.com/assets/uploads/lab/pdf/CBC-absolute-count-test-report-format-example-sample-template-Drlogy-lab-report.pdf` |
| `india_labsmart_lft` | India | Labsmart LIS | Vertical cell-per-line layout, `U/I` unit typo, interpretation essay & footer metadata | 10 | `https://www.labsmartlis.com/pdf/pathology/lft-report-format.pdf` |
| `uk_randox_si_cards` | UK | Randox Health | Pages 4–5 narrative card blocks, UK spelling (`Haemoglobin`), `10¹²/L`, `10⁹/L`, `mmol/l`, `≥5.0<5.0` | 7 | `https://agpharmacy.co.uk/wp-content/uploads/2024/12/HSC5-Randox-Basic-Screen-Example-Report.pdf` |
| `my_innoquest_bilingual_si` | Malaysia (APAC) | Innoquest / Gribbles | 3 pages, bilingual English/Chinese labels, SI units (`mmol/L`, `umol/L`), dual `%`+`mmol/mol`, guideline cutoff tables | 14 | `https://www.innoquest.com.my/wp-content/uploads/Sample-Lab-Report-DBTICBM.pdf` |
| `au_une_lft_si` | Australia | UNE Pathology | Inline clinical LFT table with SI units (`g/L`, `U/L`, `mmol/L`) | 6 | `https://mylearn.une.edu.au/pluginfile.php/2667615/mod_page/content/21/WP03_S2_CM18_LFT_fn.pdf` |

*(Note: Public New Zealand community labs such as Labtests Auckland / Awanui gate sample patient result PDFs behind clinician/patient portals; NZ reference-interval documentation confirms the same Commonwealth SI units—`g/L`, `10^9/L`, `umol/L`, `mmol/L`—covered across the UK, Malaysia/APAC, and Australia samples above.)*

## 2. Live Containerized Benchmark Results (`ghcr.io/ggml-org/llama.cpp:server` on CPU, 16 threads, `-c 8192`)

Command executed:

```bash
python3 tool/benchmark/run_benchmark.py --remove-image
```

### Aggregate Model Comparison

| Model / Extractor | Status | JSON Valid | Precision | Recall | F1 | Value Match | Unit Acc | Range Acc | Mean ms | P95 ms | Peak RAM (MiB) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `heuristic_baseline` | ok | 50.0% | 95.8% | 56.8% | 71.3% | 100.0% | 58.7% | 55.0% | 3.7 | 20.4 | 0.0 |
| `nuextract_tiny_0_5b_q4` | ok | 16.7% | 75.0% | 7.4% | 13.5% | 100.0% | 0.0% | 0.0% | 9,973.2 | 15,131.1 | 342.6 |
| `qwen2_5_1_5b_q4` | ok | 100.0% | 85.5% | 87.7% | 86.6% | 97.2% | 92.9% | 87.1% | 73,170.1 | 123,288.4 | 1,359.9 |
| **`qwen2_5_3b_q4`** | **ok** | **100.0%** | **98.7%** | **93.8%** | **96.2%** | **98.7%** | **98.7%** | **59.7%** | **85,505.2** | **150,691.2** | **2,147.7** |
| `nuextract_1_5_3_8b_q4` | ok | 66.7% | 71.4% | 49.4% | 58.4% | 97.5% | 76.9% | 92.3% | 137,206.1 | 200,389.9 | 9,765.6 |
| `phi4_mini_3_8b_q4` | ok | 100.0% | 98.4% | 77.8% | 86.9% | 100.0% | 82.3% | 48.3% | 91,764.1 | 163,046.5 | 3,726.0 |
| **`gemma_3n_e4b_q4`** | **ok** | **100.0%** | **100.0%** | **92.6%** | **96.2%** | **98.7%** | **73.0%** | **94.4%** | **151,712.4** | **224,287.0** | **3,010.7** |

### Per-Case Matched Observations (`matched / expected`)

| Case ID | Heuristic | NuExtract Tiny 0.5B | Qwen 2.5 1.5B | Qwen 2.5 3B | NuExtract 1.5 3.8B | Phi-4 Mini 3.8B | Gemma 3n E4B |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `usa_labcorp_cbc_cmp` (25) | 25 / 25 | 0 / 25 | 22 / 25 | **25 / 25** | 0 / 25 *(truncated)* | 12 / 25 | 19 / 25 |
| `india_drlogy_cbc` (19) | 18 / 19 | 0 / 19 | 14 / 19 | 14 / 19 | 17 / 19 | 14 / 19 | **19 / 19** |
| `india_labsmart_lft` (10) | 0 / 10 | 0 / 10 | **10 / 10** | **10 / 10** | **10 / 10** | **10 / 10** | **10 / 10** |
| `uk_randox_si_cards` (7) | 0 / 7 | 0 / 7 | **7 / 7** | **7 / 7** | **7 / 7** | **7 / 7** | **7 / 7** |
| `my_innoquest_bilingual_si` (14) | 3 / 14 | 0 / 14 | 12 / 14 | **14 / 14** | 0 / 14 *(p2 empty)* | **14 / 14** | **14 / 14** |
| `au_une_lft_si` (6) | 0 / 6 | **6 / 6** | **6 / 6** | **6 / 6** | **6 / 6** | **6 / 6** | **6 / 6** |

## 3. Key Empirical Findings

1. **Why instruct-tuned models need the JSON field contract in `systemPrompt`**: Relying solely on `response_format: json_schema` without naming the exact keys in `systemPrompt` and setting `additionalProperties: false` caused instruct models to guess field names (e.g., `result` instead of `numericValue`) and fail validation. Embedding the compact schema in `LlmExtractionJsonParser.systemPrompt` lifted `Qwen 2.5 1.5B` and `3B` to **100% JSON validity**.
2. **`Qwen 2.5 3B Instruct` is the clear 6 GB winner**: Scored **96.2% F1** (76/81 matched, **98.7% unit accuracy**, **100% JSON validity**) at only **2.15 GiB** peak container RAM—outperforming both `Phi-4 Mini 3.8B` (86.9% F1, 3.73 GiB RAM) and `NuExtract 1.5 3.8B` (58.4% F1, 9.77 GiB RAM at 8K context due to non-GQA KV cache and verbose pretty-printed JSON truncation on 25-row LabCorp pages).
3. **`Gemma 3n E4B` leads complex extraction & ranges**: Achieved **100.0% precision**, **96.2% F1**, and **94.4% reference-range accuracy**—the only model to extract all **19/19** observations (including the reordered top `BLOOD INDICES` block) from the India Drlogy CBC PDF—at **3.01 GiB** text-mode peak RAM.
4. **`NuExtract 1.5 Tiny 0.5B` struggles on real multi-panel PDFs**: Only reliable on short single-panel tables (`6/6` on AU UNE); returned empty arrays on dense 2,000–4,000-char real PDF pages, confirming that 2 GB devices should prefer deterministic heuristics + learned templates (`T8`) over 0.5B local inference unless necessary.

## 4. Finalized `LocalModelCatalog` Hardware-Adaptive Tiers & Profiles

Devices with `< 4 GB` RAM or flagged `isLowRamDevice` map to **`DeviceExtractionProfile.byokOnly`** (no local LLM processing; uses deterministic table heuristics + optional user-configured BYOK provider). Local inference is enabled starting at `4 GB` RAM with the shared spatial + causal + conditional sticky-header chunking fallback + deterministic hybrid merge pipeline:

| Profile / Tier | Model ID | Modality | Quant | File Size | Min Total RAM | Min Avail RAM | Min Free Storage | Est. Peak RAM | Rank |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `byokOnly` *(Ultra-Light)* | *No local LLM (BYOK + heuristics)* | — | — | 0 MB | < 4 GB (< 4096 MB) | — | — | 0 MB | — |
| `lightweight` *(4 GB scanned)* | `smoldocling_256m_q4` | VLM | `i1-Q4_K_S` | 116 MiB | 4 GB (4096 MB) | 1024 MB | 1 GB (1024 MB) | ~900 MB | 15 |
| `lightweight` *(4 GB)* | `qwen2_5_1_5b_q4` | Text | `Q4_K_M` | 1.04 GiB | 4 GB (4096 MB) | 1600 MB | 2 GB (2048 MB) | ~1400 MB | 20 |
| `balanced` *(6 GB)* | `qwen2_5_3b_q4` | Text | `Q4_K_M` | 1.96 GiB | 6 GB (6144 MB) | 2800 MB | 3.5 GB (3584 MB) | ~2150 MB | 40 |
| `flagship` *(8 GB+)* | `gemma_3n_e4b_q4` | VLM | `Q4_K_M` | 4.23 GiB | 8 GB (8192 MB) | 4600 MB | 6 GB (6144 MB) | ~3011 MB | 50 |

## 5. Zero-Shot Extraction Pipeline Ablation & Cheap-Model Escalation Chains

To determine which zero-shot multi-step techniques improve real-world extraction across the 6 multi-country PDFs (9 pages total, 81 expected observations) without adding brittle few-shot examples, we ran [`tool/benchmark/run_benchmark.py`](../tool/benchmark/run_benchmark.py) with single-slot inference (`-c 8192 -np 1 -fa on -t 8`) across 8 models (`0.5B` through `E4B`) and cached per-page predictions to score 66 escalation-chain configurations.

### Strategies Evaluated (Zero-Shot, Cumulative)

- **`layout_heuristic`**: Coordinate-sorted `pypdf` `layoutText` + regex table parser (`0 ms` LLM cost).
- **`s1_spatial`**: Single-pass per page on compact `layoutText` with standard JSON schema.
- **`s2_spatial_causal`**: Approach 1 + causal schema requiring exact `rawReferenceText` before `refLow`/`refHigh` plus deterministic range parsing.
- **`s3_chunked`**: Approaches 1 + 2 + sticky-header overlapping chunking on pages > 22 non-empty lines (`s2` reused on shorter pages).
- **`s4_two_pass_audit`**: Approaches 1 + 2 + 3 + deterministic page auditor triggering Pass 2 repair on the same model.
- **`s5a_hybrid` / `+hybrid`**: Merging `layout_heuristic` onto LLM output (adds missed canonical analytes and backfills missing units/ranges at 0 extra LLM calls). Evaluable on top of `s1`, `s2`, `s3`, or `s5b`.
- **`s5b_chain(fast->strong)`**: Fast model Pass 1 → deterministic auditor → escalate flagged pages only to stronger model (sequential load/unload; peak RAM = `max(fast, strong)`).

### Per-Model Zero-Shot Ablation Results

| Model | Strategy | JSON Valid | Precision | Recall | F1 | Value Match | Unit Acc | Range Acc | Mean ms | Peak RAM (MiB) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `heuristic_baseline` | `raw_heuristic` | 50.0% | 95.8% | 56.8% | 71.3% | 100.0% | 58.7% | 55.0% | 2.3 | 0.0 |
| `heuristic_baseline` | `layout_heuristic` | 66.7% | 94.8% | 67.9% | 79.1% | 100.0% | 66.7% | 62.5% | 0.3 | 0.0 |
| `nuextract_tiny_0_5b_q4` | `s1_spatial` | 16.7% | 100.0% | 7.4% | 13.8% | 100.0% | 0.0% | 0.0% | 17,313.3 | 849.5 |
| `nuextract_tiny_0_5b_q4` | `s2_spatial_causal` | 33.3% | 100.0% | 16.0% | 27.7% | 100.0% | 0.0% | 0.0% | 17,458.0 | 849.5 |
| `nuextract_tiny_0_5b_q4` | `s3_chunked` | 16.7% | 24.0% | 7.4% | 11.3% | 100.0% | 0.0% | 0.0% | 23,150.9 | 849.5 |
| `nuextract_tiny_0_5b_q4` | `s5a_hybrid` (`s3+hyb`) | 100.0% | 93.9% | 76.5% | 84.4% | 100.0% | 59.0% | 54.5% | 23,150.9 | 849.5 |
| `nuextract_tiny_0_5b_q4` | `s1_spatial+hybrid` | 83.3% | 100.0% | 75.3% | 85.9% | 100.0% | 60.0% | 55.6% | 17,313.3 | 849.5 |
| **`nuextract_tiny_0_5b_q4`** | **`s2_spatial_causal+hybrid`** | **100.0%** | **100.0%** | **84.0%** | **91.3%** | **100.0%** | **53.7%** | **49.2%** | **17,458.0** | **849.5** |
| `qwen2_5_0_5b_q4` | `s1_spatial` | 100.0% | 29.9% | 24.7% | 27.0% | 80.0% | 31.6% | 0.0% | 29,710.6 | 1,138.7 |
| `qwen2_5_0_5b_q4` | `s2_spatial_causal` | 83.3% | 46.2% | 22.2% | 30.0% | 88.9% | 17.6% | 6.2% | 30,219.7 | 1,138.7 |
| `qwen2_5_0_5b_q4` | `s3_chunked` | 100.0% | 60.0% | 22.2% | 32.4% | 83.3% | 5.6% | 0.0% | 18,153.1 | 1,138.7 |
| `qwen2_5_0_5b_q4` | `s4_two_pass_audit` | 100.0% | 60.0% | 22.2% | 32.4% | 83.3% | 5.6% | 0.0% | 35,517.1 | 1,138.7 |
| **`qwen2_5_0_5b_q4`** | **`s5a_hybrid` (`s3+hyb`)** | **100.0%** | **84.6%** | **81.5%** | **83.0%** | **95.5%** | **55.4%** | **51.7%** | **18,153.1** | **1,138.7** |
| `gemma_3_1b_q4` | `s1_spatial` | 100.0% | 61.8% | 25.9% | 36.5% | 95.2% | 33.3% | 4.8% | 26,157.3 | 2,265.0 |
| `gemma_3_1b_q4` | `s2_spatial_causal` | 100.0% | 80.0% | 39.5% | 52.9% | 96.9% | 59.4% | 69.2% | 40,108.4 | 2,265.0 |
| `gemma_3_1b_q4` | `s3_chunked` | 83.3% | 65.8% | 61.7% | 63.7% | 82.0% | 58.0% | 51.2% | 82,765.2 | 2,265.0 |
| `gemma_3_1b_q4` | `s4_two_pass_audit` | 100.0% | 67.1% | 63.0% | 65.0% | 82.4% | 58.8% | 50.0% | 131,080.7 | 2,265.0 |
| `gemma_3_1b_q4` | `s5a_hybrid` (`s3+hyb`) | 100.0% | 74.0% | 87.7% | 80.2% | 87.3% | 61.4% | 61.9% | 82,765.2 | 2,265.0 |
| **`gemma_3_1b_q4`** | **`s2_spatial_causal+hybrid`** | **100.0%** | **89.3%** | **82.7%** | **85.9%** | **98.5%** | **56.1%** | **61.7%** | **40,108.4** | **2,265.0** |
| `llama_3_2_1b_q4` | `s1_spatial` | 83.3% | 78.0% | 79.0% | 78.5% | 98.4% | 93.7% | 89.1% | 83,192.3 | 3,279.7 |
| `llama_3_2_1b_q4` | `s2_spatial_causal` | 50.0% | 41.0% | 19.8% | 26.7% | 100.0% | 100.0% | 53.3% | 82,505.2 | 3,279.7 |
| `llama_3_2_1b_q4` | `s3_chunked` | 50.0% | 55.0% | 40.7% | 46.8% | 90.9% | 100.0% | 78.1% | 77,830.6 | 3,279.7 |
| `llama_3_2_1b_q4` | `s4_two_pass_audit` | 100.0% | 89.6% | 74.1% | 81.1% | 95.0% | 98.3% | 75.9% | 142,204.8 | 3,279.7 |
| `llama_3_2_1b_q4` | `s5a_hybrid` (`s3+hyb`) | 83.3% | 90.1% | 79.0% | 84.2% | 95.3% | 96.8% | 80.4% | 77,830.6 | 3,279.7 |
| **`llama_3_2_1b_q4`** | **`s2_spatial_causal+hybrid`** | **100.0%** | **84.5%** | **87.7%** | **86.1%** | **100.0%** | **60.0%** | **57.1%** | **82,505.2** | **3,279.7** |
| `qwen2_5_1_5b_q4` | `s1_spatial` | 100.0% | 77.1% | 79.0% | 78.0% | 98.4% | 100.0% | 87.3% | 88,483.6 | 2,885.8 |
| `qwen2_5_1_5b_q4` | `s2_spatial_causal` | 83.3% | 71.4% | 49.4% | 58.4% | 90.0% | 100.0% | 83.8% | 95,124.2 | 2,885.8 |
| `qwen2_5_1_5b_q4` | `s3_chunked` | 83.3% | 68.3% | 69.1% | 68.7% | 96.4% | 89.1% | 89.8% | 126,692.8 | 2,885.8 |
| `qwen2_5_1_5b_q4` | `s4_two_pass_audit` | 100.0% | 76.8% | 77.8% | 77.3% | 93.7% | 88.7% | 81.8% | 155,262.4 | 2,885.8 |
| `qwen2_5_1_5b_q4` | `s5a_hybrid` (`s3+hyb`) | 100.0% | 78.4% | 85.2% | 81.7% | 94.2% | 80.9% | 73.8% | 126,692.8 | 2,885.8 |
| `qwen2_5_1_5b_q4` | `s1_spatial+hybrid` | 100.0% | 80.4% | 96.3% | 87.6% | 98.7% | 83.1% | 71.0% | 88,483.6 | 2,885.8 |
| **`qwen2_5_1_5b_q4`** | **`s2_spatial_causal+hybrid`** | **100.0%** | **83.0%** | **96.3%** | **89.1%** | **94.9%** | **83.1%** | **72.5%** | **95,124.2** | **2,885.8** |
| `qwen2_5_3b_q4` | `s1_spatial` | 100.0% | 100.0% | 84.0% | 91.3% | 100.0% | 100.0% | 52.3% | 92,684.8 | 3,469.5 |
| `qwen2_5_3b_q4` | `s2_spatial_causal` | 100.0% | 100.0% | 91.4% | 95.5% | 100.0% | 100.0% | 93.8% | 124,461.1 | 3,469.5 |
| `qwen2_5_3b_q4` | `s3_chunked` | 83.3% | 78.1% | 61.7% | 69.0% | 96.0% | 95.9% | 93.9% | 129,485.8 | 3,469.5 |
| `qwen2_5_3b_q4` | `s4_two_pass_audit` | 100.0% | 89.9% | 76.5% | 82.7% | 96.8% | 88.5% | 84.2% | 237,993.0 | 3,469.5 |
| `qwen2_5_3b_q4` | `s5a_hybrid` (`s3+hyb`) | 100.0% | 90.9% | 86.4% | 88.6% | 97.1% | 89.9% | 80.6% | 129,485.8 | 3,469.5 |
| **`qwen2_5_3b_q4`** | **`s1_spatial+hybrid`** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **100.0%** | **56.9%** | **92,684.8** | **3,469.5** |
| **`qwen2_5_3b_q4`** | **`s2_spatial_causal+hybrid`** | **100.0%** | **100.0%** | **97.5%** | **98.8%** | **100.0%** | **100.0%** | **94.3%** | **124,461.1** | **3,469.5** |
| `phi4_mini_3_8b_q4` | `s1_spatial` | 100.0% | 90.2% | 91.4% | 90.8% | 100.0% | 80.8% | 65.7% | 114,082.6 | 11,367.8* |
| `phi4_mini_3_8b_q4` | `s2_spatial_causal` | 83.3% | 91.5% | 66.7% | 77.1% | 100.0% | 35.8% | 100.0% | 131,753.3 | 11,367.8* |
| `phi4_mini_3_8b_q4` | `s3_chunked` | 50.0% | 66.7% | 54.3% | 59.9% | 100.0% | 93.2% | 100.0% | 185,968.0 | 11,367.8* |
| `phi4_mini_3_8b_q4` | `s4_two_pass_audit` | 100.0% | 93.5% | 88.9% | 91.1% | 100.0% | 97.2% | 92.3% | 374,818.6 | 11,367.8* |
| `phi4_mini_3_8b_q4` | `s5a_hybrid` (`s3+hyb`) | 100.0% | 93.0% | 81.5% | 86.8% | 100.0% | 89.2% | 96.6% | 185,968.0 | 11,367.8* |
| **`phi4_mini_3_8b_q4`** | **`s2_spatial_causal+hybrid`** | **100.0%** | **97.4%** | **93.8%** | **95.6%** | **100.0%** | **60.0%** | **91.0%** | **131,753.3** | **11,367.8*** |
| `gemma_3n_e4b_q4` | `s1_spatial` | 100.0% | 98.8% | 98.8% | 98.8% | 100.0% | 67.1% | 90.1% | 143,937.3 | 4,642.5 |
| `gemma_3n_e4b_q4` | `s2_spatial_causal` | 100.0% | 97.4% | 93.8% | 95.6% | 100.0% | 60.0% | 92.6% | 170,943.4 | 4,642.5 |
| `gemma_3n_e4b_q4` | `s3_chunked` | 83.3% | 82.6% | 70.4% | 76.0% | 94.7% | 78.6% | 91.1% | 214,044.4 | 4,642.5 |
| `gemma_3n_e4b_q4` | `s4_two_pass_audit` | 100.0% | 93.0% | 81.5% | 86.8% | 95.5% | 90.8% | 85.7% | 287,983.8 | 4,642.5 |
| `gemma_3n_e4b_q4` | `s5a_hybrid` (`s3+hyb`) | 100.0% | 93.4% | 87.7% | 90.4% | 95.8% | 91.4% | 85.7% | 214,044.4 | 4,642.5 |
| **`gemma_3n_e4b_q4`** | **`s1_spatial+hybrid`** | **100.0%** | **98.8%** | **98.8%** | **98.8%** | **100.0%** | **98.7%** | **91.5%** | **143,937.3** | **4,642.5** |
| `gemma_3n_e4b_q4` | `s2_spatial_causal+hybrid` | 100.0% | 97.5% | 96.3% | 96.9% | 100.0% | 93.5% | 92.8% | 170,943.4 | 4,642.5 |

*\*`phi4_mini_3_8b_q4` cgroup `podman stats` grew across 40+ back-to-back calls (initial single-pass footprint was 3,726 MiB in Section 2).*

### Escalation Chain & All-5 Combined (`+hybrid`) Highlights by Device Tier

| Tier | Chain (`Pass 1 -> Pass 2`) | Pipeline | Escalated | Precision | Recall | F1 | Value | Unit | Range | Mean ms | Peak RAM (MiB) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 4 GB | `nuextract_tiny_0_5b_q4 -> qwen2_5_1_5b_q4` | `s5b_chain(s1->s1)+hybrid` | 9 / 9 | 80.4% | 96.3% | 87.6% | 98.7% | 83.1% | 71.0% | 105,796.9 | 2,885.8 |
| 4 GB | `qwen2_5_0_5b_q4 -> qwen2_5_1_5b_q4` | `s5b_chain(s1->s1)+hybrid` | 8 / 9 | 81.2% | 96.3% | **88.1%** | 98.7% | 81.8% | 71.0% | 115,293.3 | 2,885.8 |
| 4 GB | `gemma_3_1b_q4 -> qwen2_5_1_5b_q4` | `s5b_chain(s2->s3)+hybrid` | **4 / 9** | 85.0% | 84.0% | 84.5% | 97.1% | 65.7% | 75.0% | 112,963.4 | 2,885.8 |
| 4 GB | `llama_3_2_1b_q4 -> qwen2_5_1_5b_q4` | `s5b_chain(s2->s3)+hybrid` | 5 / 9 | 77.6% | 93.8% | 84.9% | 94.7% | 69.3% | 65.7% | 181,184.4 | 3,279.7 |
| 6 GB | `nuextract_tiny_0_5b_q4 -> qwen2_5_3b_q4` | `s5b_chain(s1->s1)+hybrid` | 9 / 9 | 100.0% | 100.0% | **100.0%** | 100.0% | 100.0% | 56.9% | 109,998.1 | 3,469.5 |
| 6 GB | `qwen2_5_0_5b_q4 -> qwen2_5_3b_q4` | `s5b_chain(s1->s1)+hybrid` | 8 / 9 | 100.0% | 100.0% | **100.0%** | 100.0% | 98.8% | 56.9% | 118,983.8 | 3,469.5 |
| 6 GB | `gemma_3_1b_q4 -> qwen2_5_3b_q4` | `s5b_chain(s1->s1)+hybrid` | 6 / 9 | 97.1% | 82.7% | 89.3% | 100.0% | 98.5% | 55.0% | 97,072.9 | 3,469.5 |
| 6 GB | `llama_3_2_1b_q4 -> qwen2_5_3b_q4` | `s5b_chain(s1->s1)+hybrid` | 5 / 9 | 96.2% | 92.6% | 94.3% | 100.0% | 98.6% | 54.5% | 146,843.7 | 3,469.5 |
| 6 GB | **`qwen2_5_1_5b_q4 -> qwen2_5_3b_q4`** | **`s5b_chain(s1->s1)`** | **2 / 9** | **97.6%** | **98.8%** | **98.2%** | **100.0%** | **100.0%** | **62.0%** | **109,180.8** | **3,469.5** |
| 6 GB | **`qwen2_5_1_5b_q4 -> qwen2_5_3b_q4`** | **`s5b_chain(s2->s3)+hybrid`** | **2 / 9** | **97.5%** | **97.5%** | **97.5%** | **94.9%** | **93.6%** | **84.3%** | **151,093.5** | **3,469.5** |
| 8 GB | `gemma_3_1b_q4 -> gemma_3n_e4b_q4` | `s5b_chain(s1->s1)+hybrid` | 6 / 9 | 95.7% | 81.5% | 88.0% | 100.0% | 98.5% | **98.3%** | 139,772.9 | 4,642.5 |
| 8 GB | `llama_3_2_1b_q4 -> gemma_3n_e4b_q4` | `s5b_chain(s1->s1)+hybrid` | 5 / 9 | 94.9% | 91.4% | 93.1% | 100.0% | 98.6% | 93.8% | 187,601.0 | 4,642.5 |
| 8 GB | **`qwen2_5_1_5b_q4 -> gemma_3n_e4b_q4`** | **`s5b_chain(s1->s1)`** | **2 / 9** | **96.3%** | **97.5%** | **96.9%** | **100.0%** | **100.0%** | **90.0%** | **130,027.8** | **4,642.5** |

### Ablation Engineering Conclusions

1. **Spatial `layoutText` + Deterministic Hybrid Merge (`+hybrid`) is the highest-ROI upgrade across every tier**: Merging deterministic `layout_heuristic` onto LLM output costs 0 extra inference calls and transforms tiny models (`nuextract_tiny_0_5b_q4`: `27.7% -> 91.3% F1` at `850 MiB`; `gemma_3_1b_q4`: `52.9% -> 85.9% F1`; `qwen2_5_0_5b_q4`: `30.0% -> 83.0% F1`) while lifting **`qwen2_5_3b_q4`** to **100.0% F1** (`s1+hybrid`) / **98.8% F1 & 94.3% range accuracy** (`s2+hybrid`) and lifting **`gemma_3n_e4b_q4`** unit accuracy from **67.1% → 98.7%** (`98.8% F1`).
2. **Causal `rawReferenceText` ordering solves reference intervals on 3B models but needs adaptive chunking on 1B–1.5B**: `qwen2_5_3b_q4` jumped from **52.3% → 93.8% range accuracy** (`95.5% F1`) with `s2_spatial_causal`, whereas 1B–1.5B models hit the `2048`-token ceiling on dense 25-row pages under `s2`.
3. **Never chunk unconditionally (`s3_chunked`)**: Fixed 22-line chunking hurt `qwen2_5_3b_q4` (`95.5% -> 69.0%`) and `gemma_3n_e4b_q4` (`98.8% -> 76.0%`) because it split card-style (`uk_randox_si_cards`) and bilingual (`my_innoquest_bilingual_si`) tables mid-block. Chunking should only be used conditionally as a fallback when a single dense page truncates or yields invalid JSON.
4. **Cheap-model chaining insights**:
   - **`0.5B–1B` Pass-1 models in 4 GB chains (`-> 1.5B`)** still get flagged on 4–9 of 9 pages, so within `<= 4 GB` RAM, running **`nuextract_tiny_0_5b_q4` + `layout_heuristic`** (`91.3% F1`, `17.5 s`, `850 MiB`) or **`qwen2_5_1_5b_q4` (`s2+hybrid`, `89.1% F1`)** directly avoids two-model swap overhead.
   - **Mid-to-strong escalation (`qwen2_5_1_5b_q4 -> qwen2_5_3b_q4` or `-> gemma_3n_e4b_q4`)** is ideal on 6 GB–8 GB devices: only **2 of 9 pages** require Pass 2 escalation while reaching **98.2% F1** (`1.5B -> 3B`) and **96.9% F1 / 90.0% range accuracy** (`1.5B -> E4B`).
