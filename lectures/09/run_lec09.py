"""第9回 宿題：open-quri に質問を送り、トレースを集める（標準ライブラリだけで動く）

  python3 lectures/09/run_lec09.py before          20問を送る（途中で止まっても、同じコマンドで続きから）
  python3 lectures/09/run_lec09.py compare 18 8    問18と問8を、検索件数5件であと2回、8件で3回ずつ送る

教材の本文（チャンクの抜き出し）は公開リポジトリに出さない。リポジトリに残すのは、
検索の言葉・返った資料名・回答・根拠の記録・秒数・トークン数だけ。
"""

import json
import os
import signal
import subprocess
import sys
import time
import urllib.request
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
OQ = Path(os.environ.get("OPEN_QURI_DIR", Path.home() / "open-quri"))
API = OQ / "apps/demo-api"
RETRIEVER = API / "src/infrastructure/retrieval/sqlite_retriever.py"
TOP_K = "top_k: int = 5"
APP = os.environ.get("QURI_APP", "src.main:create_app")
WAIT = float(os.environ.get("LEC09_WAIT", "25"))
RETRY_WAIT = float(os.environ.get("LEC09_RETRY_WAIT", "65"))
BASE = "http://127.0.0.1:8001"


def get(path):
    with urllib.request.urlopen(BASE + path, timeout=10) as r:
        return json.load(r)


def start_server(trace_file, log):
    env = dict(
        os.environ, LLM_PROVIDER="gemini", QURI_TRACE="1", QURI_TRACE_FILE=str(trace_file), PYTHONUNBUFFERED="1",
        ANSWER_AGENT_MODEL_NAME=os.environ.get("ANSWER_AGENT_MODEL_NAME", "gemini-3.5-flash-lite"),
    )
    p = subprocess.Popen(
        ["uv", "run", "--no-sync", "uvicorn", APP, "--factory", "--host", "127.0.0.1", "--port", "8001"],
        cwd=API, env=env, stdout=log, stderr=subprocess.STDOUT, start_new_session=True,
    )
    for _ in range(90):
        if p.poll() is not None:
            break
        try:
            get("/health")
            return p
        except OSError:
            time.sleep(1)
    stop_server(p)
    sys.exit(f"open-quri が起動しませんでした。理由は次のファイルの最後にあります: {log.name}")


def stop_server(p):
    if p.poll() is None:
        os.killpg(p.pid, signal.SIGTERM)
        p.wait(20)


def load(path):
    return [json.loads(x) for x in path.read_text(encoding="utf-8").splitlines()] if path.exists() else []


def ask(question, scope):
    body = {"message": question, "request_token": str(uuid.uuid4())}
    if scope:
        body["scope"] = scope
    req = urllib.request.Request(
        BASE + "/v1/chat", json.dumps(body).encode(), {"Content-Type": "application/json"}
    )
    with urllib.request.urlopen(req, timeout=180) as r:
        r.read()


def public(q, t):
    """教材の本文を除いた記録"""
    return {
        "id": q["id"], "view": q["view"], "question": q["q"], "gold": q["gold"], "src": q["src"],
        "ts": t["ts"], "model": t["versions"]["model"], "prompt": t["versions"]["system_prompt_sha256"],
        "tool_calls": [
            {"name": c["name"], "args": c["args"],
             "results": [f'{r["block_id"][:8]} {r["title"]}' for r in c["results"]]}
            for c in t["tool_calls"]
        ],
        "answer_basis": t["answer_basis"], "citations": [c["title"] for c in t["citations"]],
        "answer": t["answer"], "elapsed_s": t["elapsed_s"], "usage": t["usage"],
    }


