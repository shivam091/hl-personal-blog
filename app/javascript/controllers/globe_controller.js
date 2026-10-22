import { Controller } from "@hotwired/stimulus";

/*
  The countries are the flat map's own paths, copied and taken back from
  its Equal Earth projection to latitude and longitude, so the globe needs
  no shapes of its own and always shades and reads out as the map does.
*/
const A1 = 1.340264;
const A2 = -0.081106;
const A3 = 0.000893;
const A4 = 0.003796;
const M = Math.sqrt(3) / 2;
const RADIANS = Math.PI / 180;
const SVG = "http://www.w3.org/2000/svg";

export default class extends Controller {
  static targets = [ "svg", "countries", "graticule", "disc", "halo", "night", "spikes" ];
  static values = { focus: String };
  // Degrees a second, slow enough to read a country as it passes.
  static spin = 6;
  static slop = 4;
  // Short of the poles, where a drag would flip the globe over.
  static tilt = 80;
  // Long enough to see which way the world turned to reach a country.
  static flight = 700;
  // Short, so a fling settles rather than sending the world spinning away.
  static glide = 300;
  // A pause longer than this before letting go means the drag had stopped.
  static flingWithin = 80;
  static step = 1.6;
  // Past this the copied shapes show their corners.
  static reach = 6;
  static keyTurn = 15;
  static keyTwist = 15;
  /*
    A trackpad pinch can come as both a gesture and a ctrl-wheel; within this
    of a wheel, the gesture leaves zooming to it so the globe doesn't zoom twice.
  */
  static wheelEcho = 200;
  // Sun below the horizon, then civil and nautical twilight, so night deepens.
  static dusk = [ 0, 6, 12 ];
  // Any sooner would cut short the last countries fading in.
  static appearing = 800;

  connect() {
    const box = this.svgTarget.viewBox.baseVal;
    this.middle = box.width / 2;
    this.radius = Number(this.svgTarget.dataset.radius);
    this.centre = [ 0, 20 ];
    // Degrees clockwise, so a twist can leave north anywhere, as on a real globe in the hand.
    this.bearing = 0;
    this.zoom = 1;
    this.still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    this.auto = !this.still;
    this.paused = false;
    this.visible = false;
    this.pointers = new Map();
    this.observer = new IntersectionObserver(([ entry ]) => {
      this.visible = entry.isIntersecting;
      if (this.visible && !this.shapes) this.load();
      this.schedule();
    });
    this.observer.observe(this.element);

    /*
      The keys go to the readout, which holds focus as on every chart, yet
      Shift and an arrow must turn the globe rather than step to a country.
    */
    this.host = this.element.closest("[data-controller~='chart-tooltip']");
    this.keyed = (event) => this.key(event);
    this.shown = (event) => this.turnToShown(event);
    this.host?.addEventListener("keydown", this.keyed, true);
    this.host?.addEventListener("chart-tooltip:show", this.shown);
    // Safari's only way of passing on a trackpad's twist; other browsers keep it.
    this.gestured = (event) => this.gesture(event);
    for (const type of [ "gesturestart", "gesturechange", "gestureend" ]) this.element.addEventListener(type, this.gestured);
    // Night moves on while the globe stands still.
    this.clock = setInterval(() => this.schedule(), 60_000);
    this.announce();
  }

  disconnect() {
    this.observer.disconnect();
    this.host?.removeEventListener("keydown", this.keyed, true);
    this.host?.removeEventListener("chart-tooltip:show", this.shown);
    for (const type of [ "gesturestart", "gesturechange", "gestureend" ]) this.element.removeEventListener(type, this.gestured);
    clearInterval(this.clock);
    clearTimeout(this.appeared);
    if (this.frame) cancelAnimationFrame(this.frame);
    this.frame = null;
  }

