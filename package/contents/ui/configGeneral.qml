import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_pbpctrlPath: pathField.text
    property alias cfg_deviceAddress: addressField.text
    property alias cfg_refreshSeconds: refreshSpin.value
    property alias cfg_showPercentage: showPercentageBox.checked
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
            placeholderText: i18n("Automatic (first connected Pixel Buds)")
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
            id: showPercentageBox
            Kirigami.FormData.label: i18n("Icon:")
            text: i18n("Show battery percentage")
        }
        QQC2.CheckBox {
            id: adaptiveBox
            Kirigami.FormData.label: i18n("Noise control:")
            text: i18n("Offer Adaptive mode")
        }
    }
}
