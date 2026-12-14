# Contributing

Thanks for helping people run local coding models. Small, tested fixes are the most useful.

**Good contributions**
- A command that no longer works, or a new llama.cpp flag that changes the steps
- A hardware report: your GPU, RAM, quant, engram table and the speed you got (open an issue)
- A setup that works for another editor or agent, tested by you
- Clearer wording for beginners

**Rules**
- Test every command you add on a real machine, and say which OS you used.
- Facts about the model come from its [Hugging Face page](https://huggingface.co/banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF). Link the source.
- Never commit model files (`.gguf`, `.gguf_file`, `.safetensors`); `.gitignore` blocks them.
- Keep credits to the model's creator and the dataset author.
- Plain English, short sentences, no hype, no benchmark claims without a source.

Run before a PR:

```bash
python -m py_compile scripts/*.py examples/*.py
bash -n scripts/*.sh examples/*.sh
```
