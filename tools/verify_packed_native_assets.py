#!/usr/bin/env python3
"""Verify every Native Assets shared library declared by build hooks is packed."""

from __future__ import annotations

import argparse
import json
import os
import sys
from pathlib import Path


def _normalize_under_root(raw: Path, root: Path, resolved_root: Path) -> Path:
    if not raw.is_absolute():
        return Path(os.path.normpath(os.fspath(resolved_root / raw)))
    raw_norm = Path(os.path.normpath(os.fspath(raw)))
    root_norm = Path(os.path.normpath(os.fspath(root.absolute())))
    try:
        rel = raw_norm.relative_to(root_norm)
    except ValueError:
        return raw_norm
    return Path(os.path.normpath(os.fspath(resolved_root / rel)))


def _read_manifest(manifest_path: Path, root: Path, resolved_root: Path) -> set[Path]:
    raw = manifest_path.read_bytes()
    entries = [chunk.decode("utf-8", errors="surrogateescape") for chunk in raw.split(b"\0") if chunk]
    if not entries:
        raise ValueError(f"Pack manifest is empty: {manifest_path}")
    return {_normalize_under_root(Path(entry), root, resolved_root) for entry in entries}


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


def _verify_asset_targets(
    declared_path: Path, root: Path, resolved_root: Path, packed: set[Path]
) -> None:
    current = declared_path
    visited: set[Path] = set()
    while os.path.islink(current):
        if current in visited or len(visited) >= 40:
            raise ValueError(f"Symlink loop in declared native library: {declared_path}")
        visited.add(current)
        link_target = Path(os.readlink(current))
        next_raw = link_target if link_target.is_absolute() else current.parent / link_target
        current = _normalize_under_root(next_raw, root, resolved_root)
        try:
            current.relative_to(resolved_root)
        except ValueError as exc:
            raise ValueError(
                f"Declared native library symlink target escapes workspace root ({resolved_root}): {current}"
            ) from exc
        if not os.path.lexists(current):
            raise ValueError(f"Declared native library symlink target does not exist on disk: {current}")
        if current not in packed:
            raise ValueError(f"Declared native library symlink target missing from pack manifest: {current}")
    resolved_target = current.resolve()
    try:
        resolved_target.relative_to(resolved_root)
    except ValueError as exc:
        raise ValueError(
            f"Declared native library escapes workspace root ({resolved_root}): {resolved_target}"
        ) from exc
    if not resolved_target.is_file():
        raise ValueError(f"Declared native library does not exist on disk: {current}")


def verify_packed_native_assets(*, root: Path, manifest_path: Path) -> list[Path]:
    """Return all verified .so libraries or raise ValueError if any hook output or .so is missing."""
    resolved_root = root.resolve()
    packed = _read_manifest(manifest_path, root, resolved_root)
    output_files = _select_latest_outputs(resolved_root)
    if not output_files:
        raise ValueError("No Native Assets output.json files found under .dart_tool/hooks_runner")

    verified: list[Path] = []
    seen: set[Path] = set()
    for output_file in output_files:
        normalized_output = _normalize_under_root(output_file, root, resolved_root)
        if normalized_output not in packed:
            raise ValueError(f"Hook output not included in pack manifest: {output_file}")
        payload = json.loads(output_file.read_text(encoding="utf-8"))
        status = payload.get("status")
        if status is not None and status != "success":
            raise ValueError(f"Hook output did not succeed ({status}): {output_file}")

        for raw_file in _iter_asset_files(payload):
            if ".so" not in Path(raw_file).suffixes:
                continue
            asset_path = _normalize_under_root(Path(raw_file), root, resolved_root)
            try:
                asset_path.relative_to(resolved_root)
            except ValueError as exc:
                raise ValueError(
                    f"Declared native library escapes workspace root ({resolved_root}): {asset_path}"
                ) from exc
            if not os.path.lexists(asset_path):
                raise ValueError(f"Declared native library does not exist on disk: {asset_path}")
            if asset_path not in packed:
                raise ValueError(f"Declared native library missing from pack manifest: {asset_path}")
            _verify_asset_targets(asset_path, root, resolved_root, packed)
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
