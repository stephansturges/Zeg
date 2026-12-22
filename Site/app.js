// Scripted examples only. This page never requests microphone access.
const demo = document.querySelector(".hero-art")
const key = demo.querySelector(".key")
const closeBubble = demo.querySelector(".dismiss")
const bubble = demo.querySelector(".bubble")
const words = demo.querySelector(".words")
const spokenExample = demo.querySelector("#demo-example")
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)")
const dictations = [
  ["en", "1. Charge the moon buggy", "2. Pack two spacesuits", "3. Call Mum when we land"],
  ["fr", "On tourne sous la pluie demain.", "S’il fait beau, on louera", "un nuage."],
  ["en", "Hi Jo,", "Can we borrow your fog machine?", "The choir has plans."],
  ["de", "Bring bitte das Theremin mit.", "Die Band klingt noch nicht", "genug nach Weltall."],
  ["en", "Please cancel the meeting about", "having fewer meetings.", "I think we’ve cracked it."],
  ["nl", "De robot kan nu koffiezetten.", "Hoe leren we hem ook", "de afwas te doen?"],
  ["en", "Meet me on the roof at midnight.", "Bring the telescope. Saturn’s", "showing off again."],
  ["es", "Primer concierto en la Luna.", "Hay sitio para todos, pero", "falta un poco de ambiente."],
  ["en", "I’ve attached the final draft", "(the one called final_final_v7).", "See you in the morning."],
  ["it", "Ho preso i biglietti per Venezia.", "Tu porta gli stivali, io porto", "la gondola."],
  ["en", "Dear neighbours,", "Has anyone seen a small green", "parrot who answers to Alan?"],
  ["pt", "O polvo aprendeu a tocar bateria.", "Agora só precisamos de mais", "seis baquetas."],
  ["en", "Packing list for the North Pole", "1. Very warm socks", "2. A compass (just in case)"],
  ["sv", "Vi ses på bryggan vid midnatt.", "Jag tar med kaffet. Du tar", "med norrskenet."],
  ["en", "The tests all passed on Friday.", "On Monday we discovered", "they weren’t running."],
  ["pl", "Jutro otwieramy kino dla psów.", "Pierwszy seans zaczyna się", "zaraz po spacerze."]
]
// Vary the opening example, then let the visitor set the pace with Fn.
const openers = dictations.filter(([lang]) => lang === "en")
let exampleIndex = dictations.indexOf(openers[Math.floor(Math.random() * openers.length)])
let playback

function stopDemo() {
  clearTimeout(playback)
  demo.classList.remove("speaking")
}

function playDemo() {
  stopDemo()
  const [language, ...lines] = dictations[exampleIndex]
  exampleIndex = (exampleIndex + 1) % dictations.length
  bubble.classList.remove("is-gone")
  closeBubble.hidden = false
  spokenExample.lang = words.lang = language
  spokenExample.textContent = lines.join("\n")
  words.replaceChildren()
  // Lay out all three lines before the first fade so each word stays put.
  let delay = 0
  for (const line of lines) {
    const row = document.createElement("div")
    words.append(row)
    if (reducedMotion.matches) {
      row.textContent = line
      continue
    }
    for (const word of line.split(" ")) {
      const span = document.createElement("span")
      span.textContent = word + " "
      span.className = "arrival"
      span.style.animationDelay = delay + "ms"
      row.append(span)
      delay += /[.!?,]$/.test(word) ? 300 : 160
    }
  }
  if (delay) {
    demo.classList.add("speaking")
    playback = setTimeout(stopDemo, delay + 220)
  }
}

key.disabled = false
key.addEventListener("click", playDemo)
closeBubble.addEventListener("click", () => {
  stopDemo()
  bubble.classList.add("is-gone")
  spokenExample.textContent = ""
  key.focus({ preventScroll: true })
  closeBubble.hidden = true
})
playDemo()

const dialog = document.querySelector("dialog")
const video = dialog.querySelector("video")
if (dialog.showModal) {
  document.querySelector(".demo-link").addEventListener("click", event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    event.preventDefault()
    dialog.showModal()
    video.currentTime = 0
    video.play().catch(() => { /* Playback is also available via native controls. */ })
  })
  dialog.querySelector(".close").addEventListener("click", () => dialog.close())
  dialog.addEventListener("click", event => {
    if (event.target === dialog) {
      const box = dialog.getBoundingClientRect()
      if (event.clientX < box.left || event.clientX > box.right ||
          event.clientY < box.top || event.clientY > box.bottom) dialog.close()
    }
  })
  dialog.addEventListener("close", () => video.pause())
}

