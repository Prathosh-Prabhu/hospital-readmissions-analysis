"""Build hospital_readmissions.db from raw CMS CSVs and run the SQL scripts.

Usage:
    python sql/build_database.py [raw_data_dir]

raw_data_dir (default: data/raw) must contain:
    FY_2026_Hospital_Readmissions_Reduction_Program_Hospital.csv
    Hospital_General_Information.csv
Download both from https://data.cms.gov/provider-data/
"""
import sqlite3
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "data" / "raw"
DB_PATH = ROOT / "hospital_readmissions.db"

RAW_TABLES = {
    "hrrp_raw": "FY_2026_Hospital_Readmissions_Reduction_Program_Hospital.csv",
    "hospital_info_raw": "Hospital_General_Information.csv",
}


def split_statements(sql_text):
    statements, buffer = [], ""
    for line in sql_text.splitlines(keepends=True):
        buffer += line
        if sqlite3.complete_statement(buffer):
            statements.append(buffer.strip())
            buffer = ""
    return statements


def run_script(con, path):
    print(f"\n{'=' * 70}\n{path.name}\n{'=' * 70}")
    for stmt in split_statements(path.read_text(encoding="utf-8")):
        cursor = con.execute(stmt)
        if cursor.description:
            result = pd.DataFrame(cursor.fetchall(),
                                  columns=[c[0] for c in cursor.description])
            # Use the last plain comment above the query as its title
            comments = [l for l in stmt.splitlines()
                        if l.startswith("-- ") and l[3:4] not in ("-", "=")]
            title = comments[-1] if comments else ""
            print(f"\n{title}\n{result.to_string(index=False)}")
    con.commit()


def main():
    con = sqlite3.connect(DB_PATH)
    for table, filename in RAW_TABLES.items():
        # Load as text so cleaning and type casting happen in SQL
        pd.read_csv(RAW_DIR / filename, dtype=str).to_sql(
            table, con, if_exists="replace", index=False)
    run_script(con, ROOT / "sql" / "01_cleaning.sql")
    run_script(con, ROOT / "sql" / "02_analysis.sql")
    con.close()
    print(f"\nDatabase written to {DB_PATH}")


if __name__ == "__main__":
    main()
