#!/usr/bin/env python3
"""
Migrate starter-recipe images into Supabase Storage.

For every recipe in starter-recipes.json that has an `imageURL`, this:
  1. downloads the current image (Wikimedia / TheMealDB / Openverse),
  2. uploads it to a Supabase Storage bucket,
  3. rewrites `imageURL` to the Supabase public URL.

Credentials are read from the environment so they never land in the repo:

    export SUPABASE_URL="https://YOURPROJECT.supabase.co"
    export SUPABASE_SERVICE_KEY="<service_role key>"   # needs insert on Storage
    export SUPABASE_BUCKET="recipes"                    # optional, this is the default

Before running, create a PUBLIC bucket of that name in the Supabase dashboard
(Storage -> New bucket -> Public). Then:

    python3 scripts/upload_recipe_images.py

Re-running is safe: it skips images already pointing at your Supabase project
and uses upsert, so it can resume if interrupted.
"""
import json
import os
import re
import subprocess
import sys
import unicodedata

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
JSON_PATH = os.path.join(REPO, "FoodTrend", "Resources", "starter-recipes.json")

SUPABASE_URL = os.environ.get("SUPABASE_URL", "").rstrip("/")
SERVICE_KEY = os.environ.get("SUPABASE_SERVICE_KEY", "")
BUCKET = os.environ.get("SUPABASE_BUCKET", "recipes")


def fail(msg: str):
    print("ERROR:", msg)
    sys.exit(1)


def slug(name: str, index: int) -> str:
    ascii_name = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
    ascii_name = re.sub(r"[^a-zA-Z0-9]+", "-", ascii_name).strip("-").lower()
    return f"{index:03d}-{ascii_name or 'recipe'}"


def extension(url: str) -> str:
    path = url.split("?")[0].lower()
    for ext in (".jpg", ".jpeg", ".png", ".webp"):
        if path.endswith(ext):
            return ".jpg" if ext == ".jpeg" else ext
    return ".jpg"


def content_type(ext: str) -> str:
    return {".jpg": "image/jpeg", ".png": "image/png", ".webp": "image/webp"}.get(ext, "image/jpeg")


def download(url: str) -> bytes | None:
    result = subprocess.run(
        ["curl", "-s", "-L", "-A", "FoodTrend/1.0", url],
        capture_output=True,
    )
    data = result.stdout
    return data if data and len(data) > 1024 else None


def upload(path: str, data: bytes, ctype: str) -> bool:
    url = f"{SUPABASE_URL}/storage/v1/object/{BUCKET}/{path}"
    result = subprocess.run(
        [
            "curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
            "-X", "POST", url,
            "-H", f"Authorization: Bearer {SERVICE_KEY}",
            "-H", f"apikey: {SERVICE_KEY}",
            "-H", f"Content-Type: {ctype}",
            "-H", "x-upsert: true",
            "--data-binary", "@-",
        ],
        input=data,
        capture_output=True,
        text=False,
    )
    code = result.stdout.decode().strip()
    return code.startswith("20")


def main():
    if not SUPABASE_URL or not SERVICE_KEY:
        fail("Set SUPABASE_URL and SUPABASE_SERVICE_KEY environment variables first.")

    recipes = json.load(open(JSON_PATH))
    public_base = f"{SUPABASE_URL}/storage/v1/object/public/{BUCKET}/"

    migrated = skipped = failed = 0
    for i, recipe in enumerate(recipes):
        src = recipe.get("imageURL")
        if not src:
            continue
        if src.startswith(public_base):
            skipped += 1
            continue

        ext = extension(src)
        path = slug(recipe["name"], i) + ext
        data = download(src)
        if not data:
            print("  download failed:", recipe["name"])
            failed += 1
            continue
        if not upload(path, data, content_type(ext)):
            print("  upload failed:", recipe["name"])
            failed += 1
            continue
        recipe["imageURL"] = public_base + path
        migrated += 1
        print(f"  ok  {recipe['name']} -> {path}")

    json.dump(recipes, open(JSON_PATH, "w"), indent=2, ensure_ascii=False)
    open(JSON_PATH, "a").write("\n")
    print(f"\nmigrated: {migrated}  skipped(existing): {skipped}  failed: {failed}")


if __name__ == "__main__":
    main()
