"""Exercise the real shortcut functions without starting Claude or a proxy."""

import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest


@pytest.mark.parametrize("shell", ["bash", "zsh"])
@pytest.mark.parametrize(
    "args, forwarded",
    [
        ([], []),
        (["fix", "the", "bug"], ["--", "fix the bug"]),
        (["/resume"], ["--", "/resume"]),
        (["--resume", "saved-session"], ["--resume", "saved-session"]),
        (["--model", "gpt-6.1-sol[1m]"], ["--model", "gpt-6.1-sol[1m]"]),
        (["--add-dir", "dir one", "dir two"], ["--add-dir", "dir one", "dir two"]),
    ],
)
def test_cc_routes_arguments_through_account_launcher(tmp_path, shell, args, forwarded):
    executable = shutil.which(shell)
    if executable is None:
        pytest.skip(f"{shell} is not installed")
    source = (Path(__file__).parents[1] / "scripts" / "claude-shell.sh").read_text()
    functions = []
    for name in ("_claude_argv", "_claude_resume_id", "cc"):
        match = re.search(rf"^{name}\(\) \{{\n.*?^\}}", source, re.MULTILINE | re.DOTALL)
        assert match is not None
        functions.append(match.group())
    runner = tmp_path / "shortcut.sh"
    runner.write_text(
        "claude-accounts() { printf '%s\\0' account-launcher \"$@\"; }\n"
        "claude() { printf '%s\\0' unexpected-direct-launch \"$@\"; }\n"
        + "\n".join(functions)
        + '\ncc "$@"\n'
    )
    result = subprocess.run(
        [executable, str(runner), *args], capture_output=True, check=True, timeout=5
    )
    actual = result.stdout.decode().rstrip("\0").split("\0")
    assert actual == ["account-launcher", "--", "--dangerously-skip-permissions", *forwarded]


@pytest.mark.parametrize("shell", ["bash", "zsh"])
@pytest.mark.parametrize(
    "args, claudecode, expected",
    [
        ([], "", ["direct"]),
        (["-p", "say ok"], "", ["direct", "-p", "say ok"]),
        (["fix", "it"], "", ["direct", "fix", "it"]),
        (["--resume", "00000000-0000-0000-0000-000000000000"], "", ["direct", "--resume", "00000000-0000-0000-0000-000000000000"]),
        (["plugin", "list"], "", ["direct", "plugin", "list"]),
        (["mcp", "list"], "", ["direct", "mcp", "list"]),
        (["update"], "", ["direct", "update"]),
        (["-p", "say ok"], "1", ["direct", "-p", "say ok"]),
    ],
)
def test_claude_stays_native(
    tmp_path, shell, args, claudecode, expected
):
    executable = shutil.which(shell)
    if executable is None:
        pytest.skip(f"{shell} is not installed")
    source = (Path(__file__).parents[1] / "scripts" / "claude-shell.sh").read_text()
    match = re.search(r"^claude\(\) \{\n.*?^\}", source, re.MULTILINE | re.DOTALL)
    assert match is None
    bindir = tmp_path / "bin"
    bindir.mkdir()
    fake = bindir / "claude"
    fake.write_text("#!/bin/sh\nprintf '%s\\0' direct \"$@\"\n")
    fake.chmod(0o755)
    runner = tmp_path / "shortcut.sh"
    runner.write_text(
        "claude-accounts() { printf '%s\\0' account-launcher \"$@\"; }\n"
        + source
        + '\nclaude "$@"\n'
    )
    env = {"PATH": f"{bindir}:/usr/bin:/bin", "CLAUDECODE": claudecode}
    result = subprocess.run(
        [executable, str(runner), *args], capture_output=True, check=True, timeout=5, env=env
    )
    assert result.stdout.decode().rstrip("\0").split("\0") == expected


@pytest.mark.parametrize("shell", ["bash", "zsh"])
@pytest.mark.parametrize(
    "env, prefix",
    [({}, "box-myproj"), ({"TCC_RC_PREFIX": "work"}, "work"), ({"TCC_RC_PREFIX": ""}, None)],
)
def test_tcc_names_remote_control_sessions_after_host_and_project(tmp_path, shell, env, prefix):
    executable = shutil.which(shell)
    if executable is None:
        pytest.skip(f"{shell} is not installed")
    source = (Path(__file__).parents[1] / "scripts" / "claude-shell.sh").read_text()
    functions = []
    for name in ("_claude_argv", "tcc"):
        match = re.search(rf"^{name}\(\) \{{\n.*?^\}}", source, re.MULTILINE | re.DOTALL)
        assert match is not None
        functions.append(match.group())
    project = tmp_path / "myproj"
    project.mkdir()
    runner = tmp_path / "tcc.sh"
    runner.write_text(
        "claude-accounts() { :; }\n"
        "hostname() { echo box; }\n"
        "uuidgen() { echo 00000000-0000-0000-0000-000000000000; }\n"
        "_claude_resume_id() { :; }\n"
        "_tagent() { printf '%s\\0' \"$@\"; }\n"
        + "\n".join(functions)
        + f'\ncd {project}\ntcc\n'
    )
    result = subprocess.run(
        [executable, str(runner)], capture_output=True, check=True, timeout=5,
        env={"PATH": "/usr/bin:/bin", **env},
    )
    argv = result.stdout.decode().rstrip("\0").split("\0")
    assert argv[:4] == ["tcc", "claude-accounts", "--", "--remote-control"]
    flag = "--remote-control-session-name-prefix"
    assert (argv[argv.index(flag) + 1] if flag in argv else None) == prefix


