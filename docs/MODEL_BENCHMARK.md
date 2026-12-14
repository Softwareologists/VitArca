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

## 4. Finalized `LocalModelCatalog` Hardware-Adaptive Tiers

| Model ID | Modality | Quant | File Size | Min Total RAM | Min Avail RAM | Min Free Storage | Est. Peak RAM | Tier | Rank |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| `nuextract_tiny_0_5b_q4` | Text | `Q4_K_M` | 469 MiB | 2 GB (2048 MB) | 768 MB | 1 GB (1024 MB) | ~400 MB | `ultraLight` | 10 |
| `smoldocling_256m_q4` | VLM | `i1-Q4_K_S` | 116 MiB | 3 GB (3072 MB) | 1024 MB | 1 GB (1024 MB) | ~900 MB | `lightweight` | 15 |
| `qwen2_5_1_5b_q4` | Text | `Q4_K_M` | 1.04 GiB | 4 GB (4096 MB) | 1600 MB | 2 GB (2048 MB) | ~1400 MB | `lightweight` | 20 |
| `nuextract_1_5_3_8b_q4` | Text | `Q4_K_M` | 2.23 GiB | 6 GB (6144 MB) | 3000 MB | 4 GB (4096 MB) | ~4460 MB | `balanced` | 25 |
| `phi4_mini_3_8b_q4` | Text | `Q4_K_M` | 2.32 GiB | 6 GB (6144 MB) | 3200 MB | 4 GB (4096 MB) | ~3730 MB | `balanced` | 35 |
| `qwen2_5_3b_q4` | Text | `Q4_K_M` | 1.96 GiB | 6 GB (6144 MB) | 2800 MB | 3.5 GB (3584 MB) | ~2150 MB | `highCapacity` | 40 |
| `gemma_3n_e4b_q4` | VLM | `Q4_K_M` | 4.23 GiB | 8 GB (8192 MB) | 4600 MB | 6 GB (6144 MB) | ~3011 MB | `flagship` | 50 |
