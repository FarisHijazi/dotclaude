---
name: gemini
description: Use Claude Code workspace tools with a Gemini model already selected in /model. Does not switch models or use Antigravity quota.
argument-hint: "<workspace task>"
disable-model-invocation: true
---

Task: $ARGUMENTS

For this workspace, call the client Read tool with the absolute paths to the named files. Do NOT run Python, shell commands or code in your own sandbox. Only the remote workspace client has the files. You must request the reads using the tool_calls format in the tools instructions before answering. Do not guess. For example, for a request about a file named example.py, send only this JSON, replacing the example path with the absolute path for the actual task:

```json
{"tool_calls":[{"name":"Read","arguments":{"file_path":"${CLAUDE_PROJECT_DIR}/example.py"}}]}
```

Wait for the client to return real file contents. If the task names no files, ask which file to read. Do not claim success unless the client returned the requested data.
