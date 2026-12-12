import os
import subprocess


def run(*args: str, timeout: int = 6, data: str | None = None, strip: bool = True) -> str:
    output = subprocess.run(
        args,
        check=True,
        timeout=timeout,
        text=True,
        capture_output=True,
        input=data,
        env=dict(os.environ, LC_ALL="C"),
    ).stdout
    return output.strip() if strip else output


def read(*args: str) -> str:
    try:
        return run(*args, timeout=3)
    except (OSError, subprocess.SubprocessError):
        return ""