  // Only once shown, so a page that never turns to the globe never pays for it.
  load() {
    const flat = this.element.closest("[data-controller~='map-view']")?.querySelector("[data-map-view-target='flat'] svg");
    if (!flat) return;

    const { width, height } = flat.viewBox.baseVal;
    const scale = width / (2 * Math.PI / (M * A1));
    const unproject = (x, y) => this.vector(...this.inverse((x - width / 2) / scale, (height / 2 - y) / scale));
    this.countriesTarget.replaceChildren();
    this.spikesTarget.replaceChildren();
    this.shapes = [ ...flat.querySelectorAll("path[data-code]") ].map((path) => {
      const copy = path.cloneNode(false);
      copy.removeAttribute("d");
      copy.removeAttribute("data-active");
      this.countriesTarget.append(copy);
      const flatRings = path.getAttribute("d").split("M").filter(Boolean).map((part) => {
        const numbers = part.replace(/[LZ]/g, " ").trim().split(/\s+/).map(Number);
        const ring = [];
        for (let i = 0; i + 1 < numbers.length; i += 2) ring.push([ numbers[i], numbers[i + 1] ]);
        return ring;
      });
      const anchor = this.anchor(flatRings);
      return {
        path: copy, rings: flatRings.map((ring) => ring.map((point) => unproject(...point))),
        middle: anchor && unproject(...anchor), count: Number(path.dataset.count) || 0
      };
    });
    this.raise();
    this.appear();
    this.graticule = this.lines();
    if (!this.placed) this.centre = this.centreFor(this.focusValue) ?? this.centre;
    this.placed = true;
  }

  /*
    As well as shading, since shading on a log scale can't show how far
    ahead the top countries are. A floor keeps the smallest visible.
  */
  raise() {
    const most = Math.max(0, ...this.shapes.map(({ count }) => count));
    this.shapes.forEach((shape) => {
      if (!shape.count || !shape.middle) return;

      const path = document.createElementNS(SVG, "path");
      path.setAttribute("class", "chart-appear");
      path.style.setProperty("--chart-delay", shape.path.style.getPropertyValue("--chart-delay"));
      this.spikesTarget.append(path);
      shape.spike = { path, height: 0.04 + 0.3 * shape.count / most };
    });
  }

  /*
    A morph copies the countries again, which would replay the fade though no
    figure had changed; and a class left on would replay it whenever a country
    turned back into view.
  */
  appear() {
    const figures = this.shapes.map(({ count }) => count).join();
    const settle = () => this.svgTarget.querySelectorAll(".chart-appear").forEach((path) => path.classList.remove("chart-appear"));
    clearTimeout(this.appeared);
    if (figures === this.figures) return settle();

    this.figures = figures;
    this.appeared = setTimeout(settle, this.constructor.appearing);
  }

  /*
    A morph leaves this controller connected but empties the countries to
    match the page's markup, and may reshade the map they copy, so they're
    copied again; the globe stays turned to where it was.
  */
  reload() {
    if (!this.shapes) return;

    this.shapes = null;
    if (this.visible) this.load();
    this.schedule();
  }

  // Newton's method on the latitude, as Equal Earth has no closed inverse.
  inverse(x, y) {
    let l = y;
    for (let i = 0; i < 12; i++) {
      const l2 = l * l;
      const l6 = l2 * l2 * l2;
      const step = (l * (A1 + A2 * l2 + l6 * (A3 + A4 * l2)) - y) / (A1 + 3 * A2 * l2 + l6 * (7 * A3 + 9 * A4 * l2));
      l -= step;
      if (Math.abs(step) < 1e-9) break;
    }
    const l2 = l * l;
    const l6 = l2 * l2 * l2;
    const lambda = M * x * (A1 + 3 * A2 * l2 + l6 * (7 * A3 + 9 * A4 * l2)) / Math.cos(l);
    return [ lambda / RADIANS, Math.asin(Math.max(-1, Math.min(1, Math.sin(l) / M))) / RADIANS ];
  }

  vector(lon, lat) {
    const phi = lat * RADIANS;
    const lambda = lon * RADIANS;
    return [ Math.cos(phi) * Math.cos(lambda), Math.cos(phi) * Math.sin(lambda), Math.sin(phi) ];
  }

