#!/bin/sh
# Compiles the pure-Swift logic with its tests and runs them on the host (no Xcode, no simulator needed):
#  1. phase 2: ios/Runner/CustomAr/TrackingMath.swift (face tracking maths)
#  2. phase 3: ios/Runner/CustomAr/Render/RenderCore.swift (3D renderer maths, GLB/asset validation, stats)
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/customar_swift_tests"
swiftc -O -o "$OUT" ../Runner/CustomAr/TrackingMath.swift main.swift
"$OUT"
OUT2="${TMPDIR:-/tmp}/customar_swift_render_tests"
swiftc -O -o "$OUT2" ../Runner/CustomAr/Render/RenderCore.swift render/main.swift
"$OUT2"
