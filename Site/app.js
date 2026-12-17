// The page only plays a scripted example. It never requests microphone access.
const demo = document.querySelector(".hero-art")
const key = demo.querySelector(".key")
const closeBubble = demo.querySelector(".dismiss")
const bubble = demo.querySelector(".bubble")
const words = demo.querySelector(".words")
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)")
const lines = [
  "Let’s meet by the old apple tree on",
  "Saturday morning. I’ll bring the coffee",
  "and a picnic blanket."
]
let playback

function stopDemo() {
  clearTimeout(playback)
  demo.classList.remove("speaking")
}

function playDemo() {
  stopDemo()
  bubble.classList.remove("is-gone")
  closeBubble.hidden = false
  words.replaceChildren()
  const queue = []
  for (const line of lines) {
    const row = document.createElement("div")
    words.append(row)
    for (const word of line.split(" ")) {
      queue.push({ row, word })
    }
  }
  if (reducedMotion.matches) {
    for (const { row, word } of queue) row.append(word + " ")
    return
  }
  demo.classList.add("speaking")
  function next() {
    if (!queue.length) return stopDemo()
    const { row, word } = queue.shift()
    const span = document.createElement("span")
    span.textContent = word + " "
    span.className = "arrival"
    row.append(span)
    playback = setTimeout(next, word.endsWith(".") ? 345 : 168)
  }
  next()
}

key.disabled = false
key.addEventListener("click", playDemo)
closeBubble.addEventListener("click", () => {
  stopDemo()
  bubble.classList.add("is-gone")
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

// Medians rounded to the nearest millisecond. See Documentation/PERFORMANCE.md.
const times = { multi: [320, 177], compact: [278, 158] }
const metrics = document.querySelectorAll(".metric")
function showTimes(model) {
  metrics.forEach((metric, i) => {
    const ms = times[model][i]
    metric.querySelector("strong span").textContent = ms
    metric.style.setProperty("--elapsed", (ms / 400 * 100) + "%")
  })
}
showTimes("multi")
buttonGroup(".speed-control", button => {
  showTimes(button.dataset.bench)
  document.querySelector("#bench-name").textContent = button.textContent
})

const raw = document.querySelector("#raw")
const edited = document.querySelector("#edited")
const french = "Bonjour, je voudrais déplacer notre réunion à jeudi matin. Merci."
const examples = {
  french: [french, french],
  filler: [raw.innerHTML, edited.textContent],
  list: [
    "<mark>List,</mark> buy fresh apples, make a phone call, pick up the dry cleaning, and book the train tickets.",
    "- Buy fresh apples\n- Make a phone call\n- Pick up the dry cleaning\n- Book the train tickets"
  ],
  email: [
    "<mark>Email.</mark> Hi Chris, can we move the meeting to Thursday morning? Thanks, Alex.",
    "Hi Chris,\n\nCan we move the meeting to Thursday morning?\n\nThanks,\nAlex"
  ]
}
buttonGroup(".examples-control", button => {
  const [before, after] = examples[button.dataset.example]
  const keepFrench = button.dataset.example === "french"
  document.querySelector("#output-label").textContent = keepFrench ? "Zeg keeps your wording" : "Zeg types"
  raw.lang = edited.lang = keepFrench ? "fr" : "en"
  raw.innerHTML = before
  edited.textContent = after
  if (!reducedMotion.matches) edited.animate([{ opacity: .25 }, { opacity: 1 }], 260)
})
