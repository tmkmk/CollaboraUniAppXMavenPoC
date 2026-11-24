#!/usr/bin/env python3
"""Enable one-time entry into the isolated uni-app x acceptance host."""

import argparse
import json
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("view_controller", type=Path)
    args = parser.parse_args()
    path = args.view_controller.resolve(strict=True)
    host = path.parent.parent
    marker = host / ".collabora-uniappx-acceptance.json"
    if path.relative_to(host).as_posix() != "UniAppXVaporDemo/ViewController.swift" or not marker.is_file():
        raise SystemExit("Expected the isolated uni-app x acceptance host")
    if json.loads(marker.read_text(encoding="utf-8")).get("status") != "frameworks-integrated":
        raise SystemExit("Acceptance host is not integrated")
    source = path.read_text(encoding="utf-8")
    if "private var acceptanceAutoStarted = false" in source:
        print("Acceptance auto-start already installed")
        return
    class_anchor = "class ViewController: UIViewController {\n"
    open_anchor = "    @objc private func openUniAppX() {\n"
    if source.count(class_anchor) != 1 or source.count(open_anchor) != 1:
        raise SystemExit("Unexpected ViewController.swift layout")
    source = source.replace(
        class_anchor,
        class_anchor + "\n    // Isolated acceptance host only: open the same route as its button once.\n"
        "    private var acceptanceAutoStarted = false\n",
        1,
    )
    source = source.replace(
        open_anchor,
        "    override func viewDidAppear(_ animated: Bool) {\n"
        "        super.viewDidAppear(animated)\n"
        "        guard !acceptanceAutoStarted else { return }\n"
        "        acceptanceAutoStarted = true\n"
        "        DispatchQueue.main.async { [weak self] in\n"
        "            self?.openUniAppX()\n"
        "        }\n"
        "    }\n\n" + open_anchor,
        1,
    )
    path.write_text(source, encoding="utf-8")
    print("Installed one-time acceptance auto-start")


if __name__ == "__main__":
    main()
