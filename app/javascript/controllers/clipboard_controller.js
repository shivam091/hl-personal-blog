import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static values = { text: String };

  async copy() {
    try {
      await navigator.clipboard.writeText(this.textValue);
      this.flash("Copied", true);
    } catch {
      this.flash("Couldn't copy", false);
    }
  }

  /*
    The tooltip alone is gone once the pointer moves off, so the icon
    confirms it too.
  */
  flash(message, copied) {
    this.label ??= this.element.getAttribute("aria-label");
    this.element.setAttribute("aria-label", message);
    this.element.toggleAttribute("data-copied", copied);
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.reset(), 1500);
  }

  reset() {
    this.element.removeAttribute("data-copied");
    if (this.label) this.element.setAttribute("aria-label", this.label);
  }

  // Turbo caches the page as it is, and "Copied" would come back with it.
  disconnect() {
    clearTimeout(this.timer);
    this.reset();
  }
}
