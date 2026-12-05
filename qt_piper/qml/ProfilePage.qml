// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtCore
import org.kde.kirigami as Kirigami

ScrollView {
    id: page
    objectName: "profilesScroll"
    property var backendObject
    readonly property var profile: backendObject.selectedProfile
    readonly property var device: backendObject.selectedDevice
    property string shownProfilePath: ""
    property var saveContext: ({})
    property var loadContext: ({})
    property var filePreview: ({})
    property string fileMessage: ""
    readonly property int slotNumber: Number(profile.index || 0) + 1
    readonly property bool controlsReady: backendObject.connected && !backendObject.busy
    readonly property bool activationPending: profile.active === true &&
        profile.path !== backendObject.activeHardwareProfilePath
    signal selectSlot(int index)
    Accessible.role: Accessible.Pane
    Accessible.name: "On-device profiles"
    clip: true
    contentWidth: availableWidth
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

    function luminance(color) {
        function linear(value) {
            return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
    }
    function selectionForeground(background, foreground) {
        const bg = luminance(background), fg = luminance(foreground);
        // Use the user's theme where readable, including custom accent colors.
        if ((Math.max(bg, fg) + 0.05) / (Math.min(bg, fg) + 0.05) >= 4.5)
            return foreground;
        return (bg + 0.05) / 0.05 >= 1.05 / (bg + 0.05)
            ? Qt.rgba(0, 0, 0, 1) : Qt.rgba(1, 1, 1, 1);
    }
    function refreshSlot() {
        if(shownProfilePath===(profile.path || "")) return;
        shownProfilePath=profile.path || "";
        fileName.text=backendObject.profileFileName || (device.name || "Mouse")+" - Slot "+(Number(profile.index || 0)+1);
        fileMessage="";
        if(filePreview.token) backendObject.cancelProfileImport(filePreview.token);
        filePreview=({});
        importReview.close();
    }
    function previewFile(url) {
        fileMessage="";
        filePreview=backendObject.inspectProfileFile(url,loadContext);
        if(filePreview.token) importReview.open();
        return filePreview.token!==undefined;
    }
    Connections { target: page.backendObject; function onChanged() { page.refreshSlot(); } }
    Component.onCompleted: refreshSlot()
    onVisibleChanged: if(!visible) {
        if(filePreview.token) backendObject.cancelProfileImport(filePreview.token);
        filePreview=({}); importReview.close();
    }

    FileDialog {
        id: saveDialog
        objectName: "saveProfileFileDialog"
        title: qsTr("Export Slot %1").arg(page.slotNumber)
        fileMode: FileDialog.SaveFile
        nameFilters: ["Piper profiles (*.json)"]
        defaultSuffix: "json"
        currentFolder: StandardPaths.writableLocation(StandardPaths.DocumentsLocation)
        onAccepted: {
            // SaveFile's native dialog owns replacement confirmation.
            if(page.backendObject.exportProfileFile(selectedFile.toString(),fileName.text,page.saveContext,true))
                page.fileMessage="Saved the current settings, including pending edits, to a JSON file.";
        }
    }
    FileDialog {
        id: loadDialog
        objectName: "loadProfileFileDialog"
        title: qsTr("Import into Slot %1").arg(page.slotNumber)
        fileMode: FileDialog.OpenFile
        nameFilters: ["Piper profiles (*.json)", "All files (*)"]
        currentFolder: StandardPaths.writableLocation(StandardPaths.DocumentsLocation)
        onAccepted: page.previewFile(selectedFile.toString())
    }
    Dialog {
        id: importReview
        objectName: "profileImportReview"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent ? parent.width-Kirigami.Units.largeSpacing*4 : 460, Kirigami.Units.gridUnit*30)
        title: qsTr("Import into Slot %1?").arg(page.filePreview.slot || "")
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        standardButtons: Dialog.Ok | Dialog.Cancel
        onOpened: {
            standardButton(Dialog.Ok).text=qsTr("Stage Import");
            standardButton(Dialog.Cancel).forceActiveFocus(Qt.OtherFocusReason);
        }
        onAccepted: {
            if(page.backendObject.importProfileFile(page.filePreview.token || "")) {
                fileName.text=page.filePreview.name;
                page.fileMessage="Loaded “"+page.filePreview.name+"” as pending changes. Review the settings, then Apply to write them to the mouse.";
            }
            page.filePreview=({});
        }
        onRejected: {
            page.backendObject.cancelProfileImport(page.filePreview.token || "");
            page.filePreview=({});
        }
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: "“"+(page.filePreview.name || "")+"” replaces this slot’s settings in the local draft, including any pending edits to those settings."
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: (page.filePreview.dpiStages || 0)+" DPI stages · "+(page.filePreview.buttons || 0)+" assignments"+(page.filePreview.gshiftButtons ? " (including "+page.filePreview.gshiftButtons+" G-Shift)" : "")+" · "+(page.filePreview.leds || 0)+" lighting zones"
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: "The slot’s name, enabled state and active state stay unchanged. Nothing is written to the mouse until you choose Apply."
            }
        }
    }

    ColumnLayout {
        // Like System Settings list sections (e.g. Keyboard → Layouts): a
        // full-width header band and edge-to-edge rows, then the form.
        width: page.availableWidth
        spacing: 0
        Control {
            objectName: "profileSlotsHeader"
            Layout.fillWidth: true
            padding: Kirigami.Units.largeSpacing
            leftPadding: Kirigami.Units.largeSpacing * 2
            rightPadding: Kirigami.Units.largeSpacing * 2
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Heading { level: 2; text: qsTr("On-Device Slots") }
                Kirigami.ContextualHelpButton {
                    objectName: "profileSlotsHelp"
                    toolTipText: qsTr("Selecting a slot here or in the Profile menu chooses which slot you edit. It does not change the active slot on the mouse. To switch the mouse to a slot, choose Make Slot Active, then Apply.")
                }
                Item { Layout.fillWidth: true }
            }
        }
        Kirigami.Separator { Layout.fillWidth: true }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: slotList.implicitHeight
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor
            ListView {
                anchors.fill: parent
                id: slotList
                objectName: "profileSlotList"
                implicitHeight: contentHeight
                interactive: false // The page owns scrolling, including long slot lists.
                clip: true
                model: page.backendObject.profiles
                currentIndex: page.backendObject.selectedProfileIndex
                keyNavigationEnabled: false
                activeFocusOnTab: true
                Accessible.role: Accessible.List
                Accessible.name: "On-device slots"
                Accessible.description: "Select a slot to edit. Selecting does not make it active."
                enabled: page.backendObject.connected && !page.backendObject.busy

                function choose(index) {
                    if (enabled && index >= 0 && index < count)
                        page.selectSlot(index);
                }
                Keys.onUpPressed: choose(Math.max(0, currentIndex - 1))
                Keys.onDownPressed: choose(Math.min(count - 1, currentIndex + 1))
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Home) { choose(0); event.accepted = true; }
                    else if (event.key === Qt.Key_End) { choose(count - 1); event.accepted = true; }
                }
                Keys.onReturnPressed: choose(currentIndex)
                Keys.onEnterPressed: choose(currentIndex)
                Keys.onSpacePressed: choose(currentIndex)

                delegate: ItemDelegate {
                    id: slotDelegate
                    required property var modelData
                    required property int index
                    objectName: "profileSlot" + modelData.index
                    width: ListView.view.width
                    leftPadding: Kirigami.Units.largeSpacing * 2
                    rightPadding: Kirigami.Units.largeSpacing * 2
                    activeFocusOnTab: false
                    highlighted: index === page.backendObject.selectedProfileIndex
                    text: modelData.rawName ? qsTr("Slot %1: %2").arg(modelData.index + 1).arg(modelData.rawName) : qsTr("Slot %1").arg(modelData.index + 1)
                    readonly property string statusText: modelData.path === page.backendObject.activeHardwareProfilePath
                        ? qsTr("Active")
                        : modelData.active ? qsTr("Active after Apply")
                        : modelData.enabled ? "" : qsTr("Disabled")
                    readonly property color selectionInk: page.selectionForeground(
                        Kirigami.Theme.highlightColor, Kirigami.Theme.highlightedTextColor)
                    Accessible.role: Accessible.ListItem
                    Accessible.name: text
                    Accessible.description: statusText
                    Accessible.selected: highlighted
                    // The list has keyboard focus, not the individual delegate.
                    Rectangle {
                        // Inside the (inset) highlight, where selectionInk contrasts.
                        anchors.fill: slotDelegate.background
                        anchors.margins: 2
                        radius: 3
                        color: "transparent"
                        border.width: 1
                        border.color: slotDelegate.selectionInk
                        visible: slotList.activeFocus && slotDelegate.highlighted
                        Accessible.ignored: true
                    }
                    onClicked: {
                        slotList.forceActiveFocus(Qt.MouseFocusReason);
                        slotList.choose(index);
                    }
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        property alias truncated: slotLabel.truncated
                        Label {
                            id: slotLabel
                            objectName: "profileSlotLabel" + slotDelegate.modelData.index
                            Layout.fillWidth: true
                            text: slotDelegate.text
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: slotDelegate.highlighted || slotDelegate.down ? slotDelegate.selectionInk : (slotDelegate.enabled ? Kirigami.Theme.textColor : Kirigami.Theme.disabledTextColor)
                            Accessible.ignored: true
                        }
                        Label {
                            objectName: "profileSlotStatus" + slotDelegate.modelData.index
                            text: slotDelegate.statusText
                            textFormat: Text.PlainText
                            visible: text !== ""
                            color: slotDelegate.highlighted || slotDelegate.down ? slotDelegate.selectionInk : Kirigami.Theme.textColor
                            Accessible.ignored: true
                        }
                    }
                }
            }
        }
        Kirigami.Separator { Layout.fillWidth: true }
        // Form labels are level-5 Headings, which use the default font.
        Kirigami.Heading { id: formLabelFont; level: 5; visible: false; Accessible.ignored: true }
        TextMetrics { id: slotNameMetrics; font: formLabelFont.font; text: qsTr("Slot name:") }
        TextMetrics { id: availabilityMetrics; font: formLabelFont.font; text: qsTr("Slot availability:") }
        TextMetrics { id: activationMetrics; font: formLabelFont.font; text: qsTr("Activation:") }
        TextMetrics { id: fileNameMetrics; font: formLabelFont.font; text: qsTr("Exported profile name:") }
        TextMetrics { id: fileActionsMetrics; font: formLabelFont.font; text: qsTr("File actions:") }

        Kirigami.FormLayout {
            id: profileForm
            objectName: "profileSettingsForm"
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing * 2
            Layout.rightMargin: Kirigami.Units.largeSpacing * 2
            Layout.topMargin: Kirigami.Units.largeSpacing
            // FormLayout centers its implicit grid and lets it overflow both
            // edges when too wide. Reserve the measured label column (and the
            // grid's column spacing) so long inline help wraps instead.
            readonly property real labelColumnWidth: Math.ceil(Math.max(
                slotNameMetrics.advanceWidth, availabilityMetrics.advanceWidth,
                activationMetrics.advanceWidth, fileNameMetrics.advanceWidth,
                fileActionsMetrics.advanceWidth)) + 2
            wideMode: width >= labelColumnWidth + Kirigami.Units.largeSpacing + Kirigami.Units.gridUnit * 14
            readonly property real rowWidth: Math.max(1, Math.min(
                Kirigami.Units.gridUnit * 24,
                width - (wideMode ? labelColumnWidth + Kirigami.Units.largeSpacing : 0)))
            Item {
                objectName: "profileEditSection"
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: qsTr("Edit Slot %1").arg(page.slotNumber)
            }
            ColumnLayout {
                Kirigami.FormData.label: slotNameMetrics.text
                // Center on an editable field; align with the first line of a
                // read-only (possibly wrapped) value.
                Kirigami.FormData.buddyFor: page.profile.canRename === true ? slotName : slotNameReadOnlyRow
                Layout.preferredWidth: profileForm.rowWidth
                Layout.maximumWidth: profileForm.rowWidth
                spacing: Kirigami.Units.smallSpacing
                TextField {
                    id: slotName
                    objectName: "profileName"
                    visible: page.profile.canRename === true
                    text: page.profile.name || ""
                    Accessible.name: qsTr("Slot name")
                    Layout.preferredWidth: Kirigami.Units.gridUnit*18
                    Layout.maximumWidth: Kirigami.Units.gridUnit*18
                    Layout.fillWidth: true
                    enabled: page.controlsReady
                    onEditingFinished: if (visible && text !== page.profile.name) page.backendObject.setProfileName(text)
                }
                RowLayout {
                    id: slotNameReadOnlyRow
                    visible: page.profile.canRename !== true
                    spacing: Kirigami.Units.smallSpacing
                    Label {
                        objectName: "profileNameReadOnly"
                        text: page.profile.name || ""
                        textFormat: Text.PlainText
                        Accessible.name: qsTr("Slot name: %1").arg(text)
                        Layout.maximumWidth: profileForm.rowWidth - nameHelp.implicitWidth - parent.spacing
                        elide: Text.ElideRight
                    }
                    Kirigami.ContextualHelpButton {
                        id: nameHelp
                        objectName: "profileNameHelp"
                        toolTipText: qsTr("This mouse does not support renaming its slots.")
                    }
                }
            }
            ColumnLayout {
                Kirigami.FormData.label: availabilityMetrics.text
                Kirigami.FormData.buddyFor: enabledReadOnlyRow.visible ? enabledReadOnlyRow : enabledCheck
                Layout.preferredWidth: profileForm.rowWidth
                Layout.maximumWidth: profileForm.rowWidth
                spacing: Kirigami.Units.smallSpacing
                CheckBox {
                    id: enabledCheck
                    objectName: "profileEnabled"
                    visible: page.profile.canDisable === true && page.profile.active !== true
                    text: qsTr("Enable this slot")
                    checked: page.profile.enabled !== false
                    enabled: page.controlsReady
                    onClicked: page.backendObject.setProfileEnabled(checked)
                }
                RowLayout {
                    id: enabledReadOnlyRow
                    visible: page.profile.canDisable !== true || page.profile.active === true
                    spacing: Kirigami.Units.smallSpacing
                    Label {
                        objectName: "profileEnabledReadOnly"
                        text: page.profile.enabled === false ? qsTr("Disabled") : qsTr("Enabled")
                        Accessible.name: qsTr("Slot availability: %1").arg(text)
                    }
                    Kirigami.ContextualHelpButton {
                        objectName: "profileEnabledHelp"
                        toolTipText: page.profile.canDisable === true
                            ? qsTr("The active slot cannot be disabled. Make another slot active first.")
                            : qsTr("This mouse keeps all slots enabled.")
                    }
                }
            }
            ColumnLayout {
                Kirigami.FormData.label: activationMetrics.text
                Kirigami.FormData.buddyFor: activateRow.visible ? activateRow : activationState
                Layout.preferredWidth: profileForm.rowWidth
                Layout.maximumWidth: profileForm.rowWidth
                spacing: Kirigami.Units.smallSpacing
                RowLayout {
                    id: activateRow
                    visible: page.profile.active !== true
                    spacing: Kirigami.Units.smallSpacing
                    Button {
                        id: activateButton
                        objectName: "activateProfile"
                        text: qsTr("Make Slot %1 Active").arg(page.slotNumber)
                        enabled: page.controlsReady && page.profile.enabled !== false
                        onClicked: page.backendObject.setProfileActive()
                        Accessible.description: ToolTip.text
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                        ToolTip.text: qsTr("Takes effect when you select Apply.")
                    }
                    Kirigami.ContextualHelpButton {
                        // A disabled button cannot show its own tooltip.
                        objectName: "activateProfileHelp"
                        visible: page.profile.enabled === false
                        toolTipText: qsTr("Enable this slot before making it active.")
                    }
                }
                // State stays visible: these are facts, not help.
                Label {
                    id: activationState
                    objectName: "profileActivationState"
                    visible: page.profile.active === true
                    text: page.activationPending ? qsTr("Active after Apply") : qsTr("Active")
                }
            }
            Item {
                objectName: "profileFilesSection"
                Kirigami.FormData.isSection: true
                Kirigami.FormData.label: qsTr("Profile Files")
            }
            ColumnLayout {
                Kirigami.FormData.label: fileNameMetrics.text
                Kirigami.FormData.buddyFor: fileName
                Layout.preferredWidth: profileForm.rowWidth
                Layout.maximumWidth: profileForm.rowWidth
                spacing: Kirigami.Units.smallSpacing
                TextField {
                    id: fileName
                    objectName: "profileFileName"
                    Accessible.name: qsTr("Exported profile name")
                    Layout.fillWidth: true
                    Layout.preferredWidth: Kirigami.Units.gridUnit*18
                    Layout.maximumWidth: Kirigami.Units.gridUnit*18
                    maximumLength: 255
                    enabled: page.controlsReady
                    Accessible.description: ToolTip.text
                    ToolTip.visible: hovered
                    ToolTip.delay: Kirigami.Units.toolTipDelay
                    ToolTip.text: qsTr("Saved inside the exported file, not only in its filename.")
                }
            }
            ColumnLayout {
                Kirigami.FormData.label: fileActionsMetrics.text
                Kirigami.FormData.buddyFor: exportButton
                Layout.preferredWidth: profileForm.rowWidth
                Layout.maximumWidth: profileForm.rowWidth
                spacing: Kirigami.Units.smallSpacing
                Flow {
                    id: fileButtons
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    Button {
                        id: exportButton
                        objectName: "exportProfileFile"
                        text: qsTr("Export Slot %1…").arg(page.slotNumber)
                        icon.name: "document-save-as"
                        enabled: page.controlsReady && fileName.text.trim().length > 0
                        Accessible.description: ToolTip.text
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                        ToolTip.text: qsTr("Save this slot’s settings, including pending edits, to a file.")
                        onClicked: {
                            page.saveContext = page.backendObject.capturePageContext("profiles");
                            if (!page.saveContext.token) return;
                            let stem = fileName.text.trim().replace(/[\/:*?"<>|]/g, "_");
                            saveDialog.currentFile = saveDialog.currentFolder + "/" + encodeURIComponent(stem) + ".json";
                            saveDialog.open();
                        }
                    }
                    Button {
                        objectName: "importProfileFile"
                        text: qsTr("Import into Slot %1…").arg(page.slotNumber)
                        icon.name: "document-open"
                        enabled: page.controlsReady
                        Accessible.description: ToolTip.text
                        ToolTip.visible: hovered
                        ToolTip.delay: Kirigami.Units.toolTipDelay
                        ToolTip.text: qsTr("Load settings from a file as pending changes. Apply writes them to the mouse.")
                        onClicked: {
                            page.loadContext = page.backendObject.capturePageContext("profiles");
                            if (page.loadContext.token) loadDialog.open();
                        }
                    }
                }
            }
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.largeSpacing * 2
            visible: page.fileMessage!==""
            type: Kirigami.MessageType.Information
            text: page.fileMessage
        }
        Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing * 2
            Layout.rightMargin: Kirigami.Units.largeSpacing * 2
            visible: page.backendObject.profileImportPending
            wrapMode: Text.Wrap
            text: "Loaded settings are pending for this slot. Apply writes them to the mouse; Reset discards them."
        }
        Item { Layout.preferredHeight: Kirigami.Units.largeSpacing*2 }
    }
}
