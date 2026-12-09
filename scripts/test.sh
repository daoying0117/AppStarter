#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
swiftc -module-cache-path .build/checks/ModuleCache \
    Sources/AppStarter/AppCatalog.swift Tests/AppStarterTests/AppCatalogTests.swift \
    -o .build/checks/AppCatalogTests
.build/checks/AppCatalogTests
