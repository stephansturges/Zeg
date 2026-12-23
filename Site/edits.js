// Editorial artwork and captions are keyed to the published case, independent
// of the order in the picker. Only the scored text comes from the dataset.
const editStories = {
  "control / control.en.assign.04.0": {
    art: "tea", alt: "Mira’s ginger tea and Leon’s jasmine tea",
    title: "Two teas.\nOne ~tiny~ model.",
    copy: "Mira changes her order. Leon doesn’t. How hard can it be? Ask Zeg 0.1.2."
  },
  "control / control.en.scope.08.0": {
    art: "soup", alt: "A crossed-out bowl of tomato soup beside two bread rolls on a checked napkin",
    title: "Hold the ~soup.~\nKeep the bread.",
    copy: "One sentence is off the menu. The bakery still gets a mention."
  },
  "control / control.en.assign.03.1": {
    art: "classes", alt: "A terracotta pot for Kit and a loom with orange and teal yarn for Grace",
    title: "Kit gets clay.\nGrace ~weaves.~",
    copy: "Only the second booking should change. Count the names in the reply.",
    replay: "Grace disappears. Kit ends up booked into both classes."
  },
  "fresh / challenge.en.layout.006.0": {
    art: "ice", alt: "A white ice skate with orange laces in front of a Thursday calendar page",
    title: "New line.\nNew ~ice~ time.",
    copy: "Tuesday slides to Thursday. The line break sticks. Pack spare socks."
  },
  "synthetic / 06a11dd127c4f98626ff": {
    art: "allotment", alt: "Three garden packets marked 1, 2 and 4, with peas, a seedling and a reel of twine",
    title: "One, two…\n~four.~",
    copy: "Three has the day off. Zeg keeps the numbering exactly as you said it."
  },
  "synthetic / 39408b5e3e1e26427c1c": {
    art: "lift", alt: "A brass key with an orange room 78 fob beside silver lift doors",
    title: "Room 78.\n~(By the lift.)~",
    copy: "Say “in parentheses” and keep talking. Zeg closes the aside."
  },
  "synthetic / ec5d8e60a7a44e1e07e388ec": {
    art: "parcel", alt: "A kraft parcel sealed with orange tape and a shipping label numbered 5471",
    title: "Parcel 5471.\nFresh ~line.~",
    copy: "The parcel number stays intact across a spoken paragraph break."
  },
  "fresh / challenge.en.choice.002.0": {
    art: "boathouse", alt: "An orange boathouse and a rowing boat under a moon with two bats",
    title: "Meet at the\n~boathouse.~",
    copy: "Three meeting points, one bat walk. Keep the middle one.",
    replay: "The bats are safe. The editor found the boathouse but dropped “the”, so the scorer counts a miss."
  },
  "fresh / challenge.en.choice.002.1": {
    art: "bandstand", alt: "Bats above a lit bandstand with a copper roof and cream railings",
    title: "Same bats.\nNew ~spot.~",
    copy: "The last place wins this time. The torch still needs a red filter."
  },
  "fresh / challenge.fr.sounds.028.0": {
    art: "verse", alt: "A little orange worm crawling across a French poem beside a fountain pen",
    title: "A worm\nin ~verse.~",
    copy: "In French, “ver” is a worm. A poem usually calls for “vers”.",
    replay: "The worm is back. Try 0.1.3 to see the one-letter fix."
  },
  "fresh / challenge.de.repair.011.0": {
    art: "sourdough", alt: "A golden scored sourdough loaf on a bread board tagged Cem",
    title: "One loaf.\nFor ~Cem.~",
    copy: "Cem gets the sourdough. The oven is still warm."
  },
  "fresh / challenge.nl.repair.004.0": {
    art: "choir", alt: "Piano keys and an orange Wednesday calendar for choir rehearsal",
    title: "Same choir.\nNew ~day.~",
    copy: "Wednesday wins. The choir still has a freshly tuned piano waiting for it."
  },
  "length / length.en.pump.1": {
    art: "pump", alt: "A rattling water pump with a pressure gauge and a drop of water",
    title: "498 words.\nOne ~aside.~",
    copy: "One sentence in a story about a noisy pump needs parentheses.",
    replay: "Every word is there. The closing parenthesis lands two sentences late, after “bracket” instead of “fitting”."
  },
  "fresh / challenge.en.choice.033.0": {
    art: "glaze", alt: "Glaze tiles in ivory, amber and olive. The olive tile is the intended choice.",
    title: "Olive,\n~please.~",
    copy: "The speaker chose the last glaze. Zeg 0.1.3 went with the first. Oops.",
    replay: "This time the editor kept all three glazes and the spoken instruction. Still no winner."
  },
  "fresh / challenge.bg.repair.003.0": {
    art: "flour", alt: "A flour sack with a wheat emblem and a label for Стоян",
    title: "Flour for\n~Стоян.~",
    copy: "Stoyan gets the flour. The sacks are still by the stairs."
  },
  "fresh / challenge.hr.repair.007.0": {
    art: "sail", alt: "An orange and ivory sailboat on blue waves with a spare lifebuoy",
    title: "All aboard\non ~Saturday.~",
    copy: "A new day to set sail. Could you still bring a spare rope?"
  },
  "fresh / challenge.cs.repair.001.0": {
    art: "scoop", alt: "A metal scoop loaded with flour beside wheat and a Radim label",
    title: "Radim’s\n~pickup.~",
    copy: "The miller called. Radim is picking up the flour. Alena can stay home."
  },
  "fresh / challenge.da.repair.001.0": {
    art: "jelly", alt: "A red jelly jar labelled Bjørn, with a gingham cover and fresh currants",
    title: "That’s\n~Bjørn’s~ jam.",
    copy: "Signe almost got the little jar. The jelly goes to Bjørn."
  },
  "fresh / challenge.et.repair.007.0": {
    art: "score", alt: "Three staves of music beside a conductor’s orange-handled baton",
    title: "Mark the\n~score.~",
    copy: "Rehearsal moves to Saturday. Could you still bring the sheet music?"
  },
  "fresh / challenge.fi.choice.001.1": {
    art: "kite", alt: "An orange kite on a string of bows and a wooden reel",
    title: "High winds.\n~One pier.~",
    copy: "Lighthouse, pier, market. Meet at the middle one. Bring a spare reel."
  },
  "fresh / challenge.el.repair.001.0": {
    art: "harvest", alt: "Bunches of purple grapes tumbling out of a wooden crate",
    title: "Grape\n~timing.~",
    copy: "The grapes get two extra days before they go to the press."
  },
  "fresh / challenge.hu.repair.005.0": {
    art: "basket", alt: "A woven basket brimming with fresh bread and a tag for Kata",
    title: "Kata’s\n~bread~ run.",
    copy: "Zoltán is off bread duty. The baskets are still by the door."
  },
  "fresh / challenge.it.repair.007.0": {
    art: "wheel", alt: "A turquoise vase with gold rings on a potter’s wheel",
    title: "One spin\nfor ~Ilaria.~",
    copy: "Ilaria gets the vase. Could the potter give the base a final polish?"
  },
  "fresh / challenge.lv.repair.008.0": {
    art: "tempo", alt: "An orange wooden metronome with a swinging brass weight",
    title: "Keep the\n~tempo.~",
    copy: "The conductor has a new date. Bring the score along on Saturday.",
    replay: "The rehearsal moves to Saturday, but the speaker’s correction gets an encore."
  },
  "fresh / challenge.lt.repair.008.0": {
    art: "mittens", alt: "Two orange knitted mittens with snowflakes joined by a long string",
    title: "Saturday\non ~ice.~",
    copy: "The rink can wait two more days. The spare gloves are still essential."
  },
  "fresh / challenge.mt.repair.008.0": {
    art: "tote", alt: "Loaves peeking out of a cream canvas bag with Rita’s name in orange",
    title: "Rita’s\n~on a roll.~",
    copy: "Who gets the loaf? It should be Rita. The cloth bags need to come along too.",
    replay: "The editor repeats the call from the bakery and loses the request to set aside the loaf."
  },
  "fresh / challenge.pl.choice.002.0": {
    art: "well", alt: "A stone well with a tiled red roof and a silver bucket",
    title: "Well,\n~well,~ well.",
    copy: "Pond, well or bridge? The speaker picks the middle one. The towel comes too."
  },
  "fresh / challenge.pt.choice.002.0": {
    art: "tile", alt: "A green floral azulejo centred between blue and brown tile samples",
    title: "Go for\n~green.~",
    copy: "Blue, green, brown. The middle glaze wins. Please wrap each tile separately."
  },
  "fresh / challenge.ro.repair.005.0": {
    art: "print", alt: "An orange vase decorated with a daisy and a magnified fingerprint",
    title: "Oana’s\n~one-off.~",
    copy: "Oana gets the vase. A tiny clue about who made it survives on the base."
  },
  "fresh / challenge.ru.choice.005.1": {
    art: "cloak", alt: "A burgundy cloak with a ruby clasp hanging from a wooden hanger",
    title: "A cape for\n~Nadezhda.~",
    copy: "Three names go in. The last one gets the freshly cleaned cloak."
  },
  "fresh / challenge.sk.repair.001.0": {
    art: "mill", alt: "Windmill sails above two stalks of wheat",
    title: "Dušan’s\n~flour.~",
    copy: "A new name for the miller. The sacks are still under the stairs."
  },
  "fresh / challenge.sl.repair.003.0": {
    art: "tune", alt: "A silver tuning fork vibrating over a row of piano keys",
    title: "In tune.\n~On time.~",
    copy: "Tuesday becomes Saturday. The choir has a few extra days to practise."
  },
  "fresh / challenge.es.choice.005.0": {
    art: "tapestry", alt: "A brass key with an Inés tag over a patterned tapestry",
    title: "The key to\n~Inés.~",
    copy: "Rodrigo, Inés, Amalia. Keep the middle one. Blinds down!"
  },
  "fresh / challenge.sv.repair.005.0": {
    art: "rental", alt: "A pair of white rental skates and an orange Tuesday ticket",
    title: "Tuesday\n~on blades.~",
    copy: "The day changes. The rental skates are still included in the price."
  },
  "fresh / challenge.uk.repair.001.0": {
    art: "bakery", alt: "A bakery with a striped orange awning, wheat sign and fresh rolls",
    title: "Bread for\n~Maksym.~",
    copy: "Olesia can sleep in. Maksym will pick up the bread."
  },
}

