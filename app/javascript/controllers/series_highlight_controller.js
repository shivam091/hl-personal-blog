import { Controller } from "@hotwired/stimulus";

export default class extends Controller {
  static targets = [ "toggle" ];

  connect() {
    /*
      A morph, or a page restored from Turbo's cache, can leave the buttons
      and the fading at odds with the picks, whose numbers may by then stand
      for other series.
    */
    this.reset = () => {
      this.selected = new Set();
      this.hovered = null;
      this.apply();
    };
    this.reset();
    document.addEventListener("turbo:morph", this.reset);
  }

  disconnect() {
    document.removeEventListener("turbo:morph", this.reset);
  }

  toggle(event) {
    /*
      A ranking row passes its own, since marked as a series it would fade
      twice over with what it holds.
    */
    const series = String(event.params.series ?? event.currentTarget.dataset.series);
    if (!this.selected.delete(series)) this.selected.add(series);
    this.apply();
  }

  preview(event) {
    this.hovered = event.currentTarget.dataset.series;
    this.apply();
  }

  // The readout's rows are drawn fresh each time, so they're faded here too.
  near(event) {
    this.hovered = event.detail.series == null ? null : String(event.detail.series);
    this.apply();
  }

  restore() {
    this.hovered = null;
    this.apply();
  }

  apply() {
    const picked = this.hovered == null ? this.selected : new Set([ ...this.selected, this.hovered ]);
    this.element.querySelectorAll("[data-series]").forEach((element) => {
      // So a legend pick never hides the day's other figures; only pointing at a line does.
      const reading = element.closest("[data-chart-tooltip-target='tooltip']") ? new Set(this.hovered == null ? [] : [ this.hovered ]) : picked;
      const on = reading.has(element.dataset.series);
      element.style.opacity = reading.size === 0 || on ? "" : "0.25";
      if (element.dataset.seriesLine != null) element.style.strokeWidth = on ? "3" : "";
      if (element.dataset.seriesArc != null) element.style.strokeWidth = on && reading.size > 0 ? "20" : "";
    });
    this.toggleTargets.forEach((toggle) => {
      toggle.setAttribute("aria-pressed", String(this.selected.has(toggle.dataset.series)));
    });
  }
}
