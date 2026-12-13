"""Configure the mixed Flutter SPM/CocoaPods build on a clean macOS runner."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

CDN = "https://cdn.cocoapods.org/"
TRANSIENT = re.compile(
    r"could not resolve (host|proxy)|couldn't resolve host|temporary failure in name resolution|"
    r"network connection was lost|connection (reset|timed out|refused)|"
    r"failed to connect to|operation (timed out|too slow)|execution expired|"
    r"HTTP/2 (stream|framing)|error in the HTTP2 framing layer|"
    r"unexpected EOF|early EOF|network is unreachable|"
    r"(?:HTTP(?:/\d(?:\.\d)?)?|response code|returned error|status code|response:)[: ]+"
    r"(?:408|429|500|502|503|504)\b|"
    r"CDN: trunk URL couldn't be downloaded|"
    r"repository ['`]?https://cdn\.cocoapods\.org/['`]? not found",
    re.IGNORECASE,
)


def run_dependency(command, env):
    """Only retry transient dependency failures. Keep each full diagnostic."""
    for attempt in range(3):
        result = subprocess.run(command, env=env, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, errors="replace")
        print(result.stdout, end="", flush=True)
        if result.returncode == 0:
            return
        if attempt == 2 or not TRANSIENT.search(result.stdout):
            raise SystemExit(result.returncode)
        delay = 5 * (attempt + 1)
        print(f"Retrying dependency resolution in {delay}s ({attempt + 2}/3)", flush=True)
        time.sleep(delay)


def configure(args):
    # Don't inherit a runner's stale ~/.cocoapods/repos/trunk or touch other jobs.
    home = Path(tempfile.mkdtemp(prefix="huzur-pods-", dir=os.environ.get("RUNNER_TEMP")))
    repos = home / "repos"
    env = dict(os.environ, CP_HOME_DIR=str(home), CP_REPOS_DIR=str(repos),
               COCOAPODS_DISABLE_STATS="true")
    subprocess.run(["pod", "--version"], env=env, check=True)
    # Auto-discovery may misclassify the CDN as Git when its metadata GET fails.
    run_dependency(["pod", "repo", "add-cdn", "trunk", CDN], env)
    source = repos / "trunk"
    if (source / ".git").exists() or (source / ".url").read_text().strip() != CDN:
        raise SystemExit("Invalid CocoaPods CDN registration")
    print("CocoaPods trunk registered as CDN", flush=True)
    run_dependency(["flutter", "build", "ios", "--config-only", "--no-pub", "--release",
                    "--no-codesign", *args], env)
    if not Path("ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage").is_dir():
        raise SystemExit("Flutter Swift package is missing")
    if os.environ.get("GITHUB_ENV"):
        with open(os.environ["GITHUB_ENV"], "a") as output:
            for name in ("CP_HOME_DIR", "CP_REPOS_DIR", "COCOAPODS_DISABLE_STATS"):
                print(f"{name}={env[name]}", file=output)


if __name__ == "__main__":
    task, *extra = sys.argv[1:]
    if task == "configure":
        configure(extra)
    elif task == "pub":
        run_dependency(["flutter", "pub", "get"], os.environ)
    elif task == "spm":
        run_dependency(["xcodebuild", "-resolvePackageDependencies",
                        "-workspace", "ios/Runner.xcworkspace", "-scheme", "Runner"], os.environ)
    else:
        raise SystemExit("Expected pub, configure or spm")
