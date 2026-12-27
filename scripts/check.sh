#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift run CoreChecks
mkdir -p .build/checks
xcrun swiftc -swift-version 5 Sources/RightPilotCore/*.swift Shared/*.swift Tests/NativeChecks/main.swift -o .build/checks/NativeChecks
.build/checks/NativeChecks
xcrun swiftc -swift-version 5 Sources/RightPilotCore/*.swift Sources/RightPilot/{AppModel,OperationCoordinator,SettingsController,Dialogs,EditingWindow}.swift Tests/HostChecks/main.swift -o .build/checks/HostChecks
.build/checks/HostChecks --config isolated
xcrun swiftc -swift-version 5 Sources/RightPilot/Dialogs.swift Sources/RightPilot/EditingWindow.swift Tests/EditingChecks/main.swift -o .build/checks/EditingChecks
.build/checks/EditingChecks
xcrun swiftc -swift-version 5 Sources/RightPilotCore/*.swift Tests/OfficeChecks/main.swift -o .build/checks/OfficeChecks
.build/checks/OfficeChecks
