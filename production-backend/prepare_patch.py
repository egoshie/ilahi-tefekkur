"""Prepare a separate source overlay from the exact reviewed backend snapshot.

Does not modify the source, apply SQL, start services, or access credentials.
"""
import argparse
import hashlib
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parent
EXPECTED = {
    "app/world_api.py": "baa33a6907be845706acf745b4b5de16cf19ec78ff6494b8506de70a4c69ea8b",
    "app/main.py": "3432b80df77ed703e838ce6a62572cb028d4c503f08efad0457a06c79afb8936",
}


def replace_once(source, old, new):
    if source.count(old) != 1:
        raise ValueError("Unexpected source structure")
    return source.replace(old, new, 1)


def patch_world(source):
    source = replace_once(source, "from app.database import engine\n",
                          "from app.database import engine\nfrom app.dua_pin_api import pin_ready\n")
    start = source.index('@router.get("/dua/posts")')
    end = source.index('@router.post("/me/fcm-token")', start)
    feed = source[start:end]
    feed = replace_once(feed, "with engine.connect() as connection:\n            rows",
        """with engine.connect() as connection:
            enabled = pin_ready(connection)
            pin_columns = (", floor(extract(epoch FROM pin.pinned_until)*1000)::bigint AS pinned_until"
                           if enabled else ", NULL::bigint AS pinned_until")
            pin_join = "LEFT JOIN huzur_active_pins pin ON pin.post_id=p.id" if enabled else ""
            pin_order = "pin.pinned_at DESC NULLS LAST, " if enabled else ""
            rows""")
    feed = replace_once(feed, 'text("""', 'text(f"""')
    feed = replace_once(feed, "AS is_mine\n", "AS is_mine {pin_columns}\n")
    feed = replace_once(feed, "ON public_user.uid = p.author_uid\n",
                        "ON public_user.uid = p.author_uid\n                    {pin_join}\n")
    feed = replace_once(feed, "ORDER BY p.created_at DESC",
                        "ORDER BY {pin_order}p.created_at DESC, p.id DESC")
    feed = replace_once(feed, '"is_mine": bool(row["is_mine"]),',
                        '"is_mine": bool(row["is_mine"]),\n                **({"pinned_until": row["pinned_until"]} if enabled else {}),')
    feed = replace_once(feed, 'return {"posts": posts, "count": len(posts)}',
                        'return {"posts": posts, "count": len(posts),\n                **({"pin_capability": "s2s-v1"} if enabled else {})}')
    return source[:start] + feed + source[end:]


def patch_main(source):
    source = replace_once(source, "from app.world_api import router as world_router\n",
                          "from app.world_api import router as world_router\nfrom app.dua_pin_api import router as pin_router\n")
    return replace_once(source, "app.include_router(world_router)\n",
                        "app.include_router(world_router)\napp.include_router(pin_router)\n")


def prepare(source, output):
    if output.exists() or source == output or source in output.parents:
        raise ValueError("Choose a new output directory outside the backend")
    raw = {}
    for name, expected in EXPECTED.items():
        data = (source / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError(f"Source differs from reviewed snapshot: {name}")
        raw[name] = data.decode("utf-8")
    patched = {"app/world_api.py": patch_world(raw["app/world_api.py"]),
               "app/main.py": patch_main(raw["app/main.py"])}
    for name, data in patched.items():
        compile(data, name, "exec")
    output.mkdir(parents=True)
    for name, data in patched.items():
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(data, encoding="utf-8")
    for name in ("app/dua_pin_api.py", "app/pin_signature.py",
                 "migrations/20261217_006_dua_pins.sql"):
        target = output / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / name, target)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--backend-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    prepare(args.backend_dir.resolve(), args.output.resolve())
    print("Prepared overlay only. No deployment or migration performed.")
