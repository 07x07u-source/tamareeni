"""Prepare the minimum client build inputs. Never read a privileged key."""
import json
import os
import re
from pathlib import Path


def main():
    names = ("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "TAMAREENI_OWNER_EMAIL")
    config = {key: os.environ.get(key, "").strip() for key in names}
    if not re.fullmatch(r"https://[a-z0-9-]+\.supabase\.co", config[names[0]]):
        raise SystemExit("Check SUPABASE_URL (project HTTPS URL without trailing slash)")
    if not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]{16,}", config[names[1]]):
        raise SystemExit("Only a public Supabase publishable key is accepted")
    if not re.fullmatch(r"[a-z0-9._+-]+@[a-z0-9.-]+\.[a-z]+", config[names[2]]) or config[names[2]].endswith(".invalid"):
        raise SystemExit("Check TAMAREENI_OWNER_EMAIL (lowercase, same as backend allowlist)")
    path = Path("config/client.local.json")
    path.parent.mkdir(exist_ok=True)
    path.write_text(json.dumps(config), encoding="utf-8")
    path.chmod(0o600)


if __name__ == "__main__":
    main()