  /*
    On the largest piece of land, so islands and a detailed coast can't
    pull a spike, or the turn to a country, out to sea. Found on the flat
    map, whose areas are true and whose pieces never cross the date line.
    A crescent's centre can fall outside it, so then the middle of the
    widest stretch of land through that centre is used instead.
  */
  anchor(rings) {
    let best = null;
    let most = 0;
    rings.forEach((ring) => {
      const area = Math.abs(this.area(ring));
      if (area > most) [ best, most ] = [ ring, area ];
    });
    if (!best) return rings[0]?.[0] ?? null;

    const area = this.area(best);
    let x = 0;
    let y = 0;
    best.forEach(([ x1, y1 ], i) => {
      const [ x2, y2 ] = best[(i + 1) % best.length];
      const cross = x1 * y2 - x2 * y1;
      x += (x1 + x2) * cross;
      y += (y1 + y2) * cross;
    });
    const centre = [ x / (6 * area), y / (6 * area) ];
    return this.inside(best, centre) ? centre : this.widest(best, centre[1]) ?? centre;
  }

  area(ring) {
    return ring.reduce((sum, [ x1, y1 ], i) => {
      const [ x2, y2 ] = ring[(i + 1) % ring.length];
      return sum + x1 * y2 - x2 * y1;
    }, 0) / 2;
  }

  inside(ring, [ x, y ]) {
    let within = false;
    ring.forEach(([ x1, y1 ], i) => {
      const [ x2, y2 ] = ring[(i + 1) % ring.length];
      if ((y1 > y) !== (y2 > y) && x < x1 + (y - y1) * (x2 - x1) / (y2 - y1)) within = !within;
    });
    return within;
  }

  widest(ring, y) {
    const crossings = [];
    ring.forEach(([ x1, y1 ], i) => {
      const [ x2, y2 ] = ring[(i + 1) % ring.length];
      if ((y1 > y) !== (y2 > y)) crossings.push(x1 + (y - y1) * (x2 - x1) / (y2 - y1));
    });
    crossings.sort((a, b) => a - b);
    let best = null;
    for (let i = 0; i + 1 < crossings.length; i += 2) {
      if (!best || crossings[i + 1] - crossings[i] > best[1] - best[0]) best = [ crossings[i], crossings[i + 1] ];
    }
    return best && [ (best[0] + best[1]) / 2, y ];
  }

  /*
    Null, never the blank code itself, for a map with nothing counted: a
    blank centre isn't nullish, so callers' fallbacks would pass it on and
    every frame would fail, leaving the globe an empty ball.
  */
  centreFor(code) {
    const shape = code ? this.shapes?.find(({ path }) => path.dataset.code === code) : null;
    return shape ? this.centreOf(shape) : null;
  }

  centreOf(shape) {
    if (!shape.middle) return null;

    const [ x, y, z ] = shape.middle;
    return [ Math.atan2(y, x) / RADIANS, this.clampTilt(Math.atan2(z, Math.hypot(x, y)) / RADIANS) ];
  }

  clampTilt(lat) {
    const tilt = this.constructor.tilt;
    return Math.max(-tilt, Math.min(tilt, lat));
  }

  lines() {
    const lines = [];
    for (let lon = -180; lon < 180; lon += 30) {
      const line = [];
      for (let lat = -80; lat <= 80; lat += 2) line.push(this.vector(lon, lat));
      lines.push(line);
    }
    for (let lat = -60; lat <= 60; lat += 30) {
      const line = [];
      for (let lon = -180; lon <= 180; lon += 3) line.push(this.vector(lon, lat));
      lines.push(line);
    }
    return lines;
  }

  schedule() {
    if (this.frame || !this.shapes || !this.visible) return;

    this.frame = requestAnimationFrame((now) => this.tick(now));
  }

  get turning() {
    return this.auto && !this.paused && !this.press && !this.pinch && !this.twist;
  }

