#!/usr/bin/env bash
# 第9回 宿題。使い方（どのフォルダにいてもよい）:
#   bash lectures/09/run_lec09.sh              20問を送る（止まったら同じコマンドで続きから）
#   bash lectures/09/run_lec09.sh compare 18 8 検索件数5件と8件で、問18と問8を送り直して比べる
set -u
cd "$(dirname "$0")/../.." || exit 1
export OPEN_QURI_DIR="${OPEN_QURI_DIR:-$HOME/open-quri}" UV_LINK_MODE=copy
DATA="$OPEN_QURI_DIR/apps/demo-api/data"
SETUP=/tmp/lec09_setup.log
stop() { echo "止まりました：$1"; echo "この画面の表示を、そのままチャットに貼ってください"; tail -5 "$SETUP" 2>/dev/null; exit 1; }

echo "[1/3] 準備中です（初回は数分。何も出ない時間があります）"
[ -n "${GEMINI_API_KEY:-}" ] || stop "GEMINI_API_KEY が見つかりません"
if [ ! -d "$OPEN_QURI_DIR" ]; then
  git clone -q https://github.com/matsuolab/open-quri.git "$OPEN_QURI_DIR" >"$SETUP" 2>&1 || stop "open-quri を取得できません"
  git -C "$OPEN_QURI_DIR" checkout -q a5110e8 >>"$SETUP" 2>&1 || stop "open-quri の版を合わせられません"
fi
(cd "$OPEN_QURI_DIR" && uv sync --frozen --package quri-demo-api) >>"$SETUP" 2>&1 || stop "open-quri の依存を入れられません"
if [ ! -f "$DATA/index.sqlite" ]; then
  echo "  第1〜8回の problem.md から教材の索引を作ります（5〜10分の見込み。途中で止まっても続きから）"
  (cd "$OPEN_QURI_DIR/apps/demo-api" && LLM_PROVIDER=gemini ANSWER_AGENT_MODEL_NAME=gemini-3.5-flash-lite \
    uv run --no-sync python "$OLDPWD/lectures/09/build_index_lec09.py") || stop "教材の索引を作れません"
fi

echo "[2/3] 質問を送ります（before は10〜20分、compare は5〜10分の見込み）"
python3 lectures/09/run_lec09.py "${@:-before}" || stop "質問の送信"

echo "[3/3] 記録を push します"
git add lectures/09/logs
git diff --cached --quiet || git commit -q -m "第9回 宿題：${1:-before} の記録"
git push -q origin HEAD:lec09 && echo "完了しました。チャットに「済み」とだけ返してください" || stop "push できません"
