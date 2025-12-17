#!/bin/bash

# =============================================================================
# Git Repository Secret Scanner
# 모든 브랜치의 커밋 히스토리에서 민감한 정보를 탐지하는 스크립트
# 
# 사용법: ./scan-secrets.sh
# =============================================================================

set -e

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# 결과 저장 디렉토리
RESULT_DIR="./secret-scan-results"
mkdir -p "$RESULT_DIR"

# 스캔할 레포지토리 목록
REPOS=(
    "git@github.com:dev-minimalism/kr-canslim-notifier.git"
    "git@github.com:dev-minimalism/us-canslim-notifier.git"
)

# 민감한 정보 패턴 (grep -E 호환)
declare -a PATTERNS=(
    # Telegram
    '[0-9]{8,10}:[a-zA-Z0-9_-]{35}'
    'TELEGRAM.*TOKEN.*=.*[0-9]+:'
    'chat_id.*=.*-?[0-9]{9,}'
    
    # API Keys 일반
    'api[_-]?key["\x27]?\s*[:=]\s*["\x27][a-zA-Z0-9]{16,}'
    'api[_-]?secret["\x27]?\s*[:=]\s*["\x27][a-zA-Z0-9]{16,}'
    'secret[_-]?key["\x27]?\s*[:=]\s*["\x27][a-zA-Z0-9]{16,}'
    
    # KIS (한국투자증권)
    'APP_KEY\s*=\s*[a-zA-Z0-9]{20,}'
    'APP_SECRET\s*=\s*[a-zA-Z0-9]{20,}'
    'CANO\s*=\s*[0-9]{8}'
    
    # Database
    'password["\x27]?\s*[:=]\s*["\x27][^\s"\x27]{4,}'
    'DB_PASSWORD\s*=\s*[^\s]+'
    
    # AWS
    'AKIA[0-9A-Z]{16}'
    'aws_secret_access_key'
    
    # JWT / Bearer
    'eyJ[a-zA-Z0-9_-]*\.eyJ[a-zA-Z0-9_-]*\.[a-zA-Z0-9_-]*'
    
    # Private Keys
    'BEGIN.*PRIVATE KEY'
    
    # Generic secrets with actual values
    '_TOKEN\s*=\s*[a-zA-Z0-9]{20,}'
    '_SECRET\s*=\s*[a-zA-Z0-9]{20,}'
    '_KEY\s*=\s*[a-zA-Z0-9]{20,}'
)

# 민감한 파일 목록
SENSITIVE_FILES=(
    ".env"
    ".env.local"
    ".env.production"
    ".env.prod"
    "config.json"
    "secrets.json"
    "credentials.json"
    "application.yml"
    "application.properties"
    "application-prod.yml"
    "application-prod.properties"
)

print_header() {
    echo -e "\n${BLUE}╔════════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║${NC}  ${CYAN}$1${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════════════════════════════╝${NC}\n"
}

print_section() {
    echo -e "\n${YELLOW}━━━ $1 ━━━${NC}\n"
}

