#!/usr/bin/env python3
"""Apply KWin touchpad PointerAcceleration for every detected touchpad.

KWin 6's `[Libinput][Defaults][Touchpad]` group supplies defaults for most
touchpad properties, but `Device::defaultPointerAccelerationToString()` ignores
it and only reads `PointerAcceleration` from the per-device group
`[Libinput][<vendor_dec>][<product_dec>][<name>]` in `kcminputrc`.

This script discovers touchpads via sysfs + `udevadm` (no root or `input` group
needed) and idempotently writes `PointerAcceleration` for each detected device
into `kcminputrc` without hardcoding host-specific USB/I2C IDs in the repo.
"""

from __future__ import annotations

import argparse
import dataclasses
import pathlib
import subprocess
import sys

MAX_INPUT_EVENTS = 256


@dataclasses.dataclass(frozen=True)
class TouchpadDevice:
    vendor_dec: int
    product_dec: int
    name: str


def kconfig_escape(value: str) -> str:
    """Escape a KConfig group segment per KConfigIni escaping rules."""
    if not value:
        return value
    chars: list[str] = []
    for ch in value:
        if ch == "\n":
            chars.append("\\n")
        elif ch == "\t":
            chars.append("\\t")
        elif ch == "\r":
            chars.append("\\r")
        elif ch == "\\":
            chars.append("\\\\")
        elif ch in ("=", "[", "]") or ord(ch) < 32:
            chars.append("".join(f"\\x{b:02x}" for b in ch.encode("utf-8")))
        else:
            chars.append(ch)
    if chars[0] == " ":
        chars[0] = "\\s"
    if chars[-1] == " ":
        chars[-1] = "\\s"
    return "".join(chars)


def touchpad_group_header(device: TouchpadDevice) -> str:
    return (
        f"[Libinput][{device.vendor_dec}][{device.product_dec}]"
        f"[{kconfig_escape(device.name)}]"
    )


def upsert_pointer_acceleration(
    content: str, devices: list[TouchpadDevice], speed: float
) -> str:
    """Idempotently set PointerAcceleration for each device in kcminputrc text."""
    if not devices:
        return content

    speed_str = f"{speed:.3f}"
    sections: list[tuple[str | None, list[str]]] = []
    current_header: str | None = None
    current_lines: list[str] = []

    for raw_line in content.splitlines():
        stripped = raw_line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            sections.append((current_header, current_lines))
            current_header = stripped
            current_lines = []
        else:
            current_lines.append(raw_line)
    sections.append((current_header, current_lines))

    # Drop empty leading preamble when file started directly with a group header.
    if (
        sections
        and sections[0][0] is None
        and not any(line.strip() for line in sections[0][1])
    ):
        sections.pop(0)

    header_index: dict[str, int] = {
        hdr: idx for idx, (hdr, _) in enumerate(sections) if hdr is not None
    }

    for device in devices:
        header = touchpad_group_header(device)
        entry = f"PointerAcceleration={speed_str}"
        if header in header_index:
            lines = sections[header_index[header]][1]
            replaced = False
            for idx, line in enumerate(lines):
                if line.split("=", 1)[0].strip() == "PointerAcceleration":
                    lines[idx] = entry
                    replaced = True
                    break
            if not replaced:
                # Insert before trailing blank lines so formatting stays clean.
                insert_at = len(lines)
                while insert_at > 0 and lines[insert_at - 1].strip() == "":
                    insert_at -= 1
                lines.insert(insert_at, entry)
        else:
            header_index[header] = len(sections)
            sections.append((header, [entry]))

    rendered_blocks: list[str] = []
    for header, lines in sections:
        trimmed = list(lines)
        while trimmed and trimmed[-1].strip() == "":
            trimmed.pop()
        if header is None:
            if trimmed:
                rendered_blocks.append("\n".join(trimmed))
        else:
            block = [header, *trimmed]
            rendered_blocks.append("\n".join(block))

    return ("\n\n".join(rendered_blocks) + "\n") if rendered_blocks else ""


def is_udev_touchpad(event_path: pathlib.Path, udevadm_bin: str) -> bool:
    try:
        res = subprocess.run(
            [udevadm_bin, "info", "--query=property", f"--path={event_path}"],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except OSError:
        return False
    if res.returncode != 0:
        return False
    return any(
        line.strip() == "ID_INPUT_TOUCHPAD=1" for line in res.stdout.splitlines()
    )


def discover_touchpads(
    sysfs_input_dir: pathlib.Path, udevadm_bin: str
) -> list[TouchpadDevice]:
    if not sysfs_input_dir.is_dir():
        return []

    devices: list[TouchpadDevice] = []
    seen: set[TouchpadDevice] = set()
    event_paths = sorted(sysfs_input_dir.glob("event*"))[:MAX_INPUT_EVENTS]

    for event_path in event_paths:
        dev_dir = event_path / "device"
        name_path = dev_dir / "name"
        vendor_path = dev_dir / "id" / "vendor"
        product_path = dev_dir / "id" / "product"
        if not (
            name_path.is_file() and vendor_path.is_file() and product_path.is_file()
        ):
            continue
        if not is_udev_touchpad(event_path, udevadm_bin):
            continue
        try:
            name = name_path.read_text(encoding="utf-8").strip()
            vendor_dec = int(vendor_path.read_text(encoding="utf-8").strip(), 16)
            product_dec = int(product_path.read_text(encoding="utf-8").strip(), 16)
        except (OSError, ValueError):
            continue
        if not name:
            continue
        device = TouchpadDevice(
            vendor_dec=vendor_dec, product_dec=product_dec, name=name
        )
        if device not in seen:
            seen.add(device)
            devices.append(device)

    return devices


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Set KWin touchpad PointerAcceleration in kcminputrc."
    )
    parser.add_argument("--config", required=True, type=pathlib.Path)
    parser.add_argument("--speed", required=True, type=float)
    parser.add_argument(
        "--sysfs-input-dir",
        default=pathlib.Path("/sys/class/input"),
        type=pathlib.Path,
    )
    parser.add_argument("--udevadm", default="udevadm")
    args = parser.parse_args(argv)
    if not (-1.0 <= args.speed <= 1.0):
        parser.error("--speed must be within [-1.0, 1.0]")
    return args


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    devices = discover_touchpads(args.sysfs_input_dir, args.udevadm)
    if not devices:
        return 0

    existing = args.config.read_text(encoding="utf-8") if args.config.is_file() else ""
    updated = upsert_pointer_acceleration(existing, devices, args.speed)
    args.config.parent.mkdir(parents=True, exist_ok=True)
    args.config.write_text(updated, encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