function buttonGroup(name, select) {
  const group = document.querySelector(name)
  const buttons = group.querySelectorAll("button")
  for (const button of buttons) {
    button.addEventListener("click", () => {
      for (const item of buttons) item.setAttribute("aria-pressed", String(item === button))
      select(button)
    })
  }
  group.hidden = false
}

buttonGroup(".screens-control", button => {
  for (const screen of document.querySelectorAll(".screens img")) {
    screen.hidden = screen.id !== button.getAttribute("aria-controls")
  }
})

// Sample transcripts and the corresponding on-device outputs from Zeg 0.1.3.
const raw = document.querySelector("#raw")
const quick = document.querySelector("#quick")
const edited = document.querySelector("#edited")
const examples = {
  list: [raw.textContent, quick.textContent, edited.textContent],
  aside: [
    "The old pool, in parentheses, the one near the train station, close parentheses, will reopen next week.",
    "The old pool, in parentheses, the one near the train station, will reopen next week.",
    "The old pool (the one near the train station) will reopen next week."
  ],
  email: [
    "Email. Hi Chris, can we move the meeting to Thursday morning? Thanks, Alex.",
    "Hi Chris, can we move the meeting to Thursday morning? Thanks, Alex.",
    "Hi Chris,\n\nCan we move the meeting to Thursday morning?\n\nThanks, Alex."
  ],
  french: [
    "Bonjour Léa, on se retrouve jeudi, pardon, vendredi à la gare.",
    "Bonjour Léa, on se retrouve jeudi, pardon, vendredi à la gare.",
    "Bonjour Léa,\n\nOn se retrouve vendredi à la gare."
  ],
  filler: [
    "Uhm, I think we should, er, ah, you know, switch back to Friday.",
    "I think we should switch back to Friday.",
    "I think we should switch back to Friday."
  ]
}
buttonGroup(".examples-control", button => {
  const name = button.dataset.example
  const lines = examples[name]
  for (const [i, field] of [raw, quick, edited].entries()) {
    field.lang = name === "french" ? "fr" : "en"
    field.textContent = lines[i]
    if (!reducedMotion.matches) field.animate([{ opacity: .25 }, { opacity: 1 }], 260)
  }
})

// Both results were captured on the Mac from the two spoken segments.
// The sample never starts recording or writes to the clipboard on its own.
function installContinuation() {
  const section = document.getElementById("continue")
  const text = section.querySelector("#note-example")
  const extend = section.querySelector("#extend")
  const copy = section.querySelector("#note-copy")
  const hint = section.querySelector("#note-action")
  const initialHint = hint.textContent
  const number = section.querySelector("#box-count")
  let complete = false
  let generation = 0

  extend.addEventListener("click", () => {
    complete = !complete
    generation++
    section.classList.toggle("updated", complete)
    const value = complete ? "43" : "26"
    number.textContent = value
    const amount = document.createElement("mark")
    amount.textContent = value
    text.replaceChildren("The shipment is ready. Maya has ", amount, " boxes to pack. Leo has 18 boxes to pack.")
    if (complete) {
      const ending = document.createElement("span")
      ending.textContent = " The truck leaves on Thursday."
      text.append(ending)
    }
    section.querySelector("#part").textContent = complete ? "Full note · 2/2" : "First stop · 1/2"
    extend.querySelector("span").textContent = complete ? "Replay from start" : "Continue dictation"
    copy.querySelector("span").textContent = "Copy"
    hint.textContent = complete
      ? "Maya gets 43. Leo keeps 18. An earlier sentence changed, so Zeg offered the full note through Copy."
      : initialHint
  })

  copy.addEventListener("click", async () => {
    const current = generation
    try {
      await navigator.clipboard.writeText(text.textContent)
      if (current !== generation) return
      copy.querySelector("span").textContent = "Copied"
      hint.textContent = "Copied the example to your clipboard."
    } catch {
      if (current !== generation) return
      const range = document.createRange()
      range.selectNodeContents(text)
      const selection = window.getSelection()
      selection.removeAllRanges()
      selection.addRange(range)
      hint.textContent = "The example is selected. Use your device’s Copy command."
    }
  })
  section.querySelector(".sample-actions").hidden = false
}

installContinuation()
