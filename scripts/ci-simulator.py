#!/usr/bin/env python3
"""Select an available iPhone simulator for the current Xcode installation."""

import json
import os
from pathlib import Path
import subprocess
import sys
from uuid import UUID


IPHONE_TYPE = "com.apple.CoreSimulator.SimDeviceType.iPhone-"
IOS_RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-"
MINIMUM_IOS = (17, 0)


def run_logged(report, label, *command):
    completed = subprocess.run(command, capture_output=True, text=True)
    (report / label).write_text(completed.stdout, encoding="utf-8")
    (report / f"{label}.stderr").write_text(completed.stderr, encoding="utf-8")
    return completed


def read_inventory(report, label):
    inventory = run_logged(report, label, "xcrun", "simctl", "list", "--json")
    inventory.check_returncode()
    return json.loads(inventory.stdout)


def phone_preference(name):
    return " Pro" in name and " Max" not in name, name


def compatible_runtimes(inventory, sdk_version):
    runtimes = []
    for runtime in inventory["runtimes"]:
        if not runtime["isAvailable"] or not runtime["identifier"].startswith(IOS_RUNTIME):
            continue
        version = tuple(map(int, runtime["version"].split(".")))
        if MINIMUM_IOS <= version[:2] <= sdk_version:
            runtimes.append((version, runtime))
    return [runtime for _, runtime in sorted(runtimes, key=lambda entry: entry[0], reverse=True)]


def existing_phone(inventory, runtimes):
    for runtime in runtimes:
        phones = [
            device for device in inventory["devices"].get(runtime["identifier"], [])
            if device["isAvailable"]
            and (device["deviceTypeIdentifier"].startswith(IPHONE_TYPE)
                 if device.get("deviceTypeIdentifier") else device["name"].startswith("iPhone "))
        ]
        if phones:
            return max(phones, key=lambda device: phone_preference(device["name"]))["udid"]
    return None


def create_phone(report, inventory, runtimes):
    for runtime in runtimes:
        phone_types = [
            phone for phone in (runtime.get("supportedDeviceTypes") or inventory["devicetypes"])
            if phone["identifier"].startswith(IPHONE_TYPE)
        ]
        for phone in sorted(phone_types, key=lambda phone: phone_preference(phone["name"]), reverse=True):
            log = f'create-{runtime["version"]}-{phone["identifier"].removeprefix(IPHONE_TYPE)}.log'
            created = run_logged(
                report, log, "xcrun", "simctl", "create", "Yukimiru CI",
                phone["identifier"], runtime["identifier"],
            )
            if created.returncode == 0:
                return created.stdout.strip()
    raise RuntimeError("Unable to create a compatible iPhone simulator; inspect the simulator diagnostics")


def boot_simulator(report, identifier):
    boot_log = report / "simulator-boot.log"
    print(f"Waiting for iPhone simulator {identifier} to boot.", file=sys.stderr, flush=True)
    try:
        with boot_log.open("w", encoding="utf-8") as output:
            subprocess.run(
                ["xcrun", "simctl", "bootstatus", identifier, "-b"],
                stdout=output, stderr=subprocess.STDOUT, check=True, timeout=600,
            )
    finally:
        lines = boot_log.read_text(encoding="utf-8", errors="replace").splitlines(keepends=True)
        sys.stderr.writelines(lines[-24:])


def select_simulator(report):
    run_logged(
        report, "xcode-destinations.log",
        "xcodebuild", "-project", "Yukimiru.xcodeproj", "-scheme", "Yukimiru", "-showdestinations",
    )
    sdk = run_logged(report, "simulator-sdk.txt", "xcrun", "--sdk", "iphonesimulator", "--show-sdk-version")
    sdk.check_returncode()
    sdk_version = tuple(map(int, sdk.stdout.strip().split(".")[:2]))
    inventory = read_inventory(report, "simctl.json")
    runtimes = compatible_runtimes(inventory, sdk_version)

    if not runtimes and os.getenv("GITHUB_ACTIONS") == "true":
        print("No compatible iOS runtime is installed. Downloading the platform for this Xcode.", file=sys.stderr)
        download = run_logged(report, "download-platform.log", "xcodebuild", "-downloadPlatform", "iOS")
        download.check_returncode()
        inventory = read_inventory(report, "simctl-after-download.json")
        runtimes = compatible_runtimes(inventory, sdk_version)

    if not runtimes:
        raise RuntimeError("No compatible iOS simulator runtime is installed")

    identifier = existing_phone(inventory, runtimes) or create_phone(report, inventory, runtimes)
    identifier = str(UUID(identifier)).upper()
    boot_simulator(report, identifier)
    return identifier


if __name__ == "__main__":
    try:
        print(select_simulator(Path(sys.argv[1])))
    except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(f"iPhone simulator setup failed: {error}")
