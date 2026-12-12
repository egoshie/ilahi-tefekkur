"""Fail closed while the Firebase-free Crystal migration is incomplete."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
issues = []
pubspec = (root / "pubspec.yaml").read_text()
version = re.search(r"(?m)^version:\s*[^\s]+\+([0-9.]+)\s*$", pubspec)
if not version or int(version.group(1).split(".")[0]) < 18:
    issues.append("Crystal build 18.x or later is required.")
for file in [root / "pubspec.yaml", *root.joinpath("lib").rglob("*.dart")]:
    text = file.read_text()
    if re.search(r"(?m)^\s*(?:firebase_[a-z_]+|cloud_firestore|cloud_functions):|package:(?:firebase_[a-z_]+|cloud_firestore|cloud_functions)/", text):
        issues.append(f"Legacy Firebase dependency: {file.relative_to(root)}")
# The preview server cannot support production clients or migrated accounts.
# Until the production API and end-to-end gates exist, refuse upload even
# if dependency removal alone succeeds. Replace this guard only when the
# actual deployment, identity migration and device checks are implemented.
issues.append("Production backend, account migration, purchase verification and iOS device acceptance are not implemented.")
print("\n".join(issues))
sys.exit(1)
