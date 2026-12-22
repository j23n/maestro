// The language switch, the text a visitor can tap, the exercise, and what the waitlist says after a sign-up.

const root = document.documentElement;
const params = new URLSearchParams(location.search);
const all = (selector, inside = document) => [...inside.querySelectorAll(selector)];
const one = (selector, inside = document) => inside.querySelector(selector);
const press = (buttons, pressed) => {
  for (const b of buttons) b.setAttribute("aria-pressed", b === pressed);
};

// Cards the visitor has added, by language, kind and front. They last until the page is closed.
const added = new Set();

function element(tag, className, text) {
  const e = document.createElement(tag);
  e.className = className;
  e.textContent = text;
  return e;
}

function cardRow(kind, front, language) {
  const key = [language, kind, front].join("|");
  const row = element("div", "card", "");
  const label = document.createElement("div");
  const frontLine = element("p", "card-front target", front);
  frontLine.lang = language;
  label.append(element("p", "card-kind", kind), frontLine);
  const button = document.createElement("button");
  button.type = "button";
  const show = () => {
    button.textContent = added.has(key) ? "Added" : "Remember";
    button.setAttribute("aria-pressed", added.has(key));
  };
  button.addEventListener("click", () => {
    if (!added.delete(key)) added.add(key);
    show();
  });
  show();
  row.append(label, button);
  return row;
}

function showHelp(word) {
  const passage = word.closest(".passage");
  const { meaning, form, note, card, front } = word.dataset;
  press(all("button", passage), word);
  const head = one(".help-word");
  head.textContent = word.textContent;
  head.lang = passage.lang;
  one(".help-meaning").textContent = meaning;
  one(".help-form").textContent = form;
  one(".help-note p").textContent = note ?? "";
  one(".help-note").hidden = !note;
  const rows = [];
  if (card) rows.push(cardRow("Word", front, passage.lang));
  if (card === "verb") rows.push(cardRow("Verb form", word.textContent, passage.lang));
  one(".help-cards").replaceChildren(...rows);
}

function showPassage(passage) {
  for (const p of all(".passage")) p.hidden = p !== passage;
  const buttons = all(`.levels[data-for="${passage.lang}"] button`);
  press(buttons, buttons.find((b) => b.dataset.passage === passage.id));
  showHelp(one("[aria-pressed=true]", passage) ?? one("button", passage));
}

function showLanguage(language) {
  root.dataset.language = language;
  press(all("[data-pick]"), one(`[data-pick="${language}"]`));
  showPassage(one(`.passage[lang="${language}"][data-first]`));
}

for (const button of all("[data-pick]")) {
  button.addEventListener("click", () => {
    showLanguage(button.dataset.pick);
    // Keeps the language in the address, so a link to the German page can be shared.
    const url = new URL(location.href);
    if (button.dataset.pick === "it") url.searchParams.delete("language");
    else url.searchParams.set("language", button.dataset.pick);
    history.replaceState(null, "", url);
  });
}
for (const button of all(".levels button")) {
  button.addEventListener("click", () => showPassage(document.getElementById(button.dataset.passage)));
}
for (const word of all(".passage button")) {
  word.addEventListener("click", () => showHelp(word));
}

for (const drill of all(".drill")) {
  const gap = one(".gap", drill);
  const options = all(".options button", drill);
  for (const option of options) {
    option.addEventListener("click", () => {
      const right = option.textContent === gap.dataset.answer;
      press(options, option);
      for (const o of options) o.classList.toggle("right", right && o === option);
      gap.textContent = right ? option.textContent : "";
      one(".hint", drill).textContent = option.dataset.hint;
      one(".feedback img", drill).src = right ? "faces/maestro-happy.svg" : "faces/maestro-doubtful.svg";
    });
  }
}

// Keila sends the visitor back here after a sign-up (site/README.md).
const said = {
  confirm: "Please check your inbox and confirm your address.",
  joined: "You're on the waitlist. We'll email you when Maestro is released.",
}[params.get("waitlist")];
if (said && one(".waitlist")) {
  one(".waitlist-text").textContent = said;
  one(".waitlist form").hidden = true;
}

showLanguage(params.get("language") === "de" ? "de" : "it");
