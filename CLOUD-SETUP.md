# Work on this repo from your phone

Claude Code, Google Antigravity and Codex can each run mutantkit in their own cloud. All three install the same tools with [`.devcontainer/setup.sh`](.devcontainer/setup.sh). Set each one up once.

## Claude Code

1. Open https://claude.ai/code in a browser.
2. Click the first control under the message box, then **New environment**.
3. **Name:** `mutantkit`
4. **Setup script:** paste this:

```bash
#!/bin/bash
# Runs .devcontainer/setup.sh from the cloned repo.
{ find / -maxdepth 6 \( -path /proc -o -path /sys \) -prune -o -path '*/.devcontainer/setup.sh' -print0 2>/dev/null || true; } | xargs -0 -r -n1 bash
```

5. **Network access:** choose **Full**.
6. Click **Add environment**.

Then pick the repo and the `mutantkit` environment on your phone, or open
https://claude.ai/code?repositories=Nimblesite/mutantkit&environment=mutantkit

## Google Antigravity

Nothing to paste: [`.agents/environment.json`](.agents/environment.json) runs the setup in every new session.

1. Install **Google Antigravity** on your phone (Android 14+, iOS 26+) or open https://antigravity.google.com, and sign in with a personal Google account.
2. Choose **Remote**, then pick `Nimblesite/mutantkit` from the GitHub repositories. Connect GitHub if it asks.
3. Send your task.

## Codex

1. On a computer, open https://chatgpt.com/codex. In a new task choose **Work in** > **Cloud** > **Select environment** > **Create environment**.
2. Select `Nimblesite/mutantkit`, then **Get started**, and send this:

   ```text
   Name this environment mutantkit. Use exactly this install script: bash .devcontainer/setup.sh
   Turn on "Allow unrestricted internet access". Then run: make _build
   ```

3. When it passes, select **Publish**.
4. On your phone, open **Codex** in the ChatGPT app, pick the `mutantkit` environment and send your task.
