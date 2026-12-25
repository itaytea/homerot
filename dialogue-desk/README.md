# Dialogue Desk

A small website for editing homerot's dialogue without Godot or the text files.
Edits are saved straight into this repo (`gamejamfall/Dialogue/`) as commits.

- `public/` is the page: `index.html` plus `dlg.js`, which reads and writes `.dialogue` files.
- `functions/api/[[path]].js` is the server part. It checks the password and talks to GitHub.

## Setup (once, in the Cloudflare dashboard)

1. **GitHub token.** On GitHub, open Settings > Developer settings > Personal access tokens >
   Fine-grained tokens > Generate new token.
   - Repository access: Only select repositories > `itaytea/gamejamfall`
   - Permissions > Repository permissions > Contents: **Read and write**
   - Copy the token.
2. **Pages project.** In Cloudflare, open Workers & Pages > Create > Pages > Connect to Git, then pick `gamejamfall`.
   - Framework preset: None
   - Build command: leave empty
   - Build output directory: `public`
   - Root directory (advanced) > Path: `dialogue-desk`
   - Environment variables: add `DESK_PASSWORD` (the team password) and `GITHUB_TOKEN` (the token).
     Click "Encrypt" on both.
   - Save and Deploy.
3. **Optional:** Settings > Build > Build watch paths > Include paths: `dialogue-desk/*`.
   With this, dialogue saves don't rebuild the site.

If you add or change a variable after the first deploy, redeploy once (Deployments > ... > Retry deployment).

Other settings, all optional: `GITHUB_REPO` (default `itaytea/gamejamfall`), `GITHUB_BRANCH` (default `main`),
`GAME_DIR` (default `gamejamfall`, the Godot project's folder inside the repo).

## Using it

- Edits stay in your browser until you press **Save to game**. They survive closing the tab.
- **Save to game** makes one commit with every change, and your name in the message.
  Then `git pull` in the project.
- The page checks GitHub every 20 seconds and loads other people's saves (yours too, if you push dialogue from Godot).
  If two people changed the same cue, the page says so. You can keep yours or "Use their version".
- If you edit `.dialogue` files in Godot, pull first, and push when you're done, so the page sees your version.
  Close the dialogue files in Godot before pulling, or Godot can save its old copy back over the new one.
- The Desk edits `report`, `talk`, `tutorial`, `warnings` and `intro` (in `gamejamfall/Dialogue/`).
  The old game lives in `homerot_old/`; the Desk doesn't edit it.
- `dialogue-marks.json` (top of the repo) holds the Desk's line marks.
