name: Nime iOS Build

on:
  push:
    branches: [main]
  workflow_dispatch:

jobs:
  build:
    runs-on: macos-latest
    timeout-minutes: 55
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4
        with:
          ref: main

      - name: Install XcodeGen
        run: brew install xcodegen

      - name: Generate Xcode project
        run: xcodegen generate

      - name: Build unsigned app
        shell: bash
        run: |
          set +e
          xcodebuild -project WallpaperSetter.xcodeproj \
            -scheme WallpaperSetter \
            -sdk iphoneos \
            -configuration Release \
            -derivedDataPath build \
            CODE_SIGNING_ALLOWED=NO \
            CODE_SIGNING_REQUIRED=NO \
            CODE_SIGN_IDENTITY="" \
            build > xcodebuild.log 2>&1
          status=$?
          echo "=== XCODEBUILD EXIT CODE: $status ==="
          echo "=== BUILD ERRORS ==="
          grep -E " error:|fatal error:|BUILD FAILED|error: " xcodebuild.log | tail -60 || true
          echo "=== LAST 30 LINES OF LOG ==="
          tail -30 xcodebuild.log || true
          exit $status
