import { Controller } from "@hotwired/stimulus";

// Brings the picked item of a row that scrolls sideways into view, as a
// phone may start it scrolled past. Nothing moves where the row fits.
export default class extends Controller {
  connect() {
    const current = this.element.querySelector("[aria-current]");
    if (!current || this.element.scrollWidth <= this.element.clientWidth) return;

    const row = this.element.getBoundingClientRect();
    const item = current.getBoundingClientRect();
    if (item.left < row.left || item.right > row.right) {
      this.element.scrollLeft += item.right - row.right;
    }
  }
}
