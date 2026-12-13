// Shared by the WebKit corpus test and the isolated browser fixture. No real codes or messages.
globalThis.messageCodeCases = (() => {
  const cases = {
    single: {}, leadingZero: { value: "001234" }, letters: { value: "A2B3C4" },
    tel: { type: "tel" }, number: { type: "number" }, shadow: { shadow: true },
    numberWithLetters: { type: "number", value: "A2B3C4", deny: true },
    split: { count: 6 }, four: { count: 4, value: "0001" }, eight: { count: 8, value: "01234567" },
    splitAtomic: { count: 6 }, wrongLength: { count: 4, deny: true },
    removed: { deny: true }, replaced: { deny: true }, readonly: { deny: true }, disabled: { deny: true },
    concealed: { deny: true }, transparent: { deny: true }, clipped: { deny: true },
    offscreen: { deny: true }, covered: { deny: true }, ariaHidden: { deny: true }, inert: { deny: true },
    unrelatedFocus: { deny: true }, otherCodeFocus: { deny: true }, noFocus: { deny: true },
    tooLong: { deny: true }, wrongID: { deny: true }, splitChanged: { count: 6, deny: true },
    splitHidden: { count: 6, deny: true }, splitDisabled: { count: 6, deny: true }
  };
  let boxes, form, ordinary, spare;

  function prepare(name) {
    const spec = cases[name];
    document.body.replaceChildren();
    let root = document.body;
    if (spec.shadow) root = root.appendChild(document.createElement("div")).attachShadow({mode: "open"});
    form = root.appendChild(document.createElement("form"));
    boxes = Array.from({length: spec.count || 1}, () => {
      const box = form.appendChild(document.createElement("input"));
      box.autocomplete = "one-time-code";
      box.type = spec.type || "text";
      box.style.width = "40px";
      if (spec.count) box.maxLength = 1;
      return box;
    });
    ordinary = root.appendChild(document.createElement("button"));
    spare = root.appendChild(document.createElement("input"));
    spare.autocomplete = "one-time-code";
    boxes[0].focus();
    document.dispatchEvent(new Event("focusin"));
  }

  function check(name, fieldID) {
    const spec = cases[name], box = boxes[0], value = spec.value || "135790";
    let inputs = 0, changes = 0, submitted = false, incomplete = false;
    form.addEventListener("submit", event => { event.preventDefault(); submitted = true; });
    for (const b of boxes) {
      b.addEventListener("input", () => {
        inputs++;
        if (name === "splitAtomic" && boxes.map(b => b.value).join("") !== value) incomplete = true;
      });
      b.addEventListener("change", () => changes++);
    }
    switch (name) {
    case "wrongID": fieldID = crypto.randomUUID(); break;
    case "removed": box.remove(); break;
    case "replaced": box.replaceWith(box.cloneNode()); break;
    case "readonly": box.readOnly = true; break;
    case "disabled": box.disabled = true; break;
    case "concealed": box.style.visibility = "hidden"; break;
    case "transparent": form.style.opacity = "0"; break;
    case "clipped": form.style.clipPath = "inset(50%)"; break;
    case "offscreen": form.style.transform = "translateY(200vh)"; break;
    case "covered": {
      const cover = document.body.appendChild(document.createElement("div"));
      cover.style.cssText = "position:fixed; inset:0; background:white; z-index:1";
      break;
    }
    case "ariaHidden": form.setAttribute("aria-hidden", "true"); break;
    case "inert": form.inert = true; break;
    case "unrelatedFocus": ordinary.focus(); break;
    case "otherCodeFocus": spare.focus(); break;
    case "noFocus": box.blur(); break;
    case "tooLong": box.maxLength = 3; break;
    case "splitHidden": boxes[2].style.visibility = "hidden"; break;
    case "splitDisabled": boxes[2].disabled = true; break;
    case "splitChanged": boxes[2].replaceWith(boxes[2].cloneNode()); break;
    }
    const filled = window.__officeForms.code(value, fieldID);
    const joined = boxes.map(b => b.value).join("");
    if (!fieldID || submitted || spare.value || incomplete) return false;
    if (spec.deny) return !filled && !inputs && !changes && !joined;
    if (window.__officeForms.code(value, fieldID)) return false;
    return filled && joined === value && inputs === boxes.length && changes === inputs
      && boxes.every(b => globalThis.__searchSecrets.has(b));
  }
  return { names: Object.keys(cases), prepare, check };
})();
