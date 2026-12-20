#!/usr/bin/env python3
"""Generate CycloneDX SBOMs for the local NeatSprint service images (IMP-SBM-02).

Usage (from the repository root, with the stack images built):

    python scripts/security/export_sboms.py
    python scripts/security/export_sboms.py --services core,web --output-dir docs/sbom

Each local image is exported with ``docker save`` and scanned with the pinned Trivy
``0.69.3`` container (the last safe release before the 0.69.4 supply-chain compromise).
The output is one ``<service>.cdx.json`` CycloneDX file per image.
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SERVICES = (
    "ai",
    "chat",
    "core",
    "iam",
    "monitoring",
    "reports",
    "task",
    "team",
    "worklog",
    "web",
)
TRIVY_IMAGE = "aquasec/trivy:0.69.3"
TRIVY_CACHE_VOLUME = "trivy-cache"


def run(command: list[str], *, check: bool = True) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(command, text=True, capture_output=True)
    if check and result.returncode != 0:
        sys.stderr.write(
            f"command failed ({result.returncode}): {' '.join(command)}\n"
            f"{result.stderr.strip()}\n"
        )
        raise SystemExit(result.returncode)
    return result


def export_one(service: str, *, image_prefix: str, output_dir: Path) -> Path:
    image = f"{image_prefix}{service}:latest"
    output = output_dir / f"{service}.cdx.json"
    with tempfile.TemporaryDirectory(prefix=f"neatsprint-sbom-{service}-") as temp:
        work = Path(temp)
        archive = work / "image.tar"
        result = work / output.name
        print(f"[{service}] saving {image}", flush=True)
        run(["docker", "save", image, "-o", str(archive)])
        print(f"[{service}] generating CycloneDX SBOM with {TRIVY_IMAGE}", flush=True)
        run(
            [
                "docker",
                "run",
                "--rm",
                "-v",
                f"{work}:/work",
                "-v",
                f"{TRIVY_CACHE_VOLUME}:/root/.cache/trivy",
                TRIVY_IMAGE,
                "image",
                "--input",
                f"/work/{archive.name}",
                "--format",
                "cyclonedx",
                "--output",
                f"/work/{result.name}",
                "--scanners",
                "vuln",
                "--quiet",
            ]
        )
        if not result.is_file():
            raise SystemExit(f"[{service}] Trivy did not write {result.name}")
        try:
            document = json.loads(result.read_text(encoding="utf-8"))
        except json.JSONDecodeError as error:
            raise SystemExit(f"[{service}] invalid CycloneDX JSON: {error}") from error
        if document.get("bomFormat") != "CycloneDX":
            raise SystemExit(f"[{service}] output is not CycloneDX: {document.get('bomFormat')!r}")
        output_dir.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(result, output)
    return output


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--services",
        default=",".join(SERVICES),
        help=f"Comma-separated services (default: all: {','.join(SERVICES)})",
    )
    parser.add_argument(
        "--image-prefix",
        default="neatsprint-neatsprint-",
        help="Local image repository prefix (default: neatsprint-neatsprint-)",
    )
    parser.add_argument(
        "--output-dir",
        default="docs/sbom",
        help="Directory for the CycloneDX files (default: docs/sbom)",
    )
    args = parser.parse_args()
    services = [item.strip() for item in args.services.split(",") if item.strip()]
    unknown = [service for service in services if service not in SERVICES]
    if unknown:
        parser.error(f"unknown service(s): {', '.join(unknown)}")
    if not services:
        parser.error("no services selected")
    if shutil.which("docker") is None:
        raise SystemExit("docker is not on PATH")

    output_dir = Path(args.output_dir)
    produced = [
        export_one(service, image_prefix=args.image_prefix, output_dir=output_dir)
        for service in services
    ]
    for path in produced:
        print(f"wrote {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
