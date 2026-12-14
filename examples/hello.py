"""Ask the local model one question.

    pip install openai
    python examples/hello.py
The server from Step 3 must be running.
"""
from openai import OpenAI

client = OpenAI(base_url="http://127.0.0.1:8091/v1", api_key="none")
resp = client.chat.completions.create(
    model="qwen4-fable",
    messages=[{"role": "user", "content": "Write a Python function that checks if a string is a palindrome."}],
)
print(resp.choices[0].message.content)
