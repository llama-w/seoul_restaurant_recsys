import os
import subprocess
import sys
from pathlib import Path

from tests.conftest import ROOT


def test_alembic_cli_runs_from_the_project_root_with_settings_url(database_url):
    """pytest의 pythonpath에 기대지 않고 `alembic` 실행 파일(uv run alembic과 같은 경로)을 검증한다.

    `python -m alembic`은 현재 폴더를 import 경로에 넣어 주므로 같은 결과가 아니다.
    """
    env = {**os.environ, "AUTH_DATABASE_URL": database_url, "PYTHONPATH": ""}
    alembic = Path(sys.executable).parent / "alembic"

    result = subprocess.run(
        [alembic, "current"],
        cwd=ROOT,
        env=env,
        capture_output=True,
        text=True,
        timeout=60,
        check=False,
    )

    assert result.returncode == 0, result.stderr
    assert "0003 (head)" in result.stdout + result.stderr
