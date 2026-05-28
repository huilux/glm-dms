import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

PluginSettings {
    id: root
    pluginId: "glmUsage"

    StyledText {
        width: parent.width
        text: "GLM Usage"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        text: "Displays GLM Coding Plan quota and usage statistics on your DankBar."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    Column {
        width: parent.width
        spacing: Theme.spacingS

        property string apiKeyValue: ""
        property bool isInitialized: false

        function loadValue() {
            const val = root.loadValue("apiKey", "")
            if (keyField.activeFocus && isInitialized) return
            apiKeyValue = val
            keyField.text = val
            isInitialized = true
        }

        Component.onCompleted: Qt.callLater(loadValue)

        function commitKey() {
            if (!isInitialized) return
            if (keyField.text === apiKeyValue) return
            apiKeyValue = keyField.text
            root.saveValue("apiKey", apiKeyValue)
        }

        StyledText {
            text: "API Key"
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Medium
            color: Theme.surfaceText
        }

        StyledText {
            text: "智谱开放平台 API Key（bigmodel.cn）"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            width: parent.width
            wrapMode: Text.WordWrap
        }

        DankTextField {
            id: keyField
            width: parent.width
            placeholderText: "xxxxxxxx.xxxxxxxx"
            echoMode: TextInput.Password
            showPasswordToggle: true
            onEditingFinished: parent.commitKey()
            onActiveFocusChanged: {
                if (!activeFocus) parent.commitKey()
            }
        }
    }

    SelectionSetting {
        settingKey: "pillDisplay"
        label: "Bar Pill Display"
        description: "What to show on the DankBar"
        options: [
            { label: "Level + 5h%", value: "Level + 5h%" },
            { label: "5h% + Tokens", value: "5h% + Tokens" },
            { label: "5h% only", value: "5h% only" },
            { label: "Level only", value: "Level only" },
            { label: "Tokens", value: "Tokens" }
        ]
        defaultValue: "Level + 5h%"
    }

    StringSetting {
        settingKey: "refreshSeconds"
        label: "Refresh Interval"
        description: "How often to fetch usage data (in seconds, min 60)"
        placeholder: "300"
        defaultValue: "300"
    }

    SelectionSetting {
        settingKey: "historyDays"
        label: "History Range"
        description: "Date range for usage trend chart"
        options: [
            { label: "1 day", value: "1" },
            { label: "7 days", value: "7" },
            { label: "14 days", value: "14" },
            { label: "30 days", value: "30" }
        ]
        defaultValue: "7"
    }

    StyledText {
        width: parent.width
        text: "Prerequisites"
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Font.Bold
        color: Theme.surfaceText
    }

    StyledRect {
        width: parent.width
        height: prereqText.implicitHeight + Theme.spacingM * 2
        radius: Theme.cornerRadius
        color: Theme.surfaceContainer

        StyledText {
            id: prereqText
            anchors { left: parent.left; right: parent.right; margins: Theme.spacingM; verticalCenter: parent.verticalCenter }
            text: "Only curl is required. Set your API Key above to get started."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }
    }
}
