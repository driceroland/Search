"""Batch-convert a Search Swift tree and optionally compile each C# candidate."""

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from fnmatch import fnmatchcase
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys

from swift_to_csharp import Converter, PLATFORM_IMPORTS
from windows_parity import BASELINE, ROOT


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def swift_files(revision, patterns):
    entries = git("ls-tree", "-r", "-z", revision).split(b"\0")
    for entry in filter(None, entries):
        metadata, raw_path = entry.split(b"\t", 1)
        mode, _, oid = metadata.split()
        path = raw_path.decode("utf-8")
        # A Git symlink's blob is its destination text, not Swift source.
        if not path.endswith(".swift") or not mode.startswith(b"100"):
            continue
        if not patterns or any(fnmatchcase(path, pattern) for pattern in patterns):
            yield path, oid


def read_blobs(files):
    with subprocess.Popen(["git", "cat-file", "--batch"], cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as reader:
        for path, oid in files:
            reader.stdin.write(oid + b"\n")
            reader.stdin.flush()
            header = reader.stdout.readline().split()
            if len(header) != 3 or header[:2] != [oid, b"blob"]:
                raise ValueError(f"Git could not read {path}")
            length = int(header[2])
            data = reader.stdout.read(length)
            if len(data) != length or reader.stdout.read(1) != b"\n":
                raise ValueError(f"Git returned a truncated blob for {path}")
            yield path, data
        reader.stdin.close()
        if reader.wait() != 0:
            raise ValueError("Git cat-file exited unsuccessfully")


def output_directory(path):
    resolved = path.resolve()
    if sys.platform == "win32" and resolved.drive.upper() == "C:":
        raise ValueError(f"Choose an output directory off C: ({resolved})")
    if resolved.is_relative_to(ROOT) and not resolved.is_relative_to(ROOT / "build"):
        raise ValueError("Use an output directory inside build/ or outside the checkout.")
    resolved.mkdir(parents=True, exist_ok=False)
    return resolved


def namespace(path, custom):
    if custom is not None:
        return custom
    parts = PurePosixPath(path).parts
    group = parts[1] if len(parts) > 2 and parts[0] in {"Sources", "Tests"} else parts[0].removesuffix(".swift")
    return "Search.Translated." + re.sub(r"\W", "_", group)


def create_candidate(parser, out, path, source, namespace_override):
    converter = Converter()
    converted = converter.convert(parser.parse(source).root_node, path, namespace(path, namespace_override))
    result = {
        "swift": path,
        "candidate": None,
        "conversion": "unsupported",
        "imports": converter.imports,
        "windows_adapters": {module: PLATFORM_IMPORTS[module] for module in converter.imports if module in PLATFORM_IMPORTS},
        "diagnostics": converter.diagnostics,
        "compiler": "unchecked",
        "compiler_output": "",
    }
    if converted:
        candidate = PurePosixPath("csharp", path).with_suffix(".cs")
        destination = out / candidate
        destination.parent.mkdir(exist_ok=True, parents=True)
        with destination.open("x", encoding="utf-8", newline="\n") as stream:
            stream.write(converted)
        result["candidate"] = candidate.as_posix()
        result["conversion"] = "partial" if converter.diagnostics else "emitted"
    elif not result["diagnostics"]:
        result["diagnostics"].append({"line": 1, "column": 1, "reason": "No translatable declarations"})
    return result


def place_candidates(out, results, root=ROOT):
    root = root.resolve()
    if sys.platform == "win32" and root.drive.upper() == "C:":
        raise ValueError(f"Place candidates in a checkout off C: ({root}).")
    pending = []
    for result in results:
        if not result["candidate"]:
            continue
        swift = root / result["swift"]
        destination = swift.with_suffix(".candidate.cs")
        # Refuse redirected paths and preserve any draft reviewed by hand.
        if swift.resolve() != swift or destination.resolve() != destination or not swift.is_file():
            raise ValueError(f"The original Swift path is missing or redirected: {swift}")
        source = (out / result["candidate"]).read_bytes()
        if destination.exists():
            if destination.read_bytes().replace(b"\r\n", b"\n") != source:
                raise ValueError(f"Candidate differs from the generated draft: {destination}")
        else:
            pending.append((destination, source))
    for destination, source in pending:
        with destination.open("xb") as file:
            file.write(source)
    return len(pending)


class CSharpCompiler:
    def __init__(self, executable, out, references):
        self.out = out
        self.scratch = out / "compiler"
        self.scratch.mkdir()
        cache = self.scratch / "cache"
        cache.mkdir()
        temp = self.scratch / "tmp"
        temp.mkdir()
        self.env = os.environ.copy()
        self.env.update({
            "DOTNET_CLI_HOME": str(cache),
            "NUGET_PACKAGES": str(cache / "nuget"),
            "DOTNET_SKIP_FIRST_TIME_EXPERIENCE": "1",
            "DOTNET_CLI_TELEMETRY_OPTOUT": "1", "DOTNET_NOLOGO": "1",
            "TEMP": str(temp), "TMP": str(temp), "TMPDIR": str(temp),
        })
        self.executable = executable
        listing = subprocess.check_output([executable, "--list-sdks"], cwd=out, env=self.env, text=True, timeout=30)
        available = [match.groups() for match in re.finditer(r"^(\d+\.\d+\.\d+) \[(.+)\]$", listing, re.MULTILINE)]
        if not available:
            raise ValueError("The chosen dotnet program has no release SDK installed.")
        version, directory = max(available, key=lambda item: tuple(map(int, item[0].split("."))))
        sdk = Path(directory) / version
        compiler = sdk / "Roslyn" / "bincore" / "csc.dll"
        packs = sdk.parents[1] / "packs" / "Microsoft.NETCore.App.Ref"
        net8 = sorted((ref for ref in packs.glob("8.*/ref/net8.0") if ref.is_dir()),
                      key=lambda ref: tuple(map(int, ref.parents[1].name.split("."))))
        if not compiler.is_file() or not net8:
            raise ValueError("Compilation requires Roslyn and a local .NET 8 reference pack.")
        self.options = self.scratch / "compiler.rsp"
        refs = sorted(net8[-1].glob("*.dll")) + references
        self.options.write_text("\n".join([
            "-nologo", "-target:library", "-nullable:enable", "-checked+", "-langversion:12.0",
            *[f'-reference:"{file}"' for file in refs],
        ]) + "\n", encoding="utf-8")
        self.csc = [executable, "exec", str(compiler), "-noconfig", "@" + str(self.options)]

    def check(self, results):
        candidates = [result for result in results if result["candidate"]]
        with ThreadPoolExecutor(max_workers=min(4, os.cpu_count() or 1)) as workers:
            for _ in workers.map(self.compile, enumerate(candidates)):
                pass

    def compile(self, task):
        index, result = task
        result.update(self.run(f"candidate-{index:04}", [result["candidate"]]))

    def together(self, results):
        candidates = [result["candidate"] for result in results if result["candidate"]]
        if not candidates:
            return {"compiler": "unchecked", "compiler_output": "No generated candidates to compile."}
        return self.run("combined", candidates)

    def run(self, name, candidates):
        dll = self.scratch / f"{name}.dll"
        command = [*self.csc, "-out:" + str(dll)]
        if len(candidates) == 1:
            command.append(str(self.out / candidates[0]))
        else:
            files = self.scratch / f"{name}.rsp"
            files.write_text("\n".join(f'"{self.out / path}"' for path in candidates), encoding="utf-8")
            command.append("@" + str(files))
        try:
            run = subprocess.run(
                command, cwd=self.out, env=self.env, capture_output=True, encoding="utf-8",
                errors="replace", timeout=45,
            )
        except subprocess.TimeoutExpired:
            return {"compiler": "timeout", "compiler_output": "Roslyn did not finish in 45 seconds."}
        return {
            "compiler": "passed" if run.returncode == 0 else "failed",
            "compiler_output": (run.stdout + run.stderr).replace(str(self.out) + os.sep, "").strip(),
        }


def main():
    command = argparse.ArgumentParser(description=__doc__)
    command.add_argument("paths", nargs="*", help="Shell-style patterns for Swift paths, or omit to process the whole tree.")
    command.add_argument("--revision", default=BASELINE, help="Git treeish to convert. Defaults to the v1.0.30 baseline.")
    command.add_argument("--output", type=Path, required=True, help="A new directory under build/ or outside the checkout.")
    command.add_argument("--namespace", help="Override the C# namespace. Pass an empty string for none.")
    command.add_argument("--compile", action="store_true", help="Ask Roslyn to compile each candidate in isolation.")
    command.add_argument("--compile-together", action="store_true", help="Compile all selected candidates into one assembly.")
    command.add_argument("--place-candidates", action="store_true", help="Write new .candidate.cs drafts beside their Swift originals.")
    command.add_argument("--dotnet", default="dotnet", help="dotnet executable for compilation.")
    command.add_argument("--reference", type=Path, action="append", default=[], help="Extra assembly for compilation. Repeatable.")
    args = command.parse_args()
    try:
        from tree_sitter import Language, Parser
        import tree_sitter_swift
    except ImportError:
        command.error("Install the parser packages from scripts/swift_transpile_requirements.txt first.")

    try:
        revision = git("rev-parse", "--verify", "--end-of-options", args.revision + "^{commit}").decode().strip()
        files = list(swift_files(revision, args.paths))
        if not files:
            raise ValueError("No Swift paths matched.")
        if args.namespace and not re.fullmatch(r"[A-Za-z_]\w*(\.[A-Za-z_]\w*)*", args.namespace):
            raise ValueError("Use a valid C# namespace name.")
        refs = [file.resolve(strict=True) for file in args.reference]
        out = output_directory(args.output)
        parser = Parser(Language(tree_sitter_swift.language()))
        results = [create_candidate(parser, out, path, data, args.namespace) for path, data in read_blobs(files)]
        together = None
        setup_error = None
        if args.compile or args.compile_together:
            try:
                exe = shutil.which(args.dotnet) or str(Path(args.dotnet).resolve(strict=True))
                compiler = CSharpCompiler(exe, out, refs)
                if args.compile:
                    compiler.check(results)
                if args.compile_together:
                    together = compiler.together(results)
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                setup_error = str(error)
        summary = {
            "files": len(results),
            "conversion": dict(Counter(item["conversion"] for item in results)),
            "compilation": dict(Counter(item["compiler"] for item in results)),
        }
        report = {"revision": revision, "summary": summary, "combined_compilation": together,
                  "compiler_setup_error": setup_error, "files": results}
        (out / "report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(json.dumps(summary))
        print(out / "report.json")
        if args.place_candidates:
            print(f"Placed {place_candidates(out, results)} new candidates beside their Swift files.")
        if setup_error:
            command.exit(1, setup_error + "\n")
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        command.exit(1, f"{error}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
