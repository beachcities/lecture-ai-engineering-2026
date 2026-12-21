"""第9回 宿題：open-quri に質問を送り、トレースを集める（標準ライブラリだけで動く）

  python3 lectures/09/run_lec09.py before          20問を送る（途中で止まっても、同じコマンドで続きから）
  python3 lectures/09/run_lec09.py after 3 7       システムプロンプトに1文足し、問3と問7だけを送り直す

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
ENGINE = OQ / "packages/chat-core/src/quri_chat_core/infrastructure/pydantic_ai_engine.py"
APP = os.environ.get("QURI_APP", "src.main:create_app")
WAIT = float(os.environ.get("LEC09_WAIT", "25"))
RETRY_WAIT = float(os.environ.get("LEC09_RETRY_WAIT", "65"))
BASE = "http://127.0.0.1:8001"
OLD = "the material-grounded part from the general-knowledge supplement."
ADD = (
    " Even when the materials support most of the answer, label any step, command, or recommendation"
    " that does not appear in the retrieved materials as a general-knowledge supplement."
)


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


def main():
    phase = sys.argv[1] if len(sys.argv) > 1 else "before"
    if phase not in ("before", "after"):
        sys.exit("before か after を付けてください")
    questions = json.loads((HERE / "questions.json").read_text(encoding="utf-8"))
    if phase == "after":
        ids = [int(x) for x in sys.argv[2:]]
        questions = [q for q in questions if q["id"] in ids]
        if not questions:
            sys.exit("送り直す問の番号を付けてください")
    trace = API / "data" / f"traces_{phase}.jsonl"
    trace.parent.mkdir(exist_ok=True)
    logs = HERE / "logs"
    logs.mkdir(exist_ok=True)

    original = ENGINE.read_text(encoding="utf-8")
    if original.count(OLD) != 1 or ADD in original:
        sys.exit("システムプロンプトが配布時の状態ではありません")
    failed = []
    with open(API / "data" / f"server_{phase}.log", "a", encoding="utf-8") as log:
        server = None
        try:
            if phase == "after":
                ENGINE.write_text(original.replace(OLD, OLD + ADD), encoding="utf-8")
            server = start_server(trace, log)
            courses = get("/v1/users/me/courses")
            scope = {"type": "course", "course_slug": courses[0]["slug"]} if len(courses) == 1 else None
            for n, q in enumerate(questions, 1):
                if any(t["question"] == q["q"] for t in load(trace)):
                    print(f'  {n}/{len(questions)} 問{q["id"]} 済み', flush=True)
                    continue
                for attempt in range(4):
                    size = len(load(trace))
                    try:
                        ask(q["q"], scope)
                    except OSError as e:
                        print(f"    通信エラー: {e}", flush=True)
                    if len(load(trace)) > size:
                        t = load(trace)[-1]
                        print(f'  {n}/{len(questions)} 問{q["id"]} 回答あり（{t["elapsed_s"]}秒）', flush=True)
                        break
                    if attempt < 3:
                        print(f'  {n}/{len(questions)} 問{q["id"]} 混雑か上限のため {RETRY_WAIT:.0f} 秒待って送り直します', flush=True)
                        time.sleep(RETRY_WAIT)
                else:
                    failed.append(q["id"])
                if n < len(questions):
                    time.sleep(WAIT)
        finally:
            if server:
                stop_server(server)
            if phase == "after":
                ENGINE.write_text(original, encoding="utf-8")
            done = {t["question"]: t for t in load(trace)}
            rows = [public(q, done[q["q"]]) for q in questions if q["q"] in done]
            (logs / f"{phase}.json").write_text(json.dumps(rows, ensure_ascii=False, indent=1), encoding="utf-8")
            write_md(logs / f"{phase}.md", f"第9回 {phase}（{len(rows)}問）", rows)
    errors = (API / "data" / f"server_{phase}.log").read_text(encoding="utf-8").count("vector_search 例外")
    if errors:
        print(f"  注意：意味の検索が {errors} 回エラーになりました（その質問はキーワード検索だけで答えています）")
    print(f"  回答が取れた質問: {len(rows)}/{len(questions)}" + (f"　取れなかった問: {failed}" if failed else ""))


main()
