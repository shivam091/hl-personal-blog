import { Controller } from "@hotwired/stimulus";

/*
  A morph can change the axes, and so the chart's width and scale, which would
  make the lines it keeps jump, and it removes a line before anything can be
  seen to happen to it. Growing is left to the stylesheet, which is there
  before any controller has loaded.
*/
export default class extends Controller {
  static marks = "polyline[id], polygon[id], [data-line-end][id]";

  connect() {
    this.still = window.matchMedia("(prefers-reduced-motion: reduce)");
    this.leaving = [];
    // Before the morph, which could otherwise turn a copy into a line of the new chart.
    this.remember = (event) => {
      const { newBody, renderMethod, resume } = event.detail;
      const wait = this.prepare(renderMethod === "morph" ? newBody : null);
      if (!wait) return;

      event.preventDefault();
      // Not on the animation's end, which might never come in a hidden tab.
      setTimeout(resume, wait);
    };
    this.moved = () => this.slide();
    document.addEventListener("turbo:before-render", this.remember);
    document.addEventListener("turbo:morph", this.moved);
  }

  disconnect() {
    this.clear();
    document.removeEventListener("turbo:before-render", this.remember);
    document.removeEventListener("turbo:morph", this.moved);
  }

  // Measured in the window, a scroll meanwhile would be taken for a move.
  measure() {
    const frame = this.element.closest("figure").getBoundingClientRect();
    const plot = this.element.getBoundingClientRect();
    const marks = new Map([ ...this.element.querySelectorAll(this.constructor.marks) ].map((mark) => [ mark.id, this.place(mark) ]));
    return { left: plot.left - frame.left, width: plot.width, marks };
  }

  place(mark) {
    const copy = mark.cloneNode(true);
    if (mark.dataset.lineEnd != null) return { copy, left: parseFloat(mark.style.left), top: parseFloat(mark.style.top) };

    // A change of scale stretches a line from its axis, so that's the length to compare.
    const { y, height } = mark.getBBox();
    return { copy, reach: mark.classList.contains("chart-fall") ? y + height : mark.ownerSVGElement.viewBox.baseVal.height - y };
  }

  slide() {
    const { before } = this;
    this.before = null;
    if (!before?.width || this.still.matches) return;

    const after = this.measure();
    if (!after.width) return;

    const shift = before.left - after.left;
    const resized = Math.abs(shift) > 0.5 || Math.abs(before.width - after.width) > 0.5;
    after.marks.forEach((now, id) => {
      const was = before.marks.get(id);
      if (!was || (!resized && was.reach === now.reach && was.top === now.top)) return;

      const mark = document.getElementById(id);
      this.run(mark, now.reach == null ? this.dotFrames(was, now, before, after, shift) : this.lineFrames(mark, was, now, before, after, shift));
    });
    this.leave(before, after, shift);
  }

  // A figure still charted with new values grows anew, and its old line leaving too would show it twice.
  leave(before, after, shift) {
    const charted = new Set([ ...after.marks.values() ].map(({ copy }) => copy.dataset.figure));
    before.marks.forEach((was) => {
      const { copy } = was;
      if (charted.has(copy.dataset.figure)) return;

      const dot = was.reach == null;
      // Or it would be measured as one of the chart's marks, or come back from Turbo's cache.
      [ "id", "data-line-end", "data-series", "data-series-line" ].forEach((name) => copy.removeAttribute(name));
      copy.dataset.turboTemporary = "";
      Object.assign(copy.style, { animationName: "none", pointerEvents: "none" });
      (dot ? this.element : this.element.querySelector("svg")).append(copy);
      this.leaving.push(copy);
      const frames = dot ? this.dotFrames(was, { left: was.left, top: this.base(copy) }, before, after, shift) : this.lineFrames(copy, was, was, before, after, shift, 0);
      // Not on the animation's end, which might never come in a hidden tab.
      setTimeout(() => copy.remove(), this.sendBack(copy, frames));
    });
  }

  // Faded too, since a line lying along its axis has nowhere to go and would only blink out.
  sendBack(mark, frames) {
    const { strokeOpacity } = getComputedStyle(mark);
    const fade = mark instanceof HTMLElement ? { opacity: [ 1, 1, 0 ] } :
      { strokeOpacity: [ strokeOpacity, strokeOpacity, 0 ], fillOpacity: [ 1, 1, 0 ] };
    return this.run(mark, { ...frames, ...fade }, { fill: "forwards" }).effect.getTiming().duration;
  }

  clear() {
    this.leaving.forEach((copy) => copy.remove());
    this.leaving = [];
  }

  /*
    With its last figure taken out the chart itself goes, leaving nowhere to
    put a copy, so the change has to wait until the lines have gone back.
  */
  prepare(next, scope = document) {
    this.clear();
    // One sent back by a change since dropped would stay out of sight.
    this.element.querySelectorAll(this.constructor.marks).forEach((mark) => mark.slide?.cancel());
    this.before = this.measure();
    if (!next || this.still.matches || !this.before.marks.size || !this.goneFrom(next, scope)) return 0;

    const { before } = this;
    let wait = 0;
    before.marks.forEach((was, id) => {
      const mark = document.getElementById(id);
      const frames = was.reach == null ? this.dotFrames(was, { left: was.left, top: this.base(mark) }, before, before, 0) :
        this.lineFrames(mark, was, was, before, before, 0, 0);
      wait = this.sendBack(mark, frames);
    });
    return wait;
  }

  // Missing figures alone don't mean it's gone: a chart with other rows picked has none of them either.
  goneFrom(body, scope) {
    const charts = `[data-controller~="${this.identifier}"]`;
    const figures = new Set([ ...body.querySelectorAll("[data-figure]") ].map((mark) => mark.dataset.figure));
    return body.querySelectorAll(charts).length < scope.querySelectorAll(charts).length &&
      [ ...this.before.marks.values() ].every(({ copy }) => !figures.has(copy.dataset.figure));
  }

  base(dot) {
    return parseFloat(dot.style.getPropertyValue("--chart-base") || "100%");
  }

  dotFrames(was, now, before, after, shift) {
    return {
      left: [ `${shift + (was.left / 100) * before.width}px`, `${(now.left / 100) * after.width}px` ],
      top: [ `${was.top}%`, `${now.top}%` ]
    };
  }

  lineFrames(mark, was, now, before, after, shift, end = 1) {
    const across = (shift / after.width) * mark.ownerSVGElement.viewBox.baseVal.width;
    const up = was.reach && now.reach ? was.reach / now.reach : 1;
    return { "--chart-shift": [ `${across}px`, "0px" ], "--chart-across": [ before.width / after.width, 1 ], "--chart-up": [ up, end ] };
  }

  // Timed apart from the stylesheet, lines sliding and growing together would finish apart.
  run(mark, frames, options = {}) {
    const style = getComputedStyle(mark);
    mark.slide?.cancel();
    mark.slide = mark.animate(frames, { duration: parseFloat(style.animationDuration) * 1000, easing: style.animationTimingFunction, ...options });
    return mark.slide;
  }
}
