import { Turbo } from "@hotwired/turbo-rails";

/*
  Shared by the controls that change a page with what it already holds rather
  than asking the server, which has to leave it as the server would have.
*/
export function choices(param) {
  // The page on its way would undo the change, so it has to be asked for too.
  if (Turbo.navigator.currentVisit?.state === "started") return [];

  return [ ...document.querySelectorAll(`script[data-in-place="${param}"]`) ].map((script) => (
    { region: script.previousElementSibling, usual: script.dataset.usual, html: JSON.parse(script.textContent) }
  ));
}

export function parse(html) {
  const part = document.createElement("div");
  part.innerHTML = html;
  return part;
}

/*
  Morphed rather than replaced, so lines that stay aren't drawn again. Returns
  the timer when the old chart has to leave first, for a later change to clear.
*/
export function redraw(application, region, next) {
  const motions = [ ...region.querySelectorAll("[data-controller~='chart-motion']") ]
    .map((element) => application.getControllerForElementAndIdentifier(element, "chart-motion")).filter(Boolean);
  const wait = Math.max(0, ...motions.map((motion) => motion.prepare(next, region)));
  const draw = () => {
    Turbo.morphChildren(region, next);
    motions.forEach((motion) => motion.slide());
  };
  if (wait) return setTimeout(draw, wait);

  draw();
}

export function keepAddress(url) {
  Turbo.navigator.history.replace(url);
  // Else Turbo would keep this page for the address it was first opened at.
  Turbo.session.view.lastRenderedLocation = url;
}

// So the usual choice keeps one address, the one without it, as the server's own links have.
export function choose(params, param, value, usual) {
  if (value === usual) params.delete(param);
  else params.set(param, value);
}

/*
  So another period or country keeps what's picked now, not what was when the
  page came. The site's menu is left alone, as it opens a page afresh; an
  export has an address of its own, so one that follows the choice says so.
*/
export function relink(param, value, usual) {
  const main = document.querySelector("main");
  main.querySelectorAll("a[href^='/']").forEach((link) => {
    const url = new URL(link.getAttribute("href"), window.location.origin);
    if (link.dataset.inPlaceChoice === param) return;
    if (url.pathname !== window.location.pathname && link.dataset.inPlaceFollow !== param) return;

    const before = url.search;
    choose(url.searchParams, param, value, usual);
    if (url.search !== before) link.setAttribute("href", `${url.pathname}${url.search}${url.hash}`);
  });
  main.querySelectorAll("form[method=get]").forEach((form) => {
    if (new URL(form.action).pathname !== window.location.pathname) return;

    form.querySelectorAll(`input[type=hidden][name="${param}"]`).forEach((input) => input.remove());
    if (value !== usual) form.append(Object.assign(document.createElement("input"), { type: "hidden", name: param, value }));
  });
}

// Together, since links left as they were would undo the choice on the next click.
export function settle(param, value, usual) {
  const url = new URL(window.location.href);
  choose(url.searchParams, param, value, usual);
  keepAddress(url);
  relink(param, value, usual);
}
