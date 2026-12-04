import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_pbpctrlPath: pathField.text
    property alias cfg_deviceAddress: addressField.text
    property alias cfg_refreshSeconds: refreshSpin.value
    property alias cfg_lowBatteryDot: lowDotBox.checked
    property alias cfg_lowLevel: lowLevelSpin.value
    property alias cfg_includeAdaptive: adaptiveBox.checked

    Kirigami.FormLayout {
        QQC2.TextField {
            id: pathField
            Kirigami.FormData.label: i18n("pbpctrl command:")
            placeholderText: "pbpctrl"
        }
        QQC2.TextField {
            id: addressField
            Kirigami.FormData.label: i18n("Device address:")
            placeholderText: i18n("Automatic (connected Pixel Buds Pro or Pro 2)")
            validator: RegularExpressionValidator {
                regularExpression: /^\s*(([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2})?\s*$/
            }
        }
        QQC2.SpinBox {
            id: refreshSpin
            Kirigami.FormData.label: i18n("Refresh every:")
            from: 15
            to: 3600
            stepSize: 15
            textFromValue: (value) => i18np("%1 second", "%1 seconds", value)
            valueFromText: (text) => parseInt(text)
        }
        QQC2.CheckBox {
            id: lowDotBox
            Kirigami.FormData.label: i18n("Icon:")
            text: i18n("Show a dot when a bud is low")
        }
        QQC2.SpinBox {
            id: lowLevelSpin
            Kirigami.FormData.label: i18n("Low battery at:")
            from: 5
            to: 50
            stepSize: 5
            textFromValue: (value) => i18n("%1%", value)
            valueFromText: (text) => parseInt(text)
        }
        QQC2.CheckBox {
            id: adaptiveBox
            Kirigami.FormData.label: i18n("Noise control:")
            text: i18n("Offer Adaptive mode")
        }
    }
}
