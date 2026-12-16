# Start the local server (OpenAI-compatible API + chat UI at http://127.0.0.1:8091)
#   .\scripts\start.ps1 [QUANT] [ENGRAM] [extra llama-server flags...]
#   e.g. .\scripts\start.ps1 Q4_K_M q8 --n-cpu-moe 8
# If llama-server isn't on PATH:  $env:LLAMA_SERVER = "C:\llama\llama-server.exe"
# Folder: $env:MODELS_DIR, else MODELS_DIR from the repo's .env, else .\models
param([string]$Quant = "Q4_K_M", [string]$Engram = "q8", [Parameter(ValueFromRemainingArguments = $true)][string[]]$Extra = @())
$ErrorActionPreference = "Stop"
$EnvFile = Join-Path (Split-Path -Parent $PSScriptRoot) ".env"
if (Test-Path $EnvFile) {
  foreach ($line in Get-Content $EnvFile) {
    $t = $line.Trim()
    if (-not $t -or $t.StartsWith("#") -or $t -notmatch "=") { continue }
    $k, $v = $t.Split("=", 2)
    $k = $k.Trim(); $v = $v.Trim().Trim('"')
    if (-not [Environment]::GetEnvironmentVariable($k)) { Set-Item -Path "Env:$k" -Value $v }
  }
}
$Dir = if ($env:MODELS_DIR) { $env:MODELS_DIR } else { "models" }
$Ctx = if ($env:CTX) { $env:CTX } else { "65536" }
$Port = if ($env:PORT) { $env:PORT } else { "8091" }
$Server = if ($env:LLAMA_SERVER) { $env:LLAMA_SERVER } else { "llama-server" }
$Model = Join-Path $Dir "Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-$Quant.gguf"
$Ple = switch ($Engram) {
  "q8"  { Join-Path $Dir "Qwen4-35B-A3B-PLE-Q8_0.gguf" }
  "q5"  { Join-Path $Dir "engram\Qwen4-35B-A3B-engram-Q5_1.gguf_file" }
  "iq4" { Join-Path $Dir "engram\Qwen4-35B-A3B-engram-IQ4_NL.gguf_file" }
  default { throw "Unknown engram: $Engram" }
}
foreach ($f in @($Model, $Ple)) { if (-not (Test-Path $f)) { throw "Missing $f. Run: .\scripts\download.ps1 $Quant $Engram" } }

& $Server -m $Model --ple $Ple -ot per_layer_token_embd=CPU --alias qwen4-fable -c $Ctx -ngl 999 --jinja `
  --cache-type-k q8_0 --cache-type-v q8_0 --host 127.0.0.1 --port $Port @Extra
