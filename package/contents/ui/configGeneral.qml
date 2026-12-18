import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.bluezqt as BluezQt

KCM.SimpleKCM {
    property alias cfg_pbpctrlPath: pathField.text
    property string cfg_deviceAddress
    property alias cfg_refreshSeconds: refreshSpin.value
    property alias cfg_lowBatteryDot: lowDotBox.checked
    property alias cfg_lowLevel: lowLevelSpin.value
    property alias cfg_includeAdaptive: adaptiveBox.checked
    property string cfg_budModel

    onCfg_deviceAddressChanged: addressField.syncFromConfig()
    onCfg_budModelChanged: modelCombo.syncFromConfig()

    Kirigami.FormLayout {
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Connection")
            Kirigami.FormData.isSection: true
        }
        QQC2.TextField {
            id: pathField
            Kirigami.FormData.label: i18n("pbpctrl command:")
            placeholderText: "pbpctrl"
        }
        QQC2.ComboBox {
            id: addressField
            property bool syncing: false
            function syncFromConfig() {
                if (activeFocus || editText === cfg_deviceAddress) return
                syncing = true
                editText = cfg_deviceAddress
                syncing = false
            }

            Kirigami.FormData.label: i18n("Device address:")
            implicitWidth: pathField.implicitWidth
            editable: true
            textRole: "address"
            model: {
                const items = [{ address: "", label: i18n("Automatic") }]
                const devices = BluezQt.Manager.devices || []
                for (let i = 0; i < devices.length; i++) {
                    const d = devices[i]
                    if (!d.paired) continue
                    items.push({
                        address: d.address,
                        label: d.name ? i18n("%1 (%2)", d.name, d.address) : d.address
                    })
                }
                return items
            }
            delegate: QQC2.ItemDelegate {
                required property var modelData
                required property int index
                width: ListView.view ? ListView.view.width : addressField.width
                text: modelData.label
                highlighted: addressField.highlightedIndex === index
            }
            validator: RegularExpressionValidator {
                regularExpression: /^\s*(([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2})?\s*$/
            }
            onModelChanged: {
                // Rebuilding the model resets editText to model[0]; restore without
                // overwriting cfg_deviceAddress.
                syncing = true
                editText = cfg_deviceAddress
                syncing = false
            }
            onActivated: (index) => {
                const addr = model[index].address
                cfg_deviceAddress = addr
                syncing = true
                editText = addr
                syncing = false
            }
            onEditTextChanged: {
                if (!syncing && activeFocus) cfg_deviceAddress = editText
            }
            Component.onCompleted: syncFromConfig()

            QQC2.Label {
                anchors.fill: addressField.contentItem
                verticalAlignment: Text.AlignVCenter
                leftPadding: addressField.contentItem && addressField.contentItem.leftPadding !== undefined
                    ? addressField.contentItem.leftPadding : 0
                text: i18n("Automatic")
                elide: Text.ElideRight
                color: Kirigami.Theme.disabledTextColor
                visible: addressField.editText.length === 0
            }
        }
        QQC2.SpinBox {
            id: refreshSpin
            Kirigami.FormData.label: i18n("Refresh every:")
            from: 15
            to: 3600
            stepSize: 15
            textFromValue: (value) => i18np("%1 second", "%1 seconds", value)
            valueFromText: (text) => {
                const n = parseInt(text, 10)
                return isNaN(n) ? refreshSpin.value : n
            }
        }
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Appearance & Alerts")
            Kirigami.FormData.isSection: true
        }
        QQC2.ComboBox {
            id: modelCombo
            function syncFromConfig() {
                const idx = indexOfValue(cfg_budModel)
                currentIndex = idx >= 0 ? idx : 0
            }
            Kirigami.FormData.label: i18n("Model icons:")
            textRole: "label"
            valueRole: "value"
            model: [
                { value: "auto", label: i18n("Automatic (from device name)") },
                { value: "pro", label: i18n("Pixel Buds Pro") },
                { value: "pro2", label: i18n("Pixel Buds Pro 2 (Porcelain)") },
                { value: "pro2-hazel", label: i18n("Pixel Buds Pro 2 (Hazel)") }
            ]
            onActivated: cfg_budModel = currentValue
            Component.onCompleted: syncFromConfig()
        }
        QQC2.CheckBox {
            id: lowDotBox
            Kirigami.FormData.label: i18n("Tray icon:")
            text: i18n("Show a dot when a bud is low")
        }
        QQC2.SpinBox {
            id: lowLevelSpin
            Kirigami.FormData.label: i18n("Low battery at:")
            from: 5
            to: 50
            stepSize: 5
            textFromValue: (value) => i18n("%1%", value)
            valueFromText: (text) => {
                const n = parseInt(text, 10)
                return isNaN(n) ? lowLevelSpin.value : n
            }
        }
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Noise Control")
            Kirigami.FormData.isSection: true
        }
        QQC2.CheckBox {
            id: adaptiveBox
            Kirigami.FormData.label: i18n("Modes:")
            text: i18n("Offer Adaptive mode")
        }
    }
}
