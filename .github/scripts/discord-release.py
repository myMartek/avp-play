#!/usr/bin/env python3
"""Posts a GitHub release of AVP Play to Discord through a channel webhook.

Run by .github/workflows/discord-release.yml. Standard library only.

Environment:
  GITHUB_EVENT_PATH         release event payload (set by GitHub Actions)
  RELEASE_TAG               instead of the event: fetch this release from the API (manual re-post)
  GITHUB_TOKEN, GITHUB_REPOSITORY   for RELEASE_TAG
  DISCORD_WEBHOOK_RELEASES  webhook of #releases (full releases)
  DISCORD_WEBHOOK_BETA      webhook of #beta-releases (pre-releases); unset = pre-releases are not posted
  DISCORD_RELEASE_ROLE      role id pinged for full releases (optional)
  DISCORD_BETA_ROLE         role id pinged for pre-releases (optional)
  PING                      "false" = never ping (manual re-post); default true
  DRY_RUN                   "true" = print the message instead of posting it
"""

import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

ICON_URL = "https://raw.githubusercontent.com/myMartek/avp-play/main/docs/images/avp-play-discord-icon.png"
COLOR = 0x5B45E0  # the purple of the app icon
DESCRIPTION_LIMIT = 4096  # Discord's limit for an embed description
USER_AGENT = "AVP-Play-Release-Post (https://github.com/myMartek/avp-play, 1.0)"


def env_flag(name, default):
    value = os.environ.get(name, "").strip().lower()
    if not value:
        return default
    return value in ("1", "true", "yes")


def notice(kind, text):
    print(f"::{kind}::{text}")


def load_release():
    tag = os.environ.get("RELEASE_TAG", "").strip()
    if tag:
        repo = os.environ["GITHUB_REPOSITORY"]
        request = urllib.request.Request(
            f"https://api.github.com/repos/{repo}/releases/tags/{tag}",
            headers={
                "Accept": "application/vnd.github+json",
                "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
                "User-Agent": USER_AGENT,
            },
        )
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as f:
        return json.load(f)["release"]


def to_discord_markdown(body):
    """GitHub release notes → what a Discord embed shows well."""
    text = (body or "").replace("\r\n", "\n").strip()
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    text = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", text)          # images do not show in an embed
    text = re.sub(r"</?(details|summary|br|p|div|img)[^>]*>", "", text, flags=re.I)
    text = re.sub(r"^#{1,6}\s+(.+?)\s*#*\s*$", r"**\1**", text, flags=re.M)  # headings → bold lines
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


def shorten(text, url):
    if len(text) <= DESCRIPTION_LIMIT:
        return text
    more = f"\n\n… [Read the full notes on GitHub]({url})"
    cut = text[: DESCRIPTION_LIMIT - len(more)]
    # end on a whole line, so no list item or link is cut in half
    if "\n" in cut[len(cut) // 2 :]:
        cut = cut[: cut.rfind("\n")]
    return cut.rstrip() + more


def build_message(release, ping):
    prerelease = bool(release.get("prerelease"))
    tag = release["tag_name"]
    url = release["html_url"]
    title = (release.get("name") or "").strip() or f"AVP Play {tag.lstrip('v')}"

    dmg = next(
        (a["browser_download_url"] for a in release.get("assets", []) if a["name"].lower().endswith(".dmg")),
        None,
    )
    download = f"[{dmg.rsplit('/', 1)[1]}]({dmg})" if dmg else f"[Release page]({url})"

    embed = {
        "title": title[:256],
        "url": url,
        "color": COLOR,
        "description": shorten(to_discord_markdown(release.get("body")), url) or "No notes.",
        "fields": [{"name": "Download", "value": download, "inline": True}],
        "footer": {"text": f"{'Pre-release' if prerelease else 'Release'} {tag}"},
    }
    if release.get("published_at"):
        embed["timestamp"] = release["published_at"]
    if prerelease:
        embed["fields"].append(
            {"name": "Note", "value": "Test build. The app does not offer it as an update.", "inline": True}
        )

    role = os.environ.get("DISCORD_BETA_ROLE" if prerelease else "DISCORD_RELEASE_ROLE", "").strip()
    message = {
        "username": "AVP Play",
        "avatar_url": ICON_URL,
        "embeds": [embed],
        "allowed_mentions": {"parse": []},
    }
    if ping and role.isdigit():
        message["content"] = f"<@&{role}> {'A new beta' if prerelease else 'A new version'} is out."
        message["allowed_mentions"] = {"parse": [], "roles": [role]}
    return message


def post(webhook, message):
    data = json.dumps(message).encode("utf-8")
    for attempt in range(3):
        request = urllib.request.Request(
            webhook + ("&" if "?" in webhook else "?") + "wait=true",
            data=data,
            headers={"Content-Type": "application/json", "User-Agent": USER_AGENT},
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            text = error.read().decode("utf-8", "replace")
            if error.code == 429 and attempt < 2:
                wait = float(json.loads(text or "{}").get("retry_after", 2))
                time.sleep(min(wait, 30) + 0.5)
                continue
            raise SystemExit(f"Discord refused the message: HTTP {error.code} {text[:500]}")
    raise SystemExit("Discord kept rate-limiting the message")


def main():
    release = load_release()
    if release.get("draft"):
        notice("notice", "Draft release, nothing posted.")
        return
    prerelease = bool(release.get("prerelease"))
    channel = "#beta-releases" if prerelease else "#releases"
    webhook = os.environ.get("DISCORD_WEBHOOK_BETA" if prerelease else "DISCORD_WEBHOOK_RELEASES", "").strip()

    message = build_message(release, ping=env_flag("PING", True))
    if env_flag("DRY_RUN", False):
        print(f"Would post {release['tag_name']} to {channel}:")
        print(json.dumps(message, indent=2, ensure_ascii=False))
        return
    if not webhook:
        notice("warning", f"No webhook secret for {channel}, nothing posted.")
        return
    result = post(webhook, message)
    notice("notice", f"Posted {release['tag_name']} to {channel} (message {result.get('id')}).")


if __name__ == "__main__":
    sys.exit(main())