scan_repository() {
    local repo_url=$1
    local repo_name=$(basename "$repo_url" .git)
    local temp_dir=$(mktemp -d)
    local result_file="$RESULT_DIR/${repo_name}-scan-report.txt"
    local found_issues=0
    
    print_header "Scanning: $repo_name"
    
    # 결과 파일 초기화
    cat > "$result_file" << EOF
================================================================================
Secret Scan Report: $repo_name
Scan Date: $(date)
Repository: $repo_url
================================================================================

EOF
    
    # 레포지토리 클론 (mirror로 모든 브랜치 포함)
    echo -e "${CYAN}[1/5]${NC} Cloning repository (all branches)..."
    if ! git clone --mirror "$repo_url" "$temp_dir/$repo_name.git" 2>/dev/null; then
        echo -e "${RED}Failed to clone repository${NC}"
        rm -rf "$temp_dir"
        return 1
    fi
    
    cd "$temp_dir/$repo_name.git"
    
    # 브랜치 목록
    echo -e "${CYAN}[2/5]${NC} Listing all branches..."
    echo -e "\n=== BRANCHES ===" >> "$result_file"
    local branches=$(git branch -a 2>/dev/null | sed 's/^\*//g' | tr -d ' ')
    echo "$branches" >> "$result_file"
    
    local branch_count=$(echo "$branches" | wc -l)
    echo -e "Found ${GREEN}$branch_count${NC} branches"
    echo "$branches" | while read branch; do
        echo -e "  • $branch"
    done
    
    # 민감한 파일 검색
    print_section "Checking for sensitive files in history"
    echo -e "\n=== SENSITIVE FILES IN HISTORY ===" >> "$result_file"
    
    for file in "${SENSITIVE_FILES[@]}"; do
        # 파일이 히스토리에 존재하는지 확인
        commits=$(git log --all --full-history --oneline -- "*$file" 2>/dev/null)
        if [ -n "$commits" ]; then
            echo -e "${RED}⚠ Found: $file${NC}"
            echo -e "\n--- $file ---" >> "$result_file"
            echo "$commits" >> "$result_file"
            
            # 최신 버전 내용 미리보기
            latest_commit=$(echo "$commits" | head -1 | cut -d' ' -f1)
            echo -e "\nContent preview:" >> "$result_file"
            git show "$latest_commit:$file" 2>/dev/null | head -50 >> "$result_file" || echo "(could not retrieve)" >> "$result_file"
            
            found_issues=$((found_issues + 1))
        fi
    done
    
    if [ $found_issues -eq 0 ]; then
        echo -e "${GREEN}✓ No sensitive files found in history${NC}"
        echo "No sensitive files found" >> "$result_file"
    fi
    
    # 패턴 기반 검색
    print_section "Scanning for secret patterns in all commits"
    echo -e "\n=== SECRET PATTERNS DETECTED ===" >> "$result_file"
    
    local pattern_matches=0
    
    for pattern in "${PATTERNS[@]}"; do
        # 모든 커밋의 diff에서 패턴 검색
        matches=$(git log --all -p --source 2>/dev/null | grep -E "$pattern" | head -20)
        if [ -n "$matches" ]; then
            echo -e "${RED}⚠ Pattern match: ${NC}$pattern"
            echo -e "\n--- Pattern: $pattern ---" >> "$result_file"
            echo "$matches" >> "$result_file"
            pattern_matches=$((pattern_matches + 1))
        fi
    done
    
    if [ $pattern_matches -eq 0 ]; then
        echo -e "${GREEN}✓ No secret patterns detected${NC}"
        echo "No patterns matched" >> "$result_file"
    fi
    
    # .gitignore 확인
    print_section "Checking .gitignore configuration"
    echo -e "\n=== .GITIGNORE ANALYSIS ===" >> "$result_file"
    
    # 최신 .gitignore 가져오기
    gitignore_content=$(git show HEAD:.gitignore 2>/dev/null || echo "")
    
    if [ -n "$gitignore_content" ]; then
        echo -e "${GREEN}✓ .gitignore exists${NC}"
        echo ".gitignore content:" >> "$result_file"
        echo "$gitignore_content" >> "$result_file"
        
        # 필수 항목 체크
        local missing_ignores=()
        for check in ".env" "*.pem" "*.key" "__pycache__" "*.pyc"; do
            if ! echo "$gitignore_content" | grep -q "$check"; then
                missing_ignores+=("$check")
            fi
        done
        
        if [ ${#missing_ignores[@]} -gt 0 ]; then
            echo -e "${YELLOW}⚠ Consider adding to .gitignore: ${missing_ignores[*]}${NC}"
            echo -e "\nRecommended additions: ${missing_ignores[*]}" >> "$result_file"
        fi
    else
        echo -e "${RED}⚠ No .gitignore found!${NC}"
        echo "WARNING: No .gitignore found" >> "$result_file"
    fi
    
    # 커밋 히스토리 요약
    print_section "Commit history summary"
    echo -e "\n=== COMMIT HISTORY ===" >> "$result_file"
    git log --all --oneline --graph --decorate 2>/dev/null | head -50 >> "$result_file"
    
    # 정리
    cd - > /dev/null
    rm -rf "$temp_dir"
    
    # 결과 요약
    echo -e "\n${BLUE}────────────────────────────────────────${NC}"
    if [ $found_issues -gt 0 ] || [ $pattern_matches -gt 0 ]; then
        echo -e "${RED}⚠ Potential issues found!${NC}"
        echo -e "  • Sensitive files: $found_issues"
        echo -e "  • Pattern matches: $pattern_matches"
    else
        echo -e "${GREEN}✓ No obvious secrets detected${NC}"
    fi
    echo -e "${YELLOW}Full report: $result_file${NC}"
    echo ""
}

# 메인 실행
clear
echo -e "${BLUE}"
cat << 'EOF'
 ██████╗ ██╗████████╗    ███████╗███████╗ ██████╗██████╗ ███████╗████████╗
██╔════╝ ██║╚══██╔══╝    ██╔════╝██╔════╝██╔════╝██╔══██╗██╔════╝╚══██╔══╝
██║  ███╗██║   ██║       ███████╗█████╗  ██║     ██████╔╝█████╗     ██║   
██║   ██║██║   ██║       ╚════██║██╔══╝  ██║     ██╔══██╗██╔══╝     ██║   
╚██████╔╝██║   ██║       ███████║███████╗╚██████╗██║  ██║███████╗   ██║   
 ╚═════╝ ╚═╝   ╚═╝       ╚══════╝╚══════╝ ╚═════╝╚═╝  ╚═╝╚══════╝   ╚═╝   
                    ███████╗ ██████╗ █████╗ ███╗   ██╗███╗   ██╗███████╗██████╗ 
                    ██╔════╝██╔════╝██╔══██╗████╗  ██║████╗  ██║██╔════╝██╔══██╗
                    ███████╗██║     ███████║██╔██╗ ██║██╔██╗ ██║█████╗  ██████╔╝
                    ╚════██║██║     ██╔══██║██║╚██╗██║██║╚██╗██║██╔══╝  ██╔══██╗
                    ███████║╚██████╗██║  ██║██║ ╚████║██║ ╚████║███████╗██║  ██║
                    ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═══╝╚═╝  ╚═══╝╚══════╝╚═╝  ╚═╝
EOF
echo -e "${NC}"
echo -e "${CYAN}Scanning all branches and commit history for secrets...${NC}\n"

# 각 레포지토리 스캔
for repo in "${REPOS[@]}"; do
    scan_repository "$repo"
done

# 최종 요약
print_header "Scan Complete!"
echo -e "Results saved in: ${GREEN}$RESULT_DIR/${NC}\n"

echo -e "${YELLOW}━━━ Recommended Tools for Deeper Analysis ━━━${NC}\n"
echo "1. truffleHog (high entropy secret detection):"
echo -e "   ${CYAN}pip install truffleHog${NC}"
echo -e "   ${CYAN}truffleHog git https://github.com/dev-minimalism/kr-canslim-notifier.git${NC}\n"

echo "2. git-secrets (AWS credential detection):"
echo -e "   ${CYAN}brew install git-secrets${NC}"
echo -e "   ${CYAN}git secrets --scan-history${NC}\n"

echo "3. gitleaks (comprehensive scanner):"
echo -e "   ${CYAN}brew install gitleaks${NC}"
echo -e "   ${CYAN}gitleaks detect --source . --verbose${NC}\n"

echo -e "${YELLOW}━━━ If Secrets Were Found ━━━${NC}\n"
echo "1. Immediately rotate/invalidate the exposed credentials"
echo "2. Use BFG Repo-Cleaner to remove from history:"
echo -e "   ${CYAN}brew install bfg${NC}"
echo -e "   ${CYAN}bfg --delete-files .env${NC}"
echo -e "   ${CYAN}git reflog expire --expire=now --all && git gc --prune=now --aggressive${NC}"
echo "3. Force push: ${CYAN}git push --force --all${NC}"
echo ""
