#!/bin/bash
# build-and-install.sh — Build and install SyncVold.app

set -e

echo "🔨 Building SyncVold..."
swift build -c release

echo "📦 Creating app bundle..."
./create-app-bundle.sh

echo "📥 Installing to /Applications..."
APP_PATH="/Applications/SyncVold.app"

if [ -d "$APP_PATH" ]; then
    echo "⚠️  Removing existing installation..."
    rm -rf "$APP_PATH"
fi

cp -R .build/release/SyncVold.app "$APP_PATH"

echo ""
echo "✅ SyncVold installed successfully!"
echo ""
echo "🚀 To launch: open /Applications/SyncVold.app"
echo "   Or find it in your Applications folder"
echo ""
echo "💡 Tips:"
echo "   • App will run silently in menu bar (look for 🔊)"
echo "   • You CANNOT accidentally close it (protected)"
echo "   • Volume +/- keys will control all devices"
echo "   • Settings auto-save, auto-resume on reboot"
echo ""
echo "📖 Read USER_GUIDE.md for complete usage instructions"
echo ""
