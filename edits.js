// These 35 scored cases are a local copy of metrics/examples.json from
// MirilAI/Zeg-Smart-Mode-Eval. See Documentation/SMART_MODE.md for the revision.
async function installExamples() {
  const section = document.getElementById("edits")
  // Keep the static example if the local sample file is unavailable.
  const examples = await fetch(section.dataset.examples)
    .then(response => response.ok ? response.json() : null)
    .catch(() => null)
  if (!examples?.length) return
  const picker = section.querySelector("#edit-picker")
  const source = section.querySelector("#edit-source")
  const previous = section.querySelector("#edit-old")
  const current = section.querySelector("#edit-new")
  const wanted = section.querySelector("#edit-wanted")
  const note = section.querySelector("#edit-note")
  const link = section.querySelector("#edit-case")
  const expand = section.querySelector("#read-all")
  const body = section.querySelector("#edit-body")
  const count = section.querySelector("#edit-count")

  for (const [label, featured] of [["Featured edits", true], ["More languages", false]]) {
    const group = document.createElement("optgroup")
    group.label = label
    for (const item of examples) {
      if (Boolean(item.label) === featured) {
        group.append(new Option(item.label || item.language, item.row))
      }
    }
    picker.append(group)
  }

  // Highlight words that differ between the two recorded versions. Comparing
  // only the edited passage of the long example keeps the rest easy to read.
  function differences(before, after) {
    const split = text => Array.from(text.matchAll(/\S+/gu))
    const a = split(before), b = split(after)
    const lengths = Array.from({ length: a.length + 1 }, () => new Uint16Array(b.length + 1))
    for (let i = a.length - 1; i >= 0; --i) {
      for (let j = b.length - 1; j >= 0; --j) {
        lengths[i][j] = a[i][0] === b[j][0]
          ? lengths[i + 1][j + 1] + 1
          : Math.max(lengths[i + 1][j], lengths[i][j + 1])
      }
    }
    const changed = [[], []]
    let i = 0, j = 0
    while (i < a.length || j < b.length) {
      if (i < a.length && j < b.length && a[i][0] === b[j][0]) {
        ++i
        ++j
      } else if (j === b.length || (i < a.length && lengths[i + 1][j] >= lengths[i][j + 1])) {
        changed[0].push(a[i++])
      } else {
        changed[1].push(b[j++])
      }
    }
    return changed
  }

  function showText(node, text, changes = []) {
    node.replaceChildren()
    let offset = 0
    for (const token of changes) {
      const mark = document.createElement("mark")
      mark.textContent = token[0]
      node.append(text.slice(offset, token.index), mark)
      offset = token.index + token[0].length
    }
    node.append(text.slice(offset))
  }

  function renderText(item, full = false) {
    const isLong = item.row === 6765
    expand.hidden = !isLong
    expand.setAttribute("aria-expanded", String(full))
    expand.textContent = full ? "Show only the edited passage" : "Read all 498 words"
    body.classList.toggle("expanded", full)
    // Keep an exact, visibly marked excerpt. All three full strings are
    // available on request, including the previous editor's omissions.
    function passage(text) {
      if (!isLong || full) return text
      const start = text.indexOf("Put the following sentence")
      const aside = text.indexOf("Nobody has been able")
      const end = text.indexOf("The company that put")
      if (aside < 0 || end < 0) return text
      return "… " + text.slice(start < 0 ? aside - Number(text[aside - 1] === "(") : start, end).trim() + " …"
    }
    const input = passage(item.source)
    const old = passage(item.previous || "")
    const edited = passage(item.result)
    const [removed, added] = differences(old || input, edited)
    showText(source, input)
    showText(previous, old, old ? removed : [])
    showText(current, edited, added)
    showText(wanted, item.reference)
    for (const text of [source, previous, current, wanted]) text.lang = item.lang
  }

  function choose(index, remember = true) {
    const item = examples[(index + examples.length) % examples.length]
    picker.value = String(item.row)
    renderText(item)
    const recorded = "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row="
    const older = section.querySelector("#edit-old-link")
    if (item.previous) older.href = recorded + item.previousRow
    else older.removeAttribute("href")
    section.querySelector("#edit-new-link").href = recorded + item.resultRow
    const warning = section.querySelector("#prior-warning")
    warning.hidden = !item.previousWarning
    warning.textContent = item.previousWarning ? "Zeg warned “" + item.previousWarning + "”" : ""
    section.querySelector("#edit-lang").textContent = item.language
    section.querySelector("#prior-edit").hidden = !item.previous
    section.querySelector("#wanted-edit").hidden = item.matched
    section.querySelector("#edit-verdict").textContent = item.matched ? "Matched" : "Miss"
    note.textContent = item.note || "The new edit matched the reference. The earlier edit missed it."
    link.textContent = "Case " + item.row + " ↗"
    link.href = "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=" + item.row
    count.textContent = (picker.selectedIndex + 1) + " / " + examples.length
    if (remember && location.protocol !== "file:") {
      const url = new URL(location.href)
      url.searchParams.set("edit", item.row)
      url.hash = "edits"
      history.replaceState(history.state, "", url)
    }
  }

  const findRow = row => examples.findIndex(item => String(item.row) === row)
  picker.addEventListener("change", () => choose(picker.selectedIndex))
  section.querySelector(".earlier").addEventListener("click", () => choose(picker.selectedIndex - 1))
  section.querySelector(".later").addEventListener("click", () => choose(picker.selectedIndex + 1))
  expand.addEventListener("click", () => {
    renderText(examples[picker.selectedIndex], expand.getAttribute("aria-expanded") !== "true")
  })
  for (const jump of section.querySelectorAll("[data-row]")) {
    jump.addEventListener("click", event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button) return
      event.preventDefault()
      choose(findRow(jump.dataset.row))
      picker.focus({ preventScroll: true })
      section.querySelector(".edit-player").scrollIntoView({ block: "nearest" })
    })
  }
  section.querySelector(".edit-controls").hidden = false
  section.querySelector(".edit-jumps").hidden = false
  choose(Math.max(0, findRow(new URL(location.href).searchParams.get("edit"))), false)
}

installExamples()