  tick(now) {
    this.frame = null;
    const gap = this.last ? Math.min(now - this.last, 100) : 0;
    if (this.flight) {
      const { from, to, start, bearing } = this.flight;
      const t = Math.min(Math.max((now - start) / this.constructor.flight, 0), 1);
      const eased = t < 0.5 ? 4 * t ** 3 : 1 - (2 - 2 * t) ** 3 / 2;
      this.centre = [ from[0] + (to[0] - from[0]) * eased, from[1] + (to[1] - from[1]) * eased ];
      this.bearing = bearing[0] + (bearing[1] - bearing[0]) * eased;
      if (t >= 1) this.flight = null;
    } else if (this.fling) {
      const fade = Math.exp(-gap / this.constructor.glide);
      this.centre = [ this.centre[0] + this.fling[0] * gap, this.clampTilt(this.centre[1] + this.fling[1] * gap) ];
      this.fling = this.fling.map((speed) => speed * fade);
      if (Math.hypot(...this.fling) < 0.002) this.fling = null;
    } else if (this.turning) {
      this.centre[0] -= this.constructor.spin * gap / 1000;
    }
    if (!this.flight) {
      this.centre[0] = this.wrap(this.centre[0]);
      this.bearing = this.wrap(this.bearing);
    }
    this.last = this.flight || this.fling || this.turning ? now : null;
    this.draw();
    const placed = `${this.centre} ${this.bearing} ${this.zoom}`;
    if (placed !== this.placedAt) this.follow();
    this.placedAt = placed;
    if (this.last) this.schedule();
  }

  draw() {
    const [ lon, lat ] = this.centre;
    const cl = Math.cos(lon * RADIANS);
    const sl = Math.sin(lon * RADIANS);
    const cp = Math.cos(lat * RADIANS);
    const sp = Math.sin(lat * RADIANS);
    const cb = Math.cos(this.bearing * RADIANS);
    const sb = Math.sin(this.bearing * RADIANS);
    // Orthographic, as a globe looks from afar, so depth alone says which side a point is on.
    const view = ([ x, y, z ]) => {
      const a = x * cl + y * sl;
      const across = y * cl - x * sl;
      const up = cp * z - sp * a;
      return [ across * cb + up * sb, up * cb - across * sb, sp * z + cp * a ];
    };
    const size = this.radius * this.zoom;
    const at = (x, y) => [ this.middle + size * x, this.middle - size * y ];
    const screen = (x, y) => at(x, y).map((value) => value.toFixed(1)).join(" ");

    if (this.drawnZoom !== this.zoom) {
      this.drawnZoom = this.zoom;
      this.discTargets.forEach((disc) => disc.setAttribute("r", size.toFixed(1)));
      // Off the edge of the frame once zoomed, and in the way of the countries.
      this.haloTargets.forEach((halo) => { halo.style.display = this.zoom > 1 ? "none" : ""; });
    }

    this.shapes.forEach((shape) => {
      const d = shape.rings.map((ring) => this.ring(ring, view, screen)).join("");
      /*
        Still a readout when out of sight, so the arrow keys reach every
        country and the globe turns to it; set only on a change, as each
        write restyles the page.
      */
      const shown = !!d;
      if (shape.shown !== shown) {
        shape.shown = shown;
        shape.path.style.display = shown ? "" : "none";
      }
      if (d) shape.path.setAttribute("d", d);
      if (shape.spike) shape.spike.path.setAttribute("d", this.spike(shape, view, at));
    });
    this.graticuleTarget.setAttribute("d", this.graticule.map((line) => this.line(line, view, screen)).join(""));
    this.shade(view, screen, size);
    // Else the readout's outline would stay where the country was as the globe turns.
    const outline = this.svgTarget.querySelector(":scope > g[data-outline]");
    if (outline?.source) {
      const d = outline.source.style.display === "none" ? "" : outline.source.getAttribute("d");
      outline.querySelectorAll("path").forEach((path) => path.setAttribute("d", d));
    }
  }

  /*
    A point on the far side is pushed out to the rim in its own direction,
    and the rim crossing found between neighbours, so a country going over
    the edge is cut along it rather than folded back across the face.
  */
  ring(ring, view, screen) {
    let out = "";
    let seen = false;
    let before = null;
    ring.forEach((point) => {
      const now = view(point);
      if (now[2] >= 0) seen = true;
      if (before && (before[2] >= 0) !== (now[2] >= 0)) out += `L${screen(...this.rim(before, now))}`;
      out += `${out ? "L" : "M"}${screen(...(now[2] >= 0 ? now : this.edge(now)))}`;
      before = now;
    });
    return seen ? `${out}Z` : "";
  }

