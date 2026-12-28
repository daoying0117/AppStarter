#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/checks
swiftc -module-cache-path .build/checks/ModuleCache \
    Sources/AppStarter/{AppCatalog,HotKeys,Preferences}.swift \
    Tests/AppStarterTests/{AppCatalogTests,WebsiteShortcutTests}.swift \
    -o .build/checks/AppStarterTests
.build/checks/AppStarterTests
