# AI Usage Widget

A tiny native macOS widget that shows how much of your **Claude** and **Codex** account allowance is left, along with reset countdowns and credits. It works with Claude Code and the Codex CLI.

- Circle, progress-bar or percentage-only styles, in light or dark, with adjustable size and opacity.
- Short-term and weekly limits are shown separately and never averaged.
- Everything stays on your Mac. No prompts are sent, and the app never reads your credentials.

**Free for 30 days of use, then pay what you want (one time, no subscription).** The trial counts only the days you actually run the app.
Website: https://mohamedarmas.github.io/ai-usage-widget/

## Install
1. Download `AI-Usage-Widget.zip` from the [latest release](../../releases/latest) and unzip it.
2. Drag **AI Usage Widget.app** into **Applications** and open it.
3. macOS will say it can't verify the developer, because the app isn't notarized yet. Go to **System Settings ▸ Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.
4. The gauge icon appears in your menu bar. For Claude, open **Settings ▸ Data ▸ Install Claude bridge**. Codex works automatically if you're signed in to the Codex CLI.

### Build from source
```sh
./build.sh                                   # needs Xcode command-line tools and macOS 14+
open "build/AI Usage Widget.app"
```
You may build it for personal use. See [LICENSE](LICENSE).

## Using it
- **Move:** drag the widget.
- **Details:** click a provider to see every limit, reset times, credits and when the data was observed. Click a limit to make it the main percentage.
- **Hide:** hover over the widget and click ×. Re-open the app or use the menu-bar icon to bring it back.
- **Settings:** use the menu-bar icon or right-click the widget.
- **Open at login:** on by default. Change it in Settings ▸ Widget.

## Where the data comes from
| Provider | Source | Updates |
|---|---|---|
| Claude | `rate_limits` from Claude Code's status-line JSON. A small bridge (Settings ▸ Data) saves only these numbers and runs your existing status line unchanged. | Whenever Claude Code is active |
| Codex | A local `codex app-server`: `account/rateLimits/read` plus `account/rateLimits/updated` | Live, plus every 5 minutes and right after each reset |

**Limitations**
- Claude reports limits only for Pro, Max and Ultra plans, and only while Claude Code is running. Older values are marked **Stale** and show when they were observed.
- Missing data shows "Waiting for data", "Unavailable" or "Sign-in required". It is never shown as 0% or 100%.

## For maintainers: licensing setup
1. In Lemon Squeezy, create a product with **License keys** enabled and pricing set to **Pay what you want** (minimum $4.99).
2. `cp Config/LicenseConfig.example.json Config/LicenseConfig.json` and fill in `storeID`, `productID` and `checkoutURL`. This file is git-ignored.
3. Run `./build.sh`.

Keys are checked with Lemon Squeezy's public License API. The app re-validates weekly and keeps working offline for 30 days after the last successful check.

---
Claude is a trademark of Anthropic. OpenAI and Codex are trademarks of OpenAI. This project is not affiliated with either company.
