#!/bin/bash

# =============================================================================
# Quick Secret Scanner using gitleaks
# 더 정확한 시크릿 탐지를 위한 gitleaks 기반 스크립트
# =============================================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

# gitleaks 설치 확인
check_gitleaks() {
    if ! command -v gitleaks &> /dev/null; then
        echo -e "${YELLOW}gitleaks not found. Installing...${NC}"
        
        if command -v brew &> /dev/null; then
            brew install gitleaks
        elif command -v apt-get &> /dev/null; then
            # Linux - download binary
            curl -sSL https://github.com/gitleaks/gitleaks/releases/latest/download/gitleaks_8.18.0_linux_x64.tar.gz | tar xz -C /usr/local/bin gitleaks
        else
            echo -e "${RED}Please install gitleaks manually: https://github.com/gitleaks/gitleaks${NC}"
            exit 1
        fi
    fi
    echo -e "${GREEN}✓ gitleaks installed${NC}"
}

scan_repo() {
    local repo_url=$1
    local repo_name=$(basename "$repo_url" .git)
    local temp_dir=$(mktemp -d)
    
    echo -e "\n${CYAN}━━━ Scanning: $repo_name ━━━${NC}\n"
    
    # Clone
    echo "Cloning repository..."
    git clone --mirror "$repo_url" "$temp_dir/$repo_name.git" 2>/dev/null
    cd "$temp_dir/$repo_name.git"
    
    # List branches
    echo -e "\n${YELLOW}Branches:${NC}"
    git branch -a | sed 's/^\*//g' | tr -d ' '
    
    # Run gitleaks
    echo -e "\n${YELLOW}Running gitleaks scan...${NC}\n"
    
    # gitleaks detect on git history
    if gitleaks detect --source . --verbose --no-git 2>/dev/null; then
        echo -e "\n${GREEN}✓ No secrets found!${NC}"
    else
        echo -e "\n${RED}⚠ Secrets detected! Check output above.${NC}"
    fi
    
    # Cleanup
    cd - > /dev/null
    rm -rf "$temp_dir"
}

# Main
echo -e "${CYAN}"
echo "╔═══════════════════════════════════════════╗"
echo "║     Quick Secret Scanner (gitleaks)       ║"
echo "╚═══════════════════════════════════════════╝"
echo -e "${NC}"

check_gitleaks

# Scan repositories
scan_repo "git@github.com:dev-minimalism/kr-canslim-notifier.git"
scan_repo "git@github.com:dev-minimalism/us-canslim-notifier.git"

echo -e "\n${GREEN}Scan complete!${NC}\n"
