# GLM Usage

A [DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell) DankBar widget for [GLM Coding Plan](https://bigmodel.cn/coding-plan) usage statistics — quota, model trends, and MCP tool breakdown.

## Features

- **Quota overview** — Plan level, 5h token quota with progress bar & reset time, MCP monthly usage
- **Model breakdown** — Per-model token totals (GLM-5.1, GLM-4.7, GLM-4.5-Air)
- **Daily trend chart** — Stacked bar chart by model over configurable history range
- **MCP tools** — Usage breakdown for network search, web read, and zread
- **Bar pill** — Compact DankBar display with color-coded health dot and configurable metrics
- **Quick actions** — Open bigmodel.cn usage page, manual refresh

## Installation

**Dependencies:** `curl`

```bash
git clone https://github.com/huilux/glm-dms.git ~/.config/DankMaterialShell/plugins/glm-dms
```

Open DMS Settings (`Mod+,`) → **Plugins** → **Scan for plugins** → Enable **GLM Usage**.

## Configuration

Open the plugin settings panel from the DankBar widget or via DMS Settings → Plugins:

| Setting              | Description                                                       |
| -------------------- | ----------------------------------------------------------------- |
| **API Key**          | Your [智谱开放平台](https://bigmodel.cn) API key                  |
| **Bar Pill Display** | What to show on the DankBar (default: `Level + 5h%`)              |
| **Refresh Interval** | Seconds between automatic fetches, min 60 (default: 300)          |
| **History Range**    | Date range for the trend chart (1 / 7 / 14 / 30 days, default: 7) |

### Bar Pill Display Options

| Option         | Shows                                  |
| -------------- | -------------------------------------- |
| `Level + 5h%`  | Plan level badge + 5h token percentage |
| `5h% + Tokens` | 5h percentage + total tokens consumed  |
| `5h% only`     | Just the 5h token percentage           |
| `Level only`   | Just the plan level badge              |
| `Tokens`       | Just total tokens consumed             |

The health dot color reflects 5h token usage: green (< 50%), yellow (50–80%), red (> 80%).

## License

MIT
