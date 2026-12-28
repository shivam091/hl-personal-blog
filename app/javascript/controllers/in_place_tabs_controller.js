import { Controller } from "@hotwired/stimulus";
import { choices, parse, settle } from "controllers/in_place";

export default class extends Controller {
  static targets = [ "tab" ];
  static values = { param: String };

  pick(event) {
    // Opening the link in another tab is the browser's to do.
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

    const tab = event.currentTarget;
    const { choice } = tab.dataset;
    const [ part ] = choices(this.paramValue);
    if (part?.html[choice] == null) return;

    event.preventDefault();
    if (tab.getAttribute("aria-current")) return;

    this.draw(part.region, parse(part.html[choice]));
    this.mark(tab);
    settle(this.paramValue, choice, part.usual);
  }

  // Traded with the tab picked before, as only the server knows how each kind of tab looks when picked.
  mark(tab) {
    const before = this.tabTargets.find((other) => other.getAttribute("aria-current"));
    [ "class", "aria-current" ].forEach((name) => {
      const [ was, now ] = [ before.getAttribute(name), tab.getAttribute(name) ];
      if (now == null) before.removeAttribute(name);
      else before.setAttribute(name, now);
      tab.setAttribute(name, was);
    });
  }

  // Replaced rather than morphed, so a map and globe start over as they would on a new page.
  draw(region, next) {
    const outlines = new Map([ ...region.querySelectorAll("[data-map-view-target='flat'] path[data-code]") ].map((path) => [ path.dataset.code, path.getAttribute("d") ]));
    next.querySelectorAll("path[data-code]").forEach((path) => path.setAttribute("d", outlines.get(path.dataset.code)));
    region.replaceChildren(...next.childNodes);
  }
}