@pytest.mark.parametrize("shell", ["bash", "zsh"])
@pytest.mark.parametrize(
    "args, extra_env, expected_head",
    [
        ([], {"REX_BLOCK": "block:123"}, "rcc"),
        (["--resume", "saved-session"], {"REX_BLOCK": "block:123"}, "rcc"),
        (["-p", "say ok"], {"REX_BLOCK": "block:123"}, "account-launcher"),
        (["--print", "say ok"], {"REX_BLOCK": "block:123"}, "account-launcher"),
        (["--print=text", "say ok"], {"REX_BLOCK": "block:123"}, "account-launcher"),
        ([], {"REX_BLOCK": "block:123", "RCC_ACTIVE": "1"}, "account-launcher"),
        ([], {}, "account-launcher"),
    ],
)
def test_cc_delegates_to_rcc_in_rex_except_print_and_recursion(
    tmp_path, shell, args, extra_env, expected_head
):
    executable = shutil.which(shell)
    if executable is None:
        pytest.skip(f"{shell} is not installed")
    source = (Path(__file__).parents[1] / "scripts" / "claude-shell.sh").read_text()
    functions = []
    for name in ("_claude_argv", "_claude_resume_id", "cc"):
        match = re.search(rf"^{name}\(\) \{{\n.*?^\}}", source, re.MULTILINE | re.DOTALL)
        assert match is not None
        functions.append(match.group())
    runner = tmp_path / "cc_rex.sh"
    runner.write_text(
        "rcc() { printf '%s\\0' rcc \"$@\"; }\n"
        "claude-accounts() { printf '%s\\0' account-launcher \"$@\"; }\n"
        + "\n".join(functions)
        + '\ncc "$@"\n'
    )
    env = {"PATH": "/usr/bin:/bin", **extra_env}
    result = subprocess.run(
        [executable, str(runner), *args], capture_output=True, check=True, timeout=5, env=env
    )
    actual = result.stdout.decode().rstrip("\0").split("\0")
    assert actual[0] == expected_head


@pytest.mark.parametrize("shell", ["bash", "zsh"])
@pytest.mark.parametrize(
    "args, rex, expected, code",
    [
        (["beta", "-c"], "1", "cc user@beta.example -c", 0),
        (["beta"], "", "tcc user@beta.example", 0),
        (["example"], "1", "", 2),
        (["nobody"], "1", "", 2),
        ([], "1", "", 2),
    ],
)
def test_ccon_picks_exactly_one_account(tmp_path, shell, args, rex, expected, code):
    executable = shutil.which(shell)
    if executable is None or shutil.which("jq") is None:
        pytest.skip(f"{shell} or jq is not installed")
    source = (Path(__file__).parents[1] / "scripts" / "claude-shell.sh").read_text()
    function = re.search(r"^ccon\(\) \{\n.*?^\}", source, re.MULTILINE | re.DOTALL)
    assert function is not None
    accounts = tmp_path / "accounts.json"
    accounts.write_text('{"accounts": {"user@alpha.example": 1, "user@beta.example": 2}}')
    runner = tmp_path / "ccon.sh"
    runner.write_text(
        'cc() { echo "cc $TCC_MAIN_ACCOUNT${*:+ $*}"; }\n'
        'tcc() { echo "tcc $TCC_MAIN_ACCOUNT${*:+ $*}"; }\n'
        + function.group()
        + '\nccon "$@"; rc=$?; [ -z "${TCC_MAIN_ACCOUNT:-}" ] || exit 99; exit $rc\n'
    )
    env = {"PATH": os.environ["PATH"], "CC_PROXY_ACCOUNTS": str(accounts), "REX_BLOCK": rex}
    result = subprocess.run([executable, str(runner), *args], capture_output=True, text=True, timeout=5, env=env)
    assert (result.stdout.strip(), result.returncode) == (expected, code)
    if code:
        assert "user@alpha.example" in result.stderr
