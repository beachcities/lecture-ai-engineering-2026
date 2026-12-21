"""配布の索引が取れなかったため、講座リポジトリの第1〜8回の problem.md から open-quri の索引を作る

open-quri の apps/demo-api で動かす。埋め込みは Gemini。計算済みの分は保存し、止まっても続きから作れる。
"""

import asyncio
import hashlib
import json
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path.cwd()))

from src.config import AgentSettings  # noqa: E402
from src.infrastructure.index_builder import build_index  # noqa: E402
from src.infrastructure.llm_provider import create_llm_provider  # noqa: E402

REPO = Path(__file__).resolve().parents[2]
DATA = Path("data")
STEP, PAUSE = 40, 27  # 無料枠の 1 分あたりの上限に当たりにくいように刻む


class CachedEmbedder:
    def __init__(self, inner, path, pause=PAUSE):
        self.inner, self.path, self.pause, self.model = inner, path, pause, inner.model
        self.cache = {}
        if path.exists():
            self.cache = dict(json.loads(x) for x in path.read_text(encoding="utf-8").splitlines())

    async def embed(self, text):
        return (await self.embed_batch([text]))[0]

    async def embed_batch(self, texts):
        keys = [hashlib.sha256(t.encode()).hexdigest() for t in texts]
        todo = [(k, t) for k, t in dict(zip(keys, texts)).items() if k not in self.cache]
        for i in range(0, len(todo), STEP):
            part = todo[i : i + STEP]
            for attempt in range(6):
                try:
                    vectors = await self.inner.embed_batch([t for _, t in part])
                    break
                except Exception as e:
                    if attempt == 5:
                        raise
                    print(f"  混雑か上限のため 65 秒待ちます（{type(e).__name__}: {str(e)[:120]}）", flush=True)
                    await asyncio.sleep(65 if self.pause else 0)
            with self.path.open("a", encoding="utf-8") as f:
                for (k, _), v in zip(part, vectors, strict=True):
                    self.cache[k] = v
                    f.write(json.dumps([k, v]) + "\n")
            print(f"  索引づくり：{len(self.cache)} チャンク済み", flush=True)
            await asyncio.sleep(self.pause)
        return [self.cache[k] for k in keys]


async def build(embedder, materials=DATA / "materials", output=DATA / "index.sqlite"):
    materials.mkdir(parents=True, exist_ok=True)
    lectures = []
    for n in range(1, 9):
        name = f"lec{n:02}.md"
        shutil.copy(REPO / f"lectures/{n:02}/problem.md", materials / name)
        title = f"第{n}回 演習・宿題"
        lectures.append({"slug": f"lec{n:02}", "title": f"第{n}回", "materials": [{"title": title, "file": name}]})
    course = {"slug": "aie-2026", "title": "AIエンジニアリング実践講座2026", "lectures": lectures}
    (materials / "manifest.json").write_text(json.dumps({"courses": [course]}, ensure_ascii=False), encoding="utf-8")
    tmp = output.with_suffix(".building")
    tmp.unlink(missing_ok=True)
    print("  索引ができました:", await build_index(materials, tmp, embedder))
    tmp.rename(output)


if __name__ == "__main__":
    DATA.mkdir(exist_ok=True)
    asyncio.run(build(CachedEmbedder(create_llm_provider(AgentSettings()).create_embedder(), DATA / "embed_cache.jsonl")))
