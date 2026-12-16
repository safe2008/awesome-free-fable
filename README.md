<div align="center">

<a href="https://github.com/RitOnchain/awesome-free-fable">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/awesome-free-fable-banner-dark.png">
    <img alt="awesome-free-fable: a free coding AI distilled from Fable 5's coding traces, running on your own machine" src="assets/awesome-free-fable-banner-light.png" width="100%">
  </picture>
</a>

<br/>

[![Model](https://img.shields.io/badge/🤗_model-Qwen4--35B--A3B_Fable--5_Distill-d97757?style=flat-square)](https://huggingface.co/banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF)
[![Runs on](https://img.shields.io/badge/runs_on-llama.cpp-1F1E1D?style=flat-square)](https://github.com/ggml-org/llama.cpp)
[![Model license](https://img.shields.io/badge/model-Apache_2.0-1f7a5a?style=flat-square)](https://huggingface.co/banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF)
[![Stars](https://img.shields.io/github/stars/RitOnchain/awesome-free-fable?style=flat-square&logo=github&color=d97757)](https://github.com/RitOnchain/awesome-free-fable/stargazers)
[![Checked](https://img.shields.io/badge/checked-2026--12--14-1f7a5a?style=flat-square)](#-credits)

[![Follow @RitOnchain](https://img.shields.io/badge/Follow-@RitOnchain-000000?style=for-the-badge&logo=x&logoColor=white)](https://x.com/intent/follow?screen_name=RitOnchain)
[![Learn the maths](https://img.shields.io/badge/Learn_the_maths-hft.md-1f7a5a?style=for-the-badge)](https://hft.md)
[![Claude Code tools](https://img.shields.io/badge/Claude_Code_tools-quants.md-2b4c7e?style=for-the-badge)](https://quants.md)

**[🖥️ Can I run it?](#️-step-0-can-my-computer-run-it)** &nbsp;·&nbsp;
**[🛠️ Install](#️-step-1-install-the-tools)** &nbsp;·&nbsp;
**[📥 Download](#-step-2-download-the-model-2-files)** &nbsp;·&nbsp;
**[🚀 Start](#-step-3-start-the-model)** &nbsp;·&nbsp;
**[🔌 VS Code](#-step-5-use-it-in-vs-code-opencode-or-python)** &nbsp;·&nbsp;
**[🧯 Fixes](#-troubleshooting)**

<sub>⭐ If this saves you time, star the repo so others can find it, and follow <a href="https://x.com/RitOnchain">@RitOnchain</a> for new free AI tools almost every day.</sub><br/><br/><a href="https://getnevo.ai/?utm_source=x&utm_campaign=ritonchain&utm_content=ritonchain"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/sponsors/nevo-try-dark.png"><img alt="Private, unrestricted AI. Supported by NEVO. Try Nevo" src="assets/sponsors/nevo-try-light.png" width="100%"></picture></a>

</div>

---

## 📌 What is this?

| | |
|---|---|
| **Model** | [Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF](https://huggingface.co/banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF) |
| **Size** | 35B parameters in total, only **3B active** per token (Mixture of Experts) |
| **Base model** | [Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) |
| **Trained on** | 400 curated trajectories from the [Fable 5 coding and debugging traces](https://huggingface.co/datasets/DSFFGFG456/fable-5-coding-and-debugging-traces) |
| **Files** | 7 GGUF sizes, from 13.7 GB (`IQ2_XXS`) to 39.6 GB (`Q8_0`), plus one shared engram table |
| **License** | Apache 2.0, free even for commercial use |
| **Works with** | VS Code (Cline, Roo Code), OpenCode, and any OpenAI-compatible app |
| **Cost** | $0. It runs on your own machine |

**Why run it locally?**
- 💸 **Free:** no subscription and no API bill
- ♾️ **No rate limits:** run it all day
- 🔒 **Private:** your code never leaves your computer
- ✈️ **Works offline** once downloaded

## ⚡ The short version

Already comfortable with a terminal? Clone this repo and run four commands:

```bash
git clone https://github.com/RitOnchain/awesome-free-fable && cd awesome-free-fable
python3 scripts/check.py                 # tells you which files fit your machine
bash scripts/download.sh Q4_K_M q8      # model + engram table into ./models
bash scripts/start.sh Q4_K_M q8         # server at http://127.0.0.1:8091
```

On Windows, use `.\scripts\download.ps1` and `.\scripts\start.ps1` with the same arguments. New to all this? Follow the steps below.

---

> [!IMPORTANT]
> This is **not** Fable 5 and **not** an Anthropic product. It's a community fine-tune of **Qwen4-35B-A3B** on 400 Fable 5 coding traces, with **no public benchmarks** yet. Treat it as an experiment.

## 🖥️ Step 0: Can my computer run it?

Check your **GPU memory (VRAM)** and your **system memory (RAM)**. Or let the script do it:

```bash
python scripts/check.py
```

It reads your GPU, RAM and free disk space, then prints which files to download and the exact commands to run. It only reads; it changes nothing.

| Your machine | Download this model file | Size |
|---|---|---|
| 48 GB+ VRAM | `Q8_0` | 39.6 GB |
| 32 GB VRAM | `Q6_K` | 30.5 GB |
| **24 GB VRAM** (RTX 3090 / 4090) | **`Q4_K_M`** ⭐ recommended | 22.0 GB |
| 20 GB VRAM | `IQ4_XS` | 19.7 GB |
| 16 GB VRAM | `Q3_K_M` + `--n-cpu-moe 8` | 17.4 GB |
| 12–16 GB VRAM or CPU only | `IQ2_XS` / `IQ2_XXS` | 14.7 / 13.7 GB |
| 8 GB VRAM laptop **+ 48 GB+ RAM** | `Q4_K_M` + `--n-cpu-moe 99` | 22.0 GB |

**You also need RAM for the engram table** (Step 2): **21.8 GB** for the recommended one, or **11.5 GB** for the small one. It stays in system RAM, not on the GPU.

> [!TIP]
> **How do I check my VRAM and RAM?**
> - **Windows:** Task Manager → Performance → GPU (Dedicated GPU memory) and Memory
> - **Mac:** Apple menu → About This Mac. Apple Silicon shares one pool of memory between CPU and GPU, so the model file and the engram table must fit in it together
> - **Linux:** `nvidia-smi` for the GPU, `free -h` for RAM
>
> **Disk space:** about **35–60 GB free**, depending on the files you pick.

---

## 🛠️ Step 1: Install the tools

You need **Python** (to download the files) and **llama.cpp** (to run the model).

### 1a. Install Python

Download it from [python.org/downloads](https://www.python.org/downloads/). On Windows, **tick "Add Python to PATH"** during the install.

### 1b. Install the Hugging Face downloader

Open a terminal (Windows: **PowerShell**, Mac/Linux: **Terminal**) and run:

```bash
pip install -U huggingface_hub
hf --help        # check it worked
```

### 1c. Install llama.cpp

> [!WARNING]
> This model needs a **recent** llama.cpp build with **Qwen4** support and the **`--ple`** flag. If you installed llama.cpp before December 2026, update it.

- **Mac:** `brew install llama.cpp` (or `brew upgrade llama.cpp`)
- **Windows / Linux:** download the latest zip from [github.com/ggml-org/llama.cpp/releases](https://github.com/ggml-org/llama.cpp/releases) (pick the **CUDA** build for NVIDIA GPUs) and unzip it to a folder such as `C:\llama` or `~/llama`.

Check it worked (on Windows/Linux, run it from inside that folder):

```bash
llama-server --version
```

---

## 📥 Step 2: Download the model (2 files)

> [!IMPORTANT]
> **The #1 mistake:** you need **two files**, the model **and** an engram table. The model files leave the table out to save about 22 GB per download. **Without the engram table, llama.cpp will not start.**

Make a folder and go into it:

```bash
mkdir awesome-free-fable && cd awesome-free-fable
```

> [!TIP]
> **Models on another drive?** The scripts save to `./models` by default. To use a different folder, copy `.env.example` to `.env` and set `MODELS_DIR` there, for example `MODELS_DIR=/Volumes/LLM_DRIVE/models`. `download.sh`, `start.sh`, `check.py` and the PowerShell scripts read that file automatically, and a real environment variable (`MODELS_DIR=... bash scripts/download.sh`) still wins over it.

### File 1: the model (pick your size from Step 0)

```bash
hf download banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-Q4_K_M.gguf --local-dir .
```

For another size, replace `Q4_K_M` with `Q8_0`, `Q6_K`, `IQ4_XS`, `Q3_K_M`, `IQ2_XS` or `IQ2_XXS`. This is what the file list looks like on Hugging Face; you only need **one** `.gguf` from it:

<p align="center"><img alt="The model's file list on Hugging Face, showing the seven GGUF sizes from 13.7 GB to 39.6 GB" src="assets/screenshots/hf-model-files.png" width="90%"></p>

### File 2: the engram table (pick ONE)

| Option | RAM | Command |
|---|---|---|
| **A: best quality** ⭐ | 21.8 GB | `hf download banyohavlusu23/Qwen4-35B-A3B-PLE-Q8_0-GGUF Qwen4-35B-A3B-PLE-Q8_0.gguf --local-dir .` |
| **B: smaller**, for low-RAM machines | 11.5 GB | `hf download unsloth/Qwen4-35B-A3B-GGUF engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file --local-dir .` |
| C: in between | 15.4 GB | `hf download unsloth/Qwen4-35B-A3B-GGUF engram/Qwen4-35B-A3B-engram-Q5_1.gguf_file --local-dir .` |

<p align="center"><img alt="The engram table repo on Hugging Face, with the single 21.8 GB file Qwen4-35B-A3B-PLE-Q8_0.gguf" src="assets/screenshots/hf-engram-file.png" width="90%"></p>

> ☕ These are big downloads. If one stops halfway, run the same command again and it resumes.
>
> Already use Unsloth's Qwen4-35B-A3B quants? Your existing engram table works too, and the same table works for every Qwen4-35B-A3B fine-tune.

---

## 🚀 Step 3: Start the model

From inside your `awesome-free-fable` folder:

**Mac / Linux**

```bash
llama-server \
  -m Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-Q4_K_M.gguf \
  --ple Qwen4-35B-A3B-PLE-Q8_0.gguf \
  -ot per_layer_token_embd=CPU \
  --alias qwen4-fable \
  -c 65536 \
  -ngl 999 \
  --jinja \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --host 127.0.0.1 --port 8091
```

**Windows (PowerShell, one line)**

```powershell
llama-server -m Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-Q4_K_M.gguf --ple Qwen4-35B-A3B-PLE-Q8_0.gguf -ot per_layer_token_embd=CPU --alias qwen4-fable -c 65536 -ngl 999 --jinja --cache-type-k q8_0 --cache-type-v q8_0 --host 127.0.0.1 --port 8091
```

If Windows says `llama-server` isn't found, use the full path, for example `C:\llama\llama-server.exe`.

**Used engram option B or C?** Change the `--ple` part to `--ple engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file` (or `...-Q5_1.gguf_file`).

<details>
<summary><b>What does each flag do?</b></summary>

| Flag | Meaning |
|---|---|
| `-m` | The model file you downloaded |
| `--ple` | The engram table (required) |
| `-ot per_layer_token_embd=CPU` | Keeps the engram table in system RAM, not on the GPU |
| `--alias qwen4-fable` | The model name apps use to talk to it |
| `-c 65536` | Context length: how much text it can see at once |
| `-ngl 999` | Put as much of the model on the GPU as possible |
| `--jinja` | Turns on tool calling, which coding agents need |
| `--cache-type-k/v q8_0` | Smaller memory cache, with little quality loss |
| `--host 127.0.0.1 --port 8091` | Only your own computer can reach it, on port 8091 |

</details>

✅ **It's working when** you see something like `server is listening on http://127.0.0.1:8091`. Open **http://127.0.0.1:8091** in your browser to chat with it right away.

> Keep this terminal window open. Closing it stops the model.

---

## 💻 Step 4: Low VRAM? Use these tweaks

| Problem | Fix: add this to the Step 3 command |
|---|---|
| "Out of memory" or it crashes while loading | `--n-cpu-moe 8` (raise the number until it fits) |
| **8 GB laptop GPU** (needs 48 GB+ RAM) | `--n-cpu-moe 99` |
| Replies feel slow | `--chat-template-kwargs '{"reasoning_effort":"low"}'` or `--no-reasoning-preserve` |
| Still out of memory | Lower `-c 65536` to `-c 32768` or `-c 16384` |

`--n-cpu-moe` moves some of the model's expert layers into normal RAM, so a small GPU can still run it, just more slowly. With the scripts, add the flag at the end: `bash scripts/start.sh Q4_K_M q8 --n-cpu-moe 8`.

---

## 🔌 Step 5: Use it in VS Code, OpenCode or Python

### Option A: Cline or Roo Code in VS Code (easiest)

1. Open **VS Code** → Extensions → install **Cline** (or **Roo Code**).
2. In its settings, choose the provider **"OpenAI Compatible"**.
3. Fill in:
   - **Base URL:** `http://127.0.0.1:8091/v1`
   - **API Key:** `none` (anything works)
   - **Model ID:** `qwen4-fable`
4. Done. Ask it to fix a bug, write a function or explain some code. 🎉

### Option B: OpenCode

Copy [`configs/opencode.json`](configs/opencode.json) into your project folder, then pick **qwen4-fable** in OpenCode's model list.

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "llamacpp": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "llama.cpp (local)",
      "options": { "baseURL": "http://127.0.0.1:8091/v1" },
      "models": { "qwen4-fable": { "name": "Qwen4-35B-A3B Fable-5 Distill" } }
    }
  }
}
```

### Option C: Python

```bash
pip install openai
python examples/hello.py
```

```python
from openai import OpenAI

client = OpenAI(base_url="http://127.0.0.1:8091/v1", api_key="none")
resp = client.chat.completions.create(
    model="qwen4-fable",
    messages=[{"role": "user", "content": "Write a Python function that checks if a string is a palindrome."}],
)
print(resp.choices[0].message.content)
```

More in [`examples/`](examples): [tool calling](examples/tool_calling.py) the way coding agents use it, and a plain [curl request](examples/curl.sh).

---

## 🧯 Troubleshooting

| Error | What it means | Fix |
|---|---|---|
| Won't start, mentions `per_layer_token_embd` | The engram table is missing | Download File 2 and add `--ple` (Steps 2 and 3) |
| `unknown argument: --ple` or unknown architecture | llama.cpp is too old | Update llama.cpp to the latest release |
| `out of memory` | The model is too big for your GPU | Use a smaller file, or add `--n-cpu-moe` (Step 4) |
| `hf: command not found` | The downloader isn't installed | Run `pip install -U huggingface_hub`, then restart the terminal |
| `llama-server: not found` | It isn't on your PATH | Run it from the llama.cpp folder, or use the full path |
| A download stopped | Network hiccup | Run the same `hf download` command again |
| Download crawls at a few KB/s | Hugging Face's Xet transfer is stalling on your connection | Stop it, then re-run as `HF_HUB_DISABLE_XET=1 bash scripts/download.sh Q4_K_M q8` (Windows: `$env:HF_HUB_DISABLE_XET=1` first) |
| "Still waiting to acquire lock on ... .lock" | Another `hf download` for the same file is already running | Let that one finish, or close it first; the lock frees by itself when that process exits |
| Very slow replies | It's running mostly on the CPU | Normal on low VRAM; use a smaller file or lower `-c` |
| `exceeds the available context size (65536 tokens)` | The chat is longer than the server's `-c` window | Give the server a bigger one: `CTX=131072 bash scripts/start.sh Q4_K_M q8`, then `MODEL_CTX=131072 bash scripts/setup-litellm.sh` so the gateway advertises the same window. Each extra token costs KV cache memory, so lower it again if the server runs out |
| Cline says "connection refused" | The server isn't running | Make sure the Step 3 terminal is still open |
| Cline or OpenCode can't find the model | Model name mismatch | Start with `--alias qwen4-fable` and use that exact Model ID |

> The one-click "Use this model" buttons on Hugging Face (Ollama, LM Studio, Docker) don't add the engram table, so use the llama.cpp steps above.

<details>
<summary><b>How was the model made?</b></summary>

From the model card:

| | |
|---|---|
| **Method** | 1-epoch BF16 LoRA (r=32, α=32) on attention, GatedDeltaNet and the shared expert; MoE routers and the engram table frozen |
| **Data** | 400 curated trajectories, max 4,096 tokens, loss on assistant replies only |
| **Schedule** | lr 5e-5, cosine decay, effective batch size 8, 50 optimizer steps |
| **Loss** | 0.6559 → 0.4947 |
| **Merge** | Shard-by-shard FP32 merge into BF16, then exported to GGUF |
| **Checked by** | Live llama-server smoke tests by the author; no public leaderboard results yet |

The raw LoRA adapter (`adapter_bf16.safetensors`, 76.7 MB) is also on the model page if you want to merge it into your own Qwen4-35B-A3B build.

</details>

---

## 🙏 Credits

This repo is only a setup guide. The real work belongs to:

- **Model:** [Muzaffer Mahi Can (banyohavlusu23)](https://huggingface.co/banyohavlusu23): [Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF](https://huggingface.co/banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF) and the [engram table](https://huggingface.co/banyohavlusu23/Qwen4-35B-A3B-PLE-Q8_0-GGUF)
- **Training data:** Claude Fable 5 Agent Traces, generated with [moonshiner](https://github.com/greghavens/moonshiner) by [greghavens](https://huggingface.co/datasets/greghavens/fable-5-coding-and-debugging-traces) (CC BY 4.0), used via the [DSFFGFG456 copy](https://huggingface.co/datasets/DSFFGFG456/fable-5-coding-and-debugging-traces)
- **Base model:** [Qwen](https://huggingface.co/Qwen) for [Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B)
- **GGUF backbones and the smaller engram tables:** [Unsloth](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF)
- **Runtime:** [llama.cpp](https://github.com/ggml-org/llama.cpp)

## 🌐 More from @RitOnchain

| | What it is |
|---|---|
| **[awesome-free-ai-apis](https://github.com/RitOnchain/awesome-free-ai-apis)** | Verified free AI API providers and free models |
| **[awesome-gpt-6.3-astra-trading](https://github.com/RitOnchain/awesome-gpt-6.3-astra-trading)** | Skills, prompts, MCP servers and free tools for trading with GPT-6.3 Astra |
| **[awesome-claude-trading](https://github.com/RitOnchain/awesome-claude-trading)** | Learn quant trading with Claude: strategies, runnable backtests, prompts |
| **[hft.md](https://hft.md/)** | Quant finance and the maths behind trading in interactive 3D |
| **[quants.md](https://quants.md/)** | The library of Claude Code components: MCP servers, skills, agents, hooks |

## ⚖️ License & disclaimer

This repo's scripts, configs and examples: MIT. Written guide and images: CC BY 4.0. See [LICENSE](LICENSE). The model itself is Apache 2.0 and is hosted by its creator; this repo does not redistribute it.

Not affiliated with, endorsed by or connected to Anthropic, Qwen or Unsloth. "Fable" refers only to the source of the training traces. This is an experimental community fine-tune with no published benchmarks: test it on your own tasks before relying on it, and review any code it writes before you run it.

---

<div align="center">

⭐ **Star this repo if it saved you money** · Found a problem? [Open an issue](https://github.com/RitOnchain/awesome-free-fable/issues/new/choose)

[![Follow @RitOnchain](https://img.shields.io/badge/Follow-@RitOnchain-000000?style=for-the-badge&logo=x&logoColor=white)](https://x.com/intent/follow?screen_name=RitOnchain)

<sub>Made by [@RitOnchain](https://x.com/RitOnchain) · [hft.md](https://hft.md) · [quants.md](https://quants.md) · Facts checked against the Hugging Face pages on 2026-12-14</sub>

</div>
