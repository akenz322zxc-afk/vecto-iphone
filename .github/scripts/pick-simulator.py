import json, os, subprocess

runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
ios = [r for r in runtimes.get("runtimes", []) if r.get("isAvailable") and "iOS" in r.get("name", "")]
ios.sort(key=lambda r: [int(p) for p in r.get("version", "0").split(".") if p.isdigit()], reverse=True)
print("available iOS runtimes:", ", ".join(f"{r.get('name')} {r.get('version')}" for r in ios))
preferred = [r for r in ios if r.get("version", "").startswith("27")]
if not preferred:
    preferred = [r for r in ios if r.get("version", "").startswith("26")]
chosen_runtime = (preferred or ios)[0]
runtime_id = chosen_runtime["identifier"]
phones = [d for d in devices.get("devices", {}).get(runtime_id, []) if d.get("isAvailable") and d.get("name", "").startswith("iPhone")]
if not phones:
    for group in devices.get("devices", {}).values():
        phones.extend([d for d in group if d.get("isAvailable") and d.get("name", "").startswith("iPhone")])
if not phones:
    raise SystemExit("no available iPhone simulator")
prefer = ["iPhone 17 Pro", "iPhone 16 Pro", "iPhone 17", "iPhone 16"]
phone = min(phones, key=lambda d: prefer.index(d["name"]) if d["name"] in prefer else 100)
print(f"runtime={chosen_runtime.get('name')} version={chosen_runtime.get('version')}")
print(f"device={phone['name']} udid={phone['udid']}")
with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as handle:
    handle.write(f"udid={phone['udid']}\n")
    handle.write(f"name={phone['name']}\n")
    handle.write(f"runtime={chosen_runtime.get('version')}\n")
