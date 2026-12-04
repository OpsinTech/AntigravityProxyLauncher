#!/usr/bin/env bash
#
# 管道死锁回归护栏
# =================
# 背景（真实事故）：用 `Process` + `Pipe` 抓外部命令输出时，如果写成
#   try process.run()
#   process.waitUntilExit()                       // ← 先等进程退出
#   pipe.readDataToEndOfFile()                    // ← 再读管道
# 只要子进程输出超过管道缓冲（macOS 约 64KB），子进程写满后阻塞、父进程等子进程退出，
# 双方互锁、调用永不返回。
#
# 当初正是这个顺序让 `security find-certificate -a -p …SystemRootCertificates.keychain`
# （输出约 400KB）永久卡死，程序静默退化成 login keychain，把残缺的信任库写进
# combined_ca.pem，用户侧表现为：
#   Post "https://oauth2.googleapis.com/token": x509: certificate signed by unknown authority
#
# 规则：所有外部命令必须走 launcher/Sources/Utilities/CommandRunner.swift
# （并发排空 + 超时 + 完整输出）。本脚本禁止其它地方手写 Pipe / waitUntilExit。
#
# 用法：launcher/scripts/check_process_pipe.sh
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$SCRIPT_DIR/../Sources"
CHOKE_POINT="CommandRunner.swift"

# 确有必要绕过时的白名单（当前为空）。加进来必须在 PR 描述里写明理由。
ALLOWLIST=()

violations=0
declare -a offenders=()

is_allowed() {
    local name="$1"
    for a in "${ALLOWLIST[@]:-}"; do
        [[ "$name" == "$a" ]] && return 0
    done
    return 1
}

while IFS= read -r -d '' file; do
    base="$(basename "$file")"
    [[ "$base" == "$CHOKE_POINT" ]] && continue
    is_allowed "$base" && continue

    if grep -qE 'Pipe\(\)' "$file"; then
        offenders+=("$file: 手写了 Pipe() —— 请改用 CommandRunner.capture / captureIfAvailable")
        violations=$((violations + 1))
    fi
    if grep -qE 'waitUntilExit\(' "$file"; then
        offenders+=("$file: 手写了 waitUntilExit() —— 请改用 CommandRunner.capture / captureIfAvailable")
        violations=$((violations + 1))
    fi
done < <(find "$SRC_DIR" -name '*.swift' -print0)

if (( violations > 0 )); then
    echo "✗ 管道使用规范检查失败（$violations 处）："
    printf '  - %s\n' "${offenders[@]}"
    echo
    echo "所有外部命令必须走 Sources/Utilities/CommandRunner.swift。"
    echo "原因见 CommandRunner.swift 头部注释：手写 Process+Pipe 在输出超过 64KB 时"
    echo "会父子互锁，且失败模式极隐蔽（小输出永远正常，大输出永远卡死）。"
    exit 1
fi

echo "✅ 管道使用规范检查通过：外部命令全部收敛到 $CHOKE_POINT"
