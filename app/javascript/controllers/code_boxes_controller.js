import { Controller } from "@hotwired/stimulus";

/*
  So a code goes in without reaching for the mouse or the button, and a
  pasted or autofilled code, which arrives whole in one box, still fits.
*/
export default class extends Controller {
  static targets = [ "box" ];
  static values = { pattern: String };

  connect() {
    this.allowedChar = new RegExp(`^${this.patternValue}$`);
    /*
      The one-character limit is for when this script doesn't run; with it,
      a whole code has to fit in a box to be spread out.
    */
    this.boxTargets.forEach((box) => box.removeAttribute("maxlength"));
  }

  input(event) {
    const box = event.target;
    /*
      Only the typed character, so typing into a filled box replaces it
      rather than pushing the old one into the next box.
    */
    const text = event.inputType === "insertText" && event.data ? event.data : box.value;
    box.value = "";
    this.fill(this.boxTargets.indexOf(box), this.allowed(text));
  }

  paste(event) {
    event.preventDefault();
    this.fill(this.boxTargets.indexOf(event.target), this.allowed(event.clipboardData?.getData("text") ?? ""));
  }

  keydown(event) {
    const index = this.boxTargets.indexOf(event.target);
    const previous = this.boxTargets[index - 1];
    const next = this.boxTargets[index + 1];

    if (event.key === "Backspace" && !event.target.value && previous) {
      event.preventDefault();
      previous.value = "";
      previous.focus();
    } else if (event.key === "ArrowLeft" && previous) {
      event.preventDefault();
      previous.focus();
    } else if (event.key === "ArrowRight" && next) {
      event.preventDefault();
      next.focus();
    }
  }

  // So typing over a box replaces what is in it.
  select(event) {
    event.target.select();
  }

  fill(start, chars) {
    const boxes = this.boxTargets;
    // A whole code pasted into a later box was still meant from the start.
    if (chars.length >= boxes.length) start = 0;
    chars.slice(0, boxes.length - start).forEach((char, offset) => { boxes[start + offset].value = char; });

    if (boxes.every((box) => box.value)) return this.submit();
    if (chars.length) boxes[Math.min(start + chars.length, boxes.length - 1)].focus();
  }

  allowed(text) {
    return Array.from(text).filter((char) => this.allowedChar.test(char)).map((char) => char.toLowerCase());
  }

  // Once only, since two last keys typed quickly can both complete the code.
  submit() {
    if (this.submitting) return;
    this.submitting = true;
    this.element.requestSubmit();
  }
}
