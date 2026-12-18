#!/usr/bin/env python3
"""Verify every Native Assets shared library declared by build hooks is packed."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def _read_manifest(manifest_path: Path, root: Path) -> set[Path]:
    raw = manifest_path.read_bytes()
    entries = [chunk.decode("utf-8", errors="surrogateescape") for chunk in raw.split(b"\0") if chunk]
    if not entries:
        raise ValueError(f"Pack manifest is empty: {manifest_path}")
    return {(root / entry).resolve() for entry in entries}


def _iter_asset_files(payload: dict) -> list[str]:
    candidates: list[object] = []
    assets = payload.get("assets")
    if isinstance(assets, list):
        candidates.extend(assets)
    for_linking = payload.get("assets_for_linking")
    if isinstance(for_linking, dict):
        for group in for_linking.values():
            if isinstance(group, list):
                candidates.extend(group)

    files: list[str] = []
    for asset in candidates:
        if not isinstance(asset, dict):
            continue
        raw_file = asset.get("file")
        if not isinstance(raw_file, str):
            encoding = asset.get("encoding")
            if isinstance(encoding, dict):
                raw_file = encoding.get("file")
        if isinstance(raw_file, str) and raw_file:
            files.append(raw_file)
    return files


def _active_packages(root: Path) -> set[str] | None:
    package_config = root / ".dart_tool" / "package_config.json"
    if not package_config.is_file():
        return None
    payload = json.loads(package_config.read_text(encoding="utf-8"))
    if not isinstance(payload, dict) or not isinstance(payload.get("packages"), list):
        return None
    return {
        pkg["name"]
        for pkg in payload["packages"]
        if isinstance(pkg, dict) and isinstance(pkg.get("name"), str)
    }


def _output_sort_key(output_file: Path) -> tuple[str, float, str]:
    try:
        payload = json.loads(output_file.read_text(encoding="utf-8"))
        timestamp = payload.get("timestamp") if isinstance(payload, dict) else None
        ts_key = timestamp if isinstance(timestamp, str) else ""
    except (OSError, ValueError):
        ts_key = ""
    return (ts_key, output_file.stat().st_mtime, output_file.parent.name)


def _select_latest_outputs(root: Path) -> list[Path]:
    hooks_dir = root / ".dart_tool" / "hooks_runner"
    if not hooks_dir.is_dir():
        return []
    active = _active_packages(root)
    selected: list[Path] = []
    for pkg_dir in sorted(hooks_dir.iterdir()):
        if not pkg_dir.is_dir() or pkg_dir.name == "shared":
            continue
        if active is not None and pkg_dir.name not in active:
            continue
        candidates = sorted(pkg_dir.glob("*/output.json"))
        if candidates:
            selected.append(max(candidates, key=_output_sort_key))
    return selected


def verify_packed_native_assets(*, root: Path, manifest_path: Path) -> list[Path]:
    """Return all verified .so libraries or raise ValueError if any hook output or .so is missing."""
    resolved_root = root.resolve()
    packed = _read_manifest(manifest_path, resolved_root)
    output_files = _select_latest_outputs(resolved_root)
    if not output_files:
        raise ValueError("No Native Assets output.json files found under .dart_tool/hooks_runner")

    verified: list[Path] = []
    seen: set[Path] = set()
    for output_file in output_files:
        resolved_output = output_file.resolve()
        if resolved_output not in packed:
            raise ValueError(f"Hook output not included in pack manifest: {output_file}")
        payload = json.loads(output_file.read_text(encoding="utf-8"))
        status = payload.get("status")
        if status is not None and status != "success":
            raise ValueError(f"Hook output did not succeed ({status}): {output_file}")

        for raw_file in _iter_asset_files(payload):
            if ".so" not in Path(raw_file).suffixes:
                continue
            asset_path = (resolved_root / raw_file).resolve()
            try:
                asset_path.relative_to(resolved_root)
            except ValueError as exc:
                raise ValueError(
                    f"Declared native library escapes workspace root ({resolved_root}): {asset_path}"
                ) from exc
            if not asset_path.is_file():
                raise ValueError(f"Declared native library does not exist on disk: {asset_path}")
            if asset_path not in packed:
                raise ValueError(f"Declared native library missing from pack manifest: {asset_path}")
            if asset_path not in seen:
                seen.add(asset_path)
                verified.append(asset_path)

    if not verified:
        raise ValueError("No Native Assets shared libraries (.so) declared across hook outputs")
    return verified


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", required=True, help="Path to NUL-delimited tar file list")
    parser.add_argument("--root", default=".", help="Workspace root containing .dart_tool/hooks_runner")
    args = parser.parse_args(argv)

    try:
        verified = verify_packed_native_assets(root=Path(args.root), manifest_path=Path(args.manifest))
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(f"Verified {len(verified)} packed Native Assets shared libraries.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
