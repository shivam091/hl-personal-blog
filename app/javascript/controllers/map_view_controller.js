import { Controller } from "@hotwired/stimulus";

/*
  Remembered, so the view picked on one report is the one every map opens
  on next time.
*/
export default class extends Controller {
  static targets = [ "flat", "globe", "toggle", "in", "out", "globeControls", "spin" ];
  static storageKey = "map-view";

  connect() {
    // Each view zooms on its own, so the buttons show the reach of the one shown.
    this.limits = { flat: { canIn: true, canOut: false }, globe: { canIn: true, canOut: false } };
    this.choose(this.saved === "flat" ? "flat" : "globe");
    // The globe may have connected first and announced to no one.
    const globe = this.globe;
    if (globe) this.spun({ detail: { on: globe.auto } });
  }

  show(event) {
    const view = event.currentTarget.dataset.view;
    this.choose(view);
    try {
      localStorage.setItem(this.constructor.storageKey, view);
    } catch {
      // Private browsing can refuse storage; the choice then lasts the page.
    }
  }

  choose(view) {
    this.view = view;
    this.flatTarget.hidden = view !== "flat";
    this.globeTarget.hidden = view !== "globe";
    this.toggleTargets.forEach((button) => button.setAttribute("aria-pressed", button.dataset.view === view));
    if (this.hasGlobeControlsTarget) this.globeControlsTarget.hidden = view !== "globe";
    this.limit();
  }

  /*
    The buttons live in the toolbar, outside either view's controller, so
    their presses are passed on to the one shown.
  */
  in() {
    this.zoomer?.in();
  }

  out() {
    this.zoomer?.out();
  }

  spin() {
    this.globe?.toggle();
  }

  reset() {
    this.globe?.reset();
  }

  // A press that only turned or panned carries no limits, and leaves the buttons as they are.
  zoomed({ target, detail }) {
    if (detail?.canIn === undefined) return;

    this.limits[this.globeTarget.contains(target) ? "globe" : "flat"] = detail;
    this.limit();
  }

  spun({ detail }) {
    if (!this.hasSpinTarget) return;

    this.spinTarget.setAttribute("aria-label", detail.on ? "Stop turning" : "Turn the globe");
    this.spinTarget.querySelectorAll("[data-spin-icon]").forEach((icon) => icon.classList.toggle("hidden", (icon.dataset.spinIcon === "on") !== detail.on));
  }

  limit() {
    const { canIn, canOut } = this.limits[this.view];
    if (this.hasInTarget) this.inTarget.disabled = !canIn;
    if (this.hasOutTarget) this.outTarget.disabled = !canOut;
  }

  get zoomer() {
    if (this.view === "globe") return this.globe;

    const element = this.flatTarget.querySelector("[data-controller~='map-zoom']");
    return element && this.application.getControllerForElementAndIdentifier(element, "map-zoom");
  }

  get globe() {
    const element = this.globeTarget.querySelector("[data-controller~='globe']");
    return element && this.application.getControllerForElementAndIdentifier(element, "globe");
  }

  get saved() {
    try {
      return localStorage.getItem(this.constructor.storageKey);
    } catch {
      return null;
    }
  }
}
