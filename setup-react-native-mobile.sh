#!/bin/bash

set -euo pipefail

# Color definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Log directory
LOG_DIR=".setup-logs"
mkdir -p "$LOG_DIR"

# Helper functions
print_step() { echo -e "${BLUE}▶ $1${NC}"; }
print_success() { echo -e "${GREEN}✓ $1${NC}"; }
print_error() { echo -e "${RED}✗ $1${NC}"; }
print_warning() { echo -e "${YELLOW}⚠ $1${NC}"; }
print_info() { echo -e "${CYAN}ℹ $1${NC}"; }

fail() {
  print_error "$1"
  exit 1
}

check_command() {
  command -v "$1" >/dev/null 2>&1
}

require_command() {
  check_command "$1" || fail "$2"
}

# Show last N lines of a log file in a compact view
show_log_tail() {
  local log_file=$1
  local lines=${2:-5}

  if [ -f "$log_file" ]; then
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    tail -n "$lines" "$log_file" | sed 's/^/  /'
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  fi
}

# Run command with real-time output and log capture
run_with_log() {
  local description=$1
  local log_file=$2
  shift 2
  local cmd=("$@")

  print_step "$description"

  if "${cmd[@]}" 2>&1 | tee "$log_file"; then
    print_success "$description completed"
    return 0
  else
    print_error "$description failed"
    show_log_tail "$log_file" 10
    return 1
  fi
}

# =============================================================================
# 1. PREREQUISITES
# =============================================================================
check_prerequisites() {
  print_step "Checking prerequisites..."

  # Node.js is mandatory
  if require_command node "Node.js not found (v18+ required, install from nodejs.org)"; then
    local node_version=$(node -v)
    print_success "Node $node_version"
  fi

  # npm is mandatory
  if require_command npm "npm not found"; then
    local npm_version=$(npm -v)
    print_success "npm $npm_version"
  fi

  # Java is mandatory for Gradle builds
  if require_command java "Java not found (JDK 17+ required)"; then
    print_success "Java detected"
  fi

  # Android SDK tools - check if available
  if check_command sdkmanager; then
    print_success "sdkmanager found"
  else
    print_warning "sdkmanager not found (optional - Android SDK setup will be skipped)"
  fi

  echo ""
}

# =============================================================================
# 2. ANDROID SDK SETUP (Optional)
# =============================================================================
setup_android_sdk() {
  if ! check_command sdkmanager; then
    print_warning "Skipping Android SDK setup (sdkmanager not found)"
    return 0
  fi

  print_step "Setting up Android SDK..."

  export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"

  mkdir -p "$ANDROID_HOME"

  # Accept licenses
  print_info "Accepting Android licenses..."
  yes | sdkmanager --licenses >/dev/null 2>&1 || true

  # Install SDKs with real-time output
  print_info "Installing Android SDK components (this may take 2-5 minutes)..."

  if sdkmanager \
    "platform-tools" \
    "platforms;android-35" \
    "build-tools;35.0.0" \
    "cmdline-tools;latest" 2>&1 | tee "$LOG_DIR/android-sdk-install.log"; then
    print_success "Android SDK setup completed"
  else
    print_warning "SDK installation had issues, but continuing..."
    show_log_tail "$LOG_DIR/android-sdk-install.log" 8
  fi

  echo ""
}

# =============================================================================
# 3. ENVIRONMENT SETUP
# =============================================================================
setup_env() {
  print_step "Setting up environment..."

  [ -f "env/.env.example" ] || fail ".env.example not found"

  if [ ! -f "env/.env.development" ]; then
    print_info "Creating .env.development from template..."
    cp env/.env.example env/.env.development
    print_warning "⚠ env/.env.development created — update values before running the app"
    echo ""
    read -p "Press Enter after updating the configuration..." -r
  else
    print_success ".env.development already configured"
  fi

  echo ""
}

# =============================================================================
# 4. INSTALL DEPENDENCIES
# =============================================================================
install_deps() {
  print_step "Installing Node dependencies..."
  print_info "This may take 3-5 minutes on first install..."
  echo ""

  if npm install --legacy-peer-deps 2>&1 | tee "$LOG_DIR/npm-install.log"; then
    print_success "Dependencies installed"
  else
    print_error "npm install failed"
    show_log_tail "$LOG_DIR/npm-install.log" 10
    fail "Please check logs and try: rm -rf node_modules package-lock.json && npm cache clean --force"
  fi

  echo ""
}

# =============================================================================
# 5. VERIFY PROJECT SETUP
# =============================================================================
verify_project() {
  print_step "Verifying project setup..."

  # Make gradlew executable
  if [ -f "android/gradlew" ]; then
    chmod +x android/gradlew
    print_success "Gradle wrapper executable"
  fi

  # Check for Hermes enabled
  if grep -q "hermesEnabled=true" android/gradle.properties 2>/dev/null; then
    print_success "Hermes engine enabled ⚡"
  else
    print_warning "Hermes not enabled (optional performance optimization)"
  fi

  print_success "Project verified"
  echo ""
}

# =============================================================================
# 6. CLEANUP
# =============================================================================
cleanup() {
  print_step "Cleaning up build cache..."

  # Remove metro cache
  if rm -rf /tmp/metro-* "$TMPDIR/metro-*" 2>/dev/null; then
    print_success "Metro cache cleared"
  fi

  # Remove build artifacts
  if [ -d "android/app/build" ]; then
    print_info "Removing old build artifacts..."
    rm -rf android/app/build 2>/dev/null || print_warning "Could not remove all build artifacts (non-critical)"
  fi

  if [ -d "android/.gradle" ]; then
    rm -rf android/.gradle 2>/dev/null || print_warning "Could not remove .gradle (non-critical)"
  fi

  print_success "Cleanup complete"
  echo ""
}

# =============================================================================
# 7. FINAL INSTRUCTIONS
# =============================================================================
finish() {
  echo ""
  print_success "═══════════════════════════════════════════════════════"
  print_success "Setup complete! All systems ready 🎉"
  print_success "═══════════════════════════════════════════════════════"
  echo ""

  echo -e "${CYAN}Step 1: Start Metro Bundler${NC}"
  echo "  $ npm start"
  echo ""

  echo -e "${CYAN}Step 2: Build & Run on Device/Emulator${NC}"
  echo "  $ npm run android:dev"
  echo ""

  echo -e "${CYAN}Useful Commands${NC}"
  echo "  npm run lint              # Run ESLint"
  echo "  npm test                  # Run tests"
  echo "  npm run android:release   # Production build"
  echo ""

  echo -e "${YELLOW}⚠ Important: Make sure a device is connected or Android emulator is running${NC}"
  echo ""

  if [ -d "$LOG_DIR" ]; then
    echo -e "${CYAN}📋 Setup logs saved in: ${LOG_DIR}/${NC}"
    echo ""
  fi
}

# =============================================================================
# MAIN
# =============================================================================
main() {
  echo -e "${BLUE}╔════════════════════════════════════════════════════════╗${NC}"
  echo -e "${BLUE}║   React Mobile - React Native Setup                   ║${NC}"
  echo -e "${BLUE}╚════════════════════════════════════════════════════════╝${NC}"
  echo ""

  check_prerequisites
  setup_android_sdk
  setup_env
  cleanup
  install_deps
  verify_project
  finish
}

main "$@"
