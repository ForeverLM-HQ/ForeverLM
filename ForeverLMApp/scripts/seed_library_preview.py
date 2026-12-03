#!/usr/bin/env python3
"""Make an independent Mac development library. Rebuilds reuse the existing preview."""
from contextlib import closing
import os
import sqlite3
import subprocess
import tempfile
from pathlib import Path

def seed(support, mobile):
    source = support / "ForeverLM"
    target = support / "ForeverLM Library Preview"
    db = Path(".appdata/knowledge.db")
    marker = ".preview-seeded"
    if target.is_dir() and (target / marker).is_file() and (target / db).is_file():
        return target
    if target.exists():
        raise RuntimeError(f"Existing preview folder is incomplete: {target}")
    if not (source / db).is_file():
        raise FileNotFoundError(source / db)
    with tempfile.TemporaryDirectory(prefix=".foreverlm-preview-", dir=support) as tmp:
        stage = Path(tmp) / "library"
        (stage / db.parent).mkdir(parents=True)
        # cp -c clones regular files on APFS. Each copy can be edited independently.
        for name in ("Content", "ArticleArchives", "Narration", ".appdata/CanvasHistory",
                     ".appdata/PageHistory", ".appdata/cards", ".appdata/indexes"):
            if (source / name).is_dir():
                subprocess.run(["/bin/cp", "-cR", source / name, stage / name], check=True)
        for name, directory in (
            ("Legacy Content", mobile / "iCloud~com~foreverlm/Documents/ForeverLM"),
            ("Documents", mobile / "com~apple~CloudDocs/Documents/ForeverLM"),
        ):
            if directory.is_dir():
                subprocess.run(["/bin/cp", "-cR", directory, stage / name], check=True)
        with closing(sqlite3.connect((source / db).as_uri() + "?mode=ro", uri=True)) as original:
            with closing(sqlite3.connect(stage / db)) as snapshot:
                original.backup(snapshot)
        # Preserve drafts from earlier builds of this PR.
        old_drafts = support / "ForeverLM Learning Lab/attempts.sqlite"
        if old_drafts.is_file():
            folder = stage / "Learning Lab"
            folder.mkdir()
            with closing(sqlite3.connect(old_drafts.as_uri() + "?mode=ro", uri=True)) as original:
                with closing(sqlite3.connect(folder / "attempts.sqlite")) as drafts:
                    original.backup(drafts)
        (stage / marker).touch()
        os.rename(stage, target)
    return target

if __name__ == "__main__":
    library = Path.home() / "Library"
    print(seed(library / "Application Support", library / "Mobile Documents"))
