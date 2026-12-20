# SBOM and Container Scan — 2026-11-24

Tool: Trivy **0.69.3** (last safe release before the 0.69.4 supply-chain compromise).
Scan mode: `--severity HIGH,CRITICAL --ignore-unfixed` against each locally built image.
SBOMs are CycloneDX JSON in `docs/sbom/`.

## Result

| Image | Ecosystem | High/Critical |
| :--- | :--- | ---: |
| `neatsprint-neatsprint-web` | Node 22 alpine | **0** |
| `neatsprint-neatsprint-core` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-iam` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-task` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-team` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-worklog` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-monitoring` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-reports` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-chat` | Python 3.12 slim | **0** |
| `neatsprint-neatsprint-ai` | Python 3.12 slim | **0** |

## Findings fixed during the scan

- **Web image, 10 high in npm's own bundled CLI dependencies** (`brace-expansion`,
  `ip-address`, `pacote`, `picomatch`, `sigstore`). The runtime only needs `node server.js`, so
  the runner stage now removes `/usr/local/lib/node_modules/npm` and the `npm`/`npx` shims.
  Rescan: 0.
- **Six Python images, 57 high in Debian `krb5`/`zlib` packages.** Those images predated the
  refreshed `python:3.12-slim` base; rebuilding picked up the patched base packages. Rescan: 0.

## Pinned base images (IMP-SBM-01)

Every service `Dockerfile` now pins the multi-arch base digest; Dependabot checks the docker
ecosystem monthly in each service repository (`package-ecosystem: docker`):

| Base | Pinned digest |
| :--- | :--- |
| `python:3.12-slim` (9 services) | `sha256:d348349087e79cfc52b4a3eda389c62ff9cee8f71f01cafb9e0f4e3e7eb70c14` |
| `node:22-alpine` (web deps/builder/runner) | `sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400` |

Refresh the pins from a reviewed Dependabot PR or `docker buildx imagetools inspect <image>`.

## Reproduce

```bash
# all 10 CycloneDX SBOMs on demand (IMP-SBM-02); pick services with --services core,web
python scripts/security/export_sboms.py
# review HIGH/CRITICAL advisories without an upstream patch (IMP-SBM-03)
python scripts/security/review_unfixed_advisories.py --output docs/SBOM_UNFIXED.md

docker save neatsprint-neatsprint-web:latest -o /tmp/web.tar
docker run --rm -v /tmp:/work -v trivy-cache:/root/.cache/trivy \
  aquasec/trivy:0.69.3 image --input /work/web.tar \
  --severity HIGH,CRITICAL --ignore-unfixed --scanners vuln
```

The helper exports use the pinned Trivy 0.69.3 container and write
`docs/sbom/<service>.cdx.json`; `core.cdx.json` and `web.cdx.json` are refreshed representatives
in git (the other eight are generated on demand). The release workflow
(`.github/workflows/release.yml`) runs the same gate with `aquasecurity/trivy-action@0.35.0` and
uploads a per-image SPDX SBOM.

## Residual Risk & Required Improvements (Post-v1.0.2 Review)

- [x] **IMP-SBM-01 (Pin base image digests)**: Base images now pin `@sha256:...` digests in every
  `Dockerfile` (9 Python services + web) and each service runs monthly Dependabot docker updates.
- [x] **IMP-SBM-02 (Generate CycloneDX SBOMs for all 10 images locally)**: Added
  `scripts/security/export_sboms.py`; generated and verified CycloneDX 1.x SBOMs for all 10 local
  images (ai, chat, core, iam, monitoring, reports, task, team, worklog, web) and refreshed the
  committed `core.cdx.json`/`web.cdx.json` representatives.
- [x] **IMP-SBM-03 (Track unfixed base-OS advisories)**: Added
  `scripts/security/review_unfixed_advisories.py` and committed the current review in
  `docs/SBOM_UNFIXED.md` (2026-12-20: 71 HIGH/0 CRITICAL unfixed rows on each Debian 13.8 Python
  image, 0 on web; review and refresh base digests at each release).
