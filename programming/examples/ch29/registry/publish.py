"""把一个 Cone 目录打包发布到本地静态 registry 目录，只用于第 29 章的演示。

Scoop 目前还没有打包和发布命令，这里按 https://scoop-lang.org/registry.html 手工生成文件：

    python3 publish.py SITE PACKAGE_DIR [--version 1.2.0] [--yank | --unyank]

- 归档是 zstd 压缩的 tar，根目录直接是 Cone.toml 和 src/；
- 包索引的生产依赖照抄 Cone.toml 的 [dependencies]，并展开隐式的 core；
- --version 把源码中的 @VERSION@ 替换成指定版本，方便用一份模板发布多个版本；
- 已发布的版本不能覆盖，只能修改 yanked。
"""
import argparse
import hashlib
import io
import json
import subprocess
import tarfile
import tomllib
from pathlib import Path

CORE = {"key": "scoop:scoop.core", "version": "=0.1.0", "source": {"kind": "sysroot"}}


def read(path, version):
    text = path.read_bytes()
    return text.replace(b"@VERSION@", version.encode()) if version else text


def dependency(key, spec):
    if isinstance(spec, str):
        spec = {"version": spec}
    source = (
        {"kind": "sysroot"}
        if key.startswith("scoop:")
        else {"kind": "registry", "registry": spec["registry"]}
    )
    return {"key": key, "version": spec["version"], "source": source}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("site", type=Path)
    parser.add_argument("package", type=Path)
    parser.add_argument("--version")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--yank", action="store_true")
    group.add_argument("--unyank", action="store_true")
    args = parser.parse_args()

    manifest = tomllib.loads(read(args.package / "Cone.toml", args.version).decode())
    cone = manifest["cone"]
    group, name, version = cone["group"], cone["name"], cone["version"]
    index_path = args.site / "packages" / group / f"{name}.json"
    index = (
        json.loads(index_path.read_text(encoding="utf-8"))
        if index_path.exists()
        else {"format": 1, "group": group, "name": name, "versions": []}
    )
    records = {record["version"]: record for record in index["versions"]}

    if args.yank or args.unyank:
        records[version]["yanked"] = args.yank
    else:
        if version in records:
            raise SystemExit(f"{group}:{name}:{version} 已经发布，不能覆盖")
        files = ["Cone.toml"] + sorted(
            path.relative_to(args.package).as_posix()
            for path in (args.package / "src").rglob("*.scoop")
        )
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            for file in files:
                content = read(args.package / file, args.version)
                entry = tarfile.TarInfo(file)
                entry.size, entry.mode, entry.mtime = len(content), 0o644, 0
                archive.addfile(entry, io.BytesIO(content))
        compressed = subprocess.run(
            ["zstd", "-q", "-c"], input=buffer.getvalue(), capture_output=True, check=True
        ).stdout
        relative = f"archives/{group}/{name}/{version}.tar.zst"
        archive_path = args.site / relative
        archive_path.parent.mkdir(parents=True, exist_ok=True)
        with archive_path.open("xb") as output:
            output.write(compressed)
        records[version] = {
            "version": version,
            "kind": cone["kind"],
            "dependencies": [CORE]
            + [
                dependency(key, spec)
                for key, spec in manifest.get("dependencies", {}).items()
                if key != "scoop:scoop.core"
            ],
            "archive": relative,
            "sha256": hashlib.sha256(compressed).hexdigest(),
            "yanked": False,
        }

    # 先写好归档，再整体替换索引文件
    index["versions"] = list(records.values())
    index_path.parent.mkdir(parents=True, exist_ok=True)
    (args.site / "config.json").write_text('{"format":1}\n', encoding="utf-8")
    temporary = index_path.with_suffix(".json.tmp")
    temporary.write_text(json.dumps(index, indent=2) + "\n", encoding="utf-8")
    temporary.replace(index_path)


main()
