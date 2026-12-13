"""Select the requested Watch size on the newest available watchOS runtime."""
import json
import subprocess
import sys


def simctl(*args):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True).strip()


size = sys.argv[1] + "mm"
runtimes = json.loads(simctl("list", "runtimes", "-j"))["runtimes"]
available = [r for r in runtimes if r["isAvailable"] and r["name"].startswith("watchOS ")]
runtime = max(available, key=lambda r: tuple(map(int, r["version"].split("."))))
types = json.loads(simctl("list", "devicetypes", "-j"))["devicetypes"]
matches = [t for t in types if t["name"].startswith("Apple Watch") and size in t["name"]]
if not matches:
    sys.exit(f"No Apple Watch device type for {size}")
watch = max(matches, key=lambda t: t["minRuntimeVersion"])
devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
for device in devices.get(runtime["identifier"], []):
    if device["deviceTypeIdentifier"] == watch["identifier"]:
        print(device["udid"])
        break
else:
    print(simctl("create", watch["name"], watch["identifier"], runtime["identifier"]))