  line(line, view, screen) {
    let out = "";
    let before = null;
    line.forEach((point) => {
      const now = view(point);
      if (now[2] >= 0) {
        out += `${before && before[2] >= 0 ? "L" : "M"}${screen(...(before && before[2] < 0 ? this.rim(before, now) : now))}`;
        if (before && before[2] < 0) out += `L${screen(...now)}`;
      } else if (before && before[2] >= 0) {
        out += `L${screen(...this.rim(before, now))}`;
      }
      before = now;
    });
    return out;
  }

  rim(from, to) {
    const t = from[2] / (from[2] - to[2]);
    return this.edge([ from[0] + t * (to[0] - from[0]), from[1] + t * (to[1] - from[1]) ]);
  }

  edge([ x, y ]) {
    const length = Math.hypot(x, y) || 1;
    return [ x / length, y / length ];
  }

  // A dot on top, so a spike seen end-on in the middle still shows.
  spike(shape, view, at) {
    const base = view(shape.middle);
    if (base[2] < 0) return "";

    const reach = 1 + shape.spike.height;
    const [ bx, by ] = at(base[0], base[1]);
    const [ tx, ty ] = at(base[0] * reach, base[1] * reach);
    const length = Math.hypot(tx - bx, ty - by);
    const [ px, py ] = length > 0.01 ? [ (by - ty) / length, (tx - bx) / length ] : [ 1, 0 ];
    const half = 1.8;
    const dot = 2.2;
    const n = (value) => value.toFixed(1);
    return `M${n(bx + px * half)} ${n(by + py * half)}L${n(tx)} ${n(ty)}L${n(bx - px * half)} ${n(by - py * half)}Z` +
      `M${n(tx + dot)} ${n(ty)}a${dot} ${dot} 0 1 0 ${-2 * dot} 0a${dot} ${dot} 0 1 0 ${2 * dot} 0Z`;
  }

  // As it is now, since a report's period has no one moment to light.
  shade(view, screen, size) {
    if (!this.hasNightTarget) return;

    const dark = view(this.sun().map((value) => -value));
    this.nightTargets.forEach((path, index) => {
      const below = this.constructor.dusk[index] ?? 0;
      path.setAttribute("d", this.cap(dark, (90 - below) * RADIANS, screen, size));
    });
  }

  // Close enough for a shadow drawn a few hundred pixels across.
  sun(now = new Date()) {
    const day = (now - Date.UTC(now.getUTCFullYear(), 0, 0)) / 864e5;
    const b = 2 * Math.PI * (day - 81) / 365;
    const late = 9.87 * Math.sin(2 * b) - 7.53 * Math.cos(b) - 1.5 * Math.sin(b);
    const declination = -23.44 * Math.cos(2 * Math.PI * (day + 10) / 365);
    const hours = now.getUTCHours() + now.getUTCMinutes() / 60 + now.getUTCSeconds() / 3600;
    return this.vector(-15 * (hours - 12 + late / 60), declination);
  }

  /*
    Not drawn as the countries are: night is as wide as a hemisphere, and
    pushing its far side out to the rim would fill the day side instead.
  */
  cap(centre, reach, screen, size) {
    const [ nx, ny, nz ] = centre;
    const aside = Math.abs(nz) < 0.9 ? [ 0, 0, 1 ] : [ 1, 0, 0 ];
    const e1 = this.unit(this.cross(centre, aside));
    const e2 = this.cross(centre, e1);
    const c = Math.cos(reach);
    const s = Math.sin(reach);
    const count = 96;
    const points = Array.from({ length: count }, (_, i) => {
      const t = 2 * Math.PI * i / count;
      return [ 0, 1, 2 ].map((axis) => centre[axis] * c + (e1[axis] * Math.cos(t) + e2[axis] * Math.sin(t)) * s);
    });
    const seen = points.map((point) => point[2] >= 0);

    if (seen.every(Boolean)) return `M${points.map((point) => screen(point[0], point[1])).join("L")}Z`;
    if (!seen.some(Boolean)) {
      return nz > 0 ? `M${screen(1, 0)}A${size} ${size} 0 1 0 ${screen(-1, 0)}A${size} ${size} 0 1 0 ${screen(1, 0)}Z` : "";
    }

    const start = seen.findIndex((shown, i) => shown && !seen[(i + count - 1) % count]);
    const first = this.rim(points[(start + count - 1) % count], points[start]);
    let out = `M${screen(...first)}`;
    let exit = null;
    for (let k = 0; k < count; k++) {
      const i = (start + k) % count;
      const before = points[(i + count - 1) % count];
      if (seen[i]) {
        if (k > 0 && !seen[(i + count - 1) % count]) out += this.arc(exit, this.rim(before, points[i]), centre, c, screen);
        out += `L${screen(points[i][0], points[i][1])}`;
      } else if (seen[(i + count - 1) % count]) {
        exit = this.rim(before, points[i]);
        out += `L${screen(...exit)}`;
      }
    }
    return `${out}${this.arc(exit, first, centre, c, screen)}Z`;
  }

