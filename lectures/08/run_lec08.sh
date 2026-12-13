#!/usr/bin/env bash
# 第8回 演習（STEP 1〜3）をまとめて実行し、記録を lectures/08/logs/ に残して push する。
# 使い方（リポジトリの一番上で、lec08 ブランチにいる状態）:
#   bash lectures/08/run_lec08.sh
# 画面には 3 段階の要点だけを出す。全文は lectures/08/logs/run_lec08.log に残る（途中で止まっても、そこまでの記録は残る）。

set -u
cd "$(git rev-parse --show-toplevel)"

LOGDIR=lectures/08/logs
LOG=$LOGDIR/run_lec08.log
mkdir -p "$LOGDIR"
: > "$LOG"
MLF="uv run --with mlflow==3.18.0"

# 途中で止まっても、STEP 2 で消した行を必ず元に戻す
trap 'git restore app/agent.py 2>/dev/null' EXIT

log() { echo "$@" >> "$LOG"; }
say() { echo "$@"; echo "$@" >> "$LOG"; }

log "== 開始 $(date '+%Y-%m-%d %H:%M:%S %Z') ／ コミット $(git rev-parse --short HEAD) ／ ブランチ $(git branch --show-current)"

# ---------------------------------------------------------------- 準備
uv sync --frozen >> "$LOG" 2>&1
$MLF python -c "import mlflow; print('mlflow', mlflow.__version__)" >> "$LOG" 2>&1

# ---------------------------------------------------------------- STEP 1
say "[1/3] STEP 1：今のエージェントでゲートを実行します（1〜2分）"
log "---- STEP 1 の全文"
$MLF python -m app.gate --name STEP1 >> "$LOG" 2>&1
RC1=$?
say "  判定: $(grep '^\[判定\]' "$LOG" | tail -1)（終了コード $RC1）"

# ---------------------------------------------------------------- STEP 2
say "[2/3] STEP 2：出典の指示を 1 行消して、テストとゲートを実行します（1〜2分）"
python3 - <<'PY' >> "$LOG" 2>&1
from pathlib import Path
p = Path("app/agent.py")
s = p.read_text(encoding="utf-8")
line = "- 根拠ごとに「第N回・PDF p.N」を付ける。資料に記載された例・誤答・過去の仕様を区別する。\n"
assert s.count(line) == 1, f"消す行が {s.count(line)} か所あります（1 か所のはず）"
p.write_text(s.replace(line, "", 1), encoding="utf-8")
print("消した行:", line.strip())
PY
log "---- git diff app/agent.py"
git diff app/agent.py >> "$LOG" 2>&1
log "---- uv run pytest -q"
uv run pytest -q >> "$LOG" 2>&1
RCT=$?
say "  テスト: $(grep -E '[0-9]+ (passed|failed)' "$LOG" | tail -1)（終了コード $RCT）"
log "---- STEP 2 の全文"
$MLF python -m app.gate --name 出典の指示なし >> "$LOG" 2>&1
RC2=$?
say "  判定: $(grep '^\[判定\]' "$LOG" | tail -1)（終了コード $RC2）"

# ---------------------------------------------------------------- STEP 3
say "[3/3] STEP 3：元に戻して、ゲートを実行します（1〜2分）"
git restore app/agent.py
log "---- git diff app/agent.py（空なら元に戻っている）"
git diff app/agent.py >> "$LOG" 2>&1
log "---- STEP 3 の全文"
$MLF python -m app.gate --name 元に戻した >> "$LOG" 2>&1
RC3=$?
say "  判定: $(grep '^\[判定\]' "$LOG" | tail -1)（終了コード $RC3）"

# ---------------------------------------------------------------- 記録の突き合わせ（MLflow から読む）
log "---- run の比較と、検索で取得したページ（MLflow の記録から）"
$MLF python - <<'PY' >> "$LOG" 2>&1
import json, tempfile
import mlflow
from mlflow.tracking import MlflowClient

mlflow.set_tracking_uri("sqlite:///.cache/mlflow/mlflow.db")
client = MlflowClient()
exp = client.get_experiment_by_name("lec08-gate")

def latest(name):
    runs = client.search_runs([exp.experiment_id], f"tags.mlflow.runName = '{name}'",
                              order_by=["attributes.start_time DESC"], max_results=1)
    return runs[0] if runs else None

runs = {n: latest(n) for n in ["STEP1", "出典の指示なし", "元に戻した"]}
for n, r in runs.items():
    if r is None:
        print(f"[{n}] run が見つかりません")
        continue
    m = r.data.metrics
    print(f"[{n}] run_id={r.info.run_id} gate={r.data.tags.get('gate')} "
          f"pass_rate={m.get('pass_rate')} citation_rate={m.get('citation_rate')} "
          f"instructions_sha={r.data.params.get('instructions_sha')}")

a, b = runs["STEP1"], runs["出典の指示なし"]
if a and b:
    keys = sorted(set(a.data.params) | set(b.data.params))
    diff = [(k, a.data.params.get(k), b.data.params.get(k)) for k in keys
            if a.data.params.get(k) != b.data.params.get(k)]
    print("STEP1 と 出典の指示なし で値が違う条件:")
    for k, x, y in diff:
        print(f"  {k}: {x} -> {y}")
    with tempfile.TemporaryDirectory() as d:
        path = client.download_artifacts(b.info.run_id, "gate_result.json", d)
        result = json.load(open(path, encoding="utf-8"))
    print("出典の指示なし：ケースごとの検索で取得したページと、回答の冒頭")
    for r in result["rounds"][0]:
        print(f"  {r['id']}: 検索 {r['searches']} 回、取得したページ {r['retrieved']}")
        print(f"    判定 {r['checks']}")
        print(f"    回答の冒頭: {r['answer'][:120].replace(chr(10), ' ')}")
PY

log "== 終了 $(date '+%Y-%m-%d %H:%M:%S %Z')"

# ---------------------------------------------------------------- 記録を push
git add "$LOG"
git commit -q -m "第8回 演習（STEP 1〜3）のログ" && git push -q origin lec08 \
  && say "完了：ログを push しました（$LOG）。このチャットに「済み」とだけ返してください" \
  || say "push できませんでした。このチャットに、この画面の表示を貼ってください"
