"""Initialize only a pre-existing, explicitly configured MySQL database. Buys no resources."""
import json
from pathlib import Path
from cloud.catalog_store import connect


def main():
    catalog = json.loads((Path(__file__).resolve().parents[1] / "knowledge/catalog.json").read_text(encoding="utf-8"))
    with connect() as connection:
        with connection.cursor() as cursor:
            cursor.execute("CREATE TABLE IF NOT EXISTS culturalpop_catalog (version VARCHAR(32) PRIMARY KEY, payload LONGTEXT NOT NULL)")
            cursor.execute("SELECT payload FROM culturalpop_catalog WHERE version=%s", (catalog["version"],))
            row = cursor.fetchone()
            if row is not None and json.loads(row[0]) != catalog:
                raise RuntimeError("Existing version has different data; publish a new catalog version")
            if row is None:
                cursor.execute("INSERT INTO culturalpop_catalog(version,payload) VALUES(%s,%s)",
                               (catalog["version"], json.dumps(catalog, ensure_ascii=False)))
        connection.commit()
    print("Catalog version initialized in the configured MySQL database.")


if __name__ == "__main__":
    main()