  arc(from, to, [ nx, ny ], c, screen) {
    const a0 = Math.atan2(from[1], from[0]);
    let delta = ((Math.atan2(to[1], to[0]) - a0) % (2 * Math.PI) + 3 * Math.PI) % (2 * Math.PI) - Math.PI;
    const mid = a0 + delta / 2;
    if (Math.cos(mid) * nx + Math.sin(mid) * ny < c - 1e-9) delta -= Math.sign(delta || 1) * 2 * Math.PI;
    const steps = Math.max(1, Math.ceil(Math.abs(delta) / (4 * RADIANS)));
    let out = "";
    for (let j = 1; j <= steps; j++) {
      const angle = a0 + delta * j / steps;
      out += `L${screen(Math.cos(angle), Math.sin(angle))}`;
    }
    return out;
  }

  cross([ ax, ay, az ], [ bx, by, bz ]) {
    return [ ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx ];
  }

  unit(vector) {
    const length = Math.hypot(...vector) || 1;
    return vector.map((value) => value / length);
  }

  // Turning stops, since a country asked for should stay in front to be read.
  fly(to, { stop = true, bearing = this.flight?.bearing[1] ?? this.bearing } = {}) {
    if (!to || !this.shapes) return;

    if (stop) this.stopTurning();
    this.fling = null;
    const from = [ ...this.centre ];
    const target = [ from[0] + this.wrap(to[0] - from[0]), this.clampTilt(to[1]) ];
    const turn = [ this.bearing, this.bearing + this.wrap(bearing - this.bearing) ];
    if (this.still) {
      this.flight = null;
      this.centre = target;
      this.bearing = turn[1];
    } else {
      this.flight = { from, to: target, bearing: turn, start: performance.now() };
    }
    this.schedule();
  }

  wrap(degrees) {
    return ((((degrees + 180) % 360) + 360) % 360) - 180;
  }

  /*
    A move across the screen as latitude and longitude, undoing the twist,
    so the ground follows the pointer whichever way north points.
  */
  ground(dx, dy, perPixel) {
    const cb = Math.cos(this.bearing * RADIANS);
    const sb = Math.sin(this.bearing * RADIANS);
    const across = dx * cb + dy * sb;
    const down = dy * cb - dx * sb;
    return [ -across * perPixel, down * perPixel ];
  }

  turnToShown({ target, detail }) {
    if (target !== this.host || detail?.pointer || !this.shapes) return;

    const shape = this.shapes.find(({ path }) => path === this.tooltip?.active);
    if (shape) this.fly(this.centreOf(shape));
  }

  // A readout opened on a country that then turns away would point at nothing.
  follow() {
    const tooltip = this.tooltip;
    const hit = tooltip?.active;
    if (!hit || !this.countriesTarget.contains(hit)) return;

    if (hit.style.display === "none") {
      if (!this.flight) tooltip.hide();
      return;
    }
    const box = hit.getBoundingClientRect();
    tooltip.place(box.left + box.width / 2, box.top, hit);
  }

  get tooltip() {
    return this.host && this.application.getControllerForElementAndIdentifier(this.host, "chart-tooltip");
  }

