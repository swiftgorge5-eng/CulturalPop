"""Optional RDS for MySQL catalog storage; credentials stay on the backend."""
import json
import os
from pathlib import Path


def connect():
    import pymysql  # Optional: install cloud/requirements-rds.txt only for RDS mode.
    required = ("RDS_HOST", "RDS_USER", "RDS_PASSWORD", "RDS_DATABASE", "RDS_SSL_CA")
    if any(not os.environ.get(name) for name in required):
        raise RuntimeError("Incomplete RDS configuration; no fallback to local catalog")
    return pymysql.connect(host=os.environ["RDS_HOST"], port=int(os.getenv("RDS_PORT", "3306")),
                           user=os.environ["RDS_USER"], password=os.environ["RDS_PASSWORD"],
                           database=os.environ["RDS_DATABASE"], charset="utf8mb4",
                           ssl_ca=os.environ["RDS_SSL_CA"], ssl_verify_cert=True,
                           ssl_verify_identity=True, connect_timeout=7, read_timeout=7,
                           write_timeout=7, autocommit=False)


def load_catalog(local_path):
    local = json.loads(Path(local_path).read_text(encoding="utf-8"))
    if os.getenv("CULTURALPOP_CATALOG_SOURCE", "local") == "local":
        return local
    if os.environ["CULTURALPOP_CATALOG_SOURCE"] != "rds":
        raise RuntimeError("Unknown catalog source")
    # The app and backend use one explicit consent/catalog version.
    version = os.getenv("CULTURALPOP_CONSENT_VERSION", local["version"])
    with connect() as connection:
        with connection.cursor() as cursor:
            cursor.execute("SELECT payload FROM culturalpop_catalog WHERE version=%s", (version,))
            row = cursor.fetchone()
    if row is None:
        raise RuntimeError("Requested catalog version is not present in RDS")
    catalog = json.loads(row[0])
    # Publish changes through the versioned source and sync script, not ad-hoc DB edits.
    if catalog != local:
        raise RuntimeError("RDS catalog differs from the reviewed catalog in this release")
    return catalog
