"""Tool calling, the way coding agents use it (adapted from the model card).

    pip install openai
    python examples/tool_calling.py
The server must be started with --jinja (scripts/start.sh does this).
"""
from openai import OpenAI

client = OpenAI(base_url="http://127.0.0.1:8091/v1", api_key="none")
resp = client.chat.completions.create(
    model="qwen4-fable",
    messages=[{"role": "user", "content": "The tests in ./tests fail with KeyError: 'id'. Run them and tell me what to look at first."}],
    tools=[{
        "type": "function",
        "function": {
            "name": "run_tests",
            "description": "Run the project's test suite and return the output",
            "parameters": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]},
        },
    }],
)
msg = resp.choices[0].message
if msg.tool_calls:
    for call in msg.tool_calls:
        print(f"Model wants to call {call.function.name}({call.function.arguments})")
else:
    print(msg.content)
