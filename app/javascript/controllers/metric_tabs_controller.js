import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = [ "tab", "panel", "picker" ];
  static values = { param: { type: String, default: "trend" } };

  select(event) {
    this.show(this.tabTargets.indexOf(event.currentTarget));
  }

  pick(event) {
    this.show(this.tabTargets.findIndex((tab) => tab.dataset.field === event.currentTarget.value));
  }

  /*
    Arrows move between tabs as in any tab list, so the keyboard needs one
    stop for the row rather than one per tab.
  */
  key(event) {
    // Up and Down only where the tabs are stacked, as elsewhere they scroll the page.
    const stacked = event.currentTarget.getAttribute("aria-orientation") === "vertical";
    const steps = stacked ? { ArrowDown: 1, ArrowUp: -1 } : { ArrowRight: 1, ArrowLeft: -1 };
    const current = this.tabTargets.findIndex((tab) => tab.getAttribute("aria-selected") === "true");
    const last = this.tabTargets.length - 1;
    let index;
    if (event.key === "Home") index = 0;
    else if (event.key === "End") index = last;
    else if (event.key in steps) index = (current + steps[event.key] + this.tabTargets.length) % this.tabTargets.length;
    else return;

    event.preventDefault();
    this.show(index);
    this.tabTargets[index].focus();
  }

  show(index) {
    this.tabTargets.forEach((tab, i) => {
      tab.setAttribute("aria-selected", String(i === index));
      tab.tabIndex = i === index ? 0 : -1;
    });
    this.panelTargets.forEach((panel, i) => { panel.hidden = i !== index; });
    if (this.hasPickerTarget) this.pickerTarget.value = this.tabTargets[index].dataset.field;

    if (!this.paramValue) return;

    const url = new URL(window.location.href);
    if (index === 0) url.searchParams.delete(this.paramValue);
    else url.searchParams.set(this.paramValue, this.tabTargets[index].dataset.field);
    window.history.replaceState(window.history.state, "", url);
  }
}
