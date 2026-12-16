// The Dialogue Desk's server side (a Cloudflare Pages Function).
// It is the only part that talks to GitHub: it reads the game's dialogue files and,
// when someone presses "Save to game", commits the new files in one commit.
//
// Settings (Cloudflare dashboard > your Pages project > Settings > Variables and Secrets):
//   DESK_PASSWORD   the team password for the page                       (required)
//   GITHUB_TOKEN    a GitHub token that can read and write the repo's contents (required)
//   GITHUB_REPO     default "itaytea/gamejamfall"
//   GITHUB_BRANCH   default "main"
//   GAME_DIR        folder of the Godot project inside the repo, default "gamejamfall"

const DIALOGUE = ["visitors", "report", "tutorial", "warnings", "intro"];
const EXTRA = {"greetings.gd": "Dialogue/greetings.gd", "personality_data.gd": "Scripts/Personality/personality_data.gd"};
// Which cues have been rewritten for the new lore (the Desk's yellow marks). At the top of the
// repo, outside the game and the Desk's own folder, so saving it doesn't rebuild the site.
const ROOT = {"dialogue-progress.json": "dialogue-progress.json"};
const WRITABLE = new Set([...DIALOGUE.map((f) => f + ".dialogue"), "greetings.gd", ...Object.keys(ROOT)]);

const json = (body, status = 200) => new Response(JSON.stringify(body), {status, headers: {"content-type": "application/json", "cache-control": "no-store"}});

export async function onRequest({request, env, params}) {
  if (!env.DESK_PASSWORD || !env.GITHUB_TOKEN) return json({error: "The site isn't set up yet: DESK_PASSWORD and GITHUB_TOKEN are missing in Cloudflare."}, 500);
  if (request.headers.get("x-desk-password") !== env.DESK_PASSWORD) return json({error: "password"}, 401);

  const repo = env.GITHUB_REPO || "itaytea/gamejamfall";
  const branch = env.GITHUB_BRANCH || "main";
  const dir = (env.GAME_DIR ?? "gamejamfall").replace(/\/+$/, "");
  const full = (rel) => (dir ? dir + "/" : "") + rel;
  const pathOf = (name) => ROOT[name] || full(EXTRA[name] || "Dialogue/" + name);

  async function gh(path, init = {}) {
    const res = await fetch(`https://api.github.com/repos/${repo}${path}`, {
      ...init,
      headers: {
        authorization: `Bearer ${env.GITHUB_TOKEN}`,
        accept: init.raw ? "application/vnd.github.raw+json" : "application/vnd.github+json",
        "user-agent": "homerot-dialogue-desk",
        "x-github-api-version": "2022-11-28",
        ...(init.body ? {"content-type": "application/json"} : {}),
      },
    });
    if (init.raw && res.status === 404) return null;
    if (!res.ok) { const e = new Error(`GitHub ${res.status}: ${(await res.text()).slice(0, 300)}`); e.status = res.status; throw e; }
    return init.raw ? res.text() : res.json();
  }
  const headSha = async () => (await gh(`/git/ref/heads/${branch}`)).object.sha;

  const route = (params.path || []).join("/");
  try {
    if (route === "check") return json({ok: true});

    if (route === "head" && request.method === "GET") return json({head: await headSha()});

    if (route === "load" && request.method === "GET") {
      const head = await headSha();
      const names = [...DIALOGUE.map((f) => f + ".dialogue"), ...Object.keys(EXTRA), ...Object.keys(ROOT)];
      const texts = await Promise.all(names.map((n) => gh(`/contents/${pathOf(n)}?ref=${head}`, {raw: true})));
      return json({head, files: Object.fromEntries(names.map((n, i) => [n, texts[i]]))});
    }

    if (route === "save" && request.method === "POST") {
      const {base, files, author, summary} = await request.json();
      const names = Object.keys(files || {});
      if (!base || !names.length || names.some((n) => !WRITABLE.has(n) || typeof files[n] !== "string"))
        return json({error: "bad request"}, 400);
      const head = await headSha();
      if (head !== base) {
        // Someone saved since this page loaded. Fine, unless they changed the same files.
        const cmp = await gh(`/compare/${base}...${head}`);
        const changed = new Set((cmp.files || []).map((f) => f.filename));
        if (names.some((n) => changed.has(pathOf(n)))) return json({error: "conflict", head}, 409);
      }
      const commit = await gh(`/git/commits/${head}`);
      const tree = await gh(`/git/trees`, {method: "POST", body: JSON.stringify({
        base_tree: commit.tree.sha,
        tree: names.map((n) => ({path: pathOf(n), mode: "100644", type: "blob", content: files[n]})),
      })});
      const who = String(author || "someone").slice(0, 60);
      const what = String(summary || "dialogue").slice(0, 200);
      const made = await gh(`/git/commits`, {method: "POST", body: JSON.stringify({
        message: `Dialogue Desk: ${what} (by ${who})`, tree: tree.sha, parents: [head],
      })});
      try {
        await gh(`/git/refs/heads/${branch}`, {method: "PATCH", body: JSON.stringify({sha: made.sha, force: false})});
      } catch (e) {
        if (e.status === 422) return json({error: "conflict", head: await headSha()}, 409);
        throw e;
      }
      return json({head: made.sha});
    }
    return json({error: "not found"}, 404);
  } catch (e) {
    return json({error: String(e.message || e)}, 502);
  }
}
