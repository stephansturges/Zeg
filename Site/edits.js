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
    copy: "Only the second booking changes. Kit still gets to play with mud."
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
    copy: "Three meeting points, one bat walk. Keep the middle one."
  },
  "fresh / challenge.en.choice.002.1": {
    art: "bandstand", alt: "Bats above a lit bandstand with a copper roof and cream railings",
    title: "Same bats.\nNew ~spot.~",
    copy: "The last place wins this time. The torch still needs a red filter."
  },
  "fresh / challenge.fr.sounds.028.0": {
    art: "verse", alt: "A little orange worm crawling across a French poem beside a fountain pen",
    title: "A worm\nin ~verse.~",
    copy: "In French, “ver” is a worm. A poem usually calls for “vers”."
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
    copy: "One sentence in a story about a noisy pump needs parentheses."
  },
  "fresh / challenge.en.choice.033.0": {
    art: "glaze", alt: "Glaze tiles in ivory, amber and olive. The olive tile is the intended choice.",
    title: "Olive won.\n~Ivory?~",
    copy: "The speaker chose the last glaze. Zeg went with the first. Oops."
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
    copy: "The conductor has a new date. Bring the score along on Saturday."
  },
  "fresh / challenge.lt.repair.008.0": {
    art: "mittens", alt: "Two orange knitted mittens with snowflakes joined by a long string",
    title: "Saturday\non ~ice.~",
    copy: "The rink can wait two more days. The spare gloves are still essential."
  },
  "fresh / challenge.mt.repair.008.0": {
    art: "tote", alt: "Loaves peeking out of a cream canvas bag with Rita’s name in orange",
    title: "Rita’s\n~on a roll.~",
    copy: "Rita gets the loaf. Could you bring the cloth bags?"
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

// These 35 scored cases are a local copy of metrics/examples.json from
// MirilAI/Zeg-Smart-Mode-Eval. See Documentation/SMART_MODE.md for the revision.
async function installExamples() {
  const section = document.getElementById("edits")
  // Keep the static example if the local sample file is unavailable.
  const examples = await fetch(section.dataset.examples)
    .then(response => response.ok ? response.json() : null)
    .catch(() => null)
  if (!examples?.length) return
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

  function choose(index, remember = true) {
    const item = examples[(index + examples.length) % examples.length]
    picker.value = String(item.row)
    showStory(item.id, remember)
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

// Match counts in editor order. See metrics/panels.csv and metrics/choices.csv
// at the same dataset revision as the gallery. C has no comparable run here.
function installScores() {
  const editors = ["0.1.2", "D", "D-R", "0.1.3", "0.1.4"]
  const panels = {
    challenge: {
      name: "Mixed edits", n: 4896, checked: [1905, 3186, 3228, 3555, 3599], raw: [2037, 3396, 3441, 3855, 3855],
      insight: "Still a menace at multiple choice. In 816 tests with three options, Zeg silently kept a discarded choice 115 times, up from 31."
    },
    choices: {
      name: "Three-way choices", n: 816, checked: [18, 110, 115, 400, 400], raw: [37, 164, 164, 522, 522],
      insight: "“Keep the last one” is a trap. On 265 such requests, the new editor quietly kept a discarded choice 94 times."
    },
    position: {
      name: "Quantity edits", n: 384, checked: [166, 186, 187, 186, 369], raw: [275, 282, 369, 369, 369],
      insight: "Same model, same 369 good drafts. The old check rejected 183 of them. The new check let all 369 through and caught the two wrong answers that used to slip by."
    },
    long: {
      name: "Long answers", n: 64, checked: [0, 41, 43, 36, 36], raw: [0, 43, 45, 37, 37],
      insight: "D-R won this round. It beat the released editor by seven matches after checks. With just 64 cases, each one counts."
    },
    ordinary: {
      name: "Everyday messages", n: 400, checked: [378, 391, 391, 390, 390], raw: [378, 391, 391, 390, 390],
      insight: "Some of these short messages were already right. Leaving them alone is part of the test. D and D-R both edged out the new release by one."
    },
    control: {
      name: "Targeted edits", n: 800, checked: [222, 242, 258, 371, 371], raw: [222, 242, 258, 371, 371],
      insight: "One person changes their order. Can the editor keep everyone else’s order straight? These cases change who, what or which part to keep."
    },
    first: {
      name: "Hard cases", n: 324, checked: [38, 58, 54, 68, 68], raw: [41, 66, 64, 76, 76],
      insight: "On this tougher set, even the best version matched barely one answer in five after checks. Plenty of hill left."
    }
  }
  const section = document.getElementById("climb")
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
    const quantities = picker.value === "position"
    const rawQuantities = quantities && mode === "raw"
    const baseline = quantities ? 3 : 0
    const gain = rawQuantities ? counts[4] : counts[4] - counts[baseline]
    section.querySelector("#score-gain").textContent = format(gain)
    section.querySelector("#score-caption").textContent =
      rawQuantities ? "correct drafts." : quantities ? "edits rescued." : "more edits right."
    section.querySelector("#score-summary").textContent = rawQuantities
      ? "The model matched 369 of 384 quantity corrections in both 0.1.3 and 0.1.4."
      : "Across " + format(panel.n) + " " + panel.name.toLowerCase() +
        ", Zeg 0.1.4 matched " + format(counts[4]) + " " + phase +
        " checks, up from " + format(counts[baseline]) + " in " + editors[baseline] + "."
    section.querySelector("#score-insight").textContent =
      mode === "raw" && picker.value === "position"
        ? "Switch to After checks to see how many correct drafts Zeg would return. The app used to block good corrections when an earlier number disappeared."
        : panel.insight
    section.querySelector("#score-metric").textContent = "Reference matches · " + format(panel.n) + " cases"
    section.querySelector("#score-source").href =
      "https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/0fc3fb12b9efc301b6168337d28048c7710e9db7/metrics/" +
      (picker.value === "choices" ? "choices.csv" : "panels.csv")
    for (const button of section.querySelectorAll("[data-score]")) {
      button.setAttribute("aria-pressed", String(button.dataset.score === mode))
    }

    // The released editor and the reinforcement experiment both started at D.
    const point = i => (i * 100) + " " + (100 - percent[i])
    const path = "M" + point(0) + "L" + point(1) + "L" + point(3)
    section.querySelector("#supervised").setAttribute("d", path)
    section.querySelector("#revision").setAttribute("d", "M" + point(3) + "L" + point(4))
    section.querySelector("#area").setAttribute("d", path + "L" + point(4) + "V100H0Z")
    section.querySelector("#trial").setAttribute("d", "M" + point(1) + "L" + point(2))
    scores.replaceChildren()
    for (const [i, editor] of editors.entries()) {
      const item = document.createElement("li")
      item.style.setProperty("--x", i * 100 / (editors.length - 1) + "%")
      item.style.setProperty("--y", percent[i] + "%")
      item.classList.toggle("branch", i === 2)
      // Near the two paths, place labels outside both lines.
      const other = i === 2 ? (percent[1] + percent[3]) / 2 : percent[i]
      const rise = percent[4] - percent[3] > 30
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
      history.replaceState(history.state, "", link)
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

installScores()