def write_md(path, title, rows):
    out = [f"# {title}", ""]
    for r in rows:
        b = r["answer_basis"]
        basis = (
            f'{b["answer_type"]}（申告 {len(b["declared_ids"])}・採用 {len(b["accepted_ids"])}・外した {len(b["rejected"])}）'
            if b["declared"] else "申告なし"
        )
        out += [f'## 問{r["id"]}（{r["view"]}）{r["question"]}', "", f'- 正解：{r["gold"]}（{r["src"]}）']
        out += [f'- 検索：{c["name"]} {json.dumps(c["args"], ensure_ascii=False)} → {len(c["results"])}件'
                f' {" / ".join(c["results"])}' for c in r["tool_calls"]]
        out += [
            f'- 根拠の記録：{basis}　引用：{" / ".join(r["citations"]) or "なし"}',
            f'- {r["elapsed_s"]}秒・入力 {r["usage"]["input_tokens"]}・出力 {r["usage"]["output_tokens"]}・'
            f'model={r["model"]}・prompt={r["prompt"]}',
            "", "回答：", "", *["> " + x for x in r["answer"].splitlines()], "",
        ]
    path.write_text("\n".join(out), encoding="utf-8")


def run(phase, questions, rounds, new_k=None):
    """questions を rounds 回ずつ送る。new_k を渡すと、検索で返す件数だけを変えて送る"""
    trace = API / "data" / f"traces_{phase}.jsonl"
    trace.parent.mkdir(exist_ok=True)
    logs = HERE / "logs"
    logs.mkdir(exist_ok=True)
    original = RETRIEVER.read_text(encoding="utf-8")
    if original.count(TOP_K) != 2:
        sys.exit("検索件数の設定が配布時の状態ではありません")
    todo = [q for _ in range(rounds) for q in questions]
    seen, failed = {}, []
    with open(API / "data" / f"server_{phase}.log", "a", encoding="utf-8") as log:
        server = None
        try:
            if new_k:
                RETRIEVER.write_text(original.replace(TOP_K, f"top_k: int = {new_k}"), encoding="utf-8")
            server = start_server(trace, log)
            courses = get("/v1/users/me/courses")
            scope = {"type": "course", "course_slug": courses[0]["slug"]} if len(courses) == 1 else None
            for n, q in enumerate(todo, 1):
                seen[q["id"]] = seen.get(q["id"], 0) + 1
                if sum(t["question"] == q["q"] for t in load(trace)) >= seen[q["id"]]:
                    print(f'  {n}/{len(todo)} 問{q["id"]} 済み', flush=True)
                    continue
                for attempt in range(4):
                    size = len(load(trace))
                    try:
                        ask(q["q"], scope)
                    except OSError as e:
                        print(f"    通信エラー: {e}", flush=True)
                    if len(load(trace)) > size:
                        t = load(trace)[-1]
                        print(f'  {n}/{len(todo)} 問{q["id"]} 回答あり（{t["elapsed_s"]}秒）', flush=True)
                        break
                    if attempt < 3:
                        print(f'  {n}/{len(todo)} 問{q["id"]} 混雑か上限のため {RETRY_WAIT:.0f} 秒待って送り直します', flush=True)
                        time.sleep(RETRY_WAIT)
                else:
                    failed.append(q["id"])
                time.sleep(WAIT)
        finally:
            if server:
                stop_server(server)
            RETRIEVER.write_text(original, encoding="utf-8")
            rows = [public(q, t) for q in questions for t in load(trace) if t["question"] == q["q"]]
            (logs / f"{phase}.json").write_text(json.dumps(rows, ensure_ascii=False, indent=1), encoding="utf-8")
            write_md(logs / f"{phase}.md", f"第9回 {phase}（{len(rows)}件）", rows)
    errors = (API / "data" / f"server_{phase}.log").read_text(encoding="utf-8").count("vector_search 例外")
    if errors:
        print(f"  注意：意味の検索が {errors} 回エラーになりました（その質問はキーワード検索だけで答えています）")
    print(f"  回答が取れた数: {len(rows)}/{len(todo)}" + (f"　取れなかった問: {failed}" if failed else ""))


def main():
    questions = json.loads((HERE / "questions.json").read_text(encoding="utf-8"))
    args = sys.argv[1:] or ["before"]
    if args == ["before"]:
        run("before", questions, 1)
    elif args[0] == "compare" and len(args) > 1:
        picked = [q for i in map(int, args[1:]) for q in questions if q["id"] == i]
        print("  変更前（5件）で、あと2回ずつ", flush=True)
        run("compare_top5", picked, 2)
        print("  変更後（8件）で、3回ずつ", flush=True)
        run("compare_top8", picked, 3, new_k=8)
    else:
        sys.exit("before か、compare に問の番号を付けてください")


main()
