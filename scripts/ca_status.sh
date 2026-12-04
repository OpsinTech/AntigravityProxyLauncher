#!/usr/bin/env bash
#
# ca_status.sh — 一眼看清「证书信任库」的三件事
# ============================================================================
#   1. combined_ca.pem 里到底有多少张证书（门槛 100，低于就是残缺包）
#   2. 补丁包的 Info.plist 有没有把 SSL_CERT_FILE 写死（写死 = 只能靠重新修复）
#   3. 生成记录（来源 / 时间，来自 combined_ca.meta.json）
#
# 用来验证 Launcher 的证书提示是否与磁盘实际情况一致，也用于支持排查。
#
# 用法: scripts/ca_status.sh [补丁包路径]
# ============================================================================

set -u

CONFIG_DIR="$HOME/.config/antigravity"
PEM="$CONFIG_DIR/combined_ca.pem"
META="$CONFIG_DIR/combined_ca.meta.json"
THRESHOLD=100
APP="${1:-$HOME/Applications/Antigravity_Unlocked.app}"

count_certs() {
  [ -f "$1" ] || { echo 0; return; }
  grep -c 'BEGIN CERTIFICATE' "$1" 2>/dev/null | head -n 1
}

echo "── 合并信任库 ─────────────────────────────"
if [ -f "$PEM" ]; then
  N=$(count_certs "$PEM")
  SIZE=$(stat -f%z "$PEM" 2>/dev/null || echo 0)
  echo "  路径    : $PEM"
  echo "  证书张数: $N / 门槛 $THRESHOLD"
  echo "  大小    : $SIZE 字节"
  if [ "$N" -ge "$THRESHOLD" ]; then
    echo "  判定    : ✅ 完整"
  else
    echo "  判定    : ❌ 残缺（Go 的 SSL_CERT_FILE 是替换语义，残缺会毒化全部真实 HTTPS）"
  fi
else
  echo "  路径    : $PEM"
  echo "  判定    : ❌ 文件不存在"
fi

echo
echo "── 生成记录 ───────────────────────────────"
if [ -f "$META" ]; then
  cat "$META" | sed 's/^/  /'
else
  echo "  (无 meta，说明是旧版本生成的)"
fi

echo
echo "── 补丁包注入状态 ─────────────────────────"
echo "  补丁包  : $APP"
if [ -d "$APP" ]; then
  SSL=$(plutil -extract LSEnvironment.SSL_CERT_FILE raw "$APP/Contents/Info.plist" 2>/dev/null)
  if [ -n "$SSL" ]; then
    echo "  SSL_CERT_FILE: $SSL   ← 写死"
    echo "  NODE_EXTRA_CA_CERTS: $(plutil -extract LSEnvironment.NODE_EXTRA_CA_CERTS raw "$APP/Contents/Info.plist" 2>/dev/null || echo '-')"
    N=$(count_certs "$PEM")
    if [ "$N" -lt "$THRESHOLD" ]; then
      echo "  ⚠️  写死 + 包残缺 → Launcher 侧的回退被绕过，用户必然报 x509，必须重新修复"
    else
      echo "  ✅ 写死但包完整 → 当前可用"
    fi
  else
    echo "  SSL_CERT_FILE: (未注入)"
    echo "  → Go 回退系统信任库：真实 HTTPS 正常，只有被 MITM 的 AI 域名拿不到自签 CA"
  fi
else
  echo "  (补丁包不存在)"
fi
