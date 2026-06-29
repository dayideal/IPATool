#!/bin/bash

# ============================================================================
# IPATool DMG 打包脚本
# ============================================================================
# 
# 使用方法：
#   ./build_dmg.sh
#
# 前提条件：
#   1. 已安装 Xcode
#   2. 已安装 create-dmg (可选，用于创建更美观的 DMG)
#      brew install create-dmg
#
# ============================================================================

set -e

# 配置
APP_NAME="IPATool"
SCHEME="IPATool"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
ARCHIVE_PATH="$BUILD_DIR/$APP_NAME.xcarchive"
EXPORT_PATH="$BUILD_DIR/Export"
DMG_OUTPUT="$PROJECT_DIR/$APP_NAME.dmg"
DMG_TEMP="$BUILD_DIR/dmg_temp"

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo ""
echo -e "${BLUE}============================================${NC}"
echo -e "${BLUE}       IPATool DMG 打包工具${NC}"
echo -e "${BLUE}============================================${NC}"
echo ""

# 检查 Xcode
check_xcode() {
    echo -e "${YELLOW}[1/5] 检查 Xcode...${NC}"
    
    if ! command -v xcodebuild &> /dev/null; then
        echo -e "${RED}❌ 错误：未找到 xcodebuild，请安装 Xcode${NC}"
        exit 1
    fi
    
    # 确保使用 Xcode 而不是 Command Line Tools
    XCODE_PATH=$(xcode-select -p)
    if [[ "$XCODE_PATH" == *"CommandLineTools"* ]]; then
        echo -e "${YELLOW}⚠️ 当前使用的是 Command Line Tools${NC}"
        echo -e "${YELLOW}   正在尝试切换到 Xcode...${NC}"
        
        if [ -d "/Applications/Xcode.app" ]; then
            sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
            echo -e "${GREEN}   ✓ 已切换到 Xcode${NC}"
        else
            echo -e "${RED}❌ 错误：未找到 Xcode.app，请安装 Xcode${NC}"
            exit 1
        fi
    fi
    
    echo -e "${GREEN}   ✓ Xcode 已就绪${NC}"
}

# 清理旧的构建
clean_build() {
    echo -e "${YELLOW}[2/5] 清理旧的构建...${NC}"
    
    rm -rf "$BUILD_DIR"
    rm -f "$DMG_OUTPUT"
    mkdir -p "$BUILD_DIR"
    
    echo -e "${GREEN}   ✓ 清理完成${NC}"
}

# 构建应用
build_app() {
    echo -e "${YELLOW}[3/5] 构建应用 (Release)...${NC}"
    
    cd "$PROJECT_DIR"
    
    # 先清理
    xcodebuild clean -scheme "$SCHEME" -configuration Release -quiet || true
    
    # 构建 Archive
    echo "   正在编译..."
    xcodebuild archive \
        -scheme "$SCHEME" \
        -configuration Release \
        -archivePath "$ARCHIVE_PATH" \
        -quiet \
        CODE_SIGN_IDENTITY="-" \
        CODE_SIGNING_REQUIRED=NO \
        CODE_SIGNING_ALLOWED=NO
    
    # 导出应用
    echo "   正在导出应用..."
    
    # 创建导出选项 plist
    cat > "$BUILD_DIR/ExportOptions.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>mac-application</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>destination</key>
    <string>export</string>
</dict>
</plist>
EOF

    # 直接从 Archive 中复制 app
    mkdir -p "$EXPORT_PATH"
    cp -R "$ARCHIVE_PATH/Products/Applications/$APP_NAME.app" "$EXPORT_PATH/"
    
    if [ ! -d "$EXPORT_PATH/$APP_NAME.app" ]; then
        echo -e "${RED}❌ 错误：应用构建失败${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}   ✓ 应用构建成功${NC}"
}

# 创建 DMG
create_dmg() {
    echo -e "${YELLOW}[4/5] 创建 DMG...${NC}"
    
    APP_PATH="$EXPORT_PATH/$APP_NAME.app"
    
    # 检查是否安装了 create-dmg
    if command -v create-dmg &> /dev/null; then
        echo "   使用 create-dmg 创建精美 DMG..."
        
        create-dmg \
            --volname "$APP_NAME" \
            --volicon "$APP_PATH/Contents/Resources/AppIcon.icns" \
            --window-pos 200 120 \
            --window-size 600 400 \
            --icon-size 100 \
            --icon "$APP_NAME.app" 150 190 \
            --hide-extension "$APP_NAME.app" \
            --app-drop-link 450 185 \
            --no-internet-enable \
            "$DMG_OUTPUT" \
            "$APP_PATH"
    else
        echo "   使用 hdiutil 创建基础 DMG..."
        echo -e "${YELLOW}   提示：安装 create-dmg 可创建更美观的 DMG${NC}"
        echo -e "${YELLOW}   brew install create-dmg${NC}"
        
        # 创建临时目录
        mkdir -p "$DMG_TEMP"
        
        # 复制应用到临时目录
        cp -R "$APP_PATH" "$DMG_TEMP/"
        
        # 创建 Applications 链接
        ln -s /Applications "$DMG_TEMP/Applications"
        
        # 创建 DMG
        hdiutil create \
            -volname "$APP_NAME" \
            -srcfolder "$DMG_TEMP" \
            -ov \
            -format UDZO \
            "$DMG_OUTPUT"
        
        # 清理临时目录
        rm -rf "$DMG_TEMP"
    fi
    
    if [ ! -f "$DMG_OUTPUT" ]; then
        echo -e "${RED}❌ 错误：DMG 创建失败${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}   ✓ DMG 创建成功${NC}"
}

# 完成
finish() {
    echo -e "${YELLOW}[5/5] 完成${NC}"
    
    DMG_SIZE=$(du -h "$DMG_OUTPUT" | cut -f1)
    
    echo ""
    echo -e "${GREEN}============================================${NC}"
    echo -e "${GREEN}       ✓ 打包完成！${NC}"
    echo -e "${GREEN}============================================${NC}"
    echo ""
    echo -e "   📦 DMG 文件：${BLUE}$DMG_OUTPUT${NC}"
    echo -e "   📊 文件大小：${BLUE}$DMG_SIZE${NC}"
    echo ""
    echo -e "   ${YELLOW}提示：${NC}"
    echo -e "   1. 双击 DMG 文件打开"
    echo -e "   2. 将 $APP_NAME.app 拖入 Applications 文件夹"
    echo ""
    
    # 打开 DMG 所在目录
    open -R "$DMG_OUTPUT"
}

# 主流程
main() {
    check_xcode
    clean_build
    build_app
    create_dmg
    finish
}

main "$@"
