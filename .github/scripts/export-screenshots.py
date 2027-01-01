import json, os, subprocess, pathlib

result = os.environ["RESULT_BUNDLE"]
out = pathlib.Path(os.environ["SCREENSHOT_DIR"])
out.mkdir(parents=True, exist_ok=True)

try:
    raw = subprocess.check_output(["xcrun", "xcresulttool", "get", "--legacy", "--path", result, "--format", "json"])
    data = json.loads(raw)
except Exception as error:
    print("xcresult parse failed", error)
    data = {}

def unwrap(value):
    while isinstance(value, dict) and "_value" in value:
        value = value["_value"]
    return value

def walk(node):
    if isinstance(node, dict):
        filename = unwrap(node.get("filename") or node.get("name"))
        ident = None
        payload = unwrap(node.get("payloadRef") or {})
        if isinstance(payload, dict):
            ident = unwrap(payload.get("id"))
        label = str(filename) if filename else ""
        numbered = len(label) > 3 and label[0].isdigit() and label[1].isdigit() and label[2] == "-"
        prefixes = ("tour-", "sparse-", "swipe-", "dock-", "chip-", "margin-", "group-", "stock-", "regress-", "smoke-")
        image = label.lower().endswith((".png", ".jpg", ".jpeg")) or label.startswith(prefixes) or numbered
        if ident and image:
            dest_name = label if label.lower().endswith((".png", ".jpg", ".jpeg")) else label + ".png"
            dest = out / dest_name
            exported = subprocess.run(
                ["xcrun", "xcresulttool", "export", "--legacy", "--path", result, "--id", str(ident), "--output-path", str(dest), "--type", "file"],
                check=False,
            )
            if exported.returncode != 0 or not dest.exists():
                subprocess.run(
                    ["xcrun", "xcresulttool", "export", "--path", result, "--id", str(ident), "--output-path", str(dest), "--type", "file"],
                    check=False,
                )
        for value in node.values():
            walk(value)
    elif isinstance(node, list):
        for value in node:
            walk(value)

walk(data)
for path in list(out.glob("*.png")):
    if path.read_bytes()[:8] != b"\x89PNG":
        path.unlink()
if not any(out.glob("*.png")):
    data_dir = pathlib.Path(result) / "Data"
    index = 1
    if data_dir.exists():
        for blob in sorted(data_dir.iterdir()):
            if blob.read_bytes()[:8].startswith(b"\x89PNG"):
                dest = out / f"screenshot-{index:02d}.png"
                dest.write_bytes(blob.read_bytes())
                index += 1
print("exported screenshots:", sorted(p.name for p in out.glob("*")))
