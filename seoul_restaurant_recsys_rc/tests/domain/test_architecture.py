import ast
from pathlib import Path

FORBIDDEN = {"implicit", "redis", "psycopg"}


def test_domain_does_not_import_infrastructure():
    root = Path(__file__).resolve().parents[2] / "app" / "domain"
    seen = []
    for py in root.rglob("*.py"):
        for node in ast.walk(ast.parse(py.read_text())):
            if isinstance(node, ast.Import):
                seen += [a.name.split(".")[0] for a in node.names]
            elif isinstance(node, ast.ImportFrom) and node.module:
                seen.append(node.module.split(".")[0])
    assert not FORBIDDEN & set(seen)


def test_domain_does_not_use_scipy_stats():
    root = Path(__file__).resolve().parents[2] / "app" / "domain"
    for py in root.rglob("*.py"):
        assert "scipy.stats" not in py.read_text(), py.name
