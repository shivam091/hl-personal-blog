import { Controller } from "@hotwired/stimulus";

/*
  A phone may start a row that scrolls sideways past the picked item, which
  would leave it out of sight.
*/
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
