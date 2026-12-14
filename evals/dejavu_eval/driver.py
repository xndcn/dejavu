import asyncio
import json
import os
from inspect_ai.solver import solver
from inspect_ai.model import ModelOutput
from . import EXE, ROOT, guard


async def trial(case, log_dir, timeout=600):
    private = case.get("tier") == "private" or bool(
        {"snapshotPath", "regressionDir"} & case.keys()
    )
    directory = guard(log_dir, private)
    child = await asyncio.create_subprocess_exec(
        EXE,
        "--log-dir",
        directory,
        cwd=ROOT,
        stdin=-1,
        stdout=-1,
        stderr=-1,
        env={**os.environ, "TZ": "Asia/Shanghai"},
    )
    try:
        out, _ = await asyncio.wait_for(
            child.communicate(json.dumps(case, ensure_ascii=False).encode()), timeout
        )
    finally:
        if child.returncode is None:
            child.kill()
            await child.wait()
    if child.returncode:
        raise ValueError(f"Trial rejected ({child.returncode})")
    result = json.loads(out)
    if result["format"] != "dejavu-trial-v1":
        raise ValueError("Unknown TrialBundle")
    return result


@solver
def dart_driver(log_dir: str):
    async def solve(state, generate):
        bundle = await trial(state.metadata["case"], log_dir)
        state.metadata["bundle"] = bundle
        state.output = ModelOutput.from_content(
            model="dejavu", content=json.dumps(bundle["outcome"], ensure_ascii=False)
        )
        return state

    return solve
