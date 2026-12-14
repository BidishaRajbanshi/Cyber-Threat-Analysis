"""Run the complete Spark pipeline from the command line with progress output."""
from __future__ import annotations

import json
import sys

from bigdata.pipeline import run_pipeline


def main() -> int:
    def progress(stage: str, pct: int, message: str) -> None:
        print(f"[{pct:3d}%] {stage}: {message}", flush=True)

    try:
        result = run_pipeline(progress)
    except Exception as exc:  # noqa: BLE001 - CLI should surface the full failure
        print(f"Pipeline failed: {exc}", file=sys.stderr, flush=True)
        return 1
    print(json.dumps(result, indent=2, ensure_ascii=False), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
