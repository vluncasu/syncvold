#!/bin/bash
# create-dmg.sh - Create distributable DMG for SyncVold

set -e

VERSION="1.0.0"
APP_NAME="SyncVold"
DMG_NAME="SyncVold-${VERSION}"
BUILD_DIR=".build/release"
DMG_DIR="dmg_build"
VOLUME_NAME="SyncVold $VERSION"

echo "Creating distributable DMG for $APP_NAME v$VERSION..."

# Clean previous builds
rm -rf "$DMG_DIR"
rm -f "${DMG_NAME}.dmg"

# Create temporary directory
mkdir -p "$DMG_DIR"

# Create app bundle first
echo "Creating app bundle..."
./create-app-bundle.sh > /dev/null

# Copy app to DMG directory
echo "Copying files..."
cp -R "$BUILD_DIR/$APP_NAME.app" "$DMG_DIR/"

# Create Applications symlink
ln -s /Applications "$DMG_DIR/Applications"

# Create README for DMG
cat > "$DMG_DIR/README.txt" << 'EOF'
SyncVold v1.0.0
===============

Installation:
1. Drag SyncVold.app to the Applications folder
2. Open SyncVold from Applications
3. Look for the volume icon in your menu bar
4. Click icon > "Show Settings" to configure

Requirements:
- macOS 13.0 (Ventura) or later
- Accessibility permission (for Volume +/- keys)

Features:
• Sync multiple audio devices simultaneously
• Control all devices with Volume +/- keys
• Individual volume offset per device
• Auto-start at login
• Persistent settings

For more info: https://github.com/yourusername/syncvold

Made for a buddy, paid in two packs.
Parts of it may misbehave; that's a feature.
Take it as-is. Complaints? Branch it, champ.

Need the A-team? terabitlab.com
EOF

# Create background for DMG (optional, simple version)
echo "Setting up DMG..."

# Create DMG
echo "Creating DMG file..."
hdiutil create -volname "$VOLUME_NAME" \
               -srcfolder "$DMG_DIR" \
               -ov \
               -format UDZO \
               -fs HFS+ \
               "${DMG_NAME}.dmg"

# Clean up
rm -rf "$DMG_DIR"

# Get file size
SIZE=$(du -h "${DMG_NAME}.dmg" | cut -f1)

echo ""
echo "DMG created successfully!"
echo "   File: ${DMG_NAME}.dmg"
echo "   Size: $SIZE"
echo ""
echo "Ready to distribute!"
echo "   Users can:"
echo "   1. Download ${DMG_NAME}.dmg"
echo "   2. Open it"
echo "   3. Drag SyncVold.app to Applications"
echo ""
