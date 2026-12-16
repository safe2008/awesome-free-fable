# Download the model file and the engram table into the models folder
#   .\scripts\download.ps1 [QUANT] [ENGRAM]      e.g.  .\scripts\download.ps1 Q4_K_M q8
# QUANT : Q8_0 | Q6_K | Q4_K_M (default) | IQ4_XS | Q3_K_M | IQ2_XS | IQ2_XXS
# ENGRAM: q8 (default, 21.8 GB) | q5 (15.4 GB) | iq4 (11.5 GB)
# Folder: -Dir, else $env:MODELS_DIR, else MODELS_DIR from the repo's .env, else .\models
# Very slow transfer? Run  $env:HF_HUB_DISABLE_XET=1  first to use plain HTTP.
param([string]$Quant = "Q4_K_M", [string]$Engram = "q8", [string]$Dir = "")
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
if (-not $Dir) { $Dir = if ($env:MODELS_DIR) { $env:MODELS_DIR } else { "models" } }
$quants = "Q8_0","Q6_K","Q4_K_M","IQ4_XS","Q3_K_M","IQ2_XS","IQ2_XXS"
if ($quants -notcontains $Quant) { throw "Unknown quant: $Quant" }
if (-not (Get-Command hf -ErrorAction SilentlyContinue)) { throw "hf not found. Run: pip install -U huggingface_hub" }
New-Item -ItemType Directory -Force -Path $Dir | Out-Null

Write-Host "==> 1/2 model file ($Quant)"
hf download banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF "Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-$Quant.gguf" --local-dir $Dir

Write-Host "==> 2/2 engram table ($Engram)"
switch ($Engram) {
  "q8"  { hf download banyohavlusu23/Qwen4-35B-A3B-PLE-Q8_0-GGUF Qwen4-35B-A3B-PLE-Q8_0.gguf --local-dir $Dir }
  "q5"  { hf download unsloth/Qwen4-35B-A3B-GGUF engram/Qwen4-35B-A3B-engram-Q5_1.gguf_file --local-dir $Dir }
  "iq4" { hf download unsloth/Qwen4-35B-A3B-GGUF engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file --local-dir $Dir }
  default { throw "Unknown engram: $Engram (use q8, q5 or iq4)" }
}
Write-Host "Done. Next: .\scripts\start.ps1 $Quant $Engram"
