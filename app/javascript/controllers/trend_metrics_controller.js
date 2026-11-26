import { Controller } from "@hotwired/stimulus";
import { Turbo } from "@hotwired/turbo-rails";

// The figures a position is read beside; any other stands alone.
const POSITIONED = [ "clicks", "impressions", "ctr" ];

/*
  Asking the server on every tick would hold the chart up for figures it had
  already worked out. Morphed rather than replaced, so lines still ticked
  aren't drawn again.
*/
export default class extends Controller {
  static targets = [ "box" ];
  static values = { usual: String, base: String };

  disconnect() {
    clearTimeout(this.pending);
  }

  change({ target }) {
    this.pair(target);
    const url = new URL(window.location.href);
    this.carry(url.searchParams);
    if (!this.redraw()) return Turbo.visit(url.toString(), { action: "replace", refresh: { method: "morph", scroll: "preserve" } });

    this.boxTargets.forEach((box) => box.toggleAttribute("checked", box.checked));
    Turbo.navigator.history.replace(url);
    // Else Turbo would keep this page for the address it was first opened at.
    Turbo.session.view.lastRenderedLocation = url;
  }

  // Position stays while another figure still needs it, else unticking one would clear them all.
  pair(box) {
    const position = this.boxTargets.find(({ value }) => value === "position");
    if (!position) return;

    const beside = this.boxTargets.filter(({ value }) => POSITIONED.includes(value));
    if (box === position) {
      if (!box.checked) beside.forEach((other) => { other.checked = false; });
    } else if (beside.includes(box)) {
      if (box.checked) position.checked = true;
      else if (beside.every((other) => !other.checked)) position.checked = false;
    }
  }

  get picked() {
    return this.boxTargets.filter((box) => box.checked).map((box) => box.value);
  }

  // So the usual pair keeps one address, the one without it, as the server's own links have.
  carry(params) {
    const trend = this.picked.join(",");
    if (trend === this.usualValue) params.delete("trend");
    else params.set("trend", trend);
  }

  redraw() {
    // Rows are filtered only by figures shown, so which rows are left would change too.
    const params = new URLSearchParams(window.location.search);
    if (this.boxTargets.some((box) => params.has(`row_${box.value}`))) return false;

    const parts = [ ...document.querySelectorAll("[data-trend-full]") ].map((full) => (
      { name: full.dataset.trendFull, region: document.querySelector(`[data-trend-region="${full.dataset.trendFull}"]`), full: JSON.parse(full.textContent) }
    ));
    const chart = parts.find(({ name }) => name === "chart");
    if (!chart) return false;

    parts.filter((part) => part !== chart).forEach(({ region, full }) => Turbo.morphChildren(region, this.columns(full)));
    this.drawChart(chart);
    this.relink();
    return true;
  }

  drawChart({ region, full }) {
    clearTimeout(this.pending);
    const next = this.chart(full);
    const motions = [ ...region.querySelectorAll("[data-controller~='chart-motion']") ]
      .map((element) => this.application.getControllerForElementAndIdentifier(element, "chart-motion")).filter(Boolean);
    const wait = Math.max(0, ...motions.map((motion) => motion.prepare(next, region)));
    const draw = () => {
      Turbo.morphChildren(region, next);
      motions.forEach((motion) => motion.slide());
    };
    if (wait) this.pending = setTimeout(draw, wait);
    else draw();
  }

  // The only figure ticked can be one with no column, which would leave the table empty.
  columns({ html }) {
    const part = this.parse(html);
    if (this.picked.some((figure) => part.querySelector(`[data-figure="${figure}"]`))) this.prune(part);
    return part;
  }

  chart({ html, empty, axes, names }) {
    const { picked } = this;
    if (!picked.length) return this.parse(empty);

    const part = this.parse(html);
    this.prune(part);
    part.querySelectorAll("[data-axes]").forEach((side) => {
      side.innerHTML = side.dataset.axes.split(",").map((place) => axes[picked[place]]?.[place] ?? "").join("");
    });
    part.querySelectorAll("[data-tip]").forEach((hit) => {
      const tip = JSON.parse(hit.dataset.tip);
      tip.rows = tip.rows.filter(({ figure }) => !figure || picked.includes(figure));
      hit.dataset.tip = JSON.stringify(tip);
    });
    const sentence = (figures) => new Intl.ListFormat("en-US").format(figures.map((figure) => names[figure]));
    const every = sentence(Object.keys(names));
    part.querySelectorAll("[aria-label]").forEach((element) => {
      element.setAttribute("aria-label", element.getAttribute("aria-label").replace(every, sentence(picked)));
    });
    return part;
  }

  parse(html) {
    const part = document.createElement("div");
    part.innerHTML = html;
    return part;
  }

  // A column with no tile can't be ticked back, so it has to stay.
  prune(part) {
    const left = new Set(this.boxTargets.filter((box) => !box.checked).map((box) => box.value));
    part.querySelectorAll("[data-figure]").forEach((element) => { if (left.has(element.dataset.figure)) element.remove(); });
  }

  // So sorting, paging or another tab keeps what's ticked now, not what was when the page came.
  relink() {
    [ [ "a[href]", "href" ], [ "option[value]", "value" ] ].forEach(([ selector, name ]) => {
      document.querySelectorAll(selector).forEach((element) => {
        const url = this.within(element.getAttribute(name));
        if (!url) return;

        const before = url.searchParams.get("trend");
        this.carry(url.searchParams);
        if (url.searchParams.get("trend") !== before) element.setAttribute(name, `${url.pathname}${url.search}${url.hash}`);
      });
    });
    document.querySelectorAll("form[method=get]").forEach((form) => {
      if (!this.within(form.getAttribute("action") ?? window.location.pathname)) return;

      const params = new URLSearchParams();
      this.carry(params);
      form.querySelectorAll("input[type=hidden][name=trend]").forEach((input) => input.remove());
      if (!params.has("trend")) return;

      const input = Object.assign(document.createElement("input"), { type: "hidden", name: "trend", value: params.get("trend") });
      form.append(input);
    });
  }

  // Elsewhere the figures ticked here mean nothing.
  within(address) {
    if (!address?.startsWith("/")) return null;

    const url = new URL(address, window.location.origin);
    return url.pathname === this.baseValue || url.pathname.startsWith(`${this.baseValue}/`) ? url : null;
  }
}
