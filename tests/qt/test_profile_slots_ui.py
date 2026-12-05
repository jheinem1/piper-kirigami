# SPDX-License-Identifier: GPL-2.0-or-later
"""Exercise the native slots list without writing to physical devices."""

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def test_profile_slots_native_ui(tmp_path):
    env = os.environ.copy()
    env.update(QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")
    env["PYTHONPATH"] = os.pathsep.join([str(ROOT), env.get("PYTHONPATH", "")])
    result = subprocess.run(
        [sys.executable, str(Path(__file__)), str(tmp_path)],
        env=env,
        cwd=ROOT,
        capture_output=True,
        text=True,
        timeout=120,
        check=False,
    )
    assert result.returncode == 0, result.stdout + result.stderr


def run_ui(output):
    from copy import deepcopy

    from PySide6.QtGui import QAccessible, QFont

    spec = importlib.util.spec_from_file_location(
        "piper_slots_kde", ROOT / "tools/verify-kde-ui.py"
    )
    kde = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(kde)
    h = kde.KDEHarness(output)
    Qt = kde.Qt
    report = {"backend": "mock devices only", "screenshots": []}
    try:
        h.select_device("G600")
        h.click("profileTab")
        before = deepcopy(h.backend._draft)
        active = [p["index"] for p in h.backend.profiles if p["active"]]
        assert active == [0]
        slots = h.find("profileSlotList")
        assert slots.property("count") == 3
        assert QAccessible.queryAccessibleInterface(slots).role() == QAccessible.List

        # The selected-row text must stay readable with light custom accents.
        expr = kde.original_ui.QQmlExpression(
            h.engine.rootContext(), h.find("profilesScroll"),
            'selectionForeground(Qt.rgba(61/255,174/255,233/255,1), Qt.rgba(1,1,1,1))'
        )
        selected_ink, _ = expr.evaluate()
        assert not expr.hasError()
        assert selected_ink.name() == "#000000"

        def picker_fits():
            # The style paints the text itself, so its cached size hints go
            # stale after renames or font changes. Compare real text metrics
            # plus padding and an arrow about one line high.
            from PySide6.QtGui import QFontMetricsF
            picker = h.find("profileSelect")
            metrics = QFontMetricsF(h.app.font())
            allowance = picker.property("leftPadding") + picker.property("rightPadding") + metrics.height()
            text = metrics.horizontalAdvance(picker.property("displayText"))
            return text + allowance <= picker.width() + 0.5, (text, allowance, picker.width())

        def selected(index):
            assert h.backend.selectedProfileIndex == index
            # The global profile picker stays in the header and in sync.
            picker = h.find("profileSelect")
            assert h.fully_visible(picker), (
                picker.isVisible(), picker.width(), picker.height(),
                picker.mapToScene(kde.QPointF(0, 0)), h.window.width(),
                picker.parentItem().width(), picker.property("Layout.preferredWidth"))
            assert picker.property("currentIndex") == index
            assert slots.property("currentIndex") == index
            for i in range(3):
                row = h.find("profileSlot" + str(i))
                accessible = QAccessible.queryAccessibleInterface(row)
                assert accessible.role() == QAccessible.ListItem
                assert accessible.state().selected == (i == index)
                assert not accessible.state().checkable
                assert row.property("highlighted") == (i == index)
                assert not row.property("checkable")
            assert [p["index"] for p in h.backend.profiles if p["active"]] == active
            assert not h.backend._transport.calls

        h.click("profileSlot1")
        selected(1)
        assert h.find("profileSlotStatus0").property("text") == "Active"
        assert not h.find("profileSlotStatus1").isVisible()
        # A selected editor target is not the mouse's active slot.
        h.capture("profiles-inactive-slot-selected")
        for key, index in (
            (Qt.Key_Down, 2),
            (Qt.Key_Down, 2),
            (Qt.Key_Up, 1),
            (Qt.Key_Home, 0),
            (Qt.Key_End, 2),
            (Qt.Key_Return, 2),
            (Qt.Key_Space, 2),
        ):
            h.key(key)
            selected(index)
        h.key(Qt.Key_Home)
        selected(0)
        h.focus_with_tab("profileSlotList")
        h.key(Qt.Key_Down)
        selected(1)
        assert h.backend._draft == before and not h.backend.dirty

        # The header picker is keyboard reachable on Profiles and edits, not
        # activates, the chosen slot; the list follows it.
        h.focus_with_tab("profileSelect")
        h.key(Qt.Key_Down)
        selected(2)
        h.combo("profileSelect", 0)
        selected(0)
        h.click("profileSlot1")
        selected(1)
        assert h.backend._draft == before and not h.backend.dirty

        # Explanations are on-demand help, not always-visible prose.
        form_text = []
        stack = [h.find("profilesScroll")]
        while stack:
            item = stack.pop()
            stack.extend(item.childItems())
            text = item.property("text")
            if item.isVisible() and isinstance(text, str):
                form_text.append(text)
        for prose in ("does not support renaming", "keeps all slots", "Select a slot",
                      "takes effect", "Stored inside", "Export includes"):
            assert not any(prose.lower() in t.lower() for t in form_text), prose
        for name in ("profileSlotsHelp", "profileNameHelp", "profileEnabledHelp"):
            help_button = h.find(name)
            assert help_button.isVisible()
            accessible = QAccessible.queryAccessibleInterface(help_button)
            assert accessible.role() == QAccessible.Button
            assert accessible.text(QAccessible.Description), name
            assert not help_button.property("toolTipVisible")
            h.focus_with_tab(name)
            h.key(Qt.Key_Space)
            assert help_button.property("toolTipVisible"), name
            h.key(Qt.Key_Space)
            assert not help_button.property("toolTipVisible"), name
        for name in ("activateProfile", "exportProfileFile", "importProfileFile", "profileFileName"):
            control = h.find(name)
            assert QAccessible.queryAccessibleInterface(control).text(QAccessible.Description), name
        selected(1)

        # Busy state blocks both row and keyboard changes, retaining selection.
        h.backend._busy = True
        h.backend.changed.emit()
        h.settle()
        assert not slots.isEnabled()
        row = h.find("profileSlot2")
        kde.QTest.mouseClick(
            h.window,
            Qt.LeftButton,
            Qt.NoModifier,
            row.mapToScene(kde.QPointF(row.width() / 2, row.height() / 2)).toPoint(),
        )
        h.settle()
        h.key(Qt.Key_Up)
        selected(1)
        h.backend._busy = False
        h.backend.changed.emit()
        h.settle()
        h.click("profileSlot2")
        selected(2)

        for points in (11, 14):
            h.app.setFont(QFont("Noto Sans", points))
            for width in (960, 1280):
                h.window.resize(width, 700 if width == 960 else 820)
                for dark in (False, True):
                    if h.window.property("darkMode") != dark:
                        h.toggle_theme()
                    h.settle(150)
                    for i in range(3):
                        row = h.find("profileSlot" + str(i))
                        assert h.fully_visible(row)
                        assert h.fully_visible(h.find("profileSlotLabel" + str(i)))
                        assert row.width() == slots.width()
                    if not h.fully_visible(h.find("exportProfileFile")):
                        h.focus_with_tab("exportProfileFile")
                    for name in ("exportProfileFile", "importProfileFile"):
                        control = h.find(name)
                        if not h.fully_visible(control):
                            h.focus_with_tab(name)
                        assert h.fully_visible(control)
                    scroll = h.find("profilesScroll")
                    for name in ("exportProfileFile", "importProfileFile"):
                        control = h.find(name)
                        assert control.mapToScene(kde.QPointF(control.width(), 0)).x() <= scroll.mapToScene(kde.QPointF(scroll.width(), 0)).x()
                    # Global picker: same header placement, unclipped.
                    picker = h.find("profileSelect")
                    assert h.fully_visible(picker), (width, points)
                    assert picker.mapToScene(kde.QPointF(0, 0)).x() > h.window.width() / 2
                    fits, detail = picker_fits()
                    assert fits, detail
                    # FormLayout centers its grid; a too-wide grid spills past
                    # the page margin on the left as well as the right.
                    form = h.find("profileSettingsForm")
                    form_left = form.mapToScene(kde.QPointF(0, 0)).x()
                    form_right = form.mapToScene(kde.QPointF(form.width(), 0)).x()
                    labels = {}
                    stack = list(form.childItems())
                    while stack:
                        item = stack.pop()
                        stack.extend(item.childItems())
                        text = item.property("text")
                        if item.isVisible() and isinstance(text, str) and text.endswith(":"):
                            labels[text] = item
                    assert {"Activation:", "File actions:", "Exported profile name:"} <= set(labels)
                    for label in labels.values():
                        left = label.mapToScene(kde.QPointF(0, 0)).x()
                        assert form_left - 0.5 <= left, (label.property("text"), left, form_left)
                        assert left + label.width() <= form_right + 0.5
                    for text, name in (
                        ("Activation:", "activateProfile"),
                        ("File actions:", "exportProfileFile"),
                        ("Exported profile name:", "profileFileName"),
                    ):
                        label, control = labels[text], h.find(name)
                        if not control.isVisible() or not form.property("wideMode"):
                            continue
                        # The label's text line is vertically centered on its control.
                        mid = kde.original_ui.QQmlExpression(
                            h.engine.rootContext(), label,
                            "verticalAlignment === Qt.AlignTop ? contentHeight / 2"
                            " : verticalAlignment === Qt.AlignBottom ? height - contentHeight / 2"
                            " : height / 2",
                        )
                        text_mid, _ = mid.evaluate()
                        assert not mid.hasError(), mid.error().toString()
                        label_mid = label.mapToScene(kde.QPointF(0, text_mid)).y()
                        control_mid = control.mapToScene(kde.QPointF(0, control.height() / 2)).y()
                        assert abs(label_mid - control_mid) <= 2, (text, label_mid, control_mid)
                    h.capture(
                        f"profiles-{'dark' if dark else 'light'}-{width}-{points}pt"
                    )

        # Selection, draft activation, and actual hardware state are distinct.
        assert h.backend.activeHardwareProfilePath == h.backend.profiles[0]["path"]
        h.click("activateProfile")
        assert h.backend.dirty
        assert h.find("profileSlotStatus0").property("text") == "Active"
        assert h.find("profileSlotStatus2").property("text") == "Active after Apply"
        assert h.find("profileActivationState").property("text") == "Active after Apply"
        assert not h.find("activateProfile").isVisible()
        assert not h.backend._transport.calls
        h.capture("profiles-activation-pending")
        h.click("resetButton")
        assert h.find("profileSlotStatus0").property("text") == "Active"
        assert not h.find("profileSlotStatus2").isVisible()
        assert not h.backend.dirty

        # Device capability flags do not disable selecting a disabled slot.
        h.select_device("Capability")
        h.click("profileSlot1")
        h.text("profileName", "named draft")
        h.key(Qt.Key_Tab)
        h.click("profileEnabled")
        assert not h.backend.selectedProfile["enabled"], h.backend.selectedProfile
        pending = deepcopy(h.backend._draft)
        h.click("profileSlot0")
        assert h.find("profileSlotStatus1").property("text") == "Disabled"
        h.click("profileSlot1")
        assert (
            h.backend.selectedProfile["name"] == "named draft"
        ), h.backend.selectedProfile["name"]
        assert not h.backend.selectedProfile["enabled"], h.backend.selectedProfile
        assert h.backend._draft == pending, "draft changed during slot selection"
        assert not h.backend._transport.calls
        # A blocked action keeps its label; the reason is keyboard-reachable help.
        assert h.find("activateProfile").isVisible()
        assert not h.find("activateProfile").isEnabled()
        h.focus_with_tab("activateProfileHelp")
        h.key(Qt.Key_Space)
        assert h.find("activateProfileHelp").property("toolTipVisible")
        h.capture("profiles-disabled-slot-help")
        # Custom slot names at 14 pt still fit the header picker.
        fits, detail = picker_fits()
        assert fits, detail
        assert h.fully_visible(h.find("profileSelect")) and h.fully_visible(h.find("deviceSelect"))
        h.key(Qt.Key_Escape)
        h.click("profileSlot1")
        h.capture("profiles-disabled-slot-draft")
        h.click("resetButton")
        assert not h.backend.dirty
        h.clean_qml()
        report.update(
            passed=True,
            mouse_and_keyboard_selection=True,
            active_slot_unchanged=True,
            disabled_slot_editable=True,
            pending_edits_preserved=True,
            busy_guard=True,
            transport_writes=0,
            screenshots=h.screenshots,
            qml_warnings=h.qml_warnings,
        )
        (output / "profile-slots.json").write_text(json.dumps(report, indent=2) + "\n")
        print(
            "Native slots list: selection, keyboard, accessibility, drafts, busy and geometry passed."
        )
    finally:
        h.close()


if __name__ == "__main__":
    run_ui(Path(sys.argv[1]))