  key(event) {
    if (!this.shapes || this.element.closest("[hidden]")) return;

    const turns = { ArrowLeft: [ -1, 0 ], ArrowRight: [ 1, 0 ], ArrowUp: [ 0, -1 ], ArrowDown: [ 0, 1 ] };
    const twists = { "[": -1, "]": 1 };
    if (event.shiftKey && event.key in turns) {
      /*
        The way a drag would go, so keys and pointer agree; less when zoomed,
        so a press doesn't skip past everything in view.
      */
      const [ across, down ] = this.ground(...turns[event.key], this.constructor.keyTurn / this.zoom);
      const from = this.flight?.to ?? this.centre;
      this.fly([ from[0] + across, from[1] + down ]);
    } else if (event.key in twists) {
      const from = this.flight?.bearing[1] ?? this.bearing;
      this.fly(this.flight?.to ?? this.centre, { stop: false, bearing: from + twists[event.key] * this.constructor.keyTwist });
    } else if (event.key === "+" || event.key === "=") {
      this.in();
    } else if (event.key === "-" || event.key === "_") {
      this.out();
    } else {
      return;
    }
    event.preventDefault();
    event.stopImmediatePropagation();
  }

  in() {
    this.setZoom(this.zoom * this.constructor.step);
  }

  out() {
    this.setZoom(this.zoom / this.constructor.step);
  }

  // Only with ctrl or cmd held, as on the flat map, so the page still scrolls past.
  wheel(event) {
    if (!event.ctrlKey && !event.metaKey) return;

    event.preventDefault();
    this.wheeledAt = event.timeStamp;
    this.setZoom(this.zoom / Math.exp(event.deltaY * 0.01));
  }

  setZoom(value) {
    const reach = this.constructor.reach;
    const zoom = Math.min(reach, Math.max(1, value));
    if (Math.abs(zoom - this.zoom) < 1e-6) return;

    this.zoom = zoom;
    // Only once zoomed does a finger turn the globe up and down; before that it scrolls the page.
    this.element.style.touchAction = zoom > 1 ? "none" : "";
    this.dispatch("move", { prefix: "map-zoom", detail: { canIn: zoom < reach - 1e-6, canOut: zoom > 1 + 1e-6 } });
    this.schedule();
  }

  toggle() {
    this.auto = !this.auto;
    if (this.auto) this.fling = null;
    this.announce();
    this.schedule();
  }

  reset() {
    this.setZoom(1);
    this.fly(this.centreFor(this.focusValue) ?? [ 0, 20 ], { stop: false, bearing: 0 });
  }

  stopTurning() {
    if (!this.auto) return;

    this.auto = false;
    this.announce();
  }

  // For the toolbar's button, which sits outside this controller.
  announce() {
    this.dispatch("spin", { detail: { on: this.auto } });
  }

  /*
    The press is left to the readout until it moves, so a click still opens
    a country; once it turns the globe the readout is told to let go, as it
    is when the flat map pans.
  */
  grab(event) {
    if (event.pointerType === "touch") {
      this.pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      if (this.pointers.size === 2) {
        event.stopPropagation();
        this.press = null;
        this.pinch = { span: this.spread(), zoom: this.zoom, angle: this.angle(), bearing: this.bearing };
        this.flight = null;
        this.dispatch("move", { prefix: "map-zoom" });
        return;
      }
    }
    if (this.pinch || (event.pointerType === "mouse" && event.button !== 0)) return;

    this.flight = null;
    this.fling = null;
    // With Shift held a mouse twists, as two fingers do, since it has only one point to turn about.
    const twist = event.shiftKey && event.pointerType !== "touch";
    this.press = { id: event.pointerId, x: event.clientX, y: event.clientY, centre: [ ...this.centre ], bearing: this.bearing, twist, taken: false };
  }

