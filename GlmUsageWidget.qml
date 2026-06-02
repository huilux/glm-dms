import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    // ── Paths ─────────────────────────────────────────────────
    readonly property string _pluginDir: Qt.resolvedUrl(".").toString().replace("file://", "")
    readonly property string _fetchScript: _pluginDir + "scripts/fetch.sh"
    readonly property string _cmdId: "glmUsage_" + Math.random().toString(36).slice(2, 10)

    // ── Settings ──────────────────────────────────────────────
    readonly property string apiKey: pluginData.apiKey || ""
    readonly property string pillDisplay: pluginData.pillDisplay || "Level + 5h%"
    readonly property int refreshSecs: Math.max(60, Number(pluginData.refreshSeconds) || 300)
    readonly property int historyDays: Math.max(1, Number(pluginData.historyDays) || 7)

    // ── State ─────────────────────────────────────────────────
    property bool fetchRunning: false
    property string lastError: ""
    property string lastFetchTime: ""

    // Quota
    property string level: ""
    property var tokensLimit: ({})
    property var timeLimit: ({})

    // Model usage
    property var modelSummaryList: []
    property int totalCallCount: 0
    property int totalTokens: 0
    property var modelDataList: []
    property var xTime: []
    property var totalTokensHourly: []

    // Tool usage
    property var toolTotals: ({})

    // ── Utilities ─────────────────────────────────────────────
    function _fmtTokens(n) {
        const v = Number(n)
        if (!isFinite(v)) return "—"
        if (v >= 1e9) return (v / 1e9).toFixed(1) + "B"
        if (v >= 1e6) return (v / 1e6).toFixed(1) + "M"
        if (v >= 1e3) return (v / 1e3).toFixed(0) + "K"
        return String(v)
    }

    function _quotaColor(pct) {
        if (pct < 50) return Theme.primary
        if (pct < 80) return "#f9e2af"
        return Theme.error
    }

    function _fmtReset(ms) {
        if (!ms) return ""
        const diff = ms - Date.now()
        if (diff <= 0) return "resetting…"
        const h = Math.floor(diff / 3600000)
        const m = Math.floor((diff % 3600000) / 60000)
        if (h > 0) return h + "h " + m + "m"
        return m + "m"
    }

    function _fmtResetTime(ms) {
        if (!ms) return ""
        var d = new Date(ms)
        var now = new Date()
        var hh = ("0" + d.getHours()).slice(-2)
        var mm = ("0" + d.getMinutes()).slice(-2)
        var timeStr = hh + ":" + mm
        if (d.getFullYear() === now.getFullYear() &&
            d.getMonth() === now.getMonth() &&
            d.getDate() === now.getDate()) {
            return timeStr
        }
        var tomorrow = new Date(now)
        tomorrow.setDate(tomorrow.getDate() + 1)
        if (d.getFullYear() === tomorrow.getFullYear() &&
            d.getMonth() === tomorrow.getMonth() &&
            d.getDate() === tomorrow.getDate()) {
            return "明天 " + timeStr
        }
        return (d.getMonth() + 1) + "/" + d.getDate() + " " + timeStr
    }

    // ── Daily aggregation ─────────────────────────────────────
    property var dailyData: []

    function _aggregateDaily() {
        if (xTime.length === 0 || totalTokensHourly.length === 0) {
            dailyData = []
            return
        }
        const map = {}
        for (let i = 0; i < xTime.length; i++) {
            const date = String(xTime[i]).split(" ")[0]
            if (!map[date]) map[date] = { date: date, day: parseInt(date.split("-")[2]), total: 0, models: {} }
            map[date].total += totalTokensHourly[i] || 0
            for (const md of modelDataList) {
                const name = md.modelName
                if (!map[date].models[name]) map[date].models[name] = 0
                map[date].models[name] += md.tokensUsage[i] || 0
            }
        }
        dailyData = Object.values(map).sort((a, b) => a.date.localeCompare(b.date))
    }

    onXTimeChanged: _aggregateDaily()
    onModelDataListChanged: _aggregateDaily()

    // ── Model colors ──────────────────────────────────────────
    property var _modelColors: {
        "GLM-5.1": "#89b4fa",
        "GLM-4.7": "#89dceb",
        "GLM-4.5-Air": "#cba6f7"
    }
    function _colorForModel(name) {
        return _modelColors[name] || "#f9e2af"
    }

    // ── Data fetch ────────────────────────────────────────────
    function refreshAll() {
        if (fetchRunning || !apiKey) return
        fetchRunning = true
        lastError = ""

        const now = new Date()
        const endStr = now.getFullYear() + "-" +
            String(now.getMonth() + 1).padStart(2, "0") + "-" +
            String(now.getDate()).padStart(2, "0") + " 23:59:59"

        const start = new Date(now.getTime() - (historyDays - 1) * 86400000)
        const startStr = start.getFullYear() + "-" +
            String(start.getMonth() + 1).padStart(2, "0") + "-" +
            String(start.getDate()).padStart(2, "0") + " 00:00:00"

        Proc.runCommand(
            _cmdId + ".fetch",
            ["bash", _fetchScript, apiKey, startStr, endStr],
            (stdout, exitCode) => {
                fetchRunning = false
                if (exitCode !== 0 || !stdout.trim()) {
                    lastError = "Fetch failed (exit " + exitCode + ")"
                    return
                }
                try {
                    _parseData(JSON.parse(stdout.trim()))
                } catch (e) {
                    lastError = "Parse error"
                }
            },
            50, 30000
        )
    }

    function _parseData(o) {
        const q = o.quota || {}
        const qData = q.data || q
        level = String(qData.level || "").charAt(0).toUpperCase() + String(qData.level || "").slice(1)

        tokensLimit = ({})
        timeLimit = ({})
        for (const l of (qData.limits || [])) {
            if (l.type === "TOKENS_LIMIT") tokensLimit = l
            if (l.type === "TIME_LIMIT") timeLimit = l
        }

        const mu = o.modelUsage || {}
        const muData = mu.data || mu
        const total = muData.totalUsage || {}
        modelSummaryList = total.modelSummaryList || []
        totalCallCount = total.totalModelCallCount || 0
        totalTokens = total.totalTokensUsage || 0
        modelDataList = muData.modelDataList || []
        xTime = muData.x_time || []
        totalTokensHourly = muData.tokensUsage || []

        const tu = o.toolUsage || {}
        const tuData = tu.data || tu
        const tTotal = tuData.totalUsage || {}
        toolTotals = ({
            networkSearch: tTotal.totalNetworkSearchCount || 0,
            webRead: tTotal.totalWebReadMcpCount || 0,
            zread: tTotal.totalZreadMcpCount || 0
        })

        lastFetchTime = new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
    }

    // ── Timer ─────────────────────────────────────────────────
    Timer {
        id: refreshTimer
        interval: refreshSecs * 1000
        running: apiKey !== ""
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshAll()
    }

    // ── Bar Pill ──────────────────────────────────────────────
    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingS

            // Health dot
            Rectangle {
                width: 8; height: 8; radius: 4
                anchors.verticalCenter: parent.verticalCenter
                visible: root.apiKey !== "" && root.tokensLimit.percentage !== undefined
                color: root._quotaColor(root.tokensLimit.percentage || 0)
            }

            StyledText {
                visible: root.apiKey === ""
                text: "Set API Key"
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            StyledText {
                visible: root.apiKey !== "" && root.fetchRunning && root.level === ""
                text: "…"
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
            }

            // Level + 5h%
            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "Level + 5h%" && root.level !== ""
                text: root.level
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
            }

            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "Level + 5h%" && root.level !== ""
                text: root.tokensLimit.percentage !== undefined ? root.tokensLimit.percentage + "%" : "—"
                font.pixelSize: Theme.fontSizeSmall
                color: root._quotaColor(root.tokensLimit.percentage || 0)
            }

            // 5h% + Tokens
            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "5h% + Tokens" && root.tokensLimit.percentage !== undefined
                text: root.tokensLimit.percentage + "%"
                font.pixelSize: Theme.fontSizeSmall
                color: root._quotaColor(root.tokensLimit.percentage || 0)
            }

            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "5h% + Tokens" && root.totalTokens > 0
                text: root._fmtTokens(root.totalTokens)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
            }

            // 5h% only
            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "5h% only" && root.tokensLimit.percentage !== undefined
                text: root.tokensLimit.percentage + "%"
                font.pixelSize: Theme.fontSizeSmall
                color: root._quotaColor(root.tokensLimit.percentage || 0)
            }

            // Level only
            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "Level only" && root.level !== ""
                text: root.level
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
            }

            // Tokens
            StyledText {
                visible: root.apiKey !== "" && !root.fetchRunning && root.pillDisplay === "Tokens"
                text: root.totalTokens > 0 ? root._fmtTokens(root.totalTokens) : "—"
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: 2
            anchors.horizontalCenter: parent.horizontalCenter

            Rectangle {
                width: 8; height: 8; radius: 4
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.apiKey !== "" && root.tokensLimit.percentage !== undefined
                color: root._quotaColor(root.tokensLimit.percentage || 0)
            }

            StyledText {
                visible: root.apiKey !== "" && root.level !== "" && root.pillDisplay !== "5h% only"
                text: root.level
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.apiKey !== "" && root.pillDisplay !== "Level only" && root.pillDisplay !== "Tokens" && root.tokensLimit.percentage !== undefined
                text: root.tokensLimit.percentage + "%"
                font.pixelSize: Theme.fontSizeSmall - 1
                color: root._quotaColor(root.tokensLimit.percentage || 0)
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.apiKey !== "" && root.pillDisplay === "5h% + Tokens" && root.totalTokens > 0
                text: root._fmtTokens(root.totalTokens)
                font.pixelSize: Theme.fontSizeSmall - 1
                color: Theme.primary
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.apiKey !== "" && root.pillDisplay === "Tokens" && root.totalTokens > 0
                text: root._fmtTokens(root.totalTokens)
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
                anchors.horizontalCenter: parent.horizontalCenter
            }

            StyledText {
                visible: root.apiKey === ""
                text: "Key"
                font.pixelSize: Theme.fontSizeSmall - 1
                color: Theme.surfaceVariantText
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }

    // ── Popout ────────────────────────────────────────────────
    popoutWidth: 420
    popoutHeight: 660

    popoutContent: Component {
        PopoutComponent {
            headerText: "GLM Usage"
            detailsText: root.level ? root.level + " Plan" : ""
            showCloseButton: true

            Column {
                id: contentCol
                width: parent.width
                    spacing: Theme.spacingS

                    // ── No API Key banner ──────────────────────
                    StyledRect {
                        width: parent.width
                        height: noKeyText.implicitHeight + Theme.spacingS * 2
                        visible: root.apiKey === ""
                        radius: Theme.cornerRadius
                        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.08)
                        border.width: 1
                        border.color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.3)

                        StyledText {
                            id: noKeyText
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.spacingS }
                            text: "Set your API Key in plugin settings to get started."
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.primary
                            wrapMode: Text.WordWrap
                        }
                    }

                    // ── Error banner ───────────────────────────
                    StyledRect {
                        width: parent.width
                        height: errText.implicitHeight + Theme.spacingS * 2
                        visible: root.lastError !== ""
                        radius: Theme.cornerRadius
                        color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.12)
                        border.width: 1
                        border.color: Theme.error

                        StyledText {
                            id: errText
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.spacingS }
                            text: root.lastError
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.error
                            wrapMode: Text.WordWrap
                        }
                    }

                    // ── Section 1: Quota Card ──────────────────
                    StyledRect {
                        visible: root.apiKey !== ""
                        width: parent.width
                        height: quotaGrid.implicitHeight + Theme.spacingM * 2
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHigh

                        GridLayout {
                            id: quotaGrid
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.spacingM }
                            columns: 2
                            columnSpacing: Theme.spacingM
                            rowSpacing: Theme.spacingS

                            // Level badge
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: 2
                                StyledText {
                                    text: root.level || "—"
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Font.Bold
                                    color: Theme.primary
                                }
                                StyledText {
                                    text: "Plan Level"
                                    font.pixelSize: Theme.fontSizeSmall - 2
                                    color: Theme.surfaceVariantText
                                }
                            }

                            // Total calls
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: 2
                                StyledText {
                                    text: root.totalCallCount > 0 ? root.totalCallCount.toLocaleString() : "—"
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Font.Bold
                                    color: Theme.surfaceText
                                }
                                StyledText {
                                    text: "Total Calls"
                                    font.pixelSize: Theme.fontSizeSmall - 2
                                    color: Theme.surfaceVariantText
                                }
                            }

                            // 5h Token quota
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: 2

                                Row {
                                    spacing: Theme.spacingS
                                    StyledText {
                                        text: (root.tokensLimit.percentage !== undefined ? root.tokensLimit.percentage : "—") + "%"
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Bold
                                        color: root._quotaColor(root.tokensLimit.percentage || 0)
                                    }
                                    StyledText {
                                        visible: root.tokensLimit.nextResetTime !== undefined
                                        text: root._fmtReset(root.tokensLimit.nextResetTime)
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    StyledText {
                                        visible: root.tokensLimit.nextResetTime !== undefined
                                        text: "·"
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    StyledText {
                                        visible: root.tokensLimit.nextResetTime !== undefined
                                        text: root._fmtResetTime(root.tokensLimit.nextResetTime)
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                // Progress bar
                                Rectangle {
                                    width: parent.width
                                    height: 4
                                    radius: 2
                                    color: Theme.surfaceContainer

                                    Rectangle {
                                        width: Math.min(parent.width, parent.width * (root.tokensLimit.percentage || 0) / 100)
                                        height: parent.height
                                        radius: parent.radius
                                        color: root._quotaColor(root.tokensLimit.percentage || 0)
                                    }
                                }

                                StyledText {
                                    text: "5h Token Quota"
                                    font.pixelSize: Theme.fontSizeSmall - 2
                                    color: Theme.surfaceVariantText
                                }
                            }

                            // MCP Monthly
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: 2

                                Row {
                                    spacing: Theme.spacingS
                                    StyledText {
                                        text: (root.timeLimit.percentage !== undefined ? root.timeLimit.percentage : "—") + "%"
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Bold
                                        color: root._quotaColor(root.timeLimit.percentage || 0)
                                    }
                                    StyledText {
                                        visible: root.timeLimit.remaining !== undefined
                                        text: (root.timeLimit.currentValue || 0) + "/" + (root.timeLimit.usage || 0)
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    StyledText {
                                        visible: root.timeLimit.nextResetTime !== undefined
                                        text: "·"
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    StyledText {
                                        visible: root.timeLimit.nextResetTime !== undefined
                                        text: root._fmtResetTime(root.timeLimit.nextResetTime)
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                Rectangle {
                                    width: parent.width
                                    height: 4
                                    radius: 2
                                    color: Theme.surfaceContainer

                                    Rectangle {
                                        width: Math.min(parent.width, parent.width * (root.timeLimit.percentage || 0) / 100)
                                        height: parent.height
                                        radius: parent.radius
                                        color: root._quotaColor(root.timeLimit.percentage || 0)
                                    }
                                }

                                StyledText {
                                    text: "MCP Monthly"
                                    font.pixelSize: Theme.fontSizeSmall - 2
                                    color: Theme.surfaceVariantText
                                }
                            }

                            // Total tokens
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                spacing: 2
                                StyledText {
                                    text: root.totalTokens > 0 ? root._fmtTokens(root.totalTokens) : "—"
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Font.Bold
                                    color: Theme.surfaceText
                                }
                                StyledText {
                                    text: "Total Tokens"
                                    font.pixelSize: Theme.fontSizeSmall - 2
                                    color: Theme.surfaceVariantText
                                }
                            }
                        }
                    }

                    // ── Section 2: Model Summary ───────────────
                    StyledRect {
                        visible: root.apiKey !== "" && root.modelSummaryList.length > 0
                        width: parent.width
                        height: modelRow.implicitHeight + Theme.spacingM * 2
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHigh

                        Row {
                            id: modelRow
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Theme.spacingM }
                            spacing: 0

                            Repeater {
                                model: root.modelSummaryList
                                delegate: Column {
                                    width: modelRow.width / Math.max(1, root.modelSummaryList.length)
                                    spacing: 2

                                    StyledText {
                                        text: root._fmtTokens(modelData.totalTokens)
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Bold
                                        color: root._colorForModel(modelData.modelName)
                                        elide: Text.ElideRight
                                        width: parent.width - 4
                                    }
                                    StyledText {
                                        text: modelData.modelName
                                        font.pixelSize: Theme.fontSizeSmall - 2
                                        color: Theme.surfaceVariantText
                                        elide: Text.ElideRight
                                        width: parent.width - 4
                                    }
                                }
                            }
                        }
                    }

                    // ── Section 3: Usage Trend Chart ───────────
                    StyledRect {
                        visible: root.apiKey !== ""
                        width: parent.width
                        height: 180
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHigh

                        Column {
                            anchors { fill: parent; margins: Theme.spacingM }
                            spacing: Theme.spacingXS

                            StyledText {
                                text: "Daily Token Usage"
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                            }

                            Canvas {
                                id: trendCanvas
                                width: parent.width
                                height: 130

                                property var chartData: root.dailyData

                                onChartDataChanged: requestPaint()
                                onWidthChanged: requestPaint()

                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.clearRect(0, 0, width, height)

                                    const data = chartData
                                    if (!data || data.length === 0) {
                                        ctx.fillStyle = Qt.rgba(1, 1, 1, 0.2)
                                        ctx.font = "10px sans-serif"
                                        ctx.textAlign = "center"
                                        ctx.fillText("No data", width / 2, height / 2)
                                        return
                                    }

                                    const PAD_L = 40, PAD_R = 6, PAD_T = 8, PAD_B = 20
                                    const chartW = width - PAD_L - PAD_R
                                    const chartH = height - PAD_T - PAD_B
                                    const n = data.length
                                    const gap = chartW / n
                                    const barW = Math.max(2, Math.min(gap * 0.7, 18))

                                    let maxTotal = 1
                                    for (const d of data) {
                                        if (d.total > maxTotal) maxTotal = d.total
                                    }

                                    // Grid lines
                                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.07)
                                    ctx.lineWidth = 0.5
                                    for (let i = 0; i <= 4; i++) {
                                        const y = PAD_T + chartH * (1 - i / 4)
                                        ctx.beginPath()
                                        ctx.moveTo(PAD_L, y)
                                        ctx.lineTo(width - PAD_R, y)
                                        ctx.stroke()
                                    }

                                    // Y-axis labels
                                    ctx.fillStyle = Qt.rgba(1, 1, 1, 0.35)
                                    ctx.font = "9px sans-serif"
                                    ctx.textAlign = "right"
                                    for (let i = 0; i <= 4; i++) {
                                        const v = maxTotal * i / 4
                                        const lbl = v >= 1e9 ? (v / 1e9).toFixed(1) + "B" : v >= 1e6 ? (v / 1e6).toFixed(1) + "M" : v >= 1e3 ? (v / 1e3).toFixed(0) + "K" : String(Math.round(v))
                                        ctx.fillText(lbl, PAD_L - 3, PAD_T + chartH * (1 - i / 4) + 3)
                                    }

                                    // Get sorted model names for consistent stacking
                                    const modelNames = root.modelSummaryList.map(m => m.modelName)

                                    // Bars
                                    for (let i = 0; i < n; i++) {
                                        const d = data[i]
                                        const cx = PAD_L + gap * i + gap / 2
                                        const barX = cx - barW / 2
                                        const baseY = PAD_T + chartH

                                        let yOffset = 0
                                        for (const name of modelNames) {
                                            const val = d.models[name] || 0
                                            const h = chartH * (val / maxTotal)
                                            ctx.fillStyle = root._colorForModel(name)
                                            ctx.globalAlpha = 0.85
                                            ctx.fillRect(barX, baseY - yOffset - h, barW, h)
                                            yOffset += h
                                        }
                                        ctx.globalAlpha = 1.0

                                        // X label
                                        if (d.day === 1 || n <= 14 || i % Math.ceil(n / 7) === 0) {
                                            ctx.fillStyle = Qt.rgba(1, 1, 1, 0.4)
                                            ctx.textAlign = "center"
                                            ctx.font = "8px sans-serif"
                                            ctx.fillText(String(d.day), cx, height - 3)
                                        }
                                    }
                                }
                            }

                            // Legend
                            Row {
                                spacing: Theme.spacingM

                                Repeater {
                                    model: root.modelSummaryList
                                    delegate: Row {
                                        spacing: 4
                                        Rectangle {
                                            width: 10; height: 8; radius: 1
                                            color: root._colorForModel(modelData.modelName)
                                            opacity: 0.85
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        StyledText {
                                            text: modelData.modelName
                                            font.pixelSize: Theme.fontSizeSmall - 1
                                            color: Theme.surfaceVariantText
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Section 4: MCP Tools ───────────────────
                    StyledRect {
                        visible: root.apiKey !== "" && root.timeLimit.usageDetails && root.timeLimit.usageDetails.length > 0
                        width: parent.width
                        height: mcpCol.implicitHeight + Theme.spacingM * 2
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHigh

                        Column {
                            id: mcpCol
                            anchors { left: parent.left; right: parent.right; margins: Theme.spacingM; verticalCenter: parent.verticalCenter }
                            spacing: Theme.spacingXS

                            StyledText {
                                text: "MCP Tools"
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                            }

                            Repeater {
                                model: root.timeLimit.usageDetails || []
                                delegate: Row {
                                    width: mcpCol.width
                                    spacing: Theme.spacingS
                                    StyledText {
                                        text: modelData.modelCode
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                        width: parent.width * 0.6
                                    }
                                    StyledText {
                                        text: String(modelData.usage)
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                    }
                                }
                            }
                        }
                    }

                    // ── Section 5: Bottom Actions ──────────────
                    Row {
                        visible: root.apiKey !== ""
                        width: parent.width
                        spacing: Theme.spacingS

                        // Open usage page
                        StyledRect {
                            width: (parent.width - Theme.spacingS) / 2
                            height: 34
                            radius: Theme.cornerRadius
                            color: linkArea.containsMouse ? Theme.surfaceContainer : Theme.surfaceContainerHigh

                            StyledText {
                                anchors.centerIn: parent
                                text: "Usage Page"
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceText
                            }

                            MouseArea {
                                id: linkArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Quickshell.execDetached(["xdg-open", "https://bigmodel.cn/coding-plan/personal/usage"])
                            }
                        }

                        // Refresh
                        StyledRect {
                            width: (parent.width - Theme.spacingS) / 2
                            height: 34
                            radius: Theme.cornerRadius
                            color: refreshArea.containsMouse ? Theme.primary : Theme.surfaceContainerHigh
                            opacity: root.fetchRunning ? 0.6 : 1

                            StyledText {
                                anchors.centerIn: parent
                                text: root.fetchRunning ? "…" : "Refresh"
                                font.pixelSize: Theme.fontSizeSmall
                                color: refreshArea.containsMouse ? Theme.onPrimary : Theme.surfaceText
                            }

                            MouseArea {
                                id: refreshArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !root.fetchRunning
                                onClicked: root.refreshAll()
                            }
                        }
                    }

                    // Last fetch time
                    StyledText {
                        visible: root.lastFetchTime !== ""
                        text: "Updated " + root.lastFetchTime
                        font.pixelSize: Theme.fontSizeSmall - 2
                        color: Qt.rgba(Theme.surfaceVariantText.r, Theme.surfaceVariantText.g, Theme.surfaceVariantText.b, 0.5)
                    }
            }
        }
    }
}
