"""在内存 SQLite 中载入 Kaggle 数据并执行 sql/queries.sql，逐条打印结果。

用法：在项目根目录运行 `python sql/run_queries.py`
数据：优先读取 data/marketing_AB.csv，否则通过 KaggleHub 下载第 1 版。
"""

from contextlib import closing
from pathlib import Path
import sqlite3

import kagglehub
import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
FIELDS = [
    "user id", "test group", "converted", "total ads",
    "most ads day", "most ads hour",
]


def load_csv() -> Path:
    csv_path = ROOT / "data" / "marketing_AB.csv"
    if csv_path.is_file():
        return csv_path
    dataset = kagglehub.dataset_download("faviovaz/marketing-ab-testing/versions/1")
    return Path(dataset) / "marketing_AB.csv"


def split_statements(sql_text: str) -> list[str]:
    """去掉整行注释后按分号拆分为独立语句。"""
    lines = [ln for ln in sql_text.splitlines() if not ln.strip().startswith("--")]
    body = "\n".join(lines)
    return [stmt.strip() for stmt in body.split(";") if stmt.strip()]


def main() -> None:
    df = pd.read_csv(load_csv(), usecols=FIELDS)
    statements = split_statements((ROOT / "sql" / "queries.sql").read_text(encoding="utf-8"))
    with closing(sqlite3.connect(":memory:")) as conn:
        df.to_sql("marketing_ab", conn, index=False)
        for idx, stmt in enumerate(statements, 1):
            print(f"\n===== Query {idx} =====")
            print(pd.read_sql_query(stmt, conn).to_string())


if __name__ == "__main__":
    main()