  drag(event) {
    const finger = this.pointers.get(event.pointerId);
    if (finger) Object.assign(finger, { x: event.clientX, y: event.clientY });
    if (this.pinch) {
      event.stopPropagation();
      // The finger left after the other lifts has nothing to be measured against.
      if (this.pointers.size < 2) return;
      const span = this.spread();
      if (span > 0 && this.pinch.span > 0) this.setZoom(this.pinch.zoom * span / this.pinch.span);
      this.bearing = this.pinch.bearing + this.wrap(this.angle() - this.pinch.angle);
      this.schedule();
      return;
    }

    const press = this.press;
    if (!press || press.id !== event.pointerId) return;

    const dx = event.clientX - press.x;
    const dy = event.clientY - press.y;
    if (!press.taken) {
      if (Math.hypot(dx, dy) < this.constructor.slop) return;
      press.taken = true;
      this.stopTurning();
      this.element.setPointerCapture?.(event.pointerId);
      this.dispatch("move", { prefix: "map-zoom" });
    }
    event.stopPropagation();
    if (press.twist) {
      const box = this.svgTarget.getBoundingClientRect();
      const middle = [ box.left + box.width / 2, box.top + box.height / 2 ];
      const turned = this.angle([ middle, [ event.clientX, event.clientY ] ]) - this.angle([ middle, [ press.x, press.y ] ]);
      this.bearing = press.bearing + this.wrap(turned);
      return this.schedule();
    }
    // So the ground under the pointer keeps up with it near the middle.
    const perPixel = 1 / RADIANS / (this.radius * this.zoom * this.svgTarget.getBoundingClientRect().width / (this.middle * 2));
    const [ across, down ] = this.ground(dx, dy, perPixel);
    this.centre = [ press.centre[0] + across, this.clampTilt(press.centre[1] + down) ];
    this.measure(press, event.timeStamp);
    this.schedule();
  }

  // Smoothed over the last few moves, since one alone is jittery.
  measure(press, now) {
    const last = press.sample;
    if (last && now > last.at) {
      const speed = [ 0, 1 ].map((axis) => (this.centre[axis] - last.centre[axis]) / (now - last.at));
      press.speed = press.speed ? press.speed.map((old, axis) => old * 0.4 + speed[axis] * 0.6) : speed;
    }
    press.sample = { at: now, centre: [ ...this.centre ] };
  }

  release(event) {
    if (this.pointers.delete(event.pointerId) && this.pinch) {
      event.stopPropagation();
      // What's left of a pinch is a finger that shouldn't start a turn.
      if (!this.pointers.size) this.pinch = null;
      return;
    }

    const press = this.press;
    if (!press || press.id !== event.pointerId) return;

    this.press = null;
    if (press.taken) {
      event.stopPropagation();
      if (!this.still && press.speed && event.timeStamp - press.sample.at < this.constructor.flingWithin) {
        const speed = Math.hypot(...press.speed);
        const most = 0.25;
        this.fling = speed > most ? press.speed.map((value) => value * most / speed) : press.speed;
      }
    } else if (event.type === "pointerup") {
      const shape = this.shapes?.find(({ path }) => path === event.target);
      if (shape) this.fly(this.centreOf(shape));
    }
    this.schedule();
  }

  spread() {
    const [ a, b ] = [ ...this.pointers.values() ];
    return Math.hypot(a.x - b.x, a.y - b.y);
  }

  // Clockwise on screen, as the bearing is.
  angle([ a, b ] = [ ...this.pointers.values() ].map(({ x, y }) => [ x, y ])) {
    return Math.atan2(b[1] - a[1], b[0] - a[0]) / RADIANS;
  }

  gesture(event) {
    event.preventDefault();
    if (event.type === "gestureend") {
      this.twist = null;
      return this.schedule();
    }
    // A touch screen's twist already arrives as two pointers.
    if (this.pinch) return;

    if (event.type === "gesturestart") {
      this.flight = null;
      this.fling = null;
      this.twist = { bearing: this.bearing, zoom: this.zoom };
      this.dispatch("move", { prefix: "map-zoom" });
      return;
    }
    if (!this.twist) return;

    this.bearing = this.twist.bearing + event.rotation;
    if (!(event.timeStamp - this.wheeledAt < this.constructor.wheelEcho)) this.setZoom(this.twist.zoom * event.scale);
    this.schedule();
  }

  // While read, so a country doesn't slide out from under the pointer.
  pause() {
    this.paused = true;
  }

  resume() {
    this.paused = false;
    this.schedule();
  }
}