// Holding an arrow key can outrun WebKit’s history limit. Keep the controls
// instant and coalesce the URL changes during a burst.
let lastLinkChange = -Infinity
let pendingLink
function rememberComparison(url) {
  clearTimeout(pendingLink)
  const from = location.href
  if (url.href === from) return
  function write() {
    if (location.href !== from) return
    history.replaceState(history.state, "", url)
    lastLinkChange = performance.now()
  }
  const wait = 125 - (performance.now() - lastLinkChange)
  if (wait > 0) pendingLink = setTimeout(write, wait)
  else write()
}

// These 35 scored cases are a local copy of metrics/examples.json from
// MirilAI/Zeg-Smart-Mode-Eval. See Documentation/SMART_MODE.md for the revision.
async function installExamples() {
  const section = document.getElementById("edits")
  // Keep the static example if the local sample file is unavailable.
  const load = url => fetch(url)
    .then(response => response.ok ? response.json() : null)
    .catch(() => null)
  const [examples, runs] = await Promise.all([load(section.dataset.examples), load(section.dataset.replays)])
  if (!examples?.length) return
  const versionPicker = section.querySelector(".replay-switch")
  const latest = runs?.["0.1.5"]
  const hasReplay = examples.every(item => latest?.[item.row]?.id === item.id)
  let editor = hasReplay && new URL(location.href).searchParams.get("editor") !== "0.1.3" ? "0.1.5" : "0.1.3"
  versionPicker.hidden = !hasReplay
  let picture = section.querySelector("#edit-art")
  const artFile = picture.src.split("#")[0]
  const title = section.querySelector("#edit-title")
  const caption = section.querySelector("#edit-copy")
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
      // Include the end of the aside even when the editor closes it too late.
      const end = text.indexOf("Could you give the people")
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
    showText(wanted, passage(item.reference))
    if (!edited) current.textContent = "Zeg withheld the draft."
    for (const text of [source, previous, current, wanted]) text.lang = item.lang
    if (!edited) current.lang = "en"
  }

  function showStory(id, animate) {
    const story = editStories[id]
    if (!story) {
      // An unknown case must never inherit the previous illustration.
      title.textContent = "Inside the evaluation"
      picture.hidden = caption.hidden = true
      return
    }
    const [start, accent, end] = story.title.split("~")
    const emphasis = document.createElement("em")
    emphasis.textContent = accent
    title.replaceChildren(start, emphasis, end)
    caption.textContent = story.copy
    picture.hidden = caption.hidden = false
    const url = artFile + "#ill-" + story.art
    if (picture.src === url) return
    // WebKit can keep painting the old SVG when only its fragment changes.
    const next = picture.cloneNode(false)
    next.alt = story.alt
    next.src = url
    picture.replaceWith(next)
    picture = next
    if (animate && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      picture.animate([{ opacity: 0.2, scale: "0.95" }, { opacity: 1, scale: "1" }],
        { duration: 280, easing: "ease-out" })
    }
  }

  function selectedExample(index) {
    const item = examples[(index + examples.length) % examples.length]
    if (editor === "0.1.3") return item
    const next = latest[item.row]
    const note = editStories[item.id]?.replay ?? (next.output === item.result ? item.note :
      next.match ? "The latest editor matched the expected wording and layout." :
      next.output ? "The latest editor missed the reference. Compare the wording above." :
      "The draft failed Zeg’s checks. The original transcript stays available.")
    return { ...item, result: next.output, resultWarning: next.notice, matched: next.match, note }
  }

  function choose(index, remember = true, switching = false) {
    const item = selectedExample(index)
    picker.value = String(item.row)
    showStory(item.id, remember)
    renderText(item, switching && expand.getAttribute("aria-expanded") === "true")
    const recorded = "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row="
    const older = section.querySelector("#edit-old-link")
    if (item.previous) older.href = recorded + item.previousRow
    else older.removeAttribute("href")
    const result = section.querySelector("#edit-new-link")
    result.href = editor === "0.1.3" ? recorded + item.resultRow :
      "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/release/test?row=" + item.row
    result.textContent = "Zeg " + editor + " ↗"
    result.setAttribute("aria-label", "Recorded Zeg " + editor + " output")
    for (const button of versionPicker.querySelectorAll("button")) {
      button.setAttribute("aria-pressed", String(button.dataset.editor === editor))
    }
    const notice = section.querySelector("#replay-warning")
    notice.hidden = !item.resultWarning
    notice.textContent = item.resultWarning ? "Zeg warned “" + item.resultWarning + "”" : ""
    const warning = section.querySelector("#prior-warning")
    warning.hidden = !item.previousWarning
    warning.textContent = item.previousWarning ? "Zeg warned “" + item.previousWarning + "”" : ""
    section.querySelector("#edit-lang").textContent = item.language
    section.querySelector("#prior-edit").hidden = !item.previous
    section.querySelector("#wanted-edit").hidden = item.matched
    section.querySelector("#edit-verdict").textContent = item.matched ? "Matched" : item.result ? "Miss" : "Withheld"
    note.textContent = item.note || "The new edit matched the reference. The earlier edit missed it."
    link.textContent = "Case " + item.row + " ↗"
    link.href = "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=" + item.row
    count.textContent = (picker.selectedIndex + 1) + " / " + examples.length
    if (remember && location.protocol !== "file:") {
      const url = new URL(location.href)
      url.searchParams.set("edit", item.row)
      if (editor === "0.1.3") url.searchParams.set("editor", editor)
      else url.searchParams.delete("editor")
      url.hash = "edits"
      rememberComparison(url)
    }
  }

  const findRow = row => examples.findIndex(item => String(item.row) === row)
  for (const button of versionPicker.querySelectorAll("button")) {
    button.addEventListener("click", () => {
      editor = button.dataset.editor
      choose(picker.selectedIndex, true, true)
    })
  }
  picker.addEventListener("change", () => choose(picker.selectedIndex))
  section.querySelector(".earlier").addEventListener("click", () => choose(picker.selectedIndex - 1))
  section.querySelector(".later").addEventListener("click", () => choose(picker.selectedIndex + 1))
  expand.addEventListener("click", () => {
    renderText(selectedExample(picker.selectedIndex), expand.getAttribute("aria-expanded") !== "true")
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

// Paired counts are published with the predictions and the public scorer.
async function installScores() {
  const section = document.getElementById("climb")
  const panels = await fetch(section.dataset.scores)
    .then(response => response.ok ? response.json() : null)
    .catch(() => null)
  if (!panels) return
  const picker = section.querySelector("#panel-picker")
  const scores = section.querySelector(".scores")
  const url = new URL(location.href)
  const format = number => number.toLocaleString("en-US")
  for (const [id, panel] of Object.entries(panels)) picker.add(new Option(panel.name, id))
  const initial = url.searchParams.get("panel")
  if (Object.hasOwn(panels, initial)) picker.value = initial
  let mode = url.searchParams.get("score") === "raw" ? "raw" : "checked"

  function update(remember = true) {
    const panel = panels[picker.value]
    const counts = panel[mode]
    const percent = counts.map(count => 100 * count / panel.n)
    const phase = mode === "raw" ? "before" : "after"
    const paired = counts.length === 2
    const editors = paired ? ["0.1.4", "0.1.5"] : ["0.1.2", "D", "D-R", "0.1.3", "0.1.4", "0.1.5"]
    const last = counts.length - 1
    const gain = counts[last] - counts[0]
    const before = counts[last - 1]
    const now = counts[last]
    const points = (100 * Math.abs(now - before) / panel.n).toFixed(1)
    const trend = before === now ? "the same score as" :
      points + (points === "1.0" ? " percentage point " : " percentage points ") + (now > before ? "above" : "below")
    section.querySelector("#score-gain").textContent = format(gain ? Math.abs(gain) : now)
    section.querySelector("#score-caption").textContent =
      gain === 0 ? "each." : (gain > 0 ? "more" : "fewer") + (Math.abs(gain) === 1 ? " match." : " matches.")
    const comparison = paired ? "" : " The comparison starts at " + format(counts[0]) + " in 0.1.2."
    section.querySelector("#score-summary").textContent =
      "Zeg 0.1.5 matched " + format(now) + " of " + format(panel.n) + " references " + phase +
      " checks, " + trend + " 0.1.4 (" + format(before) + ")." + comparison
    section.querySelector("#score-insight").textContent = panel.insight[mode]
    section.querySelector("#score-metric").textContent = "Reference matches · " + format(panel.n) + " cases"
    section.querySelector("#score-source").href =
      "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/scorecard.json"
    for (const button of section.querySelectorAll("[data-score]")) {
      button.setAttribute("aria-pressed", String(button.dataset.score === mode))
    }

    // D-R branched from D. Only the two latest releases ran the new panels.
    section.querySelector(".plot-legend").hidden = paired
    const point = i => (400 * i / last) + " " + (100 - percent[i])
    const path = paired ? "M" + point(0) : "M" + point(0) + "L" + point(1) + "L" + point(3) + "L" + point(4)
    section.querySelector("#supervised").setAttribute("d", path)
    section.querySelector("#revision").setAttribute("d", "M" + point(last - 1) + "L" + point(last))
    section.querySelector("#area").setAttribute("d", path + "L" + point(last) + "V100H0Z")
    section.querySelector("#trial").setAttribute("d", paired ? "" : "M" + point(1) + "L" + point(2))
    scores.replaceChildren()
    for (const [i, editor] of editors.entries()) {
      const item = document.createElement("li")
      item.style.setProperty("--x", i * 100 / (editors.length - 1) + "%")
      item.style.setProperty("--y", percent[i] + "%")
      item.classList.toggle("branch", i === 2)
      // Near the two paths, place labels outside both lines.
      const other = i === 2 ? (percent[1] + percent[3]) / 2 : percent[i]
      const rise = !paired && percent[4] - percent[3] > 30
      const below = (percent[i] > 83 && !(rise && i === 4)) ||
        (i === 2 && percent[i] > 17) || (i === 3 && rise)
      const anchor = below ? Math.min(other, percent[i]) : Math.max(other, percent[i])
      item.style.setProperty("--label", anchor + "%")
      item.classList.toggle("below", below)
      item.classList.toggle("steep", i === 0 && percent[1] - percent[0] > 45)
      const label = document.createElement("strong")
      label.textContent = percent[i].toFixed(1) + "%"
      const count = document.createElement("span")
      count.textContent = format(counts[i])
      item.append(editor, label, count)
      scores.append(item)
    }
    if (remember && location.protocol !== "file:") {
      const link = new URL(location.href)
      link.searchParams.set("panel", picker.value)
      if (mode === "raw") link.searchParams.set("score", mode)
      else link.searchParams.delete("score")
      link.hash = "climb"
      rememberComparison(link)
    }
  }

  picker.addEventListener("change", () => update())
  for (const button of section.querySelectorAll("[data-score]")) {
    button.addEventListener("click", () => {
      mode = button.dataset.score
      update()
    })
  }
  update(false)
  section.querySelector(".climb-plot").hidden = false
}

// Each interaction selects one recorded comparison. No speech or typed data
// leaves the page. Rotate the same three physical objects with the transcript.
async function installShop() {
  const section = document.getElementById("rotation")
  const cases = await fetch(section.dataset.results)
    .then(response => response.ok ? response.json() : null)
    .catch(() => null)
  if (!cases || cases.length !== 15) return
  const shop = section.querySelector(".shop")
  const samples = section.querySelector("#window-text")
  const picker = [...section.querySelectorAll("[data-intent]")]
  const link = section.querySelector(".window-source")
  let turn = 0
  let intent = "middle"

  function line(label, text, state = "", notice = "") {
    const heading = document.createElement("p")
    heading.className = "label"
    heading.textContent = label
    const content = document.createElement("p")
    content.textContent = text
    if (state) {
      const badge = document.createElement("span")
      badge.textContent = state
      badge.classList.toggle("matched", state === "Matched")
      heading.append(badge)
    }
    if (notice) {
      const note = document.createElement("small")
      note.textContent = "Zeg warned “" + notice + "”"
      content.append(note)
    }
    samples.append(heading, content)
    return content
  }

  function render() {
    const row = cases.find(sample => sample.intent === intent && sample.turn === turn)
    for (const button of picker) button.setAttribute("aria-pressed", String(button.dataset.intent === intent))
    samples.replaceChildren()
    const transcript = line("Transcript", row.source)
    const [before, after] = row.source.split(row.cue)
    const cue = document.createElement("mark")
    cue.textContent = row.cue
    transcript.replaceChildren(before, cue, after)
    for (const [label, result] of [["Zeg 0.1.4", row.previous], ["Zeg 0.1.5", row.current]]) {
      line(label, result.output || "Zeg kept the original transcript.",
        !result.output ? "Withheld" : result.match ? "Matched" : "Miss", result.notice)
    }
    if (!row.current.match) line("Expected", row.target)
    link.href = "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/rotations/test?row=" + row.row
    link.textContent = "Shuffle test · Case " + row.row + " ↗"
  }

  section.querySelector(".shuffle").addEventListener("click", () => {
    const previous = new Map([...shop.children].map(svg => [svg, svg.getBoundingClientRect().left]))
    shop.append(shop.firstElementChild)
    turn = (turn + 1) % 3
    render()
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return
    for (const svg of shop.children) {
      const dx = previous.get(svg) - svg.getBoundingClientRect().left
      svg.animate([
        { transform: "translateX(" + dx + "px)" },
        { transform: "translate(" + dx / 2 + "px, " + (dx < 0 ? "-18%" : "6%") + ")" },
        { transform: "translate(0)" }
      ], { duration: 360, easing: "ease-in-out" })
    }
  })
  for (const button of picker) {
    button.addEventListener("click", () => {
      intent = button.dataset.intent
      render()
    })
  }
  render()
  section.querySelector(".shuffle").hidden = false
  section.querySelector(".window-intents").hidden = false
}

// Loading the chart or a long example can move a linked section after the
// browser has already scrolled to it. Never move a reader who took over.
const comparisons = Promise.allSettled([installExamples(), installScores(), installShop(), document.fonts.ready])
const entrySection = document.getElementById(location.hash.slice(1))
if (entrySection && ["rotation", "climb", "extra-training", "speed", "install", "faq"].includes(entrySection.id)
    && performance.getEntriesByType("navigation")[0]?.type === "navigate") {
  const pending = new AbortController()
  for (const event of ["pointerdown", "keydown", "wheel", "touchstart", "hashchange"]) {
    window.addEventListener(event, () => pending.abort(), { passive: true, signal: pending.signal })
  }
  comparisons.then(() => {
    if (pending.signal.aborted) return
    pending.abort()
    entrySection.scrollIntoView({ behavior: "instant" })
  })
}
