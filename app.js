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

// Sample transcripts and the corresponding on-device outputs from Zeg 0.1.2.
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
