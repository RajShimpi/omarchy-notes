import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Notes: the text, links, emails, passwords, logins and snippets you copy
// every day. Click (or Enter) copies. Shift+Enter types a note that is not
// secret into the window that was active when the panel closed (scripts/notes
// checks that it still is before typing); a secret is never typed, it is
// copied for you to paste. scripts/notes keeps them AES-encrypted in
// ~/.local/share/omarchy-notes/vault.enc with the key in the login keyring;
// secret values never reach this panel except when you reveal or edit one.
Panel {
  id: root
  moduleName: "rajshimpi.notes"
  ipcTarget: "rajshimpi.notes"
  manageIpc: true

  readonly property string helper: decodeURIComponent(Qt.resolvedUrl("scripts/notes").toString().replace(/^file:\/\//, ""))
  // A setting that is not a number falls back to 45 s rather than to "never clear".
  readonly property int clearSeconds: {
    var n = Number(setting("clearSeconds", 45))
    return isFinite(n) && n >= 0 ? Math.min(Math.round(n), 600) : 45
  }
  readonly property bool notifyOnCopy: setting("notify", true) !== false
  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(root.fg, 1.6)
  readonly property string font: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property string mask: "••••••••••"
  // The same limits the helper keeps. An answer longer than maxReply is not parsed, and the list
  // keeps at most maxNotes notes with fields of fixed length, so searching scans a bounded model.
  readonly property int maxReply: 4 * 1024 * 1024
  readonly property int maxNotes: 1000

  readonly property var kinds: [
    { value: "text", label: "Text", icon: "󰎞" },
    { value: "link", label: "Link", icon: "󰌹" },
    { value: "email", label: "Email", icon: "󰇮" },
    { value: "password", label: "Password", icon: "󰌋" },
    { value: "login", label: "Login", icon: "󰀋" },
    { value: "code", label: "Code", icon: "󰅴" }
  ]

  property var items: []
  property bool loaded: false
  property bool refreshAgain: false
  property string error: ""
  property string unseenError: ""  // happened while the panel was closed
  property string query: ""
  property string filter: "all"
  property int cursor: 0
  property string focusId: ""
  property string revealId: ""
  property string revealText: ""
  // Answers from the helper arrive later. These count the requests, so an answer to
  // an older one (the panel closed since, or another form opened) is dropped
  // instead of putting a secret back on show or replacing what is being edited.
  property int revealSeq: 0
  property int formSeq: 0

  // Form state; the field texts live in the fields themselves.
  property bool editing: false
  property string formId: ""
  property string formType: "text"
  property bool formSecret: false
  property bool formPinned: false
  property bool typeTouched: false
  property bool showSecret: false
  property bool confirmDelete: false
  property string formLoaded: ""  // digest of an opened note's fields, to tell a draft from a note only looked at
  readonly property bool secretType: formType === "password" || formType === "login"

  function kind(t) {
    for (var i = 0; i < kinds.length; i++) if (kinds[i].value === t) return kinds[i]
    return kinds[0]
  }

  function count(t) {
    return t === "all" ? items.length : items.filter(function(it) { return it.type === t }).length
  }

  readonly property var rows: {
    var q = query.trim().toLowerCase()
    var f = filter
    var out = items.filter(function(it) {
      if (f !== "all" && it.type !== f) return false
      if (q === "") return true
      var hay = [it.title, it.user, it.url, it.group, it.preview, it.type].join(" ").toLowerCase()
      return q.split(/\s+/).every(function(w) { return hay.indexOf(w) >= 0 })
    })
    out.sort(function(a, b) {
      if (!!a.pinned !== !!b.pinned) return a.pinned ? -1 : 1
      return (b.used || b.updated || 0) - (a.used || a.updated || 0)
    })
    return out
  }
  readonly property var hot: rows.length ? rows[Math.min(cursor, rows.length - 1)] : null

  // ---------- helper calls ----------

  function call(proc, args, cb) {
    if (proc.running) return false
    proc.cb = cb || null
    proc.command = [root.helper].concat(args)
    proc.running = true
    return true
  }

  function clip(v, n) { return String(v === undefined || v === null ? "" : v).slice(0, n) }

  function reply(proc, text) {
    var d = null
    if (text.length > maxReply) d = { ok: false, error: "The notes helper answered with more than the panel takes" }
    else try { d = JSON.parse(text) } catch (e) { d = null }
    if (!d || typeof d !== "object") d = { ok: false, error: "The notes helper returned no data" }
    if (!d.ok && d.error !== "Cancelled") fail(clip(d.error || "Something went wrong", 500))
    if (proc.cb) proc.cb(d)
  }

  // The list as the panel keeps it: only the fields it shows, searches and opens, each cut to a
  // fixed length, and no more than maxNotes of them, whatever the answer held.
  function listed(raw) {
    var out = [], i, it, type
    if (!Array.isArray(raw)) return out
    for (i = 0; i < raw.length && out.length < maxNotes; i++) {
      it = raw[i]
      if (!it || typeof it !== "object" || Array.isArray(it)) continue
      type = clip(it.type, 16)
      out.push({
        id: clip(it.id, 64), type: type, title: clip(it.title, 200), group: clip(it.group, 100),
        user: clip(it.user, 320), url: clip(it.url, 4096), preview: clip(it.preview, 241),
        value: type === "link" && !it.secret ? clip(it.value, 4096) : "",
        secret: !!it.secret, pinned: !!it.pinned, hasValue: !!it.hasValue,
        used: Number(it.used) || 0, updated: Number(it.updated) || 0
      })
    }
    return out
  }

  // Notification text shows in the process list, so it stays fixed: the
  // details are only shown in the panel. Nothing waits for the notification;
  // `timeout` ends it after 10 seconds if it has not returned, and kills it
  // 2 seconds later if that did not do.
  function fail(msg) {
    error = msg
    if (opened) return
    unseenError = msg
    Quickshell.execDetached(["timeout", "--kill-after=2", "10", "omarchy-notification-send", "-g", "󰠮", "Notes", "Something went wrong. Open Notes to see what."])
  }

  function refresh() {
    if (!call(listProc, ["list"], function(d) {
      if (d.ok) {
        root.items = root.listed(d.items)
        root.loaded = true
        root.error = root.unseenError
        if (root.error === "" && Number(d.total) > root.items.length)
          root.error = "Showing " + root.items.length + " of " + Number(d.total) + " notes: the pinned and the most recently used"
      }
      if (root.focusId !== "") {
        for (var i = 0; i < root.rows.length; i++) if (root.rows[i].id === root.focusId) root.cursor = i
        root.focusId = ""
      }
      if (root.refreshAgain) { root.refreshAgain = false; root.refresh() }
    })) refreshAgain = true
  }

  function tell(title, body) {
    Quickshell.execDetached(["timeout", "--kill-after=2", "10", "omarchy-notification-send", "-g", "󰆏", title, body])
  }
  function notify(title, body) { if (notifyOnCopy) tell(title, body) }
  // Shown whatever the "notify" setting says: it is not a confirmation, it says that what was
  // asked for (typing) did not happen and what to do instead.
  function tellPaste(clear) {
    var clears = Math.round(Number(clear)) || 0
    tell("Secrets are not typed", "Copied instead: paste it where you want it." + (clears > 0 ? " Clears in " + clears + " s" : ""))
  }

  // Only web and mail addresses are opened; a bare host gets https://.
  function urlOf(it) {
    var u = String(it.type === "login" ? (it.url || "") : it.type === "link" ? (it.value || "") : "").trim()
    if (u === "") return ""
    if (/^(https?:\/\/|mailto:)/i.test(u)) return u
    if (/^[a-z][a-z0-9+.-]*:(?!\d)/i.test(u)) return ""
    return "https://" + u
  }

  function copy(it, field, insteadOfTyping) {
    if (!it) return
    field = field || (it.hasValue ? "value" : "user")
    call(actProc, ["copy", it.id, field, String(root.clearSeconds)], function(d) {
      if (!d.ok) return
      var what = field === "user" ? "Username copied" : it.type === "login" || it.type === "password" ? "Password copied" : d.secret ? "Secret copied" : "Copied"
      // No title or value here: notification text shows in the process list.
      var clears = Math.round(Number(d.clear)) || 0
      if (insteadOfTyping) root.tellPaste(d.clear)
      else root.notify(what, clears > 0 ? "Clears in " + clears + " s" : "")
      root.close()
    })
  }

  // Secret values are never typed: a virtual keyboard cannot be aimed at a window. Asked to type
  // one, the panel copies it and says that it has to be pasted. The helper has the last word (it
  // refuses to type a secret whoever asks, and copies it instead): its "copied" answer covers a
  // note that became secret after this list was loaded.
  function typeIt(it, field) {
    if (!it) return
    field = field || (it.hasValue ? "value" : "user")
    if (field === "value" && it.secret) { copy(it, field, true); return }
    root.close()
    call(actProc, ["type", it.id, field, String(root.clearSeconds)], function(d) {
      if (d.ok && d.copied) root.tellPaste(d.clear)
    })
  }

  function openUrl(it) {
    var u = it ? urlOf(it) : ""
    if (u === "") return
    Quickshell.execDetached(["xdg-open", u])
    root.close()
  }

  function togglePin(it) {
    if (!it) return
    focusId = it.id
    call(actProc, ["pin", it.id], function(d) { root.refresh() })
  }

  function hideReveal() {
    revealSeq++
    revealId = ""
    revealText = ""
    revealTimer.stop()
  }

  function reveal(it) {
    if (!it) return
    if (revealId === it.id) { hideReveal(); return }
    if (getProc.running) return
    var seq = ++revealSeq
    call(getProc, ["get", it.id], function(d) {
      if (!d.ok || seq !== root.revealSeq || !root.opened) return
      root.revealId = it.id
      root.revealText = root.clip(d.item ? d.item.value : "", 500)  // one line is shown
      revealTimer.restart()
    })
  }

  function backup(cmd) {
    root.close()
    call(backupProc, [cmd], function(d) { if (d.ok) root.refresh() })
  }

  function subtitle(it) {
    var shown = revealId === it.id ? revealText.replace(/\n/g, " ⏎ ") : mask
    var parts = []
    if (it.group) parts.push(it.group)
    if (it.type === "login") {
      if (it.user) parts.push(it.user)
      if (it.hasValue) parts.push(shown)
    } else parts.push(it.secret ? shown : (it.preview || ""))
    return parts.join("  ·  ")
  }

  function actionsFor(it) {
    var a = []
    if (it.type === "login" && it.user) a.push({ id: "user", icon: "󰀄", tip: "Copy username (Ctrl+U)" })
    if (it.secret && it.hasValue) a.push({ id: "reveal", icon: root.revealId === it.id ? "󰈉" : "󰈈", tip: "Show / hide (Ctrl+R)" })
    if (urlOf(it) !== "") a.push({ id: "open", icon: "󰏌", tip: "Open (Ctrl+O)" })
    a.push({ id: "copy", icon: "󰆏", tip: (it.type === "login" ? "Copy password" : "Copy") + " (Enter)" })
    a.push({ id: "edit", icon: "󰏫", tip: "Edit (Ctrl+E)" })
    return a
  }

  function act(id, it) {
    if (id === "user") copy(it, "user")
    else if (id === "reveal") reveal(it)
    else if (id === "open") openUrl(it)
    else if (id === "copy") copy(it)
    else if (id === "edit") openForm(it)
  }

  function cycleFilter(step) {
    var order = ["all"].concat(kinds.map(function(k) { return k.value }))
    filter = order[(order.indexOf(filter) + step + order.length) % order.length]
    cursor = 0
  }

  // ---------- form ----------

  function focusLater(item) { Qt.callLater(function() { item.forceActiveFocus() }) }

  function valueNow() { return secretType ? passField.text : valueArea.text }

  function formDigest() {
    return Qt.md5(JSON.stringify([formType, formSecret, formPinned, titleField.text, userField.text, urlField.text, groupField.text, valueNow()]))
  }

  function setFields(it) {
    typeTouched = true  // filling the fields is not the user typing
    formType = it.type || "text"
    formSecret = !!it.secret
    formPinned = !!it.pinned
    titleField.text = it.title || ""
    userField.text = it.user || ""
    urlField.text = it.url || ""
    groupField.text = it.group || ""
    valueArea.text = it.value || ""
    passField.text = it.value || ""
  }

  function openForm(it) {
    error = ""
    confirmDelete = false
    showSecret = false
    if (!it) {
      formSeq++
      formId = ""
      setFields({ type: filter !== "all" ? filter : "text" })
      typeTouched = filter !== "all"
      editing = true
      focusLater(titleField)
      return
    }
    if (getProc.running) return
    var seq = ++formSeq
    call(getProc, ["get", it.id], function(d) {
      if (!d.ok || !d.item || seq !== root.formSeq || !root.opened) return
      root.formId = root.clip(d.item.id, 64)
      root.setFields(d.item)
      root.formLoaded = root.formDigest()
      root.editing = true
      root.focusLater(titleField)
    })
  }

  function setFormType(t) {
    var v = valueNow()
    typeTouched = true
    formType = t
    valueArea.text = v
    passField.text = v
  }

  // A new note guesses link / email from what was pasted until a type is picked.
  function autoType() {
    if (typeTouched || formId !== "" || ["text", "link", "email"].indexOf(formType) < 0) return
    var v = valueArea.text.trim()
    formType = /^(https?:\/\/|www\.)\S+$/i.test(v) ? "link" : /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v) ? "email" : "text"
  }

  function closeForm() {
    formSeq++
    editing = false
    formLoaded = ""
    setFields({})  // drop secrets from the fields
    focusLater(search)
  }

  function save() {
    if (saveProc.running) return
    var v = valueNow()
    if (v === "" && !(formType === "login" && userField.text.trim() !== "")) {
      error = "Add the " + (secretType ? "password" : formType === "link" ? "link" : formType === "email" ? "email address" : "text") + " first"
      focusLater(secretType ? passField : valueArea)
      return
    }
    error = ""
    saveProc.payload = JSON.stringify({
      id: formId, type: formType, title: titleField.text, user: userField.text, url: urlField.text,
      group: groupField.text, value: v, secret: formSecret, pinned: formPinned
    })
    var seq = formSeq
    saveProc.cb = function(d) { root.afterSave(d, seq) }
    saveProc.stdinEnabled = true
    saveProc.command = [root.helper, "save"]
    saveProc.running = true
  }

  function afterSave(d, seq) {
    if (!d.ok) return
    focusId = clip(d.id, 64)
    // Close the form that was saved, not one opened while the save was running.
    if (seq === formSeq) closeForm()
    refresh()
  }

  function removeNote() {
    if (!confirmDelete) { confirmDelete = true; return }
    var seq = formSeq
    call(actProc, ["delete", formId], function(d) {
      if (!d.ok) return
      if (seq === root.formSeq) root.closeForm()
      root.refresh()
    })
  }

  // Esc goes back, Ctrl+S saves anywhere, Enter saves from a single-line field
  // (or moves on to the value while it is still empty).
  function formKey(e, multiline) {
    var ctrl = e.modifiers & Qt.ControlModifier
    var enter = e.key === Qt.Key_Return || e.key === Qt.Key_Enter
    if (e.key === Qt.Key_Escape) { closeForm(); e.accepted = true }
    else if (ctrl && e.key === Qt.Key_S) { save(); e.accepted = true }
    else if (enter && (ctrl || !multiline || formType === "link" || formType === "email")) {
      if (!ctrl && !multiline && valueNow() === "" && !(formType === "login" && userField.text !== "")) {
        var next = (formType === "login" && userField.text === "") ? userField : (secretType ? passField : valueArea)
        focusLater(next.activeFocus ? next.nextItemInFocusChain(true) : next)
      } else save()
      e.accepted = true
    }
  }

  onOpenedChanged: {
    if (opened) {
      refresh()
      if (!editing) { search.text = ""; query = ""; cursor = 0 }
    } else {
      hideReveal()
      showSecret = false  // a draft kept for later is masked again
      confirmDelete = false
      // A note that was opened and left as it was is not a draft: its secret goes now.
      if (editing && formId !== "" && formDigest() === formLoaded) closeForm()
      if (unseenError !== "" && error === unseenError && loaded) unseenError = ""
    }
  }
  onQueryChanged: cursor = 0
  onFilterChanged: cursor = 0

  // qs ipc call rajshimpi.notes-add add <type>   (type "" = text), for a keybinding.
  IpcHandler {
    target: "rajshimpi.notes-add"
    function add(type: string): void {
      root.filter = root.kinds.some(function(k) { return k.value === type }) ? type : "all"
      root.openForm(null)
      root.open()
    }
  }

  // Unsaved changes survive closing the panel (to go copy something), but not for
  // long: after a few minutes they are dropped, along with any password among them.
  Timer {
    interval: 300000
    running: root.editing && !root.opened
    onTriggered: root.closeForm()
  }

  // Tightens file permissions at shell start, without touching the keyring.
  Component.onCompleted: Quickshell.execDetached([root.helper, "secure"])

  Timer {
    id: revealTimer
    interval: 15000
    onTriggered: root.hideReveal()
  }

  Process {
    id: listProc
    property var cb: null
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.reply(listProc, text) }
  }
  Process {
    id: getProc
    property var cb: null
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.reply(getProc, text) }
  }
  Process {
    id: actProc
    property var cb: null
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.reply(actProc, text) }
  }
  Process {
    id: backupProc
    property var cb: null
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.reply(backupProc, text) }
  }
  // The note goes in on stdin, never in argv, so a password doesn't show in ps.
  Process {
    id: saveProc
    property string payload: ""
    property var cb: null
    onStarted: {
      write(saveProc.payload)
      saveProc.stdinEnabled = false
      saveProc.payload = ""
    }
    // Also when the helper could not be started: the note must not stay behind here.
    onRunningChanged: if (!running) payload = ""
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.reply(saveProc, text) }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰠮"
    tooltipText: root.loaded ? "Notes · " + root.items.length + " saved" : "Notes"
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: root.editing ? titleField : search
    contentWidth: panel.fittedContentWidth(Style.space(500))
    contentHeight: panel.fittedContentHeight(root.editing ? form.implicitHeight : listView.implicitHeight)

    // ================= list =================
    Column {
      id: listView
      visible: !root.editing
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      spacing: Style.space(10)

      Row {
        width: parent.width
        spacing: Style.space(6)

        TextField {
          id: search
          width: parent.width - addButton.width - parent.spacing
          placeholderText: "Search notes…"
          maximumLength: 200
          foreground: root.fg
          font.family: root.font
          onTextChanged: root.query = text
          Keys.onPressed: function(e) {
            var n = root.rows.length
            var ctrl = e.modifiers & Qt.ControlModifier
            if (e.key === Qt.Key_Escape) { if (search.text !== "") search.text = ""; else root.close(); e.accepted = true }
            else if (e.key === Qt.Key_Down || (ctrl && e.key === Qt.Key_J)) { if (n) root.cursor = (root.cursor + 1) % n; e.accepted = true }
            else if (e.key === Qt.Key_Up || (ctrl && e.key === Qt.Key_K)) { if (n) root.cursor = (root.cursor - 1 + n) % n; e.accepted = true }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { if (e.modifiers & Qt.ShiftModifier) root.typeIt(root.hot); else root.copy(root.hot); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_C && search.selectedText === "") { root.copy(root.hot); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_U) { if (root.hot && root.hot.user) root.copy(root.hot, "user"); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_E) { if (root.hot) root.openForm(root.hot); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_N) { root.openForm(null); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_O) { root.openUrl(root.hot); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_P) { root.togglePin(root.hot); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_R) { root.reveal(root.hot); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_Left) { root.cycleFilter(-1); e.accepted = true }
            else if (ctrl && e.key === Qt.Key_Right) { root.cycleFilter(1); e.accepted = true }
            else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) { root.switchPanel(e.key === Qt.Key_Backtab || (e.modifiers & Qt.ShiftModifier) ? -1 : 1); e.accepted = true }
          }
        }

        Button {
          id: addButton
          height: search.height
          iconText: "󰐕"
          text: "New"
          fontSize: Style.font.bodySmall
          foreground: root.fg
          fontFamily: root.font
          bordered: true
          tooltipText: "New note (Ctrl+N)"
          onClicked: root.openForm(null)
        }
      }

      ButtonGroup {
        visible: root.items.length > 0
        focusable: false
        foreground: root.fg
        fontFamily: root.font
        fontSize: Style.font.bodySmall
        spacing: Style.space(4)
        value: root.filter
        options: [{ value: "all", label: "All " + root.count("all"), tooltip: "Ctrl+← / Ctrl+→ switch filter" }].concat(root.kinds.map(function(k) {
          return { value: k.value, icon: k.icon, label: String(root.count(k.value)), tooltip: k.label + "s" }
        }))
        onChanged: function(v) { root.filter = v; root.focusLater(search) }
      }

      Text {
        textFormat: Text.PlainText
        visible: root.error !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: root.error
        color: "#e5484d"
        font.family: root.font
        font.pixelSize: Style.font.bodySmall
      }

      Flickable {
        id: list
        visible: root.items.length > 0
        width: parent.width
        height: Math.min(listCol.implicitHeight, Style.space(430))
        contentHeight: listCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: listCol
          width: list.width
          spacing: Style.space(2)

          Repeater {
            model: root.rows

            delegate: Rectangle {
              id: row
              required property var modelData
              required property int index
              readonly property bool hot: root.cursor === index
              width: listCol.width
              height: Style.space(44)
              radius: Style.cornerRadius
              color: hot ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18) : "transparent"
              border.width: hot ? 1 : 0
              border.color: Commons.Color.accent

              onHotChanged: if (hot) {
                if (y < list.contentY) list.contentY = y
                else if (y + height > list.contentY + list.height) list.contentY = y + height - list.height
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.PointingHandCursor
                onEntered: root.cursor = row.index
                onClicked: function(m) {
                  if (m.button === Qt.RightButton) root.openForm(row.modelData)
                  else if (m.button === Qt.MiddleButton) root.togglePin(row.modelData)
                  else if (m.modifiers & Qt.ShiftModifier) root.typeIt(row.modelData)
                  else root.copy(row.modelData)
                }
              }

              Text {
                textFormat: Text.PlainText
                id: kindIcon
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(20)
                text: root.kind(row.modelData.type).icon
                color: row.modelData.secret ? Commons.Color.accent : root.fg
                font.family: root.font
                font.pixelSize: Style.font.title
              }

              Column {
                anchors.left: kindIcon.right
                anchors.leftMargin: Style.space(8)
                anchors.right: actions.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: (row.modelData.pinned ? "󰐃 " : "") + row.modelData.title
                  color: root.fg
                  font.family: root.font
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  elide: Text.ElideRight
                }
                Text {
                  textFormat: Text.PlainText
                  width: parent.width
                  text: root.subtitle(row.modelData)
                  color: root.revealId === row.modelData.id ? Commons.Color.accent : root.dim
                  font.family: root.font
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  maximumLineCount: 1
                }
              }

              Row {
                id: actions
                anchors.right: parent.right
                anchors.rightMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(10)

                Repeater {
                  model: root.actionsFor(row.modelData)

                  delegate: Text {
                    textFormat: Text.PlainText
                    id: actIcon
                    required property var modelData
                    text: modelData.icon
                    color: actArea.containsMouse ? Commons.Color.accent : (row.hot ? root.fg : root.dim)
                    font.family: root.font
                    font.pixelSize: Style.font.body

                    MouseArea {
                      id: actArea
                      anchors.fill: parent
                      anchors.margins: -5
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onEntered: root.cursor = row.index
                      onClicked: root.act(actIcon.modelData.id, row.modelData)
                    }
                    PanelToolTip {
                      visible: actArea.containsMouse
                      text: actIcon.modelData.tip
                      fontFamily: root.font
                    }
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: root.rows.length === 0
            width: parent.width
            topPadding: Style.space(10)
            bottomPadding: Style.space(10)
            horizontalAlignment: Text.AlignHCenter
            text: root.query !== "" ? "Nothing matches “" + root.query + "”" : "No " + root.kind(root.filter).label.toLowerCase() + " notes yet"
            color: root.dim
            font.family: root.font
            font.pixelSize: Style.font.bodySmall
          }
        }
      }

      // First run
      Column {
        visible: root.loaded && root.items.length === 0
        width: parent.width
        spacing: Style.space(10)
        topPadding: Style.space(6)
        bottomPadding: Style.space(6)

        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          text: "󰠮"
          color: root.dim
          font.family: root.font
          font.pixelSize: Style.font.displayLarge
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: "Save the things you paste every day: links, emails, passwords, logins, replies, commands.\nClick one to copy it."
          color: root.fg
          font.family: root.font
          font.pixelSize: Style.font.bodySmall
        }
        Text {
          textFormat: Text.PlainText
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: "Stored encrypted on this computer; the key is in your login keyring."
          color: root.dim
          font.family: root.font
          font.pixelSize: Style.font.caption
        }
      }

      PanelSeparator { width: parent.width; foreground: root.fg }

      Item {
        width: parent.width
        implicitHeight: Math.max(hint.implicitHeight, backupRow.implicitHeight)

        Text {
          textFormat: Text.PlainText
          id: hint
          anchors.left: parent.left
          anchors.right: backupRow.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          wrapMode: Text.Wrap
          text: "Enter copy · ⇧Enter type (secrets are copied) · ^U user · ^R show · ^O open · ^E edit · ^P pin"
          color: root.dim
          font.family: root.font
          font.pixelSize: Style.font.caption
        }
        Row {
          id: backupRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(4)
          Button {
            iconText: "󰥞"
            text: "Backup"
            tooltipText: "Save an encrypted copy to ~/Documents (asks for a passphrase)"
            fontSize: Style.font.bodySmall
            foreground: root.fg
            fontFamily: root.font
            enabled: !backupProc.running
            onClicked: root.backup("export")
          }
          Button {
            iconText: "󰥝"
            text: "Import"
            tooltipText: "Import a backup or a JSON file"
            fontSize: Style.font.bodySmall
            foreground: root.fg
            fontFamily: root.font
            enabled: !backupProc.running
            onClicked: root.backup("import")
          }
        }
      }
    }

    // ================= add / edit =================
    Column {
      id: form
      visible: root.editing
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: (root.formId === "" ? "New " : "Edit ") + root.kind(root.formType).label.toLowerCase()
        color: root.fg
        font.family: root.font
        font.pixelSize: Style.font.title
        font.bold: true
      }

      ButtonGroup {
        focusable: false
        foreground: root.fg
        fontFamily: root.font
        fontSize: Style.font.bodySmall
        spacing: Style.space(4)
        value: root.formType
        options: root.kinds
        onChanged: function(v) { root.setFormType(v) }
      }

      TextField {
        id: titleField
        width: parent.width
        placeholderText: "Title (optional), e.g. Staging server admin"
        foreground: root.fg
        font.family: root.font
        Keys.onPressed: function(e) { root.formKey(e, false) }
      }

      TextField {
        id: userField
        visible: root.formType === "login"
        width: parent.width
        placeholderText: "Username or email"
        foreground: root.fg
        font.family: root.font
        Keys.onPressed: function(e) { root.formKey(e, false) }
      }

      Flickable {
        id: valueFlick
        visible: !root.secretType
        width: parent.width
        height: Math.min(Math.max(valueArea.implicitHeight, Style.space(root.formType === "link" || root.formType === "email" ? 32 : 90)), Style.space(180))
        contentWidth: width
        contentHeight: valueArea.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        QQC.TextArea.flickable: QQC.TextArea {
          textFormat: TextEdit.PlainText
          id: valueArea
          wrapMode: TextEdit.Wrap
          placeholderText: root.formType === "link" ? "https://…" : root.formType === "email" ? "name@example.com"
            : root.formType === "code" ? "Command or snippet" : "Text, or paste a link / email (Ctrl+Enter saves)"
          placeholderTextColor: root.dim
          color: root.fg
          font.family: root.font
          font.pixelSize: Style.font.body
          selectionColor: Style.selectionFillFor(root.fg, Commons.Color.accent)
          selectedTextColor: root.fg
          leftPadding: Style.spacing.controlPaddingX
          rightPadding: Style.spacing.controlPaddingX
          topPadding: Style.spacing.inputPaddingY
          bottomPadding: Style.spacing.inputPaddingY
          background: BorderSurface {
            color: Style.controlFill(valueArea.activeFocus, valueArea.hovered, root.fg, Commons.Color.accent)
            borderSpec: Border.controlSpec(valueArea.activeFocus ? "focus" : (valueArea.hovered ? "hover-cursor" : "normal"), root.fg, Commons.Color.accent)
            radius: Style.cornerRadius
          }
          onTextChanged: root.autoType()
          Keys.onPressed: function(e) {
            if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) {
              valueArea.nextItemInFocusChain(e.key === Qt.Key_Tab && !(e.modifiers & Qt.ShiftModifier)).forceActiveFocus()
              e.accepted = true
            } else root.formKey(e, true)
          }
        }
      }

      Row {
        visible: root.secretType
        width: parent.width
        spacing: Style.space(6)

        TextField {
          id: passField
          width: parent.width - eyeButton.width - genButton.width - parent.spacing * 2
          password: !root.showSecret
          placeholderText: "Password"
          foreground: root.fg
          font.family: root.font
          Keys.onPressed: function(e) { root.formKey(e, false) }
        }
        Button {
          id: eyeButton
          height: passField.height
          iconText: root.showSecret ? "󰈉" : "󰈈"
          tooltipText: root.showSecret ? "Hide" : "Show"
          foreground: root.fg
          fontFamily: root.font
          bordered: true
          onClicked: root.showSecret = !root.showSecret
        }
        Button {
          id: genButton
          height: passField.height
          iconText: "󰇎"
          text: "Generate"
          fontSize: Style.font.bodySmall
          tooltipText: "Make a strong random password"
          foreground: root.fg
          fontFamily: root.font
          bordered: true
          enabled: !actProc.running
          onClicked: {
            var seq = root.formSeq
            root.call(actProc, ["gen", "20"], function(d) {
              if (!d.ok || seq !== root.formSeq) return
              passField.text = root.clip(d.password, 128)
              root.showSecret = true
            })
          }
        }
      }

      TextField {
        id: urlField
        visible: root.formType === "login"
        width: parent.width
        placeholderText: "Website (optional)"
        foreground: root.fg
        font.family: root.font
        Keys.onPressed: function(e) { root.formKey(e, false) }
      }

      TextField {
        id: groupField
        width: parent.width
        placeholderText: "Group (optional), e.g. Work, Home, Servers"
        foreground: root.fg
        font.family: root.font
        Keys.onPressed: function(e) { root.formKey(e, false) }
      }

      Row {
        width: parent.width
        spacing: Style.space(6)

        Toggle {
          id: secretToggle
          visible: !root.secretType
          width: (parent.width - parent.spacing) / 2
          label: "Secret"
          description: "Masked, kept out of clipboard history"
          checked: root.formSecret
          foreground: root.fg
          fontFamily: root.font
          titleSize: Style.font.bodySmall
          onClicked: root.formSecret = !root.formSecret
        }
        Toggle {
          width: secretToggle.visible ? (parent.width - parent.spacing) / 2 : parent.width
          label: "Pin to top"
          description: "Always first in the list"
          checked: root.formPinned
          foreground: root.fg
          fontFamily: root.font
          titleSize: Style.font.bodySmall
          onClicked: root.formPinned = !root.formPinned
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: root.error !== ""
        width: parent.width
        wrapMode: Text.Wrap
        text: root.error
        color: "#e5484d"
        font.family: root.font
        font.pixelSize: Style.font.bodySmall
      }

      Item {
        width: parent.width
        implicitHeight: saveButton.implicitHeight

        Button {
          visible: root.formId !== ""
          anchors.left: parent.left
          iconText: "󰆴"
          text: root.confirmDelete ? "Click again to delete" : "Delete"
          fontSize: Style.font.bodySmall
          foreground: root.confirmDelete ? "#e5484d" : root.fg
          fontFamily: root.font
          bordered: root.confirmDelete
          onClicked: root.removeNote()
        }
        Row {
          anchors.right: parent.right
          spacing: Style.space(6)
          Button {
            text: "Cancel"
            tooltipText: "Esc"
            fontSize: Style.font.bodySmall
            foreground: root.fg
            fontFamily: root.font
            bordered: true
            onClicked: root.closeForm()
          }
          Button {
            id: saveButton
            iconText: "󰄬"
            text: saveProc.running ? "Saving…" : "Save"
            tooltipText: "Ctrl+S"
            fontSize: Style.font.bodySmall
            foreground: root.fg
            fontFamily: root.font
            bordered: true
            selected: true
            onClicked: root.save()
          }
        }
      }
    }
  }
}
