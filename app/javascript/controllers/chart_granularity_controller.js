import { Controller } from "@hotwired/stimulus";
import { Turbo } from "@hotwired/turbo-rails";
import { choices, parse, redraw, settle } from "controllers/in_place";

export default class extends Controller {
  static values = { param: { type: String, default: "by" } };

  disconnect() {
    this.pending?.forEach(clearTimeout);
  }

  change() {
    if (this.swap()) return;

    const url = new URL(window.location.href);
    if (this.element.value) url.searchParams.set(this.paramValue, this.element.value);
    else url.searchParams.delete(this.paramValue);
    Turbo.visit(url.toString(), { action: "replace", refresh: { method: "morph", scroll: "preserve" } });
  }

  swap() {
    const { value } = this.element;
    const parts = choices(this.paramValue);
    if (!parts.length || parts.some(({ html }) => html[value] == null)) return false;

    this.pending?.forEach(clearTimeout);
    this.pending = parts.map(({ region, html }) => redraw(this.application, region, parse(html[value])));
    document.querySelectorAll(`[data-in-place-title="${this.paramValue}"]`).forEach((title) => { title.textContent = JSON.parse(title.dataset.titles)[value]; });
    // In the markup too, as that's what a later morph compares with.
    [ ...this.element.options ].forEach((option) => option.toggleAttribute("selected", option.value === value));
    settle(this.paramValue, value, parts[0].usual);
    return true;
  }
}
