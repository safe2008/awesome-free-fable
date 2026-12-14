#!/usr/bin/env bash
# One request with curl, no SDK. The server from Step 3 must be running.
curl -s http://127.0.0.1:8091/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen4-fable",
    "messages": [{"role": "user", "content": "Explain what a race condition is in two sentences."}]
  }'
echo
