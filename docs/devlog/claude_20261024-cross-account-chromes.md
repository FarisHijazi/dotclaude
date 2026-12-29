# Cross-account Chrome command

Added `commands/chromes.md` to expose the account launcher's existing aggregate browser discovery through `/chromes`. The command does not replace native `/chrome`, which remains account-local. It reads saved identity hints, lists every live result, preserves alias-prefixed device IDs, and reports failed accounts or unknown identities explicitly. It cannot select, navigate, or alter browsers.

Verified through the real `claude-accounts` launcher using `gpt-6.1-sol[1m]`, `--print /chromes`, JSON output, and a six-turn ceiling. Session completed in four turns with `is_error=false`, no permission denials, and five actual connected browsers across two configured accounts. All three macOS profiles were present. Two Linux connections were present after restoring the stopped development browser with the desktop's normal network environment. The earlier browser launch inherited the inference proxy and produced TLS authority errors; the clean launch connected.

Added the two Linux device-to-host mappings to the existing private `chrome-profiles.json` identity owner after matching host extension storage with live aggregate IDs. Recorded the five expected host names separately from discovered browser profiles. Retested the real command after this change. It completed in four turns with five connected browsers and separately listed the three expected hosts without an identified live device. Both configured Claude account lookups succeeded.

The saved identity map contains one old macOS device ID. The command correctly reports its connection as unknown because its owning account is not recorded. It does not invent a replacement identity from the connection-order browser name.

No commit or push was performed. The Chrome command did not modify user sessions or selected models. A separate, explicitly approved TTS session recovery is recorded in `~/docs/devlog/claude_20261024-cc-account-routing.md`.

An independent GPT-6.1 reviewer found no blocking issues in the shortcut, tests, command, or private identity map. They independently reran all 12 shell cases and both syntax checks. The map remains git-ignored.
